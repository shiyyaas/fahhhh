import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:fahhhh/core/theme_data/app_colors.dart';
import 'package:fahhhh/core/theme_data/app_radius.dart';
import 'package:fahhhh/core/theme_data/app_text_styles.dart';
import 'package:fahhhh/core/widgets/app_back_header.dart';
import 'package:fahhhh/features/home/widgets/status_badge.dart';
import 'package:fahhhh/features/home/widgets/timetable_card.dart';
import 'package:fahhhh/features/timetable/models/timetable_slot.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../attendance/providers/attendance_provider.dart';
import '../../auth/providers/auth_provider.dart';
import '../../timetable/providers/timetable_provider.dart';

enum DayAttendanceStatus { present, partial, absent, none }

/// One scheduled period plus the student's attendance for it.
class _PeriodAttendance {
  final TimetableSlot slot;
  final AttendanceStatus status;

  const _PeriodAttendance({required this.slot, required this.status});
}

/// The scheduled periods for a single date and the number the student missed.
class _DayAttendance {
  final List<_PeriodAttendance> periods;
  final int absentCount;

  const _DayAttendance({required this.periods, required this.absentCount});

  bool get hasClasses => periods.isNotEmpty;

  DayAttendanceStatus get status {
    if (!hasClasses) return DayAttendanceStatus.none;
    if (absentCount >= periods.length) return DayAttendanceStatus.absent;
    if (absentCount >= 3) return DayAttendanceStatus.partial;
    return DayAttendanceStatus.present;
  }
}

class AttendanceHistoryScreen extends ConsumerStatefulWidget {
  /// Source of the current time; tests replace it to pin the date.
  final DateTime Function() now;

  const AttendanceHistoryScreen({super.key, this.now = DateTime.now});

  @override
  ConsumerState<AttendanceHistoryScreen> createState() =>
      _AttendanceHistoryScreenState();
}

