import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fahhhh/features/auth/models/current_user.dart';
import 'package:fahhhh/features/auth/models/auth_state.dart';
import 'package:fahhhh/features/auth/models/user_role.dart';
import 'package:fahhhh/features/auth/providers/auth_provider.dart';
import 'package:fahhhh/features/department/models/department_class.dart';
import 'package:fahhhh/features/department/models/department_teacher.dart';
import 'package:fahhhh/features/department/providers/department_provider.dart';
import 'package:fahhhh/features/timetable/models/timetable_slot.dart';
import 'package:fahhhh/features/timetable/providers/timetable_provider.dart';
import 'package:fahhhh/features/timetable/screens/timetable_screen.dart';

void main() {
  final mockClasses = [
    const DepartmentClass(
      id: 'batch_s2',
      name: 'S2 BCA',
      classTeacher: 'Sheetal',
      attendancePercent: 85,
    ),
  ];

  final mockTeachers = [
    const DepartmentTeacher(
      id: 'teacher_1',
      name: 'Anu varghese',
      subject: 'Python',
    ),
  ];

  final mockSlots = [
    TimetableSlot(
      id: 'slot_1',
      subjectName: 'Python Programming',
      subjectId: 'sub_1',
      teacherName: 'Anu varghese',
      teacherId: 'teacher_1',
      classId: 'S2 BCA',
      batchId: 'batch_s2',
      dayOfWeek: DateTime.monday,
      startTime: const TimeOfDay(hour: 9, minute: 0),
      endTime: const TimeOfDay(hour: 10, minute: 0),
    ),
  ];

  final otherClassSlot = TimetableSlot(
    id: 'slot_2',
    subjectName: 'Mathematics',
    subjectId: 'sub_2',
    teacherName: 'Anu varghese',
    teacherId: 'teacher_1',
    classId: 'S3 BCA',
    batchId: 'batch_s3',
    dayOfWeek: DateTime.tuesday,
    startTime: const TimeOfDay(hour: 10, minute: 0),
    endTime: const TimeOfDay(hour: 11, minute: 0),
  );

  test(
    'Home uses an HOD teacher timetable without changing the admin feed',
    () async {
      const mockUser = CurrentUser(
        email: 'anu@mescas.org',
        name: 'Anu varghese',
        role: UserRole.teacher,
        isHOD: true,
        teacherId: 'teacher_hod',
      );
      final departmentSlots = [...mockSlots, otherClassSlot];
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith((ref) => const Authenticated(mockUser)),
          teacherTimetableProvider(
            'teacher_hod',
          ).overrideWith((ref) async => mockSlots),
          allTimetableProvider.overrideWith((ref) async => departmentSlots),
        ],
      );
      addTearDown(container.dispose);

      expect(await container.read(homeTimetableProvider.future), mockSlots);
      expect(
        await container.read(currentUserTimetableProvider.future),
        departmentSlots,
      );
    },
  );

  testWidgets('Timetable Screen renders correctly for student', (
    WidgetTester tester,
  ) async {
    const mockUser = CurrentUser(
      email: "student@mescas.org",
      name: "shiyas ps",
      role: UserRole.student,
      phone: "6235223761",
      className: "S2 BCA",
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => const Authenticated(mockUser)),
          currentUserTimetableProvider.overrideWith((ref) async => mockSlots),
          departmentClassesProvider.overrideWith((ref) async => mockClasses),
          departmentTeachersProvider.overrideWith((ref) async => mockTeachers),
        ],
        child: const MaterialApp(home: TimetableScreen()),
      ),
    );

    await tester.pumpAndSettle();

    // Student view should show the main Time Table header but NO toggles/segmented controls/dropdowns
    expect(find.text("Time Table"), findsOneWidget);
    expect(find.text("Classes"), findsNothing);
    expect(find.text("Teachers"), findsNothing);
  });

  testWidgets('Timetable Screen renders controls for HOD', (
    WidgetTester tester,
  ) async {
    const mockUser = CurrentUser(
      email: "anu@mescas.org",
      name: "Anu varghese",
      role: UserRole.teacher,
      isHOD: true,
      phone: "8796543231",
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => const Authenticated(mockUser)),
          currentUserTimetableProvider.overrideWith((ref) async => mockSlots),
          departmentClassesProvider.overrideWith((ref) async => mockClasses),
          departmentTeachersProvider.overrideWith((ref) async => mockTeachers),
        ],
        child: const MaterialApp(home: TimetableScreen()),
      ),
    );

    await tester.pumpAndSettle();

    // HOD should see Classes / Teachers segmented controls, Edit button, and Sort dropdown
    expect(find.text("Classes"), findsOneWidget);
    expect(find.text("Teachers"), findsOneWidget);
    expect(find.text("Edit"), findsOneWidget);

    // Default mode is Classes, should show "S2 BCA" select dropdown
    expect(find.text("S2 BCA"), findsOneWidget);
  });

  testWidgets('HOD forced into teacher mode hides admin edit controls', (
    WidgetTester tester,
  ) async {
    const mockUser = CurrentUser(
      email: "anu@mescas.org",
      name: "Anu varghese",
      role: UserRole.teacher,
      isHOD: true,
      phone: "8796543231",
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => const Authenticated(mockUser)),
          currentUserTimetableProvider.overrideWith((ref) async => mockSlots),
          departmentClassesProvider.overrideWith((ref) async => mockClasses),
          departmentTeachersProvider.overrideWith((ref) async => mockTeachers),
        ],
        child: const MaterialApp(home: TimetableScreen(forceTeacherMode: true)),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text("Classes"), findsNothing);
    expect(find.text("Teachers"), findsNothing);
    expect(find.text("Edit"), findsNothing);
    expect(find.text("Swap"), findsOneWidget);
  });

  testWidgets('Timetable loading and error states retain the back action', (
    WidgetTester tester,
  ) async {
    const mockUser = CurrentUser(
      email: 'teacher@mescas.org',
      name: 'Anu varghese',
      role: UserRole.teacher,
      teacherId: 'teacher_1',
    );
    final timetable = Completer<List<TimetableSlot>>();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => const Authenticated(mockUser)),
          currentUserTimetableProvider.overrideWith((ref) => timetable.future),
        ],
        child: const MaterialApp(home: TimetableScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('Loading timetable...'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsOneWidget);

    timetable.completeError(Exception('network error'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Retry'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsOneWidget);
  });

  testWidgets('A teacher class timetable uses the scoped batch feed', (
    WidgetTester tester,
  ) async {
    const batchId = '65f1a0000000000000000301';
    const mockUser = CurrentUser(
      email: 'teacher@mescas.org',
      name: 'Anu varghese',
      role: UserRole.teacher,
      teacherId: 'teacher_1',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => const Authenticated(mockUser)),
          batchTimetableProvider(
            batchId,
          ).overrideWith((ref) async => mockSlots),
          userTimetableProvider.overrideWith((ref) async => [otherClassSlot]),
        ],
        child: const MaterialApp(home: TimetableScreen(classId: batchId)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Python Programming'), findsOneWidget);
    expect(find.text('Mathematics'), findsNothing);
  });

  testWidgets('A teacher profile for another person has no swap controls', (
    WidgetTester tester,
  ) async {
    const mockUser = CurrentUser(
      email: 'hod@mescas.org',
      name: 'Anu varghese',
      role: UserRole.teacher,
      isHOD: true,
      teacherId: 'teacher_1',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => const Authenticated(mockUser)),
          currentUserTimetableProvider.overrideWith((ref) async => mockSlots),
        ],
        child: const MaterialApp(
          home: TimetableScreen(
            forceTeacherMode: true,
            teacherName: 'Anu Thomas',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Swap'), findsNothing);
  });
}
