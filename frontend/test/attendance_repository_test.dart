import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fahhhh/features/attendance/repositories/attendance_repository.dart';

import 'support/fake_dio_adapter.dart';

Map<String, dynamic> _attendancePage(RequestOptions request) {
  final page = request.queryParameters['page'] as int;
  return {
    'success': true,
    'totalPages': 3,
    'attendance': [
      {'_id': 'record-$page-a'},
      {'_id': 'record-$page-b'},
    ],
  };
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  const allIds = [
    'record-1-a',
    'record-1-b',
    'record-2-a',
    'record-2-b',
    'record-3-a',
    'record-3-b',
  ];

  test('student, batch and subject attendance load every page', () async {
    final adapter = FakeDioAdapter(_attendancePage);
    final repository = AttendanceRepository(apiClient: apiClientWith(adapter));

    final student = await repository.getStudentAttendance('student-1');
    final batch = await repository.getBatchAttendance('batch-1');
    final subject = await repository.getSubjectAttendance('subject-1');

    for (final records in [student, batch, subject]) {
      expect(records.map((r) => r['_id']), allIds);
    }
    expect(adapter.requests.map((r) => r.path), [
      for (final path in [
        '/attendance/student/student-1',
        '/attendance/batch/batch-1',
        '/attendance/subject/subject-1',
      ]) ...[path, path, path],
    ]);
  });

  test('a failed batch attendance request surfaces an error', () async {
    final adapter = FakeDioAdapter(
      (_) => {'success': false, 'message': 'Forbidden'},
    );
    final repository = AttendanceRepository(apiClient: apiClientWith(adapter));

    await expectLater(
      repository.getBatchAttendance('batch-1'),
      throwsA(
        isA<Exception>().having(
          (error) => error.toString(),
          'message',
          contains('Forbidden'),
        ),
      ),
    );
  });
}
