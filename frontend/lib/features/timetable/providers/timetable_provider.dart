import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../auth/providers/auth_provider.dart';
import '../../auth/models/user_role.dart';
import '../../department/models/department_class.dart';
import '../../department/providers/department_provider.dart';
import '../../home/widgets/status_badge.dart';
import '../models/timetable_slot.dart';
import '../../../core/network/api_client.dart';
import '../repositories/timetable_repository.dart';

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

    // The create response is not populated, so keep the names the HOD picked
    // instead of showing "Subject / Teacher / Class" until the next refetch.
    final displaySlot = createdSlot.copyWith(
      subjectName: slot.subjectName,
      teacherName: slot.teacherName,
      classId: slot.classId,
      subjectId: slot.subjectId,
      teacherId: slot.teacherId,
      batchId: slot.batchId,
    );

    state = [...state.where((item) => item.id != displaySlot.id), displaySlot];
    _invalidateTimetableQueries();
    return displaySlot;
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

  void markRecorded(String slotId) {
    state = [
      for (final slot in state)
        if (slot.id == slotId)
          slot.copyWith(status: AttendanceStatus.recorded)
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
    ref.invalidate(userTimetableProvider);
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

final classTimetableProvider =
    FutureProvider.family<List<TimetableSlot>, String>((ref, classId) async {
      if (classId.isEmpty) {
        throw const TimetableScopeException(
          'Choose a class to view its timetable.',
        );
      }
      if (RegExp(r'^[a-fA-F0-9]{24}$').hasMatch(classId)) {
        return ref.watch(batchTimetableProvider(classId).future);
      }
      final classes = await ref.watch(departmentClassesProvider.future);
      final matches = classes.where(
        (batch) =>
            batch.id != null &&
            batch.name.trim().toLowerCase() == classId.toLowerCase(),
      );
      if (matches.length != 1) {
        throw const TimetableScopeException(
          'Unable to identify the selected class.',
        );
      }
      return ref.watch(batchTimetableProvider(matches.single.id!).future);
    });

final currentUserTimetableProvider = userTimetableProvider;

// Home shows an HOD's own teaching schedule; timetable administration keeps
// using the department-wide currentUserTimetableProvider.
final homeTimetableProvider = FutureProvider<List<TimetableSlot>>((ref) async {
  final user = ref.watch(authProvider).user;
  if (user?.isHOD ?? false) {
    final teacherId = user?.teacherId ?? user?.profileId;
    if (teacherId == null || teacherId.isEmpty) {
      throw const TimetableScopeException('Your account is not linked to a teacher profile.');
    }
    return ref.watch(teacherTimetableProvider(teacherId).future);
  }
  return ref.watch(currentUserTimetableProvider.future);
});

/// Thrown when the app cannot resolve which slice of the timetable the current
/// user is allowed to read.
class TimetableScopeException implements Exception {
  final String message;
  const TimetableScopeException(this.message);

  @override
  String toString() => message;
}

/// The student's own batch. `GET /api/batches` is scoped by the backend, so a
/// student only ever receives their own batch.
final studentBatchProvider = FutureProvider<DepartmentClass?>((ref) async {
  final auth = ref.watch(authProvider);
  if (auth.role != UserRole.student) return null;

  final user = auth.user;
  if (user?.batchId != null && user!.batchId!.isNotEmpty) {
    return DepartmentClass(
      id: user.batchId,
      name: user.className ?? '',
      classTeacher: '',
      attendancePercent: 0,
    );
  }

  final classes = await ref.watch(departmentRepositoryProvider).getClasses();
  if (classes.isEmpty) return null;

  final target = (user?.className ?? '').trim().toLowerCase();
  if (target.isNotEmpty) {
    for (final item in classes) {
      if (item.name.trim().toLowerCase() == target) return item;
    }
  }
  // `GET /api/batches` is scoped to the caller, so a student only ever sees
  // their own batch here; the name match above is just a shortcut.
  return classes.first;
});

/// Timetable for the signed-in user, using the endpoint their role may call.
/// HODs read the whole collection; students read their batch; teachers read
/// their own periods.
final userTimetableProvider = FutureProvider<List<TimetableSlot>>((ref) async {
  final auth = ref.watch(authProvider);
  final user = auth.user;
  if (user == null) return const [];

  if (user.isHOD) {
    return ref.watch(allTimetableProvider.future);
  }

  if (auth.role == UserRole.student) {
    final batch = await ref.watch(studentBatchProvider.future);
    final batchId = batch?.id;
    if (batchId == null || batchId.isEmpty) {
      throw const TimetableScopeException(
        'Your account is not linked to a batch yet. Contact your department.',
      );
    }
    return ref.watch(batchTimetableProvider(batchId).future);
  }

  final teacherId =
      user.teacherId ?? user.profileId ?? await _resolveTeacherId(ref);
  if (teacherId == null || teacherId.isEmpty) {
    throw const TimetableScopeException(
      'Your account is not linked to a teacher profile yet. Contact your department.',
    );
  }
  return ref.watch(teacherTimetableProvider(teacherId).future);
});

/// `GET /api/teachers` is HOD-only, so a teacher cannot look up their own
/// profile id directly. `/api/subjects` is scoped to the caller and lists the
/// teachers of each subject, so the id is only usable when it is unambiguous:
/// one distinct teacher across every subject the caller owns.
Future<String?> _resolveTeacherId(Ref ref) async {
  final subjects = await ref.watch(departmentRepositoryProvider).getSubjects();
  final ids = <String>{for (final subject in subjects) ...subject.teacherIds};
  return ids.length == 1 ? ids.first : null;
}
