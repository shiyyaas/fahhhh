import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/providers/auth_provider.dart';
import '../../features/auth/models/auth_state.dart';

// Screens
import '../../features/auth/screens/splash_screen.dart';
import '../../features/auth/screens/login_screen.dart';
import '../../features/auth/screens/forgot_password_screen.dart';
import '../../features/auth/screens/reset_password_screen.dart';
import '../../features/navigation/screens/main_screen.dart';
import '../../features/home/screens/home.dart';
import '../../features/department/screens/department.dart';
import '../../features/my_class/screens/my_class.dart';
import '../../features/my_subjects/screens/my_subject.dart';
import '../../features/profile/screens/profile.dart';
import '../../features/profile/screens/edit_profile.dart';
import '../../features/attendance/screens/attendance_taking_screen.dart';
import '../../features/timetable/screens/timetable_screen.dart';
import '../../features/department/models/department_teacher.dart';
import '../../features/department/screens/department_class_screen.dart';
import '../../features/department/screens/archived_batches_screen.dart';
import '../../features/department/screens/archived_semester_selection_screen.dart';
import '../../features/department/screens/teacher_settings_screen.dart';
import '../../features/department/screens/teacher_details_settings_screen.dart';
import '../../features/department/screens/student_settings_screen.dart';
import '../../features/department/screens/student_details_screen.dart';
import '../../features/department/screens/subject_settings_screen.dart';
import '../../features/department/screens/subject_details_screen.dart';
import '../../features/department/screens/generate_report_screen.dart';
import '../../features/department/screens/condonation_screen.dart';
import '../../features/my_subjects/screens/subject_details_screen.dart';
import '../../features/my_subjects/screens/subject_class_lists_screen.dart';
import '../../features/inbox/screens/inbox_screen.dart';
import '../../features/profile/screens/student_profile_screen.dart';
import '../../features/profile/screens/teacher_profile_screen.dart';
import '../../features/profile/models/student_profile.dart';
import '../../features/my_subjects/screens/student_subject_detail_screen.dart';
import '../../features/department/screens/teacher_attendance_history_screen.dart';
import '../../features/profile/screens/attendance_history_screen.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final authChanges = ValueNotifier<AuthState>(ref.read(authNotifierProvider));
  ref.listen<AuthState>(
    authNotifierProvider,
    (_, next) => authChanges.value = next,
  );
  final router = GoRouter(
    initialLocation: '/',
    refreshListenable: authChanges,
    redirect: (context, state) {
      final unauthenticated = ref.read(authNotifierProvider) is! Authenticated;
      final location = state.uri.path;
      final publicRoute = const {'/', '/login', '/forgot-password', '/reset-password'}.contains(location);
      if (unauthenticated && !publicRoute) {
        return Uri(
          path: '/login',
          queryParameters: {'from': state.uri.toString()},
        ).toString();
      }
      if (!unauthenticated && location == '/login') {
        final from = state.uri.queryParameters['from'];
        final target = from == null ? null : Uri.tryParse(from);
        if (target != null &&
            !target.hasScheme &&
            !target.hasAuthority &&
            target.path.startsWith('/') &&
            !target.path.startsWith('//') &&
            !target.path.contains(r'\') &&
            target.path != '/' &&
            target.path != '/login' &&
            target.path != '/teacher-profile') {
          return target.toString();
        }
        return '/home';
      }
      return null;
    },
    routes: [
      GoRoute(path: '/', builder: (context, state) => const SplashScreen()),
      GoRoute(path: '/login', builder: (context, state) => const LoginPage()),
      GoRoute(
        path: '/forgot-password',
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: '/reset-password',
        builder: (context, state) {
          final token = state.uri.queryParameters['token'] ?? '';
          return ResetPasswordScreen(initialToken: token);
        },
      ),
      // Timetable Screen Route - outside StatefulShellRoute to hide bottom navigation bar completely
      GoRoute(
        path: '/timetable',
        builder: (context, state) {
          final mode = state.uri.queryParameters['mode'];
          final classId = state.uri.queryParameters['classId'];
          final teacherName = state.uri.queryParameters['teacherName'];
          return TimetableScreen(
            forceTeacherMode: mode == 'teacher',
            classId: classId != null ? Uri.decodeComponent(classId) : null,
            teacherName: teacherName != null
                ? Uri.decodeComponent(teacherName)
                : null,
          );
        },
      ),
      // Attendance Taking Route - outside StatefulShellRoute to hide bottom navigation bar completely
      GoRoute(
        path: '/attendance-taking/:slotId',
        builder: (context, state) {
          final slotId = state.pathParameters['slotId']!;
          return AttendanceTakingScreen(slotId: slotId);
        },
      ),
      // Attendance View Route - outside StatefulShellRoute to hide bottom navigation bar completely
      GoRoute(
        path: '/attendance-view/:slotId',
        builder: (context, state) {
          final slotId = state.pathParameters['slotId']!;
          return AttendanceTakingScreen(slotId: slotId);
        },
      ),
      // Department Class Detail Route - outside StatefulShellRoute to hide bottom navigation bar completely
      GoRoute(
        path: '/department-class/:classId',
        builder: (context, state) {
          final classId = state.pathParameters['classId']!;
          final decodedClassId = Uri.decodeComponent(classId);
          return DepartmentClassScreen(
            classId: decodedClassId,
            className: state.uri.queryParameters['name'] ?? decodedClassId,
          );
        },
      ),
      // Subject Details Route - outside StatefulShellRoute to hide bottom navigation bar completely
      GoRoute(
        path: '/subject-details/:subjectName/:className',
        builder: (context, state) {
          final subjectName = Uri.decodeComponent(
            state.pathParameters['subjectName']!,
          );
          final className = Uri.decodeComponent(
            state.pathParameters['className']!,
          );
          return SubjectDetailsScreen(
            subjectName: subjectName,
            className: className,
            batchId: state.uri.queryParameters['batchId'],
            subjectId: state.uri.queryParameters['id'],
          );
        },
      ),
      // Subject Class Lists Route - shown when a subject is taught in 2+ classes
      // outside StatefulShellRoute to hide bottom navigation bar completely
      GoRoute(
        path: '/subject-classes/:subjectName',
        builder: (context, state) {
          final subjectName = Uri.decodeComponent(
            state.pathParameters['subjectName']!,
          );
          return SubjectClassListsScreen(
            subjectName: subjectName,
            subjectId: state.uri.queryParameters['id'],
          );
        },
      ),
      // Inbox Route - outside StatefulShellRoute to hide bottom navigation bar completely
      GoRoute(path: '/inbox', builder: (context, state) => const InboxScreen()),
      // Student Profile Route - pushed from a student card, hides bottom nav
      GoRoute(
        path: '/student-profile/:className/:rollNumber/:name',
        builder: (context, state) {
          final className = Uri.decodeComponent(
            state.pathParameters['className']!,
          );
          final rollNumber = Uri.decodeComponent(
            state.pathParameters['rollNumber']!,
          );
          final name = Uri.decodeComponent(state.pathParameters['name']!);
          final imageUrl = state.uri.queryParameters['avatar'];
          return StudentProfileScreen(
            profile: buildStudentProfile(
              name: name,
              rollNumber: rollNumber,
              className: className,
              imageUrl: imageUrl,
            ),
          );
        },
      ),
      // Student Personal Subject Details Route - pushed when a student selects a subject
      GoRoute(
        path: '/student-subject-details/:subjectName/:teacherName',
        builder: (context, state) {
          final subjectName = Uri.decodeComponent(
            state.pathParameters['subjectName']!,
          );
          final teacherName = Uri.decodeComponent(
            state.pathParameters['teacherName']!,
          );
          return StudentSubjectDetailScreen(
            subjectName: subjectName,
            teacherName: teacherName,
            subjectId: state.uri.queryParameters['id'],
          );
        },
      ),
      // Attendance History Route - teacher attendance calendar
      GoRoute(
        path: '/teacher-attendance-history',
        builder: (context, state) {
          final classId = state.uri.queryParameters['classId'];
          return TeacherAttendanceHistoryScreen(
            classId: classId != null ? Uri.decodeComponent(classId) : null,
          );
        },
      ),
      // Student Attendance History Route - student attendance calendar
      GoRoute(
        path: '/attendance-history',
        builder: (context, state) => const AttendanceHistoryScreen(),
      ),
      // Generate Report Route - class attendance report with per-student %
      GoRoute(
        path: '/generate-report',
        builder: (context, state) =>
            GenerateReportScreen(classId: state.uri.queryParameters['classId']),
      ),
      // Teacher Profile Route - Figma node 1651:11914, hides bottom nav
      GoRoute(
        path: '/teacher-profile',
        builder: (context, state) {
          final teacher = state.extra as DepartmentTeacher?;
          return TeacherProfileScreen(teacher: teacher);
        },
      ),
      // Condonation Register Route - list of students with condonation
      GoRoute(
        path: '/condonation',
        builder: (context, state) => const CondonationScreen(),
      ),
      // Archived Batches Route - previous batches attendance & reports
      GoRoute(
        path: '/archived-batches',
        builder: (context, state) => const ArchivedBatchesScreen(),
      ),
      // Archived Batch Semester Selection Route
      GoRoute(
        path: '/archived-batch-semesters/:batchName',
        builder: (context, state) {
          final batchName = Uri.decodeComponent(
            state.pathParameters['batchName']!,
          );
          return ArchivedSemesterSelectionScreen(batchName: batchName);
        },
      ),
      // Teacher Settings Route - manage teacher details
      GoRoute(
        path: '/teacher-settings',
        builder: (context, state) => const TeacherSettingsScreen(),
      ),
      // Teacher Detail Settings Route - edit selected teacher details
      GoRoute(
        path: '/teacher-details/:name/:subject',
        builder: (context, state) {
          final name = Uri.decodeComponent(state.pathParameters['name']!);
          final subject = Uri.decodeComponent(state.pathParameters['subject']!);
          return TeacherDetailsSettingsScreen(name: name, subject: subject);
        },
      ),
      // Student Settings Route
      GoRoute(
        path: '/student-settings',
        builder: (context, state) => const StudentSettingsScreen(),
      ),
      // Student Detail Settings Route - edit selected student details
      GoRoute(
        path: '/student-details/:rollNumber/:name',
        builder: (context, state) {
          final rollNumber = Uri.decodeComponent(
            state.pathParameters['rollNumber']!,
          );
          final name = Uri.decodeComponent(state.pathParameters['name']!);
          return StudentDetailsScreen(rollNumber: rollNumber, name: name);
        },
      ),
      // Subject Settings Route
      GoRoute(
        path: '/subject-settings',
        builder: (context, state) => const SubjectSettingsScreen(),
      ),
      // Subject Detail Settings Route - edit selected subject details
      GoRoute(
        path: '/subject-details-settings/:name/:teacher/:rollNumber',
        builder: (context, state) {
          final name = Uri.decodeComponent(state.pathParameters['name']!);
          final teacher = Uri.decodeComponent(state.pathParameters['teacher']!);
          final rollNumber = Uri.decodeComponent(
            state.pathParameters['rollNumber']!,
          );
          return SubjectSettingsDetailsScreen(
            name: name,
            teacher: teacher,
            rollNumber: rollNumber,
          );
        },
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return MainScreen(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/home', builder: (context, state) => const Home()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/department',
                builder: (context, state) => const Department(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/class',
                builder: (context, state) => const MyClass(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/subjects',
                builder: (context, state) => const MySubject(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/profile',
                builder: (context, state) => const Profile(),
                routes: [
                  GoRoute(
                    path: 'edit',
                    builder: (context, state) => const EditProfileScreen(),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    authChanges.dispose();
  });
  return router;
});
