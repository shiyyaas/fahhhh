import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

//Design
import 'package:fahhhh/core/theme_data/app_text_styles.dart';
import 'package:fahhhh/core/widgets/app_screen_scaffold.dart';

//Widgets
import 'package:fahhhh/features/department/widgets/attendance_chart.dart';
import 'package:fahhhh/features/department/widgets/app_search_bar.dart';
import 'package:fahhhh/features/department/widgets/sort_dropdown.dart';
import 'package:fahhhh/features/my_subjects/widgets/student_attendance_history_tile.dart';
import '../../../core/widgets/app_back_header.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/providers/auth_provider.dart';
import '../../attendance/providers/attendance_provider.dart';

//Models
import 'package:fahhhh/features/my_subjects/models/student_subject_record.dart';

/// Student's personal subject details screen: shows overall attendance chart
/// and date-wise attendance records (Present / Absent / Late).
/// Pushed when a student selects a subject (hides bottom nav).
class StudentSubjectDetailScreen extends ConsumerStatefulWidget {
  final String subjectName;
  final String teacherName;
  final String? subjectId;

  const StudentSubjectDetailScreen({
    super.key,
    required this.subjectName,
    required this.teacherName,
    this.subjectId,
  });

  @override
  ConsumerState<StudentSubjectDetailScreen> createState() =>
      _StudentSubjectDetailScreenState();
}

