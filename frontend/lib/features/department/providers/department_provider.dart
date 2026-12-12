import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_client.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/models/user_role.dart';
import '../models/department_class.dart';
import '../models/department_teacher.dart';
import '../models/department_student.dart';
import '../models/department_subject.dart';
import '../repositories/department_repository.dart';

final departmentRepositoryProvider = Provider<DepartmentRepository>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return DepartmentRepository(apiClient: apiClient);
});

final departmentClassesProvider = FutureProvider<List<DepartmentClass>>((
  ref,
) async {
  final repo = ref.watch(departmentRepositoryProvider);
  return repo.getClasses();
});

final departmentTeachersProvider = FutureProvider<List<DepartmentTeacher>>((
  ref,
) async {
  final repo = ref.watch(departmentRepositoryProvider);
  return repo.getTeachers();
});

final departmentStudentsProvider =
    FutureProvider.family<List<DepartmentStudent>, String?>((
      ref,
      batchId,
    ) async {
      final repo = ref.watch(departmentRepositoryProvider);
      final scope = ref.watch(
        authProvider.select((auth) {
          final user = auth.user;
          return user == null
              ? null
              : (user.id, user.profileId, user.isHOD, user.role);
        }),
      );
      if (scope == null) {
        throw StateError('Sign in to load student rosters.');
      }
      if (scope.$3) return repo.getStudents(batchId: batchId);
      if (scope.$4 == UserRole.teacher) {
        if (batchId == null || batchId.trim().isEmpty) {
          throw StateError('A batch is required to load a teacher roster.');
        }
        return repo.getBatchStudents(batchId);
      }
      throw StateError('Student rosters are not available for this role.');
    });

final departmentSubjectsProvider = FutureProvider<List<DepartmentSubject>>((
  ref,
) async {
  final repo = ref.watch(departmentRepositoryProvider);
  return repo.getSubjects();
});

final hodDashboardProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  final repo = ref.watch(departmentRepositoryProvider);
  return repo.getHodDashboard();
});

final defaultersProvider = FutureProvider<List<Map<String, dynamic>>>((
  ref,
) async {
  final repo = ref.watch(departmentRepositoryProvider);
  return repo.getDefaulters();
});
