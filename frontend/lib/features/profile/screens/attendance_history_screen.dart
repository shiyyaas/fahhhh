import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:fahhhh/core/theme_data/app_colors.dart';
import 'package:fahhhh/core/theme_data/app_radius.dart';
import 'package:fahhhh/core/theme_data/app_text_styles.dart';
import 'package:fahhhh/features/home/widgets/timetable_card.dart';
import 'package:fahhhh/features/home/widgets/status_badge.dart';
import '../../../core/widgets/app_back_header.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/providers/auth_provider.dart';
import '../../attendance/providers/attendance_provider.dart';
import '../../timetable/providers/timetable_provider.dart';

enum DayAttendanceStatus { present, partial, absent, noClass, none }

class AttendanceHistoryScreen extends ConsumerStatefulWidget {
  const AttendanceHistoryScreen({super.key});

  @override
  ConsumerState<AttendanceHistoryScreen> createState() =>
      _AttendanceHistoryScreenState();
}

class _AttendanceHistoryScreenState
    extends ConsumerState<AttendanceHistoryScreen> {
  late DateTime _currentMonth;
  DateTime? _selectedDay;

  @override
  void initState() {
    super.initState();
    _currentMonth = DateTime(DateTime.now().year, DateTime.now().month);
    _selectedDay = DateTime.now();
  }

  void _prevMonth() {
    setState(() {
      _currentMonth = DateTime(_currentMonth.year, _currentMonth.month - 1);
    });
  }

  void _nextMonth() {
    setState(() {
      _currentMonth = DateTime(_currentMonth.year, _currentMonth.month + 1);
    });
  }

  String _monthLabel() {
    const months = [
      '',
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return '${months[_currentMonth.month]} ${_currentMonth.year}';
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;
    final studentId = user?.studentId ?? user?.profileId ?? user?.id ?? '';
    final historyAsync = ref.watch(studentAttendanceHistoryProvider(studentId));

    final Map<DateTime, DayAttendanceStatus> attendanceData = {};
    final Map<DateTime, List<Map<String, dynamic>>> recordsByDay = {};
    if (historyAsync is AsyncData) {
      final records = historyAsync.value!;
      for (final r in records) {
        if (r is Map && r['date'] != null) {
          final dt = DateTime.tryParse(r['date'].toString())?.toLocal();
          if (dt != null) {
            final key = DateTime(dt.year, dt.month, dt.day);
            recordsByDay
                .putIfAbsent(key, () => [])
                .add(Map<String, dynamic>.from(r));
          }
        }
      }
      for (final entry in recordsByDay.entries) {
        final dayRecords = entry.value;
        final allPresent = dayRecords.every(
          (r) => r['status']?.toString().toLowerCase() == 'present',
        );
        final allAbsent = dayRecords.every(
          (r) => r['status']?.toString().toLowerCase() == 'absent',
        );
        if (allPresent) {
          attendanceData[entry.key] = DayAttendanceStatus.present;
        } else if (allAbsent) {
          attendanceData[entry.key] = DayAttendanceStatus.absent;
        } else {
          attendanceData[entry.key] = DayAttendanceStatus.partial;
        }
      }
    }

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppColors.surface, AppColors.screenGradientEnd],
            stops: [0.52, 1.0],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppBackHeader(
                        title: 'Attendance History',
                        subtitle: 'View your attendance here',
                        onBack: () => context.pop(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppRadius.small,
                          vertical: 12,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _buildCalendarCard(attendanceData),
                      const SizedBox(height: 16),
                      _buildTodayLabel(),
                      const SizedBox(height: 4),
                      _buildSubjectList(attendanceData, recordsByDay),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCalendarCard(Map<DateTime, DayAttendanceStatus> attendanceData) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14),
      padding: const EdgeInsets.all(1),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.large),
        border: Border.all(
          color: AppColors.outline.withValues(alpha: 0.6),
          width: 1,
        ),
        boxShadow: const [
          BoxShadow(
            color: AppColors.controlShadow,
            blurRadius: 2.76,
            offset: Offset(0, 0.92),
          ),
          BoxShadow(
            color: AppColors.controlShadow,
            blurRadius: 1.84,
            offset: Offset(0, 0.92),
          ),
        ],
      ),
      child: Column(
        children: [
          _buildMonthNav(),
          _buildWeekdayHeaders(),
          _buildCalendarGrid(attendanceData),
          _buildLegend(),
        ],
      ),
    );
  }

  Widget _buildMonthNav() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _NavButton(icon: Icons.chevron_left_rounded, onTap: _prevMonth),
          GestureDetector(
            onTap: () {},
            child: Text(
              _monthLabel(),
              style: AppTextStyles.heading.copyWith(
                fontSize: 14.7,
                fontWeight: FontWeight.w600,
                color: AppColors.labelText,
              ),
            ),
          ),
          _NavButton(icon: Icons.chevron_right_rounded, onTap: _nextMonth),
        ],
      ),
    );
  }

  Widget _buildWeekdayHeaders() {
    const days = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: days
            .map(
              (d) => Expanded(
                child: Center(
                  child: Text(
                    d,
                    style: AppTextStyles.body.copyWith(
                      fontSize: 10.1,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            )
            .toList(),
      ),
    );
  }

  Widget _buildCalendarGrid(Map<DateTime, DayAttendanceStatus> attendanceData) {
    final firstDay = DateTime(_currentMonth.year, _currentMonth.month, 1);
    final daysInMonth = DateUtils.getDaysInMonth(
      _currentMonth.year,
      _currentMonth.month,
    );
    final startWeekday = firstDay.weekday % 7;
    final totalCells = startWeekday + daysInMonth;
    final rows = (totalCells / 7).ceil();

    final today = DateTime.now();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Column(
        children: List.generate(rows, (row) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 5.5),
            child: Row(
              children: List.generate(7, (col) {
                final index = row * 7 + col;
                final dayNum = index - startWeekday + 1;
                if (dayNum < 1 || dayNum > daysInMonth) {
                  return const Expanded(child: SizedBox(height: 38));
                }
                final date = DateTime(
                  _currentMonth.year,
                  _currentMonth.month,
                  dayNum,
                );
                final isToday =
                    date.year == today.year &&
                    date.month == today.month &&
                    date.day == today.day;
                final isSelected =
                    _selectedDay != null &&
                    date.year == _selectedDay!.year &&
                    date.month == _selectedDay!.month &&
                    date.day == _selectedDay!.day;
                final status = attendanceData[date];
                final isWeekend =
                    date.weekday == DateTime.saturday ||
                    date.weekday == DateTime.sunday;

                return Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _selectedDay = date),
                    child: SizedBox(
                      height: 38,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: isToday
                                ? BoxDecoration(
                                    gradient: const LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Color(0xFF9F882B),
                                        Color(0xFFF3D45C),
                                      ],
                                    ),
                                    borderRadius: BorderRadius.circular(13),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Color(0x66FFB900),
                                        blurRadius: 13.8,
                                        spreadRadius: 9.2,
                                      ),
                                      BoxShadow(
                                        color: AppColors.controlShadow,
                                        blurRadius: 3.68,
                                        spreadRadius: 1.84,
                                      ),
                                    ],
                                  )
                                : isSelected
                                ? BoxDecoration(
                                    color: AppColors.primary,
                                    borderRadius: BorderRadius.circular(13),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Color(0x331D71B8),
                                        blurRadius: 8,
                                        offset: Offset(0, 2),
                                      ),
                                    ],
                                  )
                                : null,
                            alignment: Alignment.center,
                            child: Text(
                              '$dayNum',
                              style: AppTextStyles.body.copyWith(
                                fontSize: 12,
                                fontWeight: isToday || isSelected
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                color: isToday || isSelected
                                    ? AppColors.surface
                                    : AppColors.headingText,
                              ),
                            ),
                          ),
                          if (!isWeekend &&
                              status != null &&
                              status != DayAttendanceStatus.none) ...[
                            const SizedBox(height: 2),
                            _AttendanceDot(status: status),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildLegend() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: const [
          _LegendItem(status: DayAttendanceStatus.present, label: 'Present'),
          SizedBox(width: 14),
          _LegendItem(status: DayAttendanceStatus.partial, label: 'Partial'),
          SizedBox(width: 14),
          _LegendItem(status: DayAttendanceStatus.absent, label: 'Absent'),
          SizedBox(width: 14),
          _LegendItem(status: DayAttendanceStatus.noClass, label: 'No Class'),
        ],
      ),
    );
  }

  Widget _buildTodayLabel() {
    final now = DateTime.now();
    final selected = _selectedDay ?? now;
    final isToday =
        selected.year == now.year &&
        selected.month == now.month &&
        selected.day == now.day;
    const months = [
      '',
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    final dateStr =
        '${months[selected.month]} ${selected.day},${selected.year}';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isToday ? 'Today' : months[selected.month],
            style: AppTextStyles.heading.copyWith(
              fontSize: 29.5,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(dateStr, style: AppTextStyles.small.copyWith(fontSize: 18)),
        ],
      ),
    );
  }

  Widget _buildSubjectList(
    Map<DateTime, DayAttendanceStatus> attendanceData,
    Map<DateTime, List<Map<String, dynamic>>> recordsByDay,
  ) {
    final slots = _getSlotsForDay(_selectedDay, attendanceData, recordsByDay);

    if (slots.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 64, bottom: 48),
        child: Center(
          child: Text(
            'No Class',
            style: AppTextStyles.heading.copyWith(
              fontSize: 22,
              color: AppColors.textSecondary,
            ),
          ),
        ),
      );
    }

    return Column(
      children: slots.map((s) {
        return TimetableCard(
          subjectName: s.$1,
          secondaryText: s.$2,
          status: s.$5,
          startTime: s.$3,
          endTime: s.$4,
          profileImage: 'assets/images/student.png',
          isStudent: true,
          isToday: true,
          isFuture: false,
        );
      }).toList(),
    );
  }

  List<(String, String, TimeOfDay, TimeOfDay, AttendanceStatus)>
  _getSlotsForDay(
    DateTime? date,
    Map<DateTime, DayAttendanceStatus> attendanceData,
    Map<DateTime, List<Map<String, dynamic>>> recordsByDay,
  ) {
    if (date != null) {
      final dayKey = DateTime(date.year, date.month, date.day);
      final dayRecords = recordsByDay[dayKey];
      if (dayRecords != null && dayRecords.isNotEmpty) {
        return dayRecords.map((r) {
          final subject = r['subject'];
          final teacher = r['teacher'];
          final subjectName = subject is Map
              ? (subject['subjectName']?.toString() ?? 'Subject')
              : 'Subject';
          final teacherName = teacher is Map
              ? (teacher['teacherName']?.toString() ?? 'Teacher')
              : 'Teacher';
          final statusStr = r['status']?.toString().toLowerCase() ?? '';
          final status = switch (statusStr) {
            'present' => AttendanceStatus.present,
            'late' => AttendanceStatus.late,
            'absent' => AttendanceStatus.absent,
            _ => AttendanceStatus.pending,
          };
          return (
            subjectName,
            teacherName,
            const TimeOfDay(hour: 9, minute: 0),
            const TimeOfDay(hour: 10, minute: 0),
            status,
          );
        }).toList();
      }
    }
    if (date == null) return [];

    if (date.weekday == DateTime.saturday || date.weekday == DateTime.sunday) {
      return [];
    }

    final dayStatus = attendanceData[DateTime(date.year, date.month, date.day)];
    if (dayStatus == DayAttendanceStatus.noClass) return [];

    final allSlots = ref.watch(allTimetableProvider).value ?? [];
    final daySlots = allSlots
        .where((s) => s.dayOfWeek == date.weekday)
        .toList();
    if (daySlots.isNotEmpty) {
      return daySlots
          .map(
            (s) => (
              s.subjectName,
              s.teacherName,
              s.startTime,
              s.endTime,
              s.studentStatus,
            ),
          )
          .toList();
    }
    return [];
  }
}

