import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fahhhh/features/department/repositories/department_repository.dart';

import 'support/fake_dio_adapter.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test('getClasses returns the batches from every page', () async {
    final adapter = FakeDioAdapter((request) {
      final page = request.queryParameters['page'] as int;
      return {
        'success': true,
        'totalPages': 2,
        'batches': [
          {'_id': 'batch-$page', 'batchName': 'BCA $page'},
        ],
      };
    });
    final repository = DepartmentRepository(apiClient: apiClientWith(adapter));

    final classes = await repository.getClasses();

    expect(classes.map((c) => c.id), ['batch-1', 'batch-2']);
  });

  test(
    'getClasses reports the backend message when the request fails',
    () async {
      final adapter = FakeDioAdapter(
        (_) => {'success': false, 'message': 'Forbidden'},
      );
      final repository = DepartmentRepository(
        apiClient: apiClientWith(adapter),
      );

      expect(
        repository.getClasses(),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('Forbidden'),
          ),
        ),
      );
    },
  );

  test('getTeachers returns the teachers from every page', () async {
    final adapter = FakeDioAdapter((request) {
      final page = request.queryParameters['page'] as int;
      return {
        'success': true,
        'totalPages': 2,
        'teachers': [
          {'_id': 'teacher-$page', 'teacherName': 'Teacher $page'},
        ],
      };
    });
    final repository = DepartmentRepository(apiClient: apiClientWith(adapter));

    final teachers = await repository.getTeachers();

    expect(teachers.map((teacher) => teacher.id), ['teacher-1', 'teacher-2']);
  });

  test('getDefaulters returns the defaulters from every page', () async {
    final adapter = FakeDioAdapter((request) {
      final page = request.queryParameters['page'] as int;
      return {
        'success': true,
        'totalPages': 2,
        'defaulters': [
          {'studentId': 'student-$page', 'attendancePercentage': '60.00'},
        ],
      };
    });
    final repository = DepartmentRepository(apiClient: apiClientWith(adapter));

    final defaulters = await repository.getDefaulters();

    expect(defaulters.map((d) => d['studentId']), ['student-1', 'student-2']);
  });
}
