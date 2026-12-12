import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_client.dart';
import '../../auth/providers/auth_provider.dart';
import '../repositories/attendance_repository.dart';

final attendanceRepositoryProvider = Provider<AttendanceRepository>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return AttendanceRepository(apiClient: apiClient);
});

final studentAttendancePercentageProvider =
    FutureProvider.family<Map<String, dynamic>, String>((ref, studentId) async {
      final repo = ref.watch(attendanceRepositoryProvider);
      return repo.getAttendancePercentage(studentId);
    });

final studentAttendanceHistoryProvider =
    FutureProvider.family<List<dynamic>, String>((ref, studentId) async {
      final repo = ref.watch(attendanceRepositoryProvider);
      return repo.getStudentAttendance(studentId);
    });

/// Batch-wide history is a HOD-only endpoint, so other roles get an empty list
/// instead of a 403 round-trip.
final batchAttendanceHistoryProvider =
    FutureProvider.family<List<dynamic>, String>((ref, batchId) async {
      final user = ref.watch(authProvider).user;
      if (user == null || !user.isHOD) return const [];

      final repo = ref.watch(attendanceRepositoryProvider);
      return repo.getBatchAttendance(batchId);
    });

/// Attendance for one class session, used to pre-fill the marking screen.
final subjectAttendanceProvider =
    FutureProvider.family<
      List<Map<String, dynamic>>,
      ({String subjectId, String batchId, String date})
    >((ref, scope) async {
      if (scope.subjectId.isEmpty || scope.batchId.isEmpty) return const [];
      final repo = ref.watch(attendanceRepositoryProvider);
      return repo.getSubjectAttendance(
        scope.subjectId,
        batchId: scope.batchId,
        date: scope.date,
      );
    });
