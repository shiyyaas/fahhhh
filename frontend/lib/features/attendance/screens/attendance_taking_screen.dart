import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme_data/app_colors.dart';
import '../../department/widgets/app_search_bar.dart';
import '../../department/widgets/sort_dropdown.dart';
import '../../../core/widgets/app_back_header.dart';
import '../../home/widgets/status_badge.dart';
import '../../timetable/models/timetable_slot.dart';
import '../../timetable/providers/timetable_provider.dart';
import '../../auth/providers/auth_provider.dart';
import '../../department/models/department_student.dart';
import '../../department/providers/department_provider.dart';
import '../providers/attendance_provider.dart';
import '../repositories/attendance_repository.dart';

class AttendanceTakingScreen extends ConsumerStatefulWidget {
  final String slotId;

  const AttendanceTakingScreen({
    super.key,
    required this.slotId,
  });

  @override
  ConsumerState<AttendanceTakingScreen> createState() => _AttendanceTakingScreenState();
}

class _AttendanceTakingScreenState extends ConsumerState<AttendanceTakingScreen> {
  String searchQuery = "";
  final Map<String, AttendanceStatus> _attendanceStates = {};
  String? _initializedKey;
  bool _isSaving = false;
  String _selectedSortFilter = "all"; // "all", "present", "absent", "late"
  DateTime? _lastSelectedDate;

  /// Attendance is identified by (slot, date). Re-seed the local marks whenever
  /// the selected date changes so yesterday's marks never leak into today.
  void _initializeStates(
    TimetableSlot slot,
    List<DepartmentStudent> students,
    List<Map<String, dynamic>> recorded,
    DateTime date,
  ) {
    final key = '${slot.id}|${_isoDate(date)}';
    if (_initializedKey == key || students.isEmpty) return;

    final byStudentId = <String, AttendanceStatus>{};
    final byRegisterNo = <String, AttendanceStatus>{};

    for (final record in recorded) {
      if (!_isSameDay(record['date'], date)) continue;
      if (!_belongsToSlotBatch(record, slot)) continue;

      final status = _statusFromServer(record['status']);
      if (status == null) continue;

      final studentRef = record['student'];
      if (studentRef is Map) {
        final id = (studentRef['_id'] ?? studentRef['id'])?.toString();
        final registerNo = studentRef['registerNo']?.toString();
        if (id != null) byStudentId[id] = status;
        if (registerNo != null) byRegisterNo[registerNo] = status;
      } else if (studentRef != null) {
        byStudentId[studentRef.toString()] = status;
      }
    }

    _attendanceStates.clear();
    for (final student in students) {
      _attendanceStates[student.rollNumber] =
          byStudentId[student.id] ??
          byRegisterNo[student.rollNumber] ??
          AttendanceStatus.pending;
    }
    _initializedKey = key;
  }

  bool _belongsToSlotBatch(Map<String, dynamic> record, TimetableSlot slot) {
    final batchRef = record['batch'];
    final recordBatchId = batchRef is Map
        ? (batchRef['_id'] ?? batchRef['id'])?.toString()
        : batchRef?.toString();
    final slotBatchId = slot.batchId;
    if (recordBatchId == null || slotBatchId == null || slotBatchId.isEmpty) {
      return true;
    }
    return recordBatchId == slotBatchId;
  }

  bool _isSameDay(dynamic rawDate, DateTime date) {
    // Records come back as UTC instants; compare them in local time.
    final parsed = DateTime.tryParse(rawDate?.toString() ?? '')?.toLocal();
    if (parsed == null) return false;
    return parsed.year == date.year &&
        parsed.month == date.month &&
        parsed.day == date.day;
  }

  AttendanceStatus? _statusFromServer(dynamic rawStatus) {
    switch (rawStatus?.toString().toLowerCase()) {
      case 'present':
        return AttendanceStatus.present;
      case 'absent':
        return AttendanceStatus.absent;
      case 'late':
        return AttendanceStatus.late;
      default:
        return null;
    }
  }

  String _serverStatus(AttendanceStatus status) {
    switch (status) {
      case AttendanceStatus.present:
        return 'Present';
      case AttendanceStatus.absent:
        return 'Absent';
      case AttendanceStatus.late:
        return 'Late';
      case AttendanceStatus.pending:
      case AttendanceStatus.recorded:
      case AttendanceStatus.recordNow:
      case AttendanceStatus.ongoing:
      case AttendanceStatus.missed:
        return 'Present';
    }
  }

