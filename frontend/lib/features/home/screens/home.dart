import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

//Design
import 'package:fahhhh/core/widgets/app_screen_scaffold.dart';

// Widgets
import 'package:fahhhh/features/home/widgets/date_btn.dart';
import 'package:fahhhh/features/home/widgets/header_section.dart';
import 'package:fahhhh/features/home/widgets/week_calendar.dart';
import 'package:fahhhh/features/home/widgets/timetable_card.dart';

// Providers & Models
import '../../auth/providers/auth_provider.dart';
import '../../auth/models/user_role.dart';
import '../../timetable/providers/timetable_provider.dart';
import '../../timetable/models/timetable_slot.dart';

class _TimetableError extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _TimetableError({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline_rounded, size: 48, color: Colors.grey.shade400),
            const SizedBox(height: 12),
            Text(
              'Unable to load your timetable',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Colors.grey.shade700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: Colors.grey.shade500),
            ),
            const SizedBox(height: 12),
            TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}

class Home extends ConsumerWidget {
  const Home({super.key});

  bool _isPeriodNow(TimeOfDay start, TimeOfDay end, bool isToday) {
    if (!isToday) return false;
    final now = DateTime.now();
    final startDt = DateTime(now.year, now.month, now.day, start.hour, start.minute);
    final endDt = DateTime(now.year, now.month, now.day, end.hour, end.minute);
    return now.isAfter(startDt) && now.isBefore(endDt);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final user = auth.user;
    final isStudent = auth.role == UserRole.student;

    final selectedDate = ref.watch(selectedDateProvider);

    final today = DateTime.now();
    final todayZero = DateTime(today.year, today.month, today.day);
    final selectedZero = DateTime(selectedDate.year, selectedDate.month, selectedDate.day);

    final bool isToday = selectedZero.isAtSameMomentAs(todayZero);
    final bool isFuture = selectedZero.isAfter(todayZero);

    // Saturday or Sunday holiday check
    final bool isWeekend = selectedDate.weekday == 6 || selectedDate.weekday == 7;

    // ── Resolve the timetable the current role is allowed to read ──────────
    final timetableAsync = ref.watch(userTimetableProvider);
    final timetable = timetableAsync.valueOrNull ?? const <TimetableSlot>[];
    final isLoadingTimetable = timetableAsync.isLoading;
    final timetableError =
        timetableAsync.hasError ? timetableAsync.error : null;

    final studentBatch = isStudent
        ? ref.watch(studentBatchProvider).valueOrNull
        : null;

    // Filter slots by weekday
    final filteredByDay = timetable
        .where((slot) => slot.dayOfWeek == selectedDate.weekday)
        .toList();

    final List<TimetableSlot> displaySlots;
    if (isStudent) {
      final studentBatchId = studentBatch?.id ?? user?.batchId;
      final userClass = (user?.className ?? '').trim().toLowerCase();
      displaySlots = filteredByDay.where((slot) {
        if (studentBatchId != null &&
            studentBatchId.isNotEmpty &&
            slot.batchId != null &&
            slot.batchId!.isNotEmpty) {
          return slot.batchId == studentBatchId;
        }
        return slot.classId.trim().toLowerCase() == userClass;
      }).toList();
    } else {
      // Teachers receive only their own periods and HODs receive every batch,
      // so the weekday filter is the only one left to apply.
      displaySlots = filteredByDay;
    }

    // Sort by start time so cards appear in schedule order
    displaySlots.sort((a, b) {
      final startA = a.startTime.hour * 60 + a.startTime.minute;
      final startB = b.startTime.hour * 60 + b.startTime.minute;
      return startA.compareTo(startB);
    });

    return Scaffold(
      body: AppScreenScaffold(
        child: Column(
            children: [
              const HeaderSection(),
              WeekCalendar(
                selectedDate: selectedDate,
                onDateSelected: (date) {
                  ref.read(selectedDateProvider.notifier).selectDate(date);
                },
              ),
              const SizedBox(height: 12),
              DateBtn(selectedDate: selectedDate),
              Expanded(
                child: isWeekend
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.weekend_rounded,
                              size: 64,
                              color: Colors.grey.shade400,
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'No Class',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                color: Colors.grey.shade600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Enjoy your weekend!',
                              style: TextStyle(
                                fontSize: 14,
                                color: Colors.grey.shade500,
                              ),
                            ),
                          ],
                        ),
                      )
                    : isLoadingTimetable
                        ? const Center(child: CircularProgressIndicator())
                        : timetableError != null
                            ? _TimetableError(
                                message: timetableError
                                    .toString()
                                    .replaceAll('Exception: ', ''),
                                onRetry: () =>
                                    ref.invalidate(userTimetableProvider),
                              )
                        : displaySlots.isEmpty
                            ? Center(
                                child: Text(
                                  'No scheduled periods found for this day.',
                                  style: TextStyle(color: Colors.grey.shade500),
                                ),
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                itemCount: displaySlots.length,
                                itemBuilder: (context, index) {
                                  final slot = displaySlots[index];
                                  final isNow = _isPeriodNow(slot.startTime, slot.endTime, isToday);

                                  return TimetableCard(
                                    subjectName: slot.subjectName,
                                    secondaryText: isStudent ? slot.teacherName : slot.classId,
                                    status: isStudent ? slot.studentStatus : slot.status,
                                    startTime: slot.startTime,
                                    endTime: slot.endTime,
                                    profileImage: isStudent ? "assets/images/student.png" : null,
                                    isStudent: isStudent,
                                    isToday: isToday,
                                    isFuture: isFuture,
                                    onTap: isStudent
                                        ? null
                                        : () {
                                            if (!context.mounted) return;
                                            if (isNow) {
                                              context.push('/attendance-taking/${slot.id}');
                                            } else {
                                              context.push('/attendance-view/${slot.id}');
                                            }
                                          },
                                  );
                                },
                              ),
              ),
            ],
        ),
      ),
    );
  }
}