import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fahhhh/core/theme_data/app_colors.dart';
import 'package:fahhhh/features/attendance/providers/attendance_provider.dart';
import 'package:fahhhh/features/auth/models/auth_state.dart';
import 'package:fahhhh/features/auth/models/current_user.dart';
import 'package:fahhhh/features/auth/models/user_role.dart';
import 'package:fahhhh/features/auth/providers/auth_provider.dart';
import 'package:fahhhh/features/profile/screens/attendance_history_screen.dart';
import 'package:fahhhh/features/timetable/models/timetable_slot.dart';
import 'package:fahhhh/features/timetable/providers/timetable_provider.dart';

const _student = CurrentUser(
  id: 'user-1',
  profileId: 'student-1',
  email: 'student@mescas.org',
  name: 'Student',
  role: UserRole.student,
);

List<TimetableSlot> _slotsForDate(DateTime date, int count, {String? batchId}) {
  return List.generate(
    count,
    (index) => TimetableSlot(
      id: 'slot-$index',
      dayOfWeek: date.weekday,
      startTime: TimeOfDay(hour: 9 + index, minute: 0),
      endTime: TimeOfDay(hour: 10 + index, minute: 0),
      subjectName: 'Subject ${index + 1}',
      teacherName: 'Teacher ${index + 1}',
      classId: 'S2 BCA',
      subjectId: 'subject-${index + 1}',
      batchId: batchId,
    ),
  );
}

List<Map<String, dynamic>> _recordsForDate(
  DateTime date,
  List<String> statuses, {
  String? batchId,
}) {
  final isoDate = DateTime(date.year, date.month, date.day).toIso8601String();
  return List.generate(
    statuses.length,
    (index) => {
      'subject': {
        '_id': 'subject-${index + 1}',
        'subjectName': 'Subject ${index + 1}',
      },
      if (batchId != null) 'batch': {'_id': batchId, 'batchName': batchId},
      'status': statuses[index],
      'date': isoDate,
    },
  );
}

final _wednesday = DateTime(2026, 7, 15, 10);

