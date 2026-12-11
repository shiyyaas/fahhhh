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
import '../../department/models/department_student.dart';
import '../../department/providers/department_provider.dart';
import '../../auth/providers/auth_provider.dart';
import '../providers/attendance_provider.dart';

class AttendanceTakingScreen extends ConsumerStatefulWidget {
  final String slotId;

  const AttendanceTakingScreen({super.key, required this.slotId});

  @override
  ConsumerState<AttendanceTakingScreen> createState() =>
      _AttendanceTakingScreenState();
}

class _AttendanceTakingScreenState
    extends ConsumerState<AttendanceTakingScreen> {
  static final RegExp _objectIdRegex = RegExp(r'^[a-fA-F0-9]{24}$');

  String searchQuery = "";
  final Map<String, AttendanceStatus> _attendanceStates = {};
  String? _loadedStateKey;
  bool _isSaving = false;
  String _selectedSortFilter = "all"; // "all", "present", "absent", "late"
  DateTime? _lastSelectedDate;

  bool _isValidObjectId(String? value) {
    return value != null && _objectIdRegex.hasMatch(value);
  }

  String _resolveSubjectId(TimetableSlot slot) {
    if (_isValidObjectId(slot.subjectId)) return slot.subjectId!;
    final subjects = ref.read(departmentSubjectsProvider).value ?? [];
    for (final sub in subjects) {
      if (sub.name.trim().toLowerCase() ==
              slot.subjectName.trim().toLowerCase() &&
          _isValidObjectId(sub.id)) {
        return sub.id!;
      }
    }
    return slot.subjectId ?? '';
  }

  String _resolveBatchId(TimetableSlot slot, List<DepartmentStudent> students) {
    if (_isValidObjectId(slot.batchId)) return slot.batchId!;
    for (final s in students) {
      if (_isValidObjectId(s.batchId)) return s.batchId!;
    }
    final batches = ref.read(departmentClassesProvider).value ?? [];
    for (final b in batches) {
      if (b.name.trim().toLowerCase() == slot.classId.trim().toLowerCase() &&
          _isValidObjectId(b.id)) {
        return b.id!;
      }
    }
    return slot.batchId ?? '';
  }

  String _extractId(dynamic field) {
    if (field is Map) {
      return field['_id']?.toString() ?? field['id']?.toString() ?? '';
    }
    return field?.toString() ?? '';
  }

  void _syncStatesFromBackend({
    required TimetableSlot slot,
    required List<DepartmentStudent> students,
    required DateTime selectedDate,
    required String subjectId,
    required String batchId,
    required AsyncValue<List<dynamic>>? existingAttendanceAsync,
  }) {
    if (students.isEmpty) return;
    if (existingAttendanceAsync != null && existingAttendanceAsync.isLoading) {
      return;
    }

    final dateKey =
        '${selectedDate.year}-${selectedDate.month}-${selectedDate.day}';
    final stateKey =
        '${slot.id}|$dateKey|$subjectId|$batchId|${existingAttendanceAsync?.hasValue == true}';
    if (_loadedStateKey == stateKey) return;

    final existingByStudentId = <String, AttendanceStatus>{};
    final records = existingAttendanceAsync?.value ?? [];
    for (final item in records) {
      if (item is! Map) continue;
      final recBatchId = _extractId(item['batch']);
      if (batchId.isNotEmpty &&
          recBatchId.isNotEmpty &&
          recBatchId != batchId) {
        continue;
      }
      final rawDate = item['date']?.toString();
      final parsedDate = rawDate != null
          ? DateTime.tryParse(rawDate)?.toLocal()
          : null;
      if (parsedDate == null ||
          parsedDate.year != selectedDate.year ||
          parsedDate.month != selectedDate.month ||
          parsedDate.day != selectedDate.day) {
        continue;
      }

      final recStudentId = _extractId(item['student']);
      if (recStudentId.isEmpty) continue;

      final statusStr = item['status']?.toString().toLowerCase() ?? '';
      final parsedStatus = switch (statusStr) {
        'present' => AttendanceStatus.present,
        'late' => AttendanceStatus.late,
        'absent' => AttendanceStatus.absent,
        _ => AttendanceStatus.pending,
      };
      existingByStudentId[recStudentId] = parsedStatus;
    }

    for (final s in students) {
      if (s.id != null && existingByStudentId.containsKey(s.id)) {
        _attendanceStates[s.rollNumber] = existingByStudentId[s.id]!;
      } else if (existingByStudentId.isEmpty) {
        final localExisting = slot.studentAttendance[s.rollNumber];
        _attendanceStates[s.rollNumber] =
            localExisting ?? AttendanceStatus.pending;
      } else {
        _attendanceStates[s.rollNumber] = AttendanceStatus.pending;
      }
    }

    _loadedStateKey = stateKey;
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

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: const Color(0xFFEB2E2E),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _handleSave({
    required TimetableSlot slot,
    required List<DepartmentStudent> students,
    required DateTime selectedDate,
    required String subjectId,
    required String batchId,
  }) async {
    if (_isSaving) return;

    if (!_isValidObjectId(subjectId)) {
      _showError("Invalid subject ID. Please reload timetable and try again.");
      return;
    }
    if (!_isValidObjectId(batchId)) {
      _showError("Invalid batch ID. Please reload students and try again.");
      return;
    }

    final authUser = ref.read(authProvider).user;
    final teacherId = slot.teacherId?.isNotEmpty == true
        ? slot.teacherId!
        : (authUser?.teacherId ?? authUser?.profileId ?? authUser?.id ?? '');

    final records = <Map<String, dynamic>>[];
    final seenStudentIds = <String>{};
    final explicitDate = DateTime(
      selectedDate.year,
      selectedDate.month,
      selectedDate.day,
    ).toIso8601String();

    for (final s in students) {
      final status = _attendanceStates[s.rollNumber];
      if (status == null || status == AttendanceStatus.pending) continue;

      if (!_isValidObjectId(s.id)) {
        _showError("Invalid student ID for ${s.name}. Cannot save attendance.");
        return;
      }

      if (!seenStudentIds.add(s.id!)) {
        continue;
      }

      final statusStr = switch (status) {
        AttendanceStatus.present => 'Present',
        AttendanceStatus.late => 'Late',
        AttendanceStatus.absent => 'Absent',
        _ => '',
      };
      if (statusStr.isEmpty) continue;

      records.add({
        'student': s.id!,
        'subject': subjectId,
        if (_isValidObjectId(teacherId)) 'teacher': teacherId,
        'batch': batchId,
        'status': statusStr,
        'date': explicitDate,
      });
    }

    if (records.isEmpty) {
      _showError("Please mark attendance for at least one student.");
      return;
    }

    setState(() => _isSaving = true);
    final attendanceRepo = ref.read(attendanceRepositoryProvider);
    final result = await attendanceRepo.markBulkAttendance(records: records);

    if (!mounted) return;
    setState(() => _isSaving = false);

    if (!result.isSuccess) {
      _showError(
        result.errorMessage ??
            "Failed to save attendance (${result.failed} failed).",
      );
      return;
    }

    ref
        .read(timetableNotifierProvider.notifier)
        .saveAttendance(widget.slotId, _attendanceStates);
    ref.invalidate(subjectAttendanceHistoryProvider(subjectId));
    ref.invalidate(batchAttendanceHistoryProvider(batchId));

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("Attendance saved successfully!"),
        backgroundColor: AppColors.primary,
        duration: Duration(seconds: 2),
      ),
    );
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    TimetableSlot? slot;
    final localSlots = ref.watch(timetableNotifierProvider);
    final timetableAsync = ref.watch(currentUserTimetableProvider);
    final allSlots = timetableAsync.value ?? [];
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
      if (timetableAsync.isLoading) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      if (timetableAsync.hasError) {
        return Scaffold(
          appBar: AppBar(title: const Text("Schedule error")),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    "Unable to load schedule: ${timetableAsync.error}",
                    textAlign: TextAlign.center,
                  ),
                  TextButton(
                    onPressed: () =>
                        ref.invalidate(currentUserTimetableProvider),
                    child: const Text("Retry"),
                  ),
                ],
              ),
            ),
          ),
        );
      }
      return Scaffold(
        appBar: AppBar(title: const Text("Error")),
        body: const Center(child: Text("Schedule slot not found")),
      );
    }

    final initialBatchId = _resolveBatchId(slot, const []);
    final studentsAsync = ref.watch(departmentStudentsProvider(initialBatchId));
    if (studentsAsync.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (studentsAsync.hasError) {
      return Scaffold(
        appBar: AppBar(title: const Text("Roster error")),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  "Unable to load students: ${studentsAsync.error}",
                  textAlign: TextAlign.center,
                ),
                TextButton(
                  onPressed: () => ref.invalidate(
                    departmentStudentsProvider(initialBatchId),
                  ),
                  child: const Text("Retry"),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final students = studentsAsync.value ?? [];
    if (students.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text("Attendance")),
        body: const Center(child: Text("No students found for this batch.")),
      );
    }
    final selectedDate = ref.watch(selectedDateProvider);

    if (_lastSelectedDate != null && _lastSelectedDate != selectedDate) {
      _selectedSortFilter = "all";
    }
    _lastSelectedDate = selectedDate;

    final resolvedSubjectId = _resolveSubjectId(slot);
    final resolvedBatchId = _resolveBatchId(slot, students);
    final AsyncValue<List<dynamic>>? existingAttendanceAsync =
        _isValidObjectId(resolvedSubjectId)
        ? ref.watch(subjectAttendanceHistoryProvider(resolvedSubjectId))
        : null;

    _syncStatesFromBackend(
      slot: slot,
      students: students,
      selectedDate: selectedDate,
      subjectId: resolvedSubjectId,
      batchId: resolvedBatchId,
      existingAttendanceAsync: existingAttendanceAsync,
    );

    final now = DateTime.now();
    final todayZero = DateTime(now.year, now.month, now.day);
    final selectedZero = DateTime(
      selectedDate.year,
      selectedDate.month,
      selectedDate.day,
    );

    final bool isToday = selectedZero.isAtSameMomentAs(todayZero);
    final bool isPast = selectedZero.isBefore(todayZero);
    final bool isFuture = selectedZero.isAfter(todayZero);
    final bool isFetchingExisting = existingAttendanceAsync?.isLoading ?? false;

    final filteredStudents = students.where((s) {
      final matchesSearch =
          s.name.toLowerCase().contains(searchQuery.toLowerCase()) ||
          s.rollNumber.toLowerCase().contains(searchQuery.toLowerCase());

      if (!matchesSearch) return false;

      if (isPast && _selectedSortFilter != "all") {
        final currentStatus =
            _attendanceStates[s.rollNumber] ?? AttendanceStatus.pending;

        if (_selectedSortFilter == "present" &&
            currentStatus != AttendanceStatus.present) {
          return false;
        }

        if (_selectedSortFilter == "absent" &&
            currentStatus != AttendanceStatus.absent) {
          return false;
        }

        if (_selectedSortFilter == "late" &&
            currentStatus != AttendanceStatus.late) {
          return false;
        }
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
                                  onChanged: (val) =>
                                      setState(() => searchQuery = val),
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
                                    : const [
                                        'All Present',
                                        'All Absent',
                                        'All Late',
                                      ],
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
                                        _attendanceStates[s.rollNumber] =
                                            status;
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
                          child: studentsAsync.isLoading || isFetchingExisting
                              ? const Center(child: CircularProgressIndicator())
                              : filteredStudents.isEmpty
                              ? Center(
                                  child: Text(
                                    'No students found.',
                                    style: TextStyle(
                                      color: Colors.grey.shade500,
                                    ),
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
                                    final currentStatus =
                                        _attendanceStates[student.rollNumber] ??
                                        AttendanceStatus.pending;

                                    return Container(
                                      margin: const EdgeInsets.symmetric(
                                        vertical: 7,
                                        horizontal: 24,
                                      ),
                                      padding: const EdgeInsets.only(
                                        left: 16,
                                        right: 12,
                                        top: 11,
                                        bottom: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.primary,
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(
                                          color: Colors.black,
                                          width: 0.8,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(
                                              alpha: 0.1,
                                            ),
                                            blurRadius: 4,
                                            offset: const Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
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
                                          _buildStatusCapsule(
                                            currentStatus,
                                            isPast || isFetchingExisting,
                                            student.rollNumber,
                                          ),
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
                            onTap: _isSaving || isFetchingExisting
                                ? null
                                : () => _handleSave(
                                    slot: slot!,
                                    students: students,
                                    selectedDate: selectedDate,
                                    subjectId: resolvedSubjectId,
                                    batchId: resolvedBatchId,
                                  ),
                            child: Container(
                              width: 180,
                              height: 44,
                              decoration: BoxDecoration(
                                color: _isSaving
                                    ? Colors.grey.shade700
                                    : Colors.black,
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
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: Colors.white,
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

  Widget _buildStatusCapsule(
    AttendanceStatus status,
    bool isReadOnly,
    String rollNumber,
  ) {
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
