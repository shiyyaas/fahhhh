import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

//Design
import 'package:fahhhh/core/theme_data/app_colors.dart';
import 'package:fahhhh/core/theme_data/app_text_styles.dart';
import 'package:fahhhh/core/widgets/app_screen_scaffold.dart';

//Widgets
import 'package:fahhhh/features/department/widgets/segmented_toggle.dart';
import 'package:fahhhh/features/department/widgets/attendance_chart.dart';
import 'package:fahhhh/features/department/widgets/app_search_bar.dart';
import 'package:fahhhh/features/department/widgets/sort_dropdown.dart';
import 'package:fahhhh/features/department/widgets/student_list_tile.dart';
import 'package:fahhhh/features/department/widgets/subject_list_tile.dart';
import 'package:fahhhh/features/department/widgets/more_button.dart';
import 'package:fahhhh/features/department/utils/header_menu_config.dart';

//Models
import 'package:fahhhh/features/department/models/department_student.dart';
import 'package:fahhhh/features/department/models/department_subject.dart';

//Providers
import 'package:fahhhh/features/auth/providers/auth_provider.dart';
import 'package:fahhhh/features/department/providers/department_provider.dart';

class MyClass extends ConsumerStatefulWidget {
  const MyClass({super.key});

  @override
  ConsumerState<MyClass> createState() => _MyClassState();
}

class _MyClassState extends ConsumerState<MyClass> {
  int _selectedTab = 0;

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;
    final classId =
        user?.assignedClassId ??
        user?.assignedClassName ??
        user?.className ??
        '';
    final className = user?.assignedClassName ?? user?.className ?? classId;
    final studentsAsync = classId.trim().isEmpty
        ? const AsyncData<List<DepartmentStudent>>([])
        : ref.watch(departmentStudentsProvider(classId));
    final subjects = _buildSubjects(classId);

    return Scaffold(
      body: AppScreenScaffold(
        child: Column(
          children: [
            const SizedBox(height: 8),
            _MyClassHeader(
              classId: className,
              selectedSegmentIndex: _selectedTab,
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
                                  departmentStudentsProvider(classId),
                                ),
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      ),
                      data: (students) => _StudentsTab(
                        students: students,
                        classId: classId,
                        className: className,
                      ),
                    )
                  : _SubjectsTab(
                      subjects: subjects,
                      classId: classId,
                      className: className,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  List<DepartmentSubject> _buildSubjects(String classId) {
    final subjectsAsync = ref.watch(departmentSubjectsProvider);
    return subjectsAsync.valueOrNull ?? [];
  }
}

class _MyClassHeader extends StatelessWidget {
  final String classId;
  final int selectedSegmentIndex;

  const _MyClassHeader({required this.classId, this.selectedSegmentIndex = 0});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 26),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  classId,
                  style: AppTextStyles.heading.copyWith(fontSize: 30),
                ),
                const SizedBox(height: 2),
                Text(
                  'Department of Computer Science',
                  style: AppTextStyles.small.copyWith(fontSize: 16),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          MoreButton(
            pageType: HeaderPageType.myClass,
            selectedSegmentIndex: selectedSegmentIndex,
            onOptionSelected: (option) {
              final route = HeaderMenuConfig.routeFor(
                option,
                pageType: HeaderPageType.myClass,
                classId: classId,
              );
              if (route != null && context.mounted) {
                context.push(route);
              }
            },
          ),
        ],
      ),
    );
  }
}

class _StudentsTab extends StatefulWidget {
  final List<DepartmentStudent> students;
  final String classId;
  final String className;
  const _StudentsTab({
    required this.students,
    required this.classId,
    required this.className,
  });

  @override
  State<_StudentsTab> createState() => _StudentsTabState();
}

class _StudentsTabState extends State<_StudentsTab> {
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
        const AttendanceChart(),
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
                    query.isNotEmpty
                        ? 'No students match your search.'
                        : 'No students found for this class.',
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 110),
                  itemCount: students.length,
                  itemBuilder: (context, index) {
                    final student = students[index];
                    return StudentListTile(
                      student: student,
                      onTap: () {
                        if (!context.mounted) return;
                        context.push(
                          '/student-profile/${Uri.encodeComponent(widget.className)}/'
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

class _SubjectsTab extends StatefulWidget {
  final List<DepartmentSubject> subjects;
  final String classId;
  final String className;

  const _SubjectsTab({
    required this.subjects,
    required this.classId,
    required this.className,
  });

  @override
  State<_SubjectsTab> createState() => _SubjectsTabState();
}

class _SubjectsTabState extends State<_SubjectsTab> {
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
            padding: const EdgeInsets.only(bottom: 110),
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