Future<void> _pumpScreen(
  WidgetTester tester, {
  required List<TimetableSlot> slots,
  required List<Map<String, dynamic>> records,
  DateTime Function()? now,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authProvider.overrideWith((ref) => const Authenticated(_student)),
        userTimetableProvider.overrideWith((ref) async => slots),
        studentAttendanceHistoryProvider(
          'student-1',
        ).overrideWith((ref) async => records),
      ],
      child: MaterialApp(
        home: AttendanceHistoryScreen(now: now ?? () => _wednesday),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Color? _cellColor(WidgetTester tester, int day) {
  final container = tester.widget<Container>(
    find.byKey(ValueKey('attendance-day-$day')),
  );
  return (container.decoration as BoxDecoration?)?.color;
}

void _resumeApp(WidgetTester tester) {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
}

void main() {
  testWidgets('selects today by default and fills it red for a full absence', (
    tester,
  ) async {
    final today = _wednesday;
    final slots = _slotsForDate(today, 3);
    final records = _recordsForDate(today, const [
      'Absent',
      'Absent',
      'Absent',
    ]);

    await _pumpScreen(tester, slots: slots, records: records);

    expect(find.text('Today'), findsOneWidget);
    expect(_cellColor(tester, today.day), AppColors.danger);
  });

  testWidgets('uses the warning color for three absences out of four periods', (
    tester,
  ) async {
    final today = _wednesday;
    final slots = _slotsForDate(today, 4);
    final records = _recordsForDate(today, const [
      'Absent',
      'Absent',
      'Absent',
      'Present',
    ]);

    await _pumpScreen(tester, slots: slots, records: records);

    expect(_cellColor(tester, today.day), AppColors.warning);
  });

  testWidgets('uses the success color for two absences out of four periods', (
    tester,
  ) async {
    final today = _wednesday;
    final slots = _slotsForDate(today, 4);
    final records = _recordsForDate(today, const [
      'Absent',
      'Absent',
      'Present',
      'Present',
    ]);

    await _pumpScreen(tester, slots: slots, records: records);

    expect(_cellColor(tester, today.day), AppColors.success);
  });

  testWidgets('keeps a class-free day on the neutral selection style', (
    tester,
  ) async {
    final today = _wednesday;

    await _pumpScreen(tester, slots: const [], records: const []);

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('attendance-empty-state')),
        matching: find.text('No Class'),
      ),
      findsOneWidget,
    );
    expect(_cellColor(tester, today.day), AppColors.primary);
  });

  testWidgets('shows a status dot on today after another date is selected', (
    tester,
  ) async {
    final today = _wednesday;
    const otherDay = 1;
    final slots = _slotsForDate(today, 3);
    final records = _recordsForDate(today, const [
      'Absent',
      'Absent',
      'Absent',
    ]);

    await _pumpScreen(tester, slots: slots, records: records);

    await tester.tap(find.byKey(ValueKey('attendance-day-$otherDay')));
    await tester.pumpAndSettle();

    expect(_cellColor(tester, today.day), AppColors.surface);

    final dot = tester.widget<DecoratedBox>(
      find.byKey(ValueKey('attendance-dot-${today.day}')),
    );
    expect((dot.decoration as BoxDecoration).color, AppColors.danger);
  });

  testWidgets('ignores attendance recorded under a previous batch', (
    tester,
  ) async {
    final today = _wednesday;
    final slots = _slotsForDate(today, 3, batchId: 'batch-current');
    final records = _recordsForDate(today, const [
      'Absent',
      'Absent',
      'Absent',
    ], batchId: 'batch-previous');

    await _pumpScreen(tester, slots: slots, records: records);

    expect(_cellColor(tester, today.day), AppColors.success);
  });

  testWidgets('uses the current batch record when a subject has several', (
    tester,
  ) async {
    final today = _wednesday;
    final slots = _slotsForDate(today, 3, batchId: 'batch-current');
    final records = [
      ..._recordsForDate(today, const [
        'Present',
        'Present',
        'Present',
      ], batchId: 'batch-previous'),
      ..._recordsForDate(today, const [
        'Absent',
        'Absent',
        'Absent',
      ], batchId: 'batch-current'),
    ];

    await _pumpScreen(tester, slots: slots, records: records);

    expect(_cellColor(tester, today.day), AppColors.danger);
  });

  testWidgets('keeps past weekend dates neutral even with scheduled periods', (
    tester,
  ) async {
    final saturday = DateTime(2026, 7, 11);
    final sunday = DateTime(2026, 7, 12);
    final slots = [..._slotsForDate(saturday, 3), ..._slotsForDate(sunday, 3)];
    final records = [
      ..._recordsForDate(saturday, const ['Absent', 'Absent', 'Absent']),
      ..._recordsForDate(sunday, const ['Absent', 'Absent', 'Absent']),
    ];

    await _pumpScreen(tester, slots: slots, records: records);

    expect(
      find.byKey(ValueKey('attendance-dot-${saturday.day}')),
      findsNothing,
    );
    expect(find.byKey(ValueKey('attendance-dot-${sunday.day}')), findsNothing);

    await tester.tap(find.byKey(ValueKey('attendance-day-${saturday.day}')));
    await tester.pumpAndSettle();

    expect(_cellColor(tester, saturday.day), AppColors.primary);
  });

  testWidgets('keeps future dates on the neutral selection style', (
    tester,
  ) async {
    final today = _wednesday;
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    final slots = _slotsForDate(tomorrow, 3);
    final records = _recordsForDate(tomorrow, const [
      'Absent',
      'Absent',
      'Absent',
    ]);

    await _pumpScreen(tester, slots: slots, records: records);

    await tester.tap(find.byKey(ValueKey('attendance-day-${tomorrow.day}')));
    await tester.pumpAndSettle();

    expect(_cellColor(tester, tomorrow.day), AppColors.primary);
  });

  testWidgets('keeps tomorrow neutral when it falls in the next month', (
    tester,
  ) async {
    final lastDayOfMonth = DateTime(2026, 6, 30, 10);
    final tomorrow = DateTime(2026, 7, 1);
    final slots = _slotsForDate(tomorrow, 3);
    final records = _recordsForDate(tomorrow, const [
      'Absent',
      'Absent',
      'Absent',
    ]);

    await _pumpScreen(
      tester,
      slots: slots,
      records: records,
      now: () => lastDayOfMonth,
    );

    await tester.tap(find.byIcon(Icons.chevron_right_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('attendance-day-${tomorrow.day}')));
    await tester.pumpAndSettle();

    expect(find.text('July 2026'), findsOneWidget);
    expect(_cellColor(tester, tomorrow.day), AppColors.primary);
  });

  testWidgets('moves the default selection to the new day on resume', (
    tester,
  ) async {
    final tomorrow = DateTime(2026, 7, 16);
    var currentTime = _wednesday;
    final slots = [
      ..._slotsForDate(_wednesday, 3),
      ..._slotsForDate(tomorrow, 3),
    ];
    final records = _recordsForDate(_wednesday, const [
      'Absent',
      'Absent',
      'Absent',
    ]);

    await _pumpScreen(
      tester,
      slots: slots,
      records: records,
      now: () => currentTime,
    );
    expect(_cellColor(tester, _wednesday.day), AppColors.danger);

    currentTime = DateTime(2026, 7, 16, 8);
    _resumeApp(tester);
    await tester.pumpAndSettle();

    expect(find.text('Today'), findsOneWidget);
    expect(_cellColor(tester, tomorrow.day), AppColors.success);
    expect(_cellColor(tester, _wednesday.day), AppColors.surface);
    final dot = tester.widget<DecoratedBox>(
      find.byKey(ValueKey('attendance-dot-${_wednesday.day}')),
    );
    expect((dot.decoration as BoxDecoration).color, AppColors.danger);
  });

  testWidgets('refreshes attendance when the app resumes', (tester) async {
    final today = _wednesday;
    final slots = _slotsForDate(today, 3);
    final records = _recordsForDate(today, const [
      'Present',
      'Present',
      'Present',
    ]);

    await _pumpScreen(tester, slots: slots, records: records);
    expect(_cellColor(tester, today.day), AppColors.success);

    records
      ..clear()
      ..addAll(_recordsForDate(today, const ['Absent', 'Absent', 'Absent']));

    _resumeApp(tester);
    await tester.pumpAndSettle();

    expect(_cellColor(tester, today.day), AppColors.danger);
  });

  testWidgets('keeps a manually selected date when the app resumes', (
    tester,
  ) async {
    var currentTime = _wednesday;
    final slots = _slotsForDate(_wednesday, 3);

    await _pumpScreen(
      tester,
      slots: slots,
      records: const [],
      now: () => currentTime,
    );

    await tester.tap(find.byKey(const ValueKey('attendance-day-1')));
    await tester.pumpAndSettle();

    currentTime = DateTime(2026, 7, 16, 8);
    _resumeApp(tester);
    await tester.pumpAndSettle();

    expect(find.text('Today'), findsNothing);
    expect(_cellColor(tester, 1), AppColors.success);
  });
}
