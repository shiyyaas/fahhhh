import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

//Design
import 'package:fahhhh/core/theme_data/app_colors.dart';
import 'package:fahhhh/core/theme_data/app_text_styles.dart';

//Widgets
import 'package:fahhhh/features/department/widgets/segmented_toggle.dart';
import 'package:fahhhh/features/department/widgets/attendance_chart.dart';
import 'package:fahhhh/features/department/widgets/app_search_bar.dart';
import 'package:fahhhh/features/department/widgets/sort_dropdown.dart';
import 'package:fahhhh/features/department/widgets/student_list_tile.dart';
import 'package:fahhhh/features/department/widgets/more_button.dart';
import 'package:fahhhh/features/department/utils/header_menu_config.dart';

//Models
import 'package:fahhhh/features/department/models/department_student.dart';
import 'package:fahhhh/features/department/models/department_subject.dart';

//Providers
import 'package:fahhhh/features/department/providers/department_provider.dart';

//Widgets
import 'package:fahhhh/features/department/widgets/subject_list_tile.dart';

import '../../../core/widgets/app_back_header.dart';
import '../../../core/widgets/app_screen_scaffold.dart';

/// Department CLASS detail screen: attendance chart + class student list.
/// Opened by pushing to /department-class/:classId (hides bottom nav).
class DepartmentClassScreen extends ConsumerStatefulWidget {
  final String classId;
  final String className;

  const DepartmentClassScreen({
    super.key,
    required this.classId,
    required this.className,
  });

  @override
  ConsumerState<DepartmentClassScreen> createState() =>
      _DepartmentClassScreenState();
}

class _DepartmentClassScreenState extends ConsumerState<DepartmentClassScreen> {
  int _selectedTab = 0;

  List<DepartmentSubject> get _subjects {
    final subjectsAsync = ref.watch(departmentSubjectsProvider);
    return subjectsAsync.valueOrNull ?? [];
  }