  String _isoDate(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-${day}T00:00:00';
  }

  void _showMessage(String text, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: isError ? AppColors.danger : AppColors.primary,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  ({String subjectId, String batchId, String date}) _attendanceScope(
    TimetableSlot slot,
    List<DepartmentStudent> students,
    DateTime date,
  ) => (
    subjectId: slot.subjectId ?? '',
    batchId:
        slot.batchId ??
        (students.isEmpty ? null : students.first.batchId) ??
        '',
    date: _isoDate(date).split('T').first,
  );

  Future<void> _saveAttendance(
    TimetableSlot slot,
    List<DepartmentStudent> students,
    DateTime date,
  ) async {
    final records = <Map<String, dynamic>>[];
    var incomplete = 0;
    final user = ref.read(authProvider).user;
    final teacherId = slot.teacherId ?? user?.teacherId ?? user?.profileId;

    for (final student in students) {
      final status = _attendanceStates[student.rollNumber];
      if (status == null || status == AttendanceStatus.pending) continue;

      final studentId = student.id;
      final subjectId = slot.subjectId;
      final batchId = slot.batchId ?? student.batchId;

      if (studentId == null ||
          subjectId == null ||
          subjectId.isEmpty ||
          teacherId == null ||
          teacherId.isEmpty ||
          batchId == null ||
          batchId.isEmpty) {
        incomplete++;
        continue;
      }

      records.add({
        'student': studentId,
        'subject': subjectId,
        'teacher': teacherId,
        'batch': batchId,
        'status': _serverStatus(status),
        'date': _isoDate(date),
      });
    }

    if (incomplete > 0) {
      _showMessage(
        'This period is missing its subject, teacher or batch, so nothing was saved.',
        isError: true,
      );
      return;
    }

    if (records.isEmpty) {
      _showMessage('Mark at least one student before saving.', isError: true);
      return;
    }

    setState(() => _isSaving = true);

    BulkAttendanceResult result;
    try {
      result = await ref
          .read(attendanceRepositoryProvider)
          .markBulkAttendance(records: records);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      _showMessage('Attendance was not saved: $e', isError: true);
      return;
    }

    if (!mounted) return;
    setState(() => _isSaving = false);

    ref.invalidate(subjectAttendanceProvider(_attendanceScope(slot, students, date)));

    if (result.hasFailures || result.saved == 0) {
      _showMessage(
        '${result.saved} of ${result.total} records saved. ${result.firstError ?? ''}'.trim(),
        isError: true,
      );
      return;
    }

    ref.read(timetableNotifierProvider.notifier).markRecorded(slot.id);
    _showMessage('Attendance saved successfully!');
    if (context.canPop()) context.pop();
  }

  void _cycleStatus(String rollNumber) {
    final current = _attendanceStates[rollNumber] ?? AttendanceStatus.pending;
    final next = _getNextStatus(current);
    setState(() {
      _attendanceStates[rollNumber] = next;
    });
  }

  AttendanceStatus _getNextStatus(AttendanceStatus current) {
    switch (current) {
      case AttendanceStatus.pending:
        return AttendanceStatus.present;
      case AttendanceStatus.present:
        return AttendanceStatus.absent;
      case AttendanceStatus.absent:
        return AttendanceStatus.late;
      case AttendanceStatus.late:
        return AttendanceStatus.pending;
      default:
        return current;
    }
  }

  String _getSortFilterLabel(String val) {
    if (val == "present") return "Present";
    if (val == "absent") return "Absent";
    if (val == "late") return "Late";
    return "Sort by";
  }

  @override
  Widget build(BuildContext context) {
    TimetableSlot? slot;
    final localSlots = ref.watch(timetableNotifierProvider);
    final allSlots = ref.watch(userTimetableProvider).valueOrNull ?? [];
    try {
      slot = localSlots.firstWhere((s) => s.id == widget.slotId);
    } catch (_) {
      try {
        slot = allSlots.firstWhere((s) => s.id == widget.slotId);
      } catch (_) {
        slot = null;
      }
    }

    if (slot == null) {
      return Scaffold(
        appBar: AppBar(title: const Text("Error")),
        body: const Center(child: Text("Schedule slot not found")),
      );
    }

    final rosterId = slot.batchId ?? slot.classId;
    final studentsAsync = ref.watch(departmentStudentsProvider(rosterId));
    final students = studentsAsync.valueOrNull ?? const <DepartmentStudent>[];

    // Date calculations to determine past vs today vs future behavior
    final selectedDate = ref.watch(selectedDateProvider);

    if (_lastSelectedDate != null && _lastSelectedDate != selectedDate) {
      _selectedSortFilter = "all";
    }
    _lastSelectedDate = selectedDate;

    final recordedProvider = subjectAttendanceProvider(
      _attendanceScope(slot, students, selectedDate),
    );
    final recordedAsync = ref.watch(recordedProvider);
    final recorded = recordedAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    if (recordedAsync.hasValue) {
      _initializeStates(slot, students, recorded, selectedDate);
    }
    final now = DateTime.now();
    final todayZero = DateTime(now.year, now.month, now.day);
    final selectedZero = DateTime(selectedDate.year, selectedDate.month, selectedDate.day);

    final bool isToday = selectedZero.isAtSameMomentAs(todayZero);
    final bool isPast = selectedZero.isBefore(todayZero);
    final bool isFuture = selectedZero.isAfter(todayZero);

    final filteredStudents = students.where((s) {
      final matchesSearch = s.name.toLowerCase().contains(searchQuery.toLowerCase()) ||
          s.rollNumber.toLowerCase().contains(searchQuery.toLowerCase());
      if (!matchesSearch) return false;

      if (isPast && _selectedSortFilter != "all") {
        final currentStatus = _attendanceStates[s.rollNumber] ?? AttendanceStatus.pending;
        if (_selectedSortFilter == "present" && currentStatus != AttendanceStatus.present) return false;
        if (_selectedSortFilter == "absent" && currentStatus != AttendanceStatus.absent) return false;
        if (_selectedSortFilter == "late" && currentStatus != AttendanceStatus.late) return false;
      }
      return true;
    }).toList();

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.white, AppColors.screenGradientEnd],
            stops: [0.4, 1.0],
          ),
        ),
        child: SafeArea(
          child: isFuture
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildHeader(slot),
                    Expanded(
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.calendar_today_rounded,
                                size: 64,
                                color: Colors.grey.shade400,
                              ),
                              const SizedBox(height: 16),
                              const Text(
                                'Attendance Not Available',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.black54,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Attendance is not available for future dates.',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: Colors.grey.shade500,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              : Stack(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildHeader(slot),

                        // Controls section (Search & Sort By)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: AppSearchBar(
                                  onChanged: (val) => setState(() => searchQuery = val),
                                ),
                              ),
                              const SizedBox(width: 10),
                              SortDropdown(
                                value: isPast
                                    ? _getSortFilterLabel(_selectedSortFilter)
                                    : 'Mark All',
                                placeholder: isPast ? 'Sort by' : 'Mark All',
                                options: isPast
                                    ? const ['All', 'Present', 'Absent', 'Late']
                                    : const ['All Present', 'All Absent', 'All Late'],
                                onChanged: (val) {
                                  setState(() {
                                    if (isPast) {
                                      _selectedSortFilter = switch (val) {
                                        'Present' => 'present',
                                        'Absent' => 'absent',
                                        'Late' => 'late',
                                        _ => 'all',
                                      };
                                    } else {
                                      final status = val == 'All Present'
                                          ? AttendanceStatus.present
                                          : val == 'All Absent'
                                              ? AttendanceStatus.absent
                                              : AttendanceStatus.late;
                                      for (final s in students) {
                                        _attendanceStates[s.rollNumber] = status;
                                      }
                                    }
                                  });
                                },
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 8),

                        // Student list view
                        Expanded(
                          child: studentsAsync.isLoading || (recordedAsync.isLoading && !recordedAsync.hasValue)
                              ? const Center(child: CircularProgressIndicator())
                              : recordedAsync.hasError
                                  ? Center(
                                      child: TextButton(
                                        onPressed: () => ref.invalidate(recordedProvider),
                                        child: const Text('Unable to load attendance. Retry'),
                                      ),
                                    )
                              : studentsAsync.hasError
                                  ? Center(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 32),
                                        child: Text(
                                          'Unable to load this class roster: ${studentsAsync.error}',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(color: Colors.grey.shade600),
                                        ),
                                      ),
                                    )
                                  : filteredStudents.isEmpty
                                      ? Center(
                                          child: Text(
                                            students.isEmpty
                                                ? 'No students found.'
                                                : 'No students match this filter.',
                                            style: TextStyle(color: Colors.grey.shade500),
                                          ),
                                        )
                                  : ListView.builder(
                                      padding: EdgeInsets.only(
                                        top: 8,
                                        left: 0,
                                        right: 0,
                                        bottom: isToday ? 100 : 24,
                                      ),
                                      itemCount: filteredStudents.length,
                                      itemBuilder: (context, index) {
                                        final student = filteredStudents[index];
                                        final currentStatus = _attendanceStates[student.rollNumber] ?? AttendanceStatus.pending;

                                        return Container(
                                          margin: const EdgeInsets.symmetric(vertical: 7, horizontal: 24),
                                          padding: const EdgeInsets.only(
                                            left: 16,
                                            right: 12,
                                            top: 11,
                                            bottom: 10,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.primary,
                                            borderRadius: BorderRadius.circular(20),
                                            border: Border.all(color: Colors.black, width: 0.8),
                                            boxShadow: [
                                              BoxShadow(
                                                color: Colors.black.withValues(alpha: 0.1),
                                                blurRadius: 4,
                                                offset: const Offset(0, 2),
                                              ),
                                            ],
                                          ),
                                          child: Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  student.name,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontWeight: FontWeight.w500,
                                                    fontSize: 20,
                                                  ),
                                                ),
                                              ),
                                              _buildStatusCapsule(currentStatus, isPast, student.rollNumber),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                        ),
                      ],
                    ),

                    // Black center floating Save Button (only for today)
                    if (isToday)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Padding(
                          padding: const EdgeInsets.all(24.0),
                          child: GestureDetector(
                            onTap: _isSaving || recordedAsync.isLoading || recordedAsync.hasError
                                ? null
                                : () => _saveAttendance(slot!, students, selectedDate),
                            child: Container(
                              width: 180,
                              height: 44,
                              decoration: BoxDecoration(
                                color: Colors.black,
                                borderRadius: BorderRadius.circular(22),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.3),
                                    blurRadius: 8,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              alignment: Alignment.center,
                              child: _isSaving
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                        color: Colors.white,
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text(
                                      "Save",
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 20,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildHeader(TimetableSlot slot) {
    return AppBackHeader(
      title: slot.classId,
      subtitle:
          "${slot.subjectName} - ${slot.startTime.hour.toString().padLeft(2, '0')}:${slot.startTime.minute.toString().padLeft(2, '0')} to ${slot.endTime.hour.toString().padLeft(2, '0')}:${slot.endTime.minute.toString().padLeft(2, '0')}",
      onBack: () {
        if (!context.mounted) return;
        context.pop();
      },
      padding: const EdgeInsets.only(left: 8, top: 16, right: 16, bottom: 8),
    );
  }

  Widget _buildStatusCapsule(AttendanceStatus status, bool isReadOnly, String rollNumber) {
    final Color? bg;
    final Color textCol;
    final String text;

    switch (status) {
      case AttendanceStatus.present:
        bg = AppColors.success.withValues(alpha: 0.6);
        textCol = const Color(0xFFE8E8E8);
        text = "Present";
        break;
      case AttendanceStatus.absent:
        bg = AppColors.danger.withValues(alpha: 0.6);
        textCol = const Color(0xFFFFC4C4);
        text = "Absent";
        break;
      case AttendanceStatus.late:
        bg = AppColors.warning.withValues(alpha: 0.8);
        textCol = Colors.white;
        text = "Late";
        break;
      case AttendanceStatus.pending:
      default:
        bg = null;
        textCol = const Color(0xFFE6E6E6);
        text = "Pending";
        break;
    }

    return GestureDetector(
      onTap: isReadOnly ? null : () => _cycleStatus(rollNumber),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        constraints: const BoxConstraints(minWidth: 85, minHeight: 28),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          gradient: status == AttendanceStatus.pending
              ? const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF647286), Color(0xFF496388)],
                )
              : null,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: Colors.black.withValues(alpha: 0.55),
            width: 0.8,
          ),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: textCol,
            fontWeight: FontWeight.bold,
            fontSize: 15,
          ),
        ),
      ),
    );
  }
}
