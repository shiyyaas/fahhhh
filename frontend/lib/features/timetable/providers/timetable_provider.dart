import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../home/widgets/status_badge.dart';
import '../models/timetable_slot.dart';
import '../../../core/network/api_client.dart';
import '../repositories/timetable_repository.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/models/user_role.dart';

part 'timetable_provider.g.dart';

// Reactive selected date state.
@riverpod
class SelectedDate extends _$SelectedDate {
  @override
  DateTime build() => DateTime.now();

  void selectDate(DateTime date) {
    state = date;
  }
}

// Kept for compatibility with existing attendance-related code.
class Student {
  final String rollNumber;
  final String name;

  const Student({required this.rollNumber, required this.name});
}

@riverpod
class TimetableNotifier extends _$TimetableNotifier {
  @override
  List<TimetableSlot> build() => [];

  /// Replaces the local list after a successful backend fetch.
  void loadSlots(List<TimetableSlot> slots) {
    state = slots;
  }

  /// Local-only update. Keep this for UI-only changes such as attendance.
  /// For HOD timetable edits, call saveSlot() instead.
  void updateSlot(TimetableSlot updatedSlot) {
    state = [
      for (final slot in state)
        if (slot.id == updatedSlot.id) updatedSlot else slot,
    ];
  }

  /// Creates a timetable entry in MongoDB and adds the server-returned record.
  Future<TimetableSlot> createSlot(TimetableSlot slot) async {
    final repository = ref.read(timetableRepositoryProvider);
    final createdSlot = await repository.createTimetable(slot);

    state = [...state.where((item) => item.id != createdSlot.id), createdSlot];
    _invalidateTimetableQueries();
    return createdSlot;
  }

  /// Updates an existing MongoDB timetable entry and replaces local state.
  Future<TimetableSlot> saveSlot(TimetableSlot slot) async {
    if (slot.id.isEmpty) {
      throw ArgumentError(
        'Cannot update a timetable entry without a MongoDB ID.',
      );
    }

    final repository = ref.read(timetableRepositoryProvider);
    final savedSlot = await repository.updateTimetable(slot);

    state = [
      for (final item in state)
        if (item.id == savedSlot.id) savedSlot else item,
    ];
    _invalidateTimetableQueries();
    return savedSlot;
  }

  /// Deletes an entry from MongoDB, then removes it from local state.
  Future<void> deleteSlot(String id) async {
    if (id.isEmpty) {
      throw ArgumentError('Timetable ID is required.');
    }

    final repository = ref.read(timetableRepositoryProvider);
    await repository.deleteTimetable(id);

    state = state.where((slot) => slot.id != id).toList();
    _invalidateTimetableQueries();
  }

  void saveAttendance(String slotId, Map<String, AttendanceStatus> attendance) {
    state = [
      for (final slot in state)
        if (slot.id == slotId)
          slot.copyWith(
            status: AttendanceStatus.recorded,
            studentAttendance: attendance,
          )
        else
          slot,
    ];
  }

  void resetAll() {
    ref.invalidateSelf();
  }

  void _invalidateTimetableQueries() {
    ref.invalidate(allTimetableProvider);
    ref.invalidate(batchTimetableProvider);
    ref.invalidate(teacherTimetableProvider);
    ref.invalidate(currentUserTimetableProvider);
  }
}

final timetableRepositoryProvider = Provider<TimetableRepository>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return TimetableRepository(apiClient: apiClient);
});

/// All timetable entries — used by HOD.
final allTimetableProvider = FutureProvider<List<TimetableSlot>>((ref) async {
  final repository = ref.watch(timetableRepositoryProvider);
  return repository.getAllTimetable();
});

final batchTimetableProvider =
    FutureProvider.family<List<TimetableSlot>, String>((ref, batchId) async {
      final repository = ref.watch(timetableRepositoryProvider);
      return repository.getBatchTimetable(batchId);
    });

final teacherTimetableProvider =
    FutureProvider.family<List<TimetableSlot>, String>((ref, teacherId) async {
      final repository = ref.watch(timetableRepositoryProvider);
      return repository.getTeacherTimetable(teacherId);
    });

final currentUserTimetableProvider = FutureProvider<List<TimetableSlot>>((
  ref,
) async {
  final user = ref.watch(authProvider).user;
  if (user == null) {
    throw StateError('Sign in to load a timetable.');
  }
  if (user.isHOD) return ref.watch(allTimetableProvider.future);
  if (user.role == UserRole.student) {
    final batchId = user.batchId;
    if (batchId == null || batchId.isEmpty) {
      throw StateError('Your account is not linked to a batch.');
    }
    return ref.watch(batchTimetableProvider(batchId).future);
  }

  final teacherId = user.teacherId ?? user.profileId;
  if (teacherId == null || teacherId.isEmpty) {
    throw StateError('Your account is not linked to a teacher profile.');
  }
  return ref.watch(teacherTimetableProvider(teacherId).future);
});

// Home shows an HOD's own teaching schedule; timetable administration keeps
// using the department-wide currentUserTimetableProvider.
final homeTimetableProvider = FutureProvider<List<TimetableSlot>>((ref) async {
  final user = ref.watch(authProvider).user;
  if (user?.isHOD ?? false) {
    final teacherId = user?.teacherId ?? user?.profileId;
    if (teacherId == null || teacherId.isEmpty) {
      throw StateError('Your account is not linked to a teacher profile.');
    }
    return ref.watch(teacherTimetableProvider(teacherId).future);
  }
  return ref.watch(currentUserTimetableProvider.future);
});