  @override
  Widget build(BuildContext context) {
    final studentsAsync = ref.watch(departmentStudentsProvider(widget.classId));
    return Scaffold(
      body: AppScreenScaffold(
        child: Column(
          children: [
            const SizedBox(height: 8),
            AppBackHeader(
              title: widget.className,
              subtitle: 'Department of Computer Science',
              onBack: () => context.pop(),
              trailing: MoreButton(
                pageType: HeaderPageType.myClass,
                selectedSegmentIndex: _selectedTab,
                onOptionSelected: (option) {
                  final route = HeaderMenuConfig.routeFor(
                    option,
                    pageType: HeaderPageType.myClass,
                    classId: widget.classId,
                  );
                  if (route != null && context.mounted) {
                    context.push(route);
                  }
                },
              ),
              padding: const EdgeInsets.symmetric(horizontal: 26),
            ),
            const SizedBox(height: 14),
            SegmentedToggle(
              labels: const ['Students', 'Subjects'],
              selectedIndex: _selectedTab,
              onChanged: (index) => setState(() => _selectedTab = index),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: _selectedTab == 0
                  ? studentsAsync.when(
                      loading: () =>
                          const Center(child: CircularProgressIndicator()),
                      error: (error, _) => Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Unable to load class roster: $error',
                                textAlign: TextAlign.center,
                              ),
                              TextButton(
                                onPressed: () => ref.invalidate(
                                  departmentStudentsProvider(widget.classId),
                                ),
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      ),
                      data: (students) => _StudentsView(
                        students: students,
                        classId: widget.classId,
                      ),
                    )
                  : _SubjectsView(
                      subjects: _subjects,
                      classId: widget.classId,
                      className: widget.className,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StudentsView extends StatefulWidget {
  final List<DepartmentStudent> students;
  final String classId;
  const _StudentsView({required this.students, required this.classId});

  @override
  State<_StudentsView> createState() => _StudentsViewState();
}

class _StudentsViewState extends State<_StudentsView> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String _sortOption = 'Roll No';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.trim().toLowerCase();
    final students = widget.students
        .where(
          (s) =>
              query.isEmpty ||
              s.name.toLowerCase().contains(query) ||
              s.rollNumber.toLowerCase().contains(query),
        )
        .toList();

    switch (_sortOption) {
      case 'Highest':
        students.sort((a, b) => a.name.compareTo(b.name));
      case 'Lowest':
        students.sort((a, b) => b.name.compareTo(a.name));
      default: // 'Roll No'
        students.sort((a, b) => a.rollNumber.compareTo(b.rollNumber));
    }

    return Column(
      children: [
        AttendanceChart(
          isComparison: true,
          seriesList: [
            AttendanceSeries(
              name: 'Mathematics',
              color: AppColors.primary,
              data: {
                0: [26.0, 34.0, 30.0, 38.0, 36.0, 32.0, 35.0],
                1: [20.0, 36.0, 24.0, 18.0, 36.0, 25.0, 28.0],
                2: [24.0, 31.0, 33.0, 28.0, 35.0, 30.0, 33.0],
              },
              average: 82,
            ),
            AttendanceSeries(
              name: 'Physics',
              color: AppColors.success,
              data: {
                0: [32.0, 28.0, 36.0, 34.0, 32.0, 40.0, 36.0],
                1: [30.0, 28.0, 42.0, 32.0, 28.0, 39.0, 33.0],
                2: [29.0, 32.0, 36.0, 29.0, 31.0, 37.0, 32.0],
              },
              average: 85,
            ),
            AttendanceSeries(
              name: 'Chemistry',
              color: AppColors.warning,
              data: {
                0: [22.0, 24.0, 20.0, 28.0, 26.0, 24.0, 25.0],
                1: [20.0, 22.0, 26.0, 23.0, 24.0, 27.0, 25.0],
                2: [21.0, 23.0, 25.0, 25.0, 24.0, 26.0, 25.0],
              },
              average: 74,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 34),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Based on week , month & Overall',
              style: AppTextStyles.small.copyWith(fontSize: 15.7),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(
            children: [
              Expanded(
                child: AppSearchBar(
                  controller: _searchController,
                  onChanged: (value) => setState(() => _query = value),
                ),
              ),
              const SizedBox(width: 10),
              SortDropdown(
                value: _sortOption,
                onChanged: (value) => setState(() => _sortOption = value),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: students.isEmpty
              ? Center(
                  child: Text(
                    widget.students.isEmpty
                        ? 'No students found for this class.'
                        : 'No students match your search.',
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 30),
                  itemCount: students.length,
                  itemBuilder: (context, index) {
                    final student = students[index];
                    return StudentListTile(
                      student: student,
                      onTap: () {
                        if (!context.mounted) return;
                        context.push(
                          '/student-profile/${Uri.encodeComponent(widget.classId)}/'
                          '${Uri.encodeComponent(student.rollNumber)}/'
                          '${Uri.encodeComponent(student.name)}'
                          '?avatar=${Uri.encodeComponent(student.avatar ?? '')}',
                        );
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _SubjectsView extends StatefulWidget {
  final List<DepartmentSubject> subjects;
  final String classId;
  final String className;
  const _SubjectsView({
    required this.subjects,
    required this.classId,
    required this.className,
  });

  @override
  State<_SubjectsView> createState() => _SubjectsViewState();
}

class _SubjectsViewState extends State<_SubjectsView> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String _sortOption = 'Roll No';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.trim().toLowerCase();
    final subjects = widget.subjects
        .where(
          (s) =>
              query.isEmpty ||
              s.name.toLowerCase().contains(query) ||
              s.teacher.toLowerCase().contains(query),
        )
        .toList();

    switch (_sortOption) {
      case 'Highest':
        subjects.sort(
          (a, b) => b.attendancePercent.compareTo(a.attendancePercent),
        );
      case 'Lowest':
        subjects.sort(
          (a, b) => a.attendancePercent.compareTo(b.attendancePercent),
        );
      default: // 'Roll No'
        subjects.sort((a, b) => a.rollNumber.compareTo(b.rollNumber));
    }

    final colors = [
      AppColors.primary,
      AppColors.success,
      AppColors.warning,
      const Color(0xFF7C4DFF),
      const Color(0xFFFF6D00),
      const Color(0xFF00BCD4),
    ];

    final seriesList = subjects.isNotEmpty
        ? subjects.asMap().entries.map((entry) {
            final idx = entry.key;
            final s = entry.value;
            final val = s.attendancePercent.toDouble().clamp(0.0, 100.0);
            return AttendanceSeries(
              name: s.name,
              color: colors[idx % colors.length],
              data: {
                0: [val * 0.95, val * 0.98, val, val * 1.01, val * 0.97, val * 0.99, val],
                1: [val * 0.96, val, val * 0.98, val * 1.01],
                2: [val * 0.92, val * 0.95, val * 0.98, val, val * 1.01, val * 0.99],
              },
              average: s.attendancePercent,
            );
          }).toList()
        : null;

    return Column(
      children: [
        AttendanceChart(
          isComparison: true,
          seriesList: seriesList,
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 34),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Based on week , month & Overall',
              style: AppTextStyles.small.copyWith(fontSize: 15.7),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(
            children: [
              Expanded(
                child: AppSearchBar(
                  controller: _searchController,
                  onChanged: (value) => setState(() => _query = value),
                ),
              ),
              const SizedBox(width: 10),
              SortDropdown(
                value: _sortOption,
                onChanged: (value) => setState(() => _sortOption = value),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: 30),
            itemCount: subjects.length,
            itemBuilder: (context, index) {
              final subject = subjects[index];
              return SubjectListTile(
                subject: subject,
                onTap: () {
                  if (!context.mounted) return;
                  context.push(
                    '/subject-details/${Uri.encodeComponent(subject.name)}/'
                    '${Uri.encodeComponent(widget.className)}'
                    '?batchId=${Uri.encodeComponent(widget.classId)}'
                    '&id=${Uri.encodeComponent(subject.id ?? "")}',
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
