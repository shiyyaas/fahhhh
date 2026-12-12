import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fahhhh/features/inbox/models/inbox_message.dart';
import 'package:fahhhh/features/inbox/repositories/inbox_repository.dart';

import 'support/fake_dio_adapter.dart';

Map<String, dynamic> _leave(String id, String applicantType, String status) => {
  '_id': id,
  'reason': 'Conference',
  'status': status,
  'applicantType': applicantType,
  'applicantName': 'Applicant $id',
  'fromDate': '2026-12-05T00:00:00.000Z',
  'toDate': '2026-12-06T00:00:00.000Z',
};

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test(
    'teacher applications waiting on the HOD are not labelled recommended',
    () async {
      final adapter = FakeDioAdapter(
        (_) => {
          'success': true,
          'totalPages': 1,
          'leaves': [
            _leave('teacher-leave', 'TEACHER', 'PENDING_HOD'),
            _leave('student-leave', 'STUDENT', 'PENDING_HOD'),
          ],
        },
      );
      final repository = InboxRepository(apiClient: apiClientWith(adapter));

      final messages = await repository.getPendingLeaves(isHOD: true);

      final teacherLeave = messages.firstWhere((m) => m.id == 'teacher-leave');
      final studentLeave = messages.firstWhere((m) => m.id == 'student-leave');
      expect(teacherLeave.subject, 'Leave Request (Pending HOD)');
      expect(teacherLeave.type, InboxMessageType.leaveRequest);
      expect(studentLeave.subject, 'Leave Request (Recommended (Pending HOD))');
      expect(studentLeave.type, InboxMessageType.leaveRecommended);
    },
  );

  test('leave requests are loaded from every page', () async {
    final adapter = FakeDioAdapter((request) {
      final page = request.queryParameters['page'] as int;
      return {
        'success': true,
        'totalPages': 2,
        'leaves': [_leave('leave-$page', 'STUDENT', 'PENDING_TEACHER')],
      };
    });
    final repository = InboxRepository(apiClient: apiClientWith(adapter));

    final messages = await repository.getPendingLeaves(isHOD: true);

    expect(messages.map((m) => m.id), ['leave-1', 'leave-2']);
  });
  test('notifications are loaded from each page', () async {
    final adapter = FakeDioAdapter((request) {
      final page = request.queryParameters['page'];
      return {
        'success': true,
        'totalPages': 2,
        'notifications': [
          {'_id': 'notification-$page', 'title': 'Leave Approved'},
        ],
      };
    });
    final repository = InboxRepository(apiClient: apiClientWith(adapter));
    final notifications = await repository.getNotifications('user');
    expect(notifications.map((item) => item.id), [
      'notification-1',
      'notification-2',
    ]);
  });
}
