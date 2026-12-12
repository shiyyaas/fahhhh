import 'package:fahhhh/core/network/api_client.dart';
import 'package:fahhhh/features/attendance/providers/attendance_provider.dart';
import 'package:fahhhh/features/attendance/repositories/attendance_repository.dart';
import 'package:fahhhh/features/attendance/screens/attendance_taking_screen.dart';
import 'package:fahhhh/features/auth/models/auth_state.dart';
import 'package:fahhhh/features/auth/models/current_user.dart';
import 'package:fahhhh/features/auth/models/user_role.dart';
import 'package:fahhhh/features/auth/providers/auth_provider.dart';
import 'package:fahhhh/features/department/models/department_student.dart';
import 'package:fahhhh/features/department/providers/department_provider.dart';
import 'package:fahhhh/features/timetable/models/timetable_slot.dart';
import 'package:fahhhh/features/timetable/providers/timetable_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _FakeTimetableNotifier extends TimetableNotifier {
  _FakeTimetableNotifier(this.slots);

  final List<TimetableSlot> slots;

  @override
  List<TimetableSlot> build() => slots;
}

class _RecordingAttendanceRepository extends AttendanceRepository {
  _RecordingAttendanceRepository(this.result) : super(apiClient: ApiClient());

  final BulkAttendanceResult result;
  final List<Map<String, dynamic>> sent = [];

  @override
  Future<BulkAttendanceResult> markBulkAttendance({
    required List<Map<String, dynamic>> records,
    int concurrency = 6,
  }) async {
    sent.addAll(records);
    return result;
  }
}

void main() {
  final slot = TimetableSlot(
    id: 'slot-1',
    dayOfWeek: DateTime.now().weekday,
    startTime: const TimeOfDay(hour: 9, minute: 0),
    endTime: const TimeOfDay(hour: 10, minute: 0),
    subjectName: 'Computer Networks',
    teacherName: 'Sheetal',
    classId: 'S2 BCA',
    subjectId: 'subject-1',
    teacherId: 'teacher-1',
    batchId: 'batch-1',
  );

  const students = [
    DepartmentStudent(id: 'student-1', name: 'Aisha', rollNumber: 'R1'),
    DepartmentStudent(id: 'student-2', name: 'Bilal', rollNumber: 'R2'),
  ];

  const user = CurrentUser(
    id: 'user-1',
    profileId: 'teacher-1',
    email: 'sheetal@mescas.org',
    name: 'Sheetal',
    role: UserRole.teacher,
  );

  Future<_RecordingAttendanceRepository> pumpScreen(
    WidgetTester tester, {
    required BulkAttendanceResult result,
    List<Map<String, dynamic>> recorded = const [],
  }) async {
    final repository = _RecordingAttendanceRepository(result);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => const Authenticated(user)),
          timetableNotifierProvider.overrideWith(
            () => _FakeTimetableNotifier([slot]),
          ),
          userTimetableProvider.overrideWith((ref) async => [slot]),
          departmentStudentsProvider(
            'batch-1',
          ).overrideWith((ref) async => students),
          subjectAttendanceProvider.overrideWith((ref, scope) async {
            final today = DateTime.now().toIso8601String().split('T').first;
            return scope.date == today ? recorded : const [];
          }),
          attendanceRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp.router(
          routerConfig: GoRouter(
            initialLocation: '/attendance',
            routes: [
              GoRoute(
                path: '/',
                builder: (context, state) => const Scaffold(body: Text('Home')),
              ),
              GoRoute(
                path: '/attendance',
                builder: (context, state) =>
                    const AttendanceTakingScreen(slotId: 'slot-1'),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    return repository;
  }

  testWidgets('saves Late marks with the selected date', (tester) async {
    final repository = await pumpScreen(
      tester,
      result: const BulkAttendanceResult(saved: 2, failed: 0),
    );

    // R1: pending -> present -> absent -> late
    final r1Capsule = find.descendant(
      of: find.ancestor(of: find.text('Aisha'), matching: find.byType(Row)),
      matching: find.byType(GestureDetector),
    );
    await tester.tap(r1Capsule.last);
    await tester.pump();
    await tester.tap(r1Capsule.last);
    await tester.pump();
    await tester.tap(r1Capsule.last);
    await tester.pump();

    expect(find.text('Late'), findsOneWidget);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(repository.sent, hasLength(1));
    final record = repository.sent.single;
    expect(record['student'], 'student-1');
    expect(record['subject'], 'subject-1');
    expect(record['teacher'], 'teacher-1');
    expect(record['batch'], 'batch-1');
    expect(record['status'], 'Late');

    final now = DateTime.now();
    final expectedDate =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    expect(record['date'], '${expectedDate}T00:00:00');
  });

  testWidgets('reports how many records were actually saved', (tester) async {
    await pumpScreen(
      tester,
      result: const BulkAttendanceResult(
        saved: 1,
        failed: 1,
        firstError: 'Attendance already marked',
      ),
    );

    final r2Capsule = find.descendant(
      of: find.ancestor(of: find.text('Bilal'), matching: find.byType(Row)),
      matching: find.byType(GestureDetector),
    );
    await tester.tap(r2Capsule.last);
    await tester.pump();

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.textContaining('1 of 2 records saved'), findsOneWidget);
    expect(find.textContaining('Attendance already marked'), findsOneWidget);
  });

  testWidgets('marks reset when the selected date changes', (tester) async {
    final today = DateTime.now();
    final todayIso =
        '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';

    await pumpScreen(
      tester,
      result: const BulkAttendanceResult(saved: 0, failed: 0),
      recorded: [
        {
          'student': {'_id': 'student-1', 'registerNo': 'R1'},
          'batch': {'_id': 'batch-1'},
          'status': 'Present',
          'date': todayIso,
        },
      ],
    );

    // R1 was already marked today on the server, so the screen shows it.
    expect(find.text('Present'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(AttendanceTakingScreen)),
      listen: false,
    );
    container
        .read(selectedDateProvider.notifier)
        .selectDate(today.subtract(const Duration(days: 1)));
    await tester.pumpAndSettle();

    // Yesterday has no records, so nothing carries over from today.
    expect(find.text('Present'), findsNothing);
    expect(find.text('Pending'), findsNWidgets(2));
  });
}