class _NavButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _NavButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 29,
        height: 29,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.small),
        ),
        child: Icon(icon, size: 16, color: AppColors.headingText),
      ),
    );
  }
}

class _AttendanceDot extends StatelessWidget {
  final DayAttendanceStatus status;
  const _AttendanceDot({required this.status});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 5.5,
      height: 5.5,
      decoration: BoxDecoration(gradient: _gradient(), shape: BoxShape.circle),
    );
  }

  Gradient _gradient() {
    switch (status) {
      case DayAttendanceStatus.present:
        return const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1D8844), Color(0xFF21DB65)],
        );
      case DayAttendanceStatus.partial:
        return const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF9F882B), Color(0xFFF3D45C)],
        );
      case DayAttendanceStatus.absent:
        return const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFAE4040), Color(0xFFF96363)],
        );
      case DayAttendanceStatus.noClass:
        return const LinearGradient(
          colors: [Color(0xFFD4D4D8), Color(0xFFD4D4D8)],
        );
      case DayAttendanceStatus.none:
        return const LinearGradient(
          colors: [Colors.transparent, Colors.transparent],
        );
    }
  }
}

class _LegendItem extends StatelessWidget {
  final DayAttendanceStatus status;
  final String label;
  const _LegendItem({required this.status, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9.2,
          height: 9.2,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: _legendGradient(),
          ),
        ),
        const SizedBox(width: 5.5),
        Text(
          label,
          style: AppTextStyles.body.copyWith(
            fontSize: 9.2,
            fontWeight: FontWeight.w500,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }

  Gradient _legendGradient() {
    switch (status) {
      case DayAttendanceStatus.present:
        return const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1D8844), Color(0xFF21DB65)],
        );
      case DayAttendanceStatus.partial:
        return const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF9F882B), Color(0xFFF3D45C)],
        );
      case DayAttendanceStatus.absent:
        return const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFAE4040), Color(0xFFF96363)],
        );
      case DayAttendanceStatus.noClass:
        return const LinearGradient(
          colors: [Color(0xFFD4D4D8), Color(0xFFD4D4D8)],
        );
      case DayAttendanceStatus.none:
        return const LinearGradient(
          colors: [Colors.transparent, Colors.transparent],
        );
    }
  }
}