class _StudentSubjectDetailScreenState
    extends ConsumerState<StudentSubjectDetailScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String _sortOption = 'Roll No';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  int _statusWeight(StudentAttendanceStatus s) {
    switch (s) {
      case StudentAttendanceStatus.present:
        return 2;
      case StudentAttendanceStatus.late:
        return 1;
      case StudentAttendanceStatus.absent:
        return 0;
    }
  }

  static String _monthName(int m) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return months[(m - 1).clamp(0, 11)];
  }

  static String _weekdayName(int d) {
    const days = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    return days[(d - 1).clamp(0, 6)];
  }

  bool _matchesSelectedSubject(dynamic item) {
    if (item is! Map) return false;
    final subject = item['subject'];
    String itemSubId = '';
    String itemSubName = '';
    if (subject is Map) {
      itemSubId = subject['_id']?.toString() ?? subject['id']?.toString() ?? '';
      itemSubName =
          subject['subjectName']?.toString() ??
          subject['name']?.toString() ??
          '';
    } else if (subject != null) {
      itemSubId = subject.toString();
    }

    final targetId = widget.subjectId?.trim() ?? '';
    if (targetId.isNotEmpty && itemSubId.isNotEmpty) {
      return itemSubId == targetId;
    }
    return itemSubName.trim().toLowerCase() ==
        widget.subjectName.trim().toLowerCase();
  }

  double _computePercentage(
    List<StudentSubjectRecord> records,
    String latePolicy,
  ) {
    if (records.isEmpty) return 0;
    final lateWeight = switch (latePolicy) {
      'absent' => 0.0,
      'partial' => 0.5,
      _ => 1.0,
    };
    final attended = records.fold<double>(
      0,
      (total, record) =>
          total +
          switch (record.status) {
            StudentAttendanceStatus.present => 1,
            StudentAttendanceStatus.late => lateWeight,
            StudentAttendanceStatus.absent => 0,
          },
    );
    return attended * 100 / records.length;
  }

  @override
  Widget build(BuildContext context) {
    final authUser = ref.watch(authProvider).user;
    final studentId =
        authUser?.studentId ?? authUser?.profileId ?? authUser?.id ?? '';
    final historyAsync = ref.watch(studentAttendanceHistoryProvider(studentId));

    final List<({DateTime date, StudentSubjectRecord record})>
    datedRecords = historyAsync.maybeWhen(
      data: (historyList) {
        return historyList.where(_matchesSelectedSubject).map((item) {
          final dateRaw = item['date']?.toString() ?? '';
          final statusStr = item['status']?.toString() ?? 'Present';
          final parsedDate = (DateTime.tryParse(dateRaw) ?? DateTime.now())
              .toLocal();
          final formatted =
              '${_monthName(parsedDate.month)} ${parsedDate.day} | ${_weekdayName(parsedDate.weekday)}';
          final status = switch (statusStr.trim().toLowerCase()) {
            'absent' => StudentAttendanceStatus.absent,
            'late' => StudentAttendanceStatus.late,
            _ => StudentAttendanceStatus.present,
          };
          return (
            date: parsedDate,
            record: StudentSubjectRecord(dateStr: formatted, status: status),
          );
        }).toList();
      },
      orElse: () => <({DateTime date, StudentSubjectRecord record})>[],
    );

    final percentageAsync = ref.watch(
      studentAttendancePercentageProvider(studentId),
    );
    final latePolicy =
        percentageAsync.valueOrNull?['latePolicy']?.toString() ?? 'present';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    DateTime daysAgo(int days) =>
        DateTime(today.year, today.month, today.day - days);
    final tomorrow = daysAgo(-1);
    final firstDate = datedRecords.fold<DateTime>(
      today,
      (oldest, entry) => entry.date.isBefore(oldest) ? entry.date : oldest,
    );
    final calendarSpan =
        DateTime.utc(today.year, today.month, today.day)
            .difference(
              DateTime.utc(firstDate.year, firstDate.month, firstDate.day),
            )
            .inDays +
        1;
    final spans = [7, 30, calendarSpan < 2 ? 2 : calendarSpan];
    final pointCounts = [7, 4, calendarSpan.clamp(2, 6)];
    final chartData = <int, List<double>>{};
    final chartLabels = <int, List<String>>{};
    final averages = <int, int>{};
    for (var filter = 0; filter < spans.length; filter++) {
      final span = spans[filter];
      final pointCount = pointCounts[filter];
      final cutoff = daysAgo(span - 1);
      final window = datedRecords
          .where(
            (entry) =>
                !entry.date.isBefore(cutoff) && entry.date.isBefore(tomorrow),
          )
          .toList();
      final points = <double>[];
      final labels = <String>[];
      for (var point = 1; point <= pointCount; point++) {
        final until = daysAgo(span - 1 - (span * point / pointCount).ceil());
        final records = window
            .where((entry) => entry.date.isBefore(until))
            .map((entry) => entry.record)
            .toList();
        if (records.isEmpty) continue;
        points.add(_computePercentage(records, latePolicy));
        final day = DateTime(until.year, until.month, until.day - 1);
        labels.add('${day.month}/${day.day}');
      }
      chartData[filter] = points;
      chartLabels[filter] = labels;
      if (points.isNotEmpty) averages[filter] = points.last.round();
    }

    final allRecords = datedRecords.map((e) => e.record).toList();
    final query = _query.trim().toLowerCase();
    final records = allRecords
        .where(
          (r) =>
              query.isEmpty ||
              r.dateStr.toLowerCase().contains(query) ||
              r.status.name.toLowerCase().contains(query),
        )
        .toList();

    switch (_sortOption) {
      case 'Highest':
        records.sort(
          (a, b) => _statusWeight(b.status).compareTo(_statusWeight(a.status)),
        );
      case 'Lowest':
        records.sort(
          (a, b) => _statusWeight(a.status).compareTo(_statusWeight(b.status)),
        );
      default: // 'Roll No' / natural chronological order
        break;
    }

    return Scaffold(
      body: AppScreenScaffold(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),
              AppBackHeader(
                title: widget.subjectName,
                subtitle: widget.teacherName,
                onBack: () => context.pop(),
                padding: const EdgeInsets.symmetric(horizontal: 20),
              ),
              const SizedBox(height: 14),
              if (historyAsync.hasValue && percentageAsync.hasValue)
                AttendanceChart(
                  customData: chartData,
                  customLabels: chartLabels,
                  customAverages: averages,
                )
              else if (percentageAsync.hasError)
                const Text('Unable to load attendance statistics.'),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 27),
                child: Text(
                  'Based on week , month & Overall',
                  style: AppTextStyles.small.copyWith(fontSize: 15.7),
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
                        onChanged: (val) => setState(() => _query = val),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SortDropdown(
                      value: _sortOption,
                      onChanged: (val) => setState(() => _sortOption = val),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              if (historyAsync.isLoading)
                const Padding(
                  padding: EdgeInsets.only(top: 32),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (historyAsync.hasError)
                Center(
                  child: TextButton(
                    onPressed: () => ref.invalidate(
                      studentAttendanceHistoryProvider(studentId),
                    ),
                    child: const Text('Unable to load attendance. Retry'),
                  ),
                )
              else if (records.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 32),
                  child: Center(
                    child: Text(
                      'No attendance records for ${widget.subjectName}.',
                      style: AppTextStyles.small.copyWith(fontSize: 14),
                    ),
                  ),
                )
              else
                for (final record in records)
                  StudentAttendanceHistoryTile(record: record),
            ],
          ),
        ),
      ),
    );
  }
}
