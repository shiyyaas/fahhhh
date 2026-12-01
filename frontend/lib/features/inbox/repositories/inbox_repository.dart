import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../models/inbox_message.dart';

class InboxRepository {
  final ApiClient _apiClient;

  InboxRepository({required ApiClient apiClient}) : _apiClient = apiClient;

  /// Fetch notifications for a user from GET /api/notifications/:userId
  Future<List<InboxMessage>> getNotifications(String userId) async {
    if (userId.isEmpty) return [];
    try {
      final response = await _apiClient.dio.get(
        ApiEndpoints.userNotifications(userId),
      );
      if (response.data['success'] == true) {
        final list = response.data['notifications'] as List? ?? [];
        return list.map((item) {
          final title = item['title']?.toString() ?? 'Notification';
          final message = item['message']?.toString() ?? '';
          final id = item['_id']?.toString() ?? '';
          final lowerTitle = title.toLowerCase();

          InboxMessageType type = InboxMessageType.teacherSwapAccepted;
          if (lowerTitle.contains('leave approved')) {
            type = InboxMessageType.leaveApproved;
          } else if (lowerTitle.contains('leave rejected')) {
            type = InboxMessageType.leaveRejected;
          } else if (lowerTitle.contains('leave recommended')) {
            type = InboxMessageType.leaveRecommended;
          } else if (lowerTitle.contains('leave')) {
            type = InboxMessageType.leaveRequest;
          } else if (lowerTitle.contains('review')) {
            type = InboxMessageType.studentIssueReview;
          } else if (lowerTitle.contains('verified')) {
            type = InboxMessageType.studentIssueVerified;
          } else if (lowerTitle.contains('rejected')) {
            type = InboxMessageType.studentIssueRejected;
          }

          return InboxMessage(
            id: id,
            type: type,
            senderName: 'System / HOD',
            subject: title,
            body: message,
            hasActions: false,
            status: item['isRead'] == true
                ? InboxMessageStatus.accepted
                : InboxMessageStatus.none,
          );
        }).toList();
      }
      return [];
    } catch (e) {
      debugPrint('[InboxRepository] getNotifications error: $e');
      return [];
    }
  }

  /// Mark notification as read
  Future<bool> markAsRead(String notificationId) async {
    try {
      final response = await _apiClient.dio.put(
        ApiEndpoints.markNotificationRead(notificationId),
      );
      return response.data['success'] == true;
    } catch (e) {
      debugPrint('[InboxRepository] markAsRead error: $e');
      return false;
    }
  }

  /// Submit a leave application (Student or Teacher)
  Future<({bool success, String? message})> applyLeave({
    required String reason,
    required DateTime fromDate,
    required DateTime toDate,
  }) async {
    try {
      final response = await _apiClient.dio.post(
        ApiEndpoints.leaves,
        data: {
          'reason': reason.trim(),
          'fromDate': DateTime(
            fromDate.year,
            fromDate.month,
            fromDate.day,
          ).toIso8601String(),
          'toDate': DateTime(
            toDate.year,
            toDate.month,
            toDate.day,
          ).toIso8601String(),
        },
      );
      if (response.data is Map && response.data['success'] == true) {
        return (
          success: true,
          message:
              response.data['message']?.toString() ??
              'Leave applied successfully',
        );
      }
      return (
        success: false,
        message:
            (response.data is Map
                ? response.data['message']?.toString()
                : null) ??
            'Failed to submit leave',
      );
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? e.response!.data['message']?.toString()
          : e.message;
      debugPrint('[InboxRepository] applyLeave error: $msg');
      return (success: false, message: msg ?? 'Failed to submit leave');
    } catch (e) {
      debugPrint('[InboxRepository] applyLeave error: $e');
      return (success: false, message: e.toString());
    }
  }

