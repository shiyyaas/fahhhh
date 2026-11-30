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

List<TimetableSlot> _slotsForDate(DateTime date, int count) {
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
    ),
  );
}

List<Map<String, dynamic>> _recordsForDate(
  DateTime date,
  List<String> statuses,
) {
  final isoDate = DateTime(date.year, date.month, date.day).toIso8601String();
  return List.generate(
    statuses.length,
    (index) => {
      'subject': {
        '_id': 'subject-${index + 1}',
        'subjectName': 'Subject ${index + 1}',
      },
      'status': statuses[index],
      'date': isoDate,
    },
  );
}

Future<void> _pumpScreen(
  WidgetTester tester, {
  required List<TimetableSlot> slots,
  required List<Map<String, dynamic>> records,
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
      child: const MaterialApp(home: AttendanceHistoryScreen()),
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

void main() {
  testWidgets('selects today by default and fills it red for a full absence', (
    tester,
  ) async {
    final today = DateTime.now();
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
    final today = DateTime.now();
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
    final today = DateTime.now();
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
    final today = DateTime.now();

    await _pumpScreen(tester, slots: const [], records: const []);

    expect(find.text('No Class'), findsWidgets);
    expect(_cellColor(tester, today.day), AppColors.primary);
  });

  testWidgets('shows a status dot on today after another date is selected', (
    tester,
  ) async {
    final today = DateTime.now();
    final otherDay = today.day == 1 ? 2 : 1;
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

  testWidgets('keeps future dates on the neutral selection style', (
    tester,
  ) async {
    final today = DateTime.now();
    final daysInMonth = DateUtils.getDaysInMonth(today.year, today.month);
    if (today.day >= daysInMonth) return;

    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    final slots = _slotsForDate(today, 3);
    final records = _recordsForDate(today, const [
      'Absent',
      'Absent',
      'Absent',
    ]);

    await _pumpScreen(tester, slots: slots, records: records);

    await tester.tap(find.byKey(ValueKey('attendance-day-${tomorrow.day}')));
    await tester.pumpAndSettle();

    expect(_cellColor(tester, tomorrow.day), AppColors.primary);
  });
}