class _AttendanceHistoryScreenState
    extends ConsumerState<AttendanceHistoryScreen>
    with WidgetsBindingObserver {
  static const List<String> _months = [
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

  static const List<String> _weekdays = [
    '',
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  late DateTime _today;
  late DateTime _currentMonth;
  late DateTime _selectedDay;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _today = _dateOnly(widget.now());
    _currentMonth = DateTime(_today.year, _today.month);
    _selectedDay = _today;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _syncToday();
  }

  void _syncToday() {
    final now = _dateOnly(widget.now());
    if (_isSameDate(now, _today)) return;

    setState(() {
      if (_isSameDate(_selectedDay, _today)) {
        _selectedDay = now;
        _currentMonth = DateTime(now.year, now.month);
      }
      _today = now;
    });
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

  String _monthLabel() =>
      '${_months[_currentMonth.month]} ${_currentMonth.year}';

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;
    final studentId = user?.studentId ?? user?.profileId ?? '';

    final historyAsync = ref.watch(studentAttendanceHistoryProvider(studentId));
    final timetableAsync = ref.watch(userTimetableProvider);

    final recordsByDate = _groupAttendanceByDate(
      historyAsync.valueOrNull ?? const <dynamic>[],
    );
    final timetable = timetableAsync.valueOrNull ?? const <TimetableSlot>[];

    final attendanceAvailable =
        historyAsync.hasValue &&
        !historyAsync.isLoading &&
        !historyAsync.hasError;

    final selectedDay = _attendanceForDate(
      _selectedDay,
      timetable,
      recordsByDate,
    );
    final selectedStatus = _statusForDate(
      _selectedDay,
      selectedDay,
      attendanceAvailable: attendanceAvailable,
    );

    final errorMessage = (historyAsync.error ?? timetableAsync.error)
        ?.toString()
        .replaceAll('Exception: ', '');
    final isLoading = historyAsync.isLoading || timetableAsync.isLoading;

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
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppBackHeader(
                  title: 'Attendance History',
                  subtitle: 'View your attendance here',
                  onBack: () => context.pop(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                ),
                if (errorMessage != null)
                  _buildErrorBanner(errorMessage, studentId),
                const SizedBox(height: 8),
                _buildCalendarCard(
                  recordsByDate: recordsByDate,
                  timetable: timetable,
                  attendanceAvailable: attendanceAvailable,
                ),
                const SizedBox(height: 16),
                _buildSelectedDateHeader(selectedStatus),
                const SizedBox(height: 8),
                _buildSubjectList(
                  selectedDay,
                  isLoading: isLoading,
                  errorMessage: errorMessage,
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildErrorBanner(String message, String studentId) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              message,
              style: AppTextStyles.small.copyWith(color: AppColors.danger),
            ),
          ),
          TextButton(
            onPressed: () {
              ref.invalidate(studentAttendanceHistoryProvider(studentId));
              ref.invalidate(userTimetableProvider);
            },
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildCalendarCard({
    required Map<DateTime, List<Map<String, dynamic>>> recordsByDate,
    required List<TimetableSlot> timetable,
    required bool attendanceAvailable,
  }) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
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
            blurRadius: 3,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Column(
        children: [
          _buildMonthNav(),
          _buildWeekdayHeaders(),
          _buildCalendarGrid(
            recordsByDate: recordsByDate,
            timetable: timetable,
            attendanceAvailable: attendanceAvailable,
          ),
          _buildLegend(),
        ],
      ),
    );
  }

  Widget _buildMonthNav() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _NavButton(icon: Icons.chevron_left_rounded, onTap: _prevMonth),
          Text(
            _monthLabel(),
            style: AppTextStyles.heading.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.labelText,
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
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: days
            .map(
              (day) => Expanded(
                child: Center(
                  child: Text(
                    day,
                    style: AppTextStyles.body.copyWith(
                      fontSize: 10,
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

  Widget _buildCalendarGrid({
    required Map<DateTime, List<Map<String, dynamic>>> recordsByDate,
    required List<TimetableSlot> timetable,
    required bool attendanceAvailable,
  }) {
    final firstDay = DateTime(_currentMonth.year, _currentMonth.month, 1);
    final daysInMonth = DateUtils.getDaysInMonth(
      _currentMonth.year,
      _currentMonth.month,
    );
    final startWeekday = firstDay.weekday % 7;
    final totalCells = startWeekday + daysInMonth;
    final rows = (totalCells / 7).ceil();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        children: List.generate(rows, (row) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: List.generate(7, (column) {
                final index = row * 7 + column;
                final dayNumber = index - startWeekday + 1;
                if (dayNumber < 1 || dayNumber > daysInMonth) {
                  return const Expanded(child: SizedBox(height: 40));
                }

                final date = DateTime(
                  _currentMonth.year,
                  _currentMonth.month,
                  dayNumber,
                );
                final day = _attendanceForDate(date, timetable, recordsByDate);
                final status = _statusForDate(
                  date,
                  day,
                  attendanceAvailable: attendanceAvailable,
                );

                return Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _selectedDay = date),
                    child: _buildDateCell(date, dayNumber, status),
                  ),
                );
              }),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildDateCell(
    DateTime date,
    int dayNumber,
    DayAttendanceStatus status,
  ) {
    final isSelected = _isSameDate(date, _selectedDay);
    final isToday = _isSameDate(date, _today);
    final hasStatus = status != DayAttendanceStatus.none;

    if (isSelected) {
      final fillColor = hasStatus ? _statusColor(status) : AppColors.primary;
      final textColor = hasStatus ? AppColors.headingText : AppColors.surface;

      return Container(
        key: ValueKey('attendance-day-$dayNumber'),
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: fillColor,
          borderRadius: BorderRadius.circular(AppRadius.small),
          boxShadow: [
            BoxShadow(
              color: fillColor.withValues(alpha: 0.35),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Text(
          '$dayNumber',
          style: AppTextStyles.body.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: textColor,
          ),
        ),
      );
    }

    return Container(
      key: ValueKey('attendance-day-$dayNumber'),
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.small),
        border: Border.all(
          color: isToday
              ? AppColors.primary.withValues(alpha: 0.55)
              : AppColors.outline.withValues(alpha: 0.12),
          width: 1,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '$dayNumber',
            style: AppTextStyles.body.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: AppColors.headingText,
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            width: 6,
            height: 6,
            child: hasStatus
                ? DecoratedBox(
                    key: ValueKey('attendance-dot-$dayNumber'),
                    decoration: BoxDecoration(
                      color: _statusColor(status),
                      shape: BoxShape.circle,
                    ),
                  )
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildLegend() {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 16,
        runSpacing: 8,
        children: [
          _LegendItem(color: AppColors.success, label: 'Present'),
          _LegendItem(color: AppColors.warning, label: 'Partial'),
          _LegendItem(color: AppColors.danger, label: 'Absent'),
          _LegendItem(color: AppColors.pending, label: 'No Class'),
        ],
      ),
    );
  }

  Widget _buildSelectedDateHeader(DayAttendanceStatus status) {
    final isToday = _isSameDate(_selectedDay, _today);
    final label = isToday ? 'Today' : _weekdays[_selectedDay.weekday];
    final dateLabel =
        '${_months[_selectedDay.month]} ${_selectedDay.day}, ${_selectedDay.year}';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                label,
                style: AppTextStyles.heading.copyWith(
                  fontSize: 29,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (status != DayAttendanceStatus.none) ...[
                const SizedBox(width: 12),
                _DayStatusPill(status: status),
              ],
            ],
          ),
          Text(dateLabel, style: AppTextStyles.small.copyWith(fontSize: 16)),
        ],
      ),
    );
  }

  Widget _buildSubjectList(
    _DayAttendance day, {
    required bool isLoading,
    required String? errorMessage,
  }) {
    if (errorMessage != null) return const SizedBox.shrink();

    if (isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      );
    }

    if (!day.hasClasses) {
      return Padding(
        key: const ValueKey('attendance-empty-state'),
        padding: const EdgeInsets.only(top: 32, bottom: 24),
        child: Center(
          child: Text(
            'No Class',
            style: AppTextStyles.heading.copyWith(
              fontSize: 20,
              color: AppColors.textSecondary,
            ),
          ),
        ),
      );
    }

    final isToday = _isSameDate(_selectedDay, _today);
    final isFuture = _selectedDay.isAfter(_today);

    return Column(
      children: day.periods
          .map(
            (period) => TimetableCard(
              subjectName: period.slot.subjectName,
              secondaryText: period.slot.teacherName,
              status: period.status,
              startTime: period.slot.startTime,
              endTime: period.slot.endTime,
              profileImage: 'assets/images/student.png',
              isStudent: true,
              isToday: isToday,
              isFuture: isFuture,
            ),
          )
          .toList(),
    );
  }

  _DayAttendance _attendanceForDate(
    DateTime date,
    List<TimetableSlot> timetable,
    Map<DateTime, List<Map<String, dynamic>>> recordsByDate,
  ) {
    final daySlots =
        timetable.where((slot) => slot.dayOfWeek == date.weekday).toList()
          ..sort(
            (a, b) => _minutesOfDay(
              a.startTime,
            ).compareTo(_minutesOfDay(b.startTime)),
          );

    if (daySlots.isEmpty) {
      return const _DayAttendance(periods: [], absentCount: 0);
    }

    final records = recordsByDate[_dateOnly(date)] ?? const [];
    final periods = <_PeriodAttendance>[];
    var absentCount = 0;

    for (final slot in daySlots) {
      final record = _findRecordForSlot(slot, records);
      final status = record == null
          ? AttendanceStatus.pending
          : _attendanceStatusFrom(record);

      if (status == AttendanceStatus.absent) absentCount++;
      periods.add(_PeriodAttendance(slot: slot, status: status));
    }

    return _DayAttendance(periods: periods, absentCount: absentCount);
  }

  DayAttendanceStatus _statusForDate(
    DateTime date,
    _DayAttendance day, {
    required bool attendanceAvailable,
  }) {
    final isWeekend =
        date.weekday == DateTime.saturday || date.weekday == DateTime.sunday;
    if (!attendanceAvailable ||
        isWeekend ||
        date.isAfter(_today) ||
        !day.hasClasses) {
      return DayAttendanceStatus.none;
    }
    return day.status;
  }

  Map<DateTime, List<Map<String, dynamic>>> _groupAttendanceByDate(
    List<dynamic> records,
  ) {
    final grouped = <DateTime, List<Map<String, dynamic>>>{};

    for (final raw in records) {
      if (raw is! Map) continue;

      final record = Map<String, dynamic>.from(raw);
      final parsed = DateTime.tryParse(record['date']?.toString() ?? '');
      if (parsed == null) continue;

      final local = parsed.toLocal();
      final key = DateTime(local.year, local.month, local.day);
      grouped.putIfAbsent(key, () => <Map<String, dynamic>>[]).add(record);
    }

    return grouped;
  }

  Map<String, dynamic>? _findRecordForSlot(
    TimetableSlot slot,
    List<Map<String, dynamic>> records,
  ) {
    final slotSubjectId = slot.subjectId?.trim() ?? '';
    final slotSubjectName = slot.subjectName.trim().toLowerCase();

    for (final record in records) {
      if (!_belongsToSlotBatch(record, slot)) continue;

      final subject = record['subject'];
      final recordSubjectId = subject is Map
          ? (subject['_id'] ?? subject['id'])?.toString().trim() ?? ''
          : subject?.toString().trim() ?? '';

      if (slotSubjectId.isNotEmpty && recordSubjectId.isNotEmpty) {
        if (slotSubjectId == recordSubjectId) return record;
        continue;
      }

      final recordSubjectName = subject is Map
          ? (subject['subjectName'] ?? subject['name'] ?? subject['title'])
                    ?.toString()
                    .trim()
                    .toLowerCase() ??
                ''
          : '';

      if (slotSubjectName.isNotEmpty &&
          recordSubjectName.isNotEmpty &&
          slotSubjectName == recordSubjectName) {
        return record;
      }
    }

    return null;
  }

  bool _belongsToSlotBatch(Map<String, dynamic> record, TimetableSlot slot) {
    final slotBatchId = slot.batchId?.trim() ?? '';
    if (slotBatchId.isEmpty) return true;

    final batch = record['batch'];
    final recordBatchId = batch is Map
        ? (batch['_id'] ?? batch['id'])?.toString().trim() ?? ''
        : batch?.toString().trim() ?? '';

    return recordBatchId.isEmpty || recordBatchId == slotBatchId;
  }

  AttendanceStatus _attendanceStatusFrom(Map<String, dynamic> record) {
    switch (record['status']?.toString().trim().toLowerCase()) {
      case 'present':
        return AttendanceStatus.present;
      case 'late':
        return AttendanceStatus.late;
      case 'absent':
        return AttendanceStatus.absent;
      default:
        return AttendanceStatus.pending;
    }
  }

  Color _statusColor(DayAttendanceStatus status) {
    switch (status) {
      case DayAttendanceStatus.present:
        return AppColors.success;
      case DayAttendanceStatus.partial:
        return AppColors.warning;
      case DayAttendanceStatus.absent:
        return AppColors.danger;
      case DayAttendanceStatus.none:
        return AppColors.primary;
    }
  }

  int _minutesOfDay(TimeOfDay time) => time.hour * 60 + time.minute;

  static DateTime _dateOnly(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  static bool _isSameDate(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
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
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.small),
          border: Border.all(
            color: AppColors.outline.withValues(alpha: 0.12),
            width: 1,
          ),
        ),
        child: Icon(icon, size: 16, color: AppColors.headingText),
      ),
    );
  }
}

class _DayStatusPill extends StatelessWidget {
  final DayAttendanceStatus status;

  const _DayStatusPill({required this.status});

  @override
  Widget build(BuildContext context) {
    final color = status == DayAttendanceStatus.present
        ? AppColors.success
        : status == DayAttendanceStatus.partial
        ? AppColors.warning
        : AppColors.danger;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(AppRadius.small),
      ),
      child: Text(
        _label,
        style: AppTextStyles.body.copyWith(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          color: AppColors.headingText,
        ),
      ),
    );
  }

  String get _label {
    switch (status) {
      case DayAttendanceStatus.present:
        return 'Present';
      case DayAttendanceStatus.partial:
        return 'Partial';
      case DayAttendanceStatus.absent:
        return 'Absent';
      case DayAttendanceStatus.none:
        return 'No Class';
    }
  }
}

class _LegendItem extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendItem({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: AppTextStyles.body.copyWith(
            fontSize: 10,
            fontWeight: FontWeight.w500,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}
