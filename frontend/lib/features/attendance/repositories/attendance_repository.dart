import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';

class BulkAttendanceResult {
  final int succeeded;
  final int failed;
  final String? errorMessage;

  const BulkAttendanceResult({
    required this.succeeded,
    required this.failed,
    this.errorMessage,
  });

  bool get isSuccess => failed == 0 && succeeded > 0;
}

class AttendanceRepository {
  final ApiClient _apiClient;

  AttendanceRepository({required ApiClient apiClient}) : _apiClient = apiClient;

  /// Mark single student attendance
  Future<bool> markAttendance({
    required String studentId,
    required String subjectId,
    required String teacherId,
    required String batchId,
    required String status, // 'Present', 'Absent', or 'Late'
    String? date,
  }) async {
    try {
      final response = await _apiClient.dio.post(
        ApiEndpoints.markAttendance,
        data: {
          'student': studentId,
          'subject': subjectId,
          'teacher': teacherId,
          'batch': batchId,
          'status': status,
          if (date != null) 'date': date,
        },
      );
      return response.data['success'] == true;
    } catch (e) {
      debugPrint('[AttendanceRepository] markAttendance error: $e');
      return false;
    }
  }

  /// Mark bulk attendance for a list of students, awaiting every request
  /// and returning success/failure counts with the first error message.
  Future<BulkAttendanceResult> markBulkAttendance({
    required List<Map<String, dynamic>> records,
  }) async {
    int succeeded = 0;
    int failed = 0;
    String? firstError;

    for (final record in records) {
      try {
        final response = await _apiClient.dio.post(
          ApiEndpoints.markAttendance,
          data: record,
        );
        if (response.data is Map && response.data['success'] == true) {
          succeeded++;
        } else {
          failed++;
          firstError ??=
              (response.data is Map
                  ? response.data['message']?.toString()
                  : null) ??
              'Failed to mark attendance';
        }
      } on DioException catch (e) {
        failed++;
        final msg = e.response?.data is Map
            ? e.response!.data['message']?.toString()
            : e.message;
        firstError ??= msg ?? 'Network error while saving attendance';
        debugPrint(
          '[AttendanceRepository] markBulkAttendance item DioError: $msg',
        );
      } catch (e) {
        failed++;
        firstError ??= e.toString();
        debugPrint('[AttendanceRepository] markBulkAttendance item error: $e');
      }
    }

    return BulkAttendanceResult(
      succeeded: succeeded,
      failed: failed,
      errorMessage: firstError,
    );
  }

  /// Get attendance percentage for a student
  Future<Map<String, dynamic>?> getAttendancePercentage(
    String studentId,
  ) async {
    if (studentId.isEmpty) return null;
    try {
      final response = await _apiClient.dio.get(
        ApiEndpoints.attendancePercentage(studentId),
      );
      if (response.data['success'] == true) {
        return response.data as Map<String, dynamic>;
      }
      return null;
    } catch (e) {
      debugPrint('[AttendanceRepository] getAttendancePercentage error: $e');
      return null;
    }
  }

  /// Get batch attendance list
  Future<List<dynamic>> getBatchAttendance(String batchId) async {
    if (batchId.isEmpty) return [];
    try {
      final response = await _apiClient.dio.get(
        ApiEndpoints.batchAttendance(batchId),
      );
      if (response.data['success'] == true) {
        return (response.data['attendance'] as List?) ?? [];
      }
      return [];
    } catch (e) {
      debugPrint('[AttendanceRepository] getBatchAttendance error: $e');
      return [];
    }
  }

  /// Get subject attendance list (for Teacher / HOD)
  Future<List<dynamic>> getSubjectAttendance(String subjectId) async {
    if (subjectId.isEmpty) return [];
    try {
      final response = await _apiClient.dio.get(
        ApiEndpoints.subjectAttendance(subjectId),
      );
      if (response.data['success'] == true) {
        return (response.data['attendance'] as List?) ?? [];
      }
      return [];
    } catch (e) {
      debugPrint('[AttendanceRepository] getSubjectAttendance error: $e');
      return [];
    }
  }

  /// Get student attendance list
  Future<List<dynamic>> getStudentAttendance(String studentId) async {
    if (studentId.isEmpty) return [];
    try {
      final response = await _apiClient.dio.get(
        ApiEndpoints.studentAttendance(studentId),
      );
      if (response.data['success'] == true) {
        return (response.data['attendance'] as List?) ?? [];
      }
      return [];
    } catch (e) {
      debugPrint('[AttendanceRepository] getStudentAttendance error: $e');
      return [];
    }
  }
}
