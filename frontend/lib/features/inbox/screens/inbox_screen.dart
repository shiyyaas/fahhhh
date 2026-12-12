import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

// Design
import 'package:fahhhh/core/widgets/app_screen_scaffold.dart';
import 'package:fahhhh/core/theme_data/app_colors.dart';
import 'package:fahhhh/core/widgets/app_back_header.dart';

// Widgets
import 'package:fahhhh/features/inbox/widgets/inbox_filter_bar.dart';
import 'package:fahhhh/features/inbox/widgets/inbox_message_tile.dart';

// Models
import 'package:fahhhh/features/inbox/models/inbox_message.dart';

// Providers
import 'package:fahhhh/features/auth/providers/auth_provider.dart';
import 'package:fahhhh/features/auth/models/user_role.dart';
import 'package:fahhhh/features/inbox/providers/inbox_provider.dart';

/// Inbox screen supporting role-specific filters and all 7 notification variants
/// from Figma node 1888-18306 (Admin/HOD, Teacher, and Student).
class InboxScreen extends ConsumerStatefulWidget {
  const InboxScreen({super.key});

  @override
  ConsumerState<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends ConsumerState<InboxScreen> {
  int _selectedFilter = 0;

  // Local state for interactive acceptance / dismissal
  late List<InboxMessage> _adminMessages;
  late List<InboxMessage> _teacherMessages;
  late List<InboxMessage> _studentMessages;

  static const List<String> _adminFilters = [
    'All',
    'Teacher',
    'Student',
    'Leave',
  ];
  static const List<String> _teacherFilters = [
    'All',
    'Accepted',
    'Rejected',
    'Leave',
  ];
  static const List<String> _studentFilters = [
    'All',
    'Under Review',
    'Verified',
    'Rejected',
  ];

  @override
  void initState() {
    super.initState();
    _adminMessages = [];
    _teacherMessages = [];
    _studentMessages = [];
  }

  bool get _isAdmin {
    final auth = ref.read(authProvider);
    return auth.role == UserRole.teacher && (auth.user?.isHOD ?? false);
  }

  bool get _isStudent {
    final auth = ref.read(authProvider);
    return auth.role == UserRole.student;
  }

  bool _isLeaveType(InboxMessageType type) {
    return type == InboxMessageType.leaveRequest ||
        type == InboxMessageType.leaveRecommended ||
        type == InboxMessageType.leaveApproved ||
        type == InboxMessageType.leaveRejected;
  }

  List<InboxMessage> _getFilteredMessages(List<InboxMessage> source) {
    if (_isAdmin) {
      if (_selectedFilter == 1) {
        return source
            .where((m) => m.type == InboxMessageType.teacherSwapRequest)
            .toList();
      } else if (_selectedFilter == 2) {
        return source
            .where((m) => m.type == InboxMessageType.studentIssueReport)
            .toList();
      } else if (_selectedFilter == 3) {
        return source.where((m) => _isLeaveType(m.type)).toList();
      }
      return source;
    } else if (!_isStudent) {
      // Teacher role
      if (_selectedFilter == 1) {
        return source
            .where((m) => m.type == InboxMessageType.teacherSwapAccepted)
            .toList();
      } else if (_selectedFilter == 2) {
        return source
            .where((m) => m.type == InboxMessageType.teacherSwapRejected)
            .toList();
      } else if (_selectedFilter == 3) {
        return source.where((m) => _isLeaveType(m.type)).toList();
      }
      return source;
    } else {
      // Student role
      if (_selectedFilter == 1) {
        return source
            .where(
              (m) =>
                  m.type == InboxMessageType.studentIssueReview ||
                  m.type == InboxMessageType.leaveRequest ||
                  m.type == InboxMessageType.leaveRecommended,
            )
            .toList();
      } else if (_selectedFilter == 2) {
        return source
            .where(
              (m) =>
                  m.type == InboxMessageType.studentIssueVerified ||
                  m.type == InboxMessageType.leaveApproved,
            )
            .toList();
      } else if (_selectedFilter == 3) {
        return source
            .where(
              (m) =>
                  m.type == InboxMessageType.studentIssueRejected ||
                  m.type == InboxMessageType.leaveRejected,
            )
            .toList();
      }
      return source;
    }
  }

  Future<void> _handleAccept(InboxMessage message) async {
    final authUser = ref.read(authProvider).user;
    final profileId = authUser?.id ?? authUser?.effectiveProfileId ?? '';

    if (_isLeaveType(message.type)) {
      final repo = ref.read(inboxRepositoryProvider);
      final bool ok;
      final String successText;
      if (!_isAdmin && !_isStudent) {
        ok = await repo.recommendLeave(message.id);
        successText = 'Leave request recommended to HOD.';
      } else {
        ok = await repo.approveLeave(message.id);
        successText = 'Leave request approved.';
      }
      if (!mounted) return;
      if (!ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Failed to update leave request.'),
            backgroundColor: Color(0xFFEB2E2E),
            duration: Duration(seconds: 3),
          ),
        );
        return;
      }
      ref.invalidate(pendingLeavesProvider);
      if (profileId.isNotEmpty) {
        ref.invalidate(userNotificationsProvider(profileId));
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(successText),
          backgroundColor: AppColors.primary,
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Swap requests cannot be accepted from the app yet.'),
        backgroundColor: AppColors.danger,
        duration: Duration(seconds: 3),
      ),
    );
  }

  Future<void> _handleReject(InboxMessage message) async {
    final authUser = ref.read(authProvider).user;
    final profileId = authUser?.id ?? authUser?.effectiveProfileId ?? '';

    if (_isLeaveType(message.type)) {
      final ok = await ref
          .read(inboxRepositoryProvider)
          .rejectLeave(message.id);
      if (!mounted) return;
      if (!ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Failed to reject leave request.'),
            backgroundColor: Color(0xFFEB2E2E),
            duration: Duration(seconds: 3),
          ),
        );
        return;
      }
      ref.invalidate(pendingLeavesProvider);
      if (profileId.isNotEmpty) {
        ref.invalidate(userNotificationsProvider(profileId));
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Leave request rejected.'),
          backgroundColor: Color(0xFFEB2E2E),
          duration: Duration(seconds: 3),
        ),
      );
      return;
    }

    const text = 'Only leave requests can be rejected from the app right now.';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: const Color(0xFFEB2E2E),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _handleReview(InboxMessage message) {
    setState(() {
      _adminMessages.removeWhere((m) => m.id == message.id);
    });

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Attendance issue marked for review.'),
        backgroundColor: AppColors.primary,
        duration: Duration(seconds: 3),
      ),
    );
  }

  Future<void> _showApplyLeaveDialog() async {
    final reasonController = TextEditingController();
    DateTime fromDate = DateTime.now();
    DateTime toDate = DateTime.now();
    bool isSubmitting = false;

    String formatDate(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Apply for Leave'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: reasonController,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Reason',
                        hintText: 'Enter reason for leave',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: isSubmitting
                                ? null
                                : () async {
                                    final picked = await showDatePicker(
                                      context: context,
                                      initialDate: fromDate,
                                      firstDate: DateTime.now().subtract(
                                        const Duration(days: 7),
                                      ),
                                      lastDate: DateTime.now().add(
                                        const Duration(days: 365),
                                      ),
                                    );
                                    if (picked != null) {
                                      setDialogState(() {
                                        fromDate = picked;
                                        if (toDate.isBefore(fromDate)) {
                                          toDate = fromDate;
                                        }
                                      });
                                    }
                                  },
                            icon: const Icon(Icons.date_range, size: 16),
                            label: Text('From: ${formatDate(fromDate)}'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: isSubmitting
                                ? null
                                : () async {
                                    final picked = await showDatePicker(
                                      context: context,
                                      initialDate: toDate.isBefore(fromDate)
                                          ? fromDate
                                          : toDate,
                                      firstDate: fromDate,
                                      lastDate: DateTime.now().add(
                                        const Duration(days: 365),
                                      ),
                                    );
                                    if (picked != null) {
                                      setDialogState(() => toDate = picked);
                                    }
                                  },
                            icon: const Icon(Icons.date_range, size: 16),
                            label: Text('To: ${formatDate(toDate)}'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSubmitting
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          final reason = reasonController.text.trim();
                          if (reason.isEmpty) {
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Please enter a reason for leave.',
                                ),
                                backgroundColor: Color(0xFFEB2E2E),
                              ),
                            );
                            return;
                          }
                          setDialogState(() => isSubmitting = true);
                          final result = await ref
                              .read(inboxRepositoryProvider)
                              .applyLeave(
                                reason: reason,
                                fromDate: fromDate,
                                toDate: toDate,
                              );
                          if (!mounted) return;
                          if (result.success) {
                            if (dialogContext.mounted) {
                              Navigator.of(dialogContext).pop();
                            }
                            final authUser = ref.read(authProvider).user;
                            final profileId =
                                authUser?.effectiveProfileId ??
                                authUser?.id ??
                                '';
                            ref.invalidate(pendingLeavesProvider);
                            if (profileId.isNotEmpty) {
                              ref.invalidate(
                                userNotificationsProvider(profileId),
                              );
                            }
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  result.message ??
                                      'Leave applied successfully.',
                                ),
                                backgroundColor: AppColors.primary,
                              ),
                            );
                          } else {
                            if (dialogContext.mounted) {
                              setDialogState(() => isSubmitting = false);
                            }
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  result.message ??
                                      'Failed to apply for leave.',
                                ),
                                backgroundColor: const Color(0xFFEB2E2E),
                              ),
                            );
                          }
                        },
                  child: isSubmitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Submit'),
                ),
              ],
            );
          },
        );
      },
    );
    reasonController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<String> filters = _isAdmin
        ? _adminFilters
        : _isStudent
        ? _studentFilters
        : _teacherFilters;

    final authUser = ref.watch(authProvider).user;
    final profileId = authUser?.id ?? authUser?.effectiveProfileId ?? '';
    final liveLeaves = ref.watch(pendingLeavesProvider).value ?? [];
    final liveNotifications =
        ref.watch(userNotificationsProvider(profileId)).value ?? [];

    final activeLocal = _isAdmin
        ? _adminMessages
        : (!_isStudent ? _teacherMessages : _studentMessages);
    final approvedLeaveIds = {
      for (final leave in liveLeaves)
        if (leave.type == InboxMessageType.leaveApproved) leave.id,
    };
    final combined = [
      ...liveLeaves,
      ...liveNotifications.where(
        (notification) =>
            notification.type != InboxMessageType.leaveApproved ||
            (notification.leaveId == null
                ? approvedLeaveIds.isEmpty
                : !approvedLeaveIds.contains(notification.leaveId)),
      ),
      ...activeLocal,
    ];
    final messages = _getFilteredMessages(combined);

    return Scaffold(
      backgroundColor: AppColors.surface,
      floatingActionButton: _isStudent
          ? FloatingActionButton.extended(
              onPressed: _showApplyLeaveDialog,
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.note_add_outlined),
              label: const Text('Apply Leave'),
            )
          : null,
      body: AppScreenScaffold(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppBackHeader(
              title: 'Inbox',
              subtitle: 'View messages here',
              onBack: () => context.pop(),
              padding: const EdgeInsets.symmetric(horizontal: 20),
            ),
            const SizedBox(height: 14),
            // Horizontally scrollable filter bar that never overflows on small screens
            InboxFilterBar(
              labels: filters,
              selectedIndex: _selectedFilter,
              onChanged: (index) {
                setState(() => _selectedFilter = index);
              },
            ),
            const SizedBox(height: 14),
            // Messages list
            Expanded(
              child: messages.isEmpty
                  ? Center(
                      child: Text(
                        'No messages',
                        style: GoogleFonts.inter(
                          color: Colors.grey.shade500,
                          fontSize: 15,
                        ),
                      ),
                    )
                  : ListView.builder(
                      physics: const BouncingScrollPhysics(),
                      padding: EdgeInsets.only(
                        left: 18,
                        right: 18,
                        top: 6,
                        bottom: _isStudent ? 84 : 6,
                      ),
                      itemCount: messages.length,
                      itemBuilder: (context, index) {
                        final message = messages[index];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: InboxMessageTile(
                            message: message,
                            onAccept: () => _handleAccept(message),
                            onReject: () => _handleReject(message),
                            onReview: () => _handleReview(message),
                          ),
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