  /// Fetch leaves for current user role (Student: own leaves, Class Teacher: assigned students + own, HOD: department)
  Future<List<InboxMessage>> getPendingLeaves({
    bool isHOD = false,
    bool isStudent = false,
  }) async {
    try {
      final response = await _apiClient.dio.get(ApiEndpoints.leaves);
      if (response.data['success'] == true) {
        final list = response.data['leaves'] as List? ?? [];
        return list.map((item) {
          final id = item['_id']?.toString() ?? '';
          final reason = item['reason']?.toString() ?? 'Leave request';
          final status = item['status']?.toString() ?? 'PENDING_TEACHER';
          final applicantType = item['applicantType']?.toString() ?? 'STUDENT';
          final applicantName = item['applicantName']?.toString();

          final fromRaw = item['fromDate']?.toString();
          final toRaw = item['toDate']?.toString();
          final fromDt = fromRaw != null
              ? DateTime.tryParse(fromRaw)?.toLocal()
              : null;
          final toDt = toRaw != null
              ? DateTime.tryParse(toRaw)?.toLocal()
              : null;
          final dateLine = (fromDt != null && toDt != null)
              ? '${fromDt.year}-${fromDt.month.toString().padLeft(2, '0')}-${fromDt.day.toString().padLeft(2, '0')} to ${toDt.year}-${toDt.month.toString().padLeft(2, '0')}-${toDt.day.toString().padLeft(2, '0')}\n'
              : '';

          final isTeacherApplicant = applicantType == 'TEACHER';

          final statusLabel = switch (status) {
            'PENDING_TEACHER' => 'Pending Class Teacher',
            'PENDING_HOD' =>
              isTeacherApplicant ? 'Pending HOD' : 'Recommended (Pending HOD)',
            'APPROVED' => 'Approved',
            'REJECTED' => 'Rejected',
            _ => status,
          };

          final type = switch (status) {
            'APPROVED' => InboxMessageType.leaveApproved,
            'REJECTED' => InboxMessageType.leaveRejected,
            'PENDING_HOD' when !isTeacherApplicant =>
              InboxMessageType.leaveRecommended,
            _ => InboxMessageType.leaveRequest,
          };

          final bool canRecommend =
              !isHOD &&
              !isStudent &&
              status == 'PENDING_TEACHER' &&
              applicantType == 'STUDENT';
          final bool canApproveReject =
              isHOD && (status == 'PENDING_TEACHER' || status == 'PENDING_HOD');

          return InboxMessage(
            id: id,
            type: type,
            senderName: (applicantName != null && applicantName.isNotEmpty)
                ? applicantName
                : '$applicantType Leave Request',
            subject: 'Leave Request ($statusLabel)',
            body: '$dateLine$reason\nStatus: $statusLabel',
            hasActions: canRecommend || canApproveReject,
            acceptLabel: canRecommend ? 'Recommend' : 'Accept',
            showRejectAction: canApproveReject,
            status: status == 'APPROVED'
                ? InboxMessageStatus.accepted
                : status == 'REJECTED'
                ? InboxMessageStatus.rejected
                : InboxMessageStatus.pending,
          );
        }).toList();
      }
      return [];
    } catch (e) {
      debugPrint('[InboxRepository] getPendingLeaves error: $e');
      return [];
    }
  }

  /// Recommend leave (Class Teacher / HOD)
  Future<bool> recommendLeave(String leaveId) async {
    try {
      final response = await _apiClient.dio.put(
        ApiEndpoints.recommendLeave(leaveId),
      );
      return response.data['success'] == true;
    } catch (e) {
      debugPrint('[InboxRepository] recommendLeave error: $e');
      return false;
    }
  }

  /// Approve leave (HOD)
  Future<bool> approveLeave(String leaveId) async {
    try {
      final response = await _apiClient.dio.put(
        ApiEndpoints.approveLeave(leaveId),
      );
      return response.data['success'] == true;
    } catch (e) {
      debugPrint('[InboxRepository] approveLeave error: $e');
      return false;
    }
  }

  /// Reject leave (HOD)
  Future<bool> rejectLeave(String leaveId) async {
    try {
      final response = await _apiClient.dio.put(
        ApiEndpoints.rejectLeave(leaveId),
      );
      return response.data['success'] == true;
    } catch (e) {
      debugPrint('[InboxRepository] rejectLeave error: $e');
      return false;
    }
  }
}
