import 'package:dio/dio.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';

/// Outcome of a bulk save, so callers can report partial failures.
class BulkAttendanceResult {
  final int saved;
  final int failed;
  final String? firstError;

  const BulkAttendanceResult({
    required this.saved,
    required this.failed,
    this.firstError,
  });

  bool get hasFailures => failed > 0;
  int get total => saved + failed;
}

class AttendanceRepository {
  final ApiClient _apiClient;

  AttendanceRepository({required ApiClient apiClient}) : _apiClient = apiClient;

  /// Mark single student attendance. Throws on failure so the caller can react.
  Future<void> markAttendance({
    required String studentId,
    required String subjectId,
    required String teacherId,
    required String batchId,
    required String status, // 'Present', 'Absent' or 'Late'
    required DateTime date,
  }) async {
    await _apiClient.dio.post(
      ApiEndpoints.markAttendance,
      data: {
        'student': studentId,
        'subject': subjectId,
        'teacher': teacherId,
        'batch': batchId,
        'status': status,
        'date': _isoDate(date),
      },
    );
  }

  /// Mark bulk attendance for a list of students.
  ///
  /// Records are sent in small parallel batches, and every failure is counted
  /// so the UI can say "12 of 60 saved" instead of claiming success.
  Future<BulkAttendanceResult> markBulkAttendance({
    required List<Map<String, dynamic>> records,
    int concurrency = 6,
  }) async {
    var saved = 0;
    var failed = 0;
    String? firstError;

    for (var start = 0; start < records.length; start += concurrency) {
      final chunk = records.skip(start).take(concurrency);
      final results = await Future.wait(
        chunk.map((record) async {
          try {
            final response = await _apiClient.dio.post(
              ApiEndpoints.markAttendance,
              data: record,
            );
            final data = response.data;
            return data is Map && data['success'] == true
                ? null
                : (data is Map ? data['message']?.toString() : 'Unexpected server response');
          } on DioException catch (e) {
            final data = e.response?.data;
            return data is Map && data['message'] != null
                ? data['message'].toString()
                : 'Unable to reach the server';
          } catch (e) {
            return e.toString();
          }
        }),
      );

      for (final error in results) {
        if (error == null) {
          saved++;
        } else {
          failed++;
          firstError ??= error;
        }
      }
    }

    return BulkAttendanceResult(
      saved: saved,
      failed: failed,
      firstError: firstError,
    );
  }

  /// Get attendance percentage for a student
  Future<Map<String, dynamic>> getAttendancePercentage(String studentId) async {
    if (studentId.isEmpty) {
      throw Exception('This account is not linked to a student profile.');
    }
    final response = await _apiClient.dio.get(ApiEndpoints.attendancePercentage(studentId));
    final data = response.data;
    if (data is! Map || data['success'] != true) {
      throw Exception(
        data is Map ? data['message'] ?? 'Unable to load attendance percentage' : 'Invalid server response',
      );
    }
    return Map<String, dynamic>.from(data);
  }

  /// Get batch attendance list
  Future<List<dynamic>> getBatchAttendance(String batchId) async {
    final response = await _apiClient.dio.get(ApiEndpoints.batchAttendance(batchId));
    final data = response.data;
    if (data is! Map || data['success'] != true) {
      throw Exception(
        data is Map ? data['message'] ?? 'Unable to load batch attendance' : 'Invalid server response',
      );
    }
    return (data['attendance'] as List?) ?? [];
  }

  /// Get student attendance list
  Future<List<dynamic>> getStudentAttendance(String studentId) async {
    if (studentId.isEmpty) {
      throw Exception('This account is not linked to a student profile.');
    }
    final response = await _apiClient.dio.get(ApiEndpoints.studentAttendance(studentId));
    final data = response.data;
    if (data is! Map || data['success'] != true) {
      throw Exception(
        data is Map ? data['message'] ?? 'Unable to load attendance' : 'Invalid server response',
      );
    }
    return (data['attendance'] as List?) ?? [];
  }

  /// Attendance already recorded for a subject. Teachers may call this.
  Future<List<Map<String, dynamic>>> getSubjectAttendance(String subjectId) async {
    final response = await _apiClient.dio.get(ApiEndpoints.subjectAttendance(subjectId));
    final data = response.data;
    if (data is! Map || data['success'] != true) {
      throw Exception(
        data is Map ? data['message'] ?? 'Unable to load subject attendance' : 'Invalid server response',
      );
    }
    final list = (data['attendance'] as List?) ?? const [];
    return list
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  /// Local midnight, without a timezone suffix: the server normalises the
  /// value with `setHours(0, 0, 0, 0)` in its own timezone, so sending a bare
  /// `YYYY-MM-DD` (parsed as UTC) can land on the previous day.
  String _isoDate(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-${day}T00:00:00';
  }
}
