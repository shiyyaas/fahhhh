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

class Home extends ConsumerWidget {
  const Home({super.key});

  bool _isPeriodNow(TimeOfDay start, TimeOfDay end, bool isToday) {
    if (!isToday) return false;
    final now = DateTime.now();
    final startDt = DateTime(
      now.year,
      now.month,
      now.day,
      start.hour,
      start.minute,
    );
    final endDt = DateTime(now.year, now.month, now.day, end.hour, end.minute);
    return now.isAfter(startDt) && now.isBefore(endDt);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final isStudent = auth.role == UserRole.student;
    final selectedDate = ref.watch(selectedDateProvider);
    final timetableAsync = ref.watch(homeTimetableProvider);

    final today = DateTime.now();
    final todayZero = DateTime(today.year, today.month, today.day);
    final selectedZero = DateTime(
      selectedDate.year,
      selectedDate.month,
      selectedDate.day,
    );

    final bool isToday = selectedZero.isAtSameMomentAs(todayZero);
    final bool isFuture = selectedZero.isAfter(todayZero);

    // Saturday or Sunday holiday check
    final bool isWeekend =
        selectedDate.weekday == 6 || selectedDate.weekday == 7;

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
                  : timetableAsync.when(
                      loading: () =>
                          const Center(child: CircularProgressIndicator()),
                      error: (error, _) => Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Unable to load timetable: $error',
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 12),
                              TextButton(
                                onPressed: () {
                                  final user = auth.user;
                                  if (user?.isHOD ?? false) {
                                    final teacherId =
                                        user?.teacherId ?? user?.profileId;
                                    if (teacherId != null &&
                                        teacherId.isNotEmpty) {
                                      ref.invalidate(
                                        teacherTimetableProvider(teacherId),
                                      );
                                    }
                                  } else if (user?.role == UserRole.student) {
                                    final batchId = user?.batchId;
                                    if (batchId != null && batchId.isNotEmpty) {
                                      ref.invalidate(
                                        batchTimetableProvider(batchId),
                                      );
                                    }
                                  } else if (user != null) {
                                    final teacherId =
                                        user.teacherId ?? user.profileId;
                                    if (teacherId != null &&
                                        teacherId.isNotEmpty) {
                                      ref.invalidate(
                                        teacherTimetableProvider(teacherId),
                                      );
                                    }
                                  }
                                  ref.invalidate(homeTimetableProvider);
                                },
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      ),
                      data: (timetable) {
                        final displaySlots =
                            timetable
                                .where(
                                  (slot) =>
                                      slot.dayOfWeek == selectedDate.weekday,
                                )
                                .toList()
                              ..sort((a, b) {
                                final startA =
                                    a.startTime.hour * 60 + a.startTime.minute;
                                final startB =
                                    b.startTime.hour * 60 + b.startTime.minute;
                                return startA.compareTo(startB);
                              });
                        if (displaySlots.isEmpty) {
                          return Center(
                            child: Text(
                              'No scheduled periods found for this day.',
                              style: TextStyle(color: Colors.grey.shade500),
                            ),
                          );
                        }
                        return ListView.builder(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          itemCount: displaySlots.length,
                          itemBuilder: (context, index) {
                            final slot = displaySlots[index];
                            final isNow = _isPeriodNow(
                              slot.startTime,
                              slot.endTime,
                              isToday,
                            );
                            return TimetableCard(
                              subjectName: slot.subjectName,
                              secondaryText: isStudent
                                  ? slot.teacherName
                                  : slot.classId,
                              status: isStudent
                                  ? slot.studentStatus
                                  : slot.status,
                              startTime: slot.startTime,
                              endTime: slot.endTime,
                              profileImage: isStudent
                                  ? "assets/images/student.png"
                                  : null,
                              isStudent: isStudent,
                              isToday: isToday,
                              isFuture: isFuture,
                              onTap: isStudent
                                  ? null
                                  : () {
                                      if (!context.mounted) return;
                                      if (isNow) {
                                        context.push(
                                          '/attendance-taking/${slot.id}',
                                        );
                                      } else {
                                        context.push(
                                          '/attendance-view/${slot.id}',
                                        );
                                      }
                                    },
                            );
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
