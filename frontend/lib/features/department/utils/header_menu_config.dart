enum HeaderPageType { department, myClass }

class HeaderMenuConfig {
  /// Route for a header-menu option, or null when the option is not yet wired.
  ///
  /// Pass [pageType] so that 'Timetable' resolves to the admin editable view
  /// from the Department screen and to the read-only teacher view from My Class.
  static String? routeFor(
    String option, {
    HeaderPageType? pageType,
    String? classId,
  }) {
    switch (option) {
      case 'Generate Report':
        return classId == null || classId.trim().isEmpty
            ? '/generate-report'
            : Uri(
                path: '/generate-report',
                queryParameters: {'classId': classId},
              ).toString();
      case 'Timetable':
        // Department (admin/HOD) → full admin timetable with edit capability.
        // My Class → class timetable view with no dropdown.
        if (pageType == HeaderPageType.myClass) {
          final target = classId ?? 'S2 BCA';
          return '/timetable?classId=${Uri.encodeComponent(target)}';
        }
        return '/timetable';
      case 'Attendance history':
        if (pageType == HeaderPageType.myClass) {
          // Teacher view: show teacher attendance history
          final target = classId ?? 'S2 BCA';
          return '/teacher-attendance-history?classId=${Uri.encodeComponent(target)}';
        }
        return '/attendance-history';
      case 'Archived Batches':
        return '/archived-batches';
      case 'Teachers Settings':
        return '/teacher-settings';
      case 'Student settings':
        return '/student-settings';
      case 'Subject Settings':
        return '/subject-settings';
      case 'Condonation Report':
        return '/condonation';
      default:
        return null;
    }
  }

  /// Returns the dynamic menu items based on page type and toggle segment index/label.
  static List<String> getMenuItems({
    required HeaderPageType pageType,
    int selectedSegmentIndex = 0,
    String? activeSegmentLabel,
  }) {
    if (pageType == HeaderPageType.department) {
      // 0 = "Classes", 1 = "Teachers"
      final isTeachers = activeSegmentLabel != null
          ? (activeSegmentLabel.toLowerCase() == 'teachers' ||
                activeSegmentLabel.toLowerCase() == 'teacher')
          : selectedSegmentIndex == 1;

      if (isTeachers) {
        return const ['Timetable', 'Archived Batches', 'Teachers Settings'];
      } else {
        return const ['Timetable', 'Archived Batches'];
      }
    } else {
      // My Class Page
      // 0 = "Students", 1 = "Subjects"
      final isSubjects = activeSegmentLabel != null
          ? activeSegmentLabel.toLowerCase() == 'subjects'
          : selectedSegmentIndex == 1;

      if (isSubjects) {
        return const [
          'Generate Report',
          'Attendance history',
          'Timetable',
          'Check Condonation',
          'Subject Settings',
        ];
      } else {
        return const [
          'Generate Report',
          'Attendance history',
          'Timetable',
          'Check Condonation',
          'Student settings',
        ];
      }
    }
  }
}
