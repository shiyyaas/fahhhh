import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../models/department_class.dart';
import '../models/department_teacher.dart';
import '../models/department_student.dart';
import '../models/department_subject.dart';

class DepartmentRepository {
  final ApiClient _apiClient;
  static final RegExp _objectIdPattern = RegExp(r'^[a-fA-F0-9]{24}$');

  DepartmentRepository({required ApiClient apiClient}) : _apiClient = apiClient;

  String _responseMessage(dynamic data, String fallback) {
    if (data is Map && data['message'] != null) {
      return data['message'].toString();
    }
    return fallback;
  }

  Future<List<DepartmentClass>> getClasses() async {
    final batches = <DepartmentClass>[];
    var page = 1;
    var totalPages = 1;

    while (page <= totalPages) {
      final response = await _apiClient.get(
        ApiEndpoints.batches,
        queryParameters: {'page': page, 'limit': 100},
      );
      final data = response.data;
      if (data is! Map || data['success'] != true) {
        throw Exception(_responseMessage(data, 'Unable to load batches'));
      }
      if (data['batches'] is! List || data['totalPages'] is! num) {
        throw const FormatException('Invalid batches response');
      }

      batches.addAll(
        (data['batches'] as List).map(
          (item) => DepartmentClass.fromJson(item as Map<String, dynamic>),
        ),
      );
      totalPages = (data['totalPages'] as num).toInt();
      page++;
    }

    return batches;
  }

  Future<List<DepartmentTeacher>> getTeachers() async {
    final response = await _apiClient.get(ApiEndpoints.teachers);
    final data = response.data;
    if (data is! Map || data['success'] != true) {
      throw Exception(_responseMessage(data, 'Unable to load teachers'));
    }
    if (data['teachers'] is! List) {
      throw const FormatException('Invalid teachers response');
    }
    return (data['teachers'] as List)
        .map((item) => DepartmentTeacher.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<List<DepartmentStudent>> getStudents({String? batchId}) async {
    final response = await _apiClient.get(ApiEndpoints.students);
    final data = response.data;
    if (data is! Map || data['success'] != true) {
      throw Exception(_responseMessage(data, 'Unable to load students'));
    }
    if (data['students'] is! List) {
      throw const FormatException('Invalid students response');
    }
    var students = (data['students'] as List)
        .map((item) => DepartmentStudent.fromJson(item as Map<String, dynamic>))
        .toList();
    if (batchId != null && batchId.isNotEmpty) {
      students = students
          .where(
            (student) =>
                student.batchId == batchId ||
                (student.batchName ?? '').toLowerCase() ==
                    batchId.toLowerCase(),
          )
          .toList();
    }
    return students;
  }

  Future<List<DepartmentStudent>> getBatchStudents(String batchIdOrName) async {
    var batchId = batchIdOrName.trim();
    if (!_objectIdPattern.hasMatch(batchId)) {
      final batches = await getClasses();
      final matchingBatch = batches
          .where((batch) => batch.name.toLowerCase() == batchId.toLowerCase())
          .toList();
      if (matchingBatch.length != 1 || matchingBatch.first.id == null) {
        throw StateError('Unable to resolve batch "$batchIdOrName"');
      }
      batchId = matchingBatch.first.id!;
    }

    final response = await _apiClient.get(ApiEndpoints.batchStudents(batchId));
    final data = response.data;
    if (data is! Map || data['success'] != true) {
      throw Exception(_responseMessage(data, 'Unable to load batch students'));
    }
    if (data['students'] is! List) {
      throw const FormatException('Invalid batch students response');
    }
    return (data['students'] as List)
        .map((item) => DepartmentStudent.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<List<DepartmentSubject>> getSubjects() async {
    try {
      final subjects = <DepartmentSubject>[];
      var page = 1;
      var totalPages = 1;

      while (page <= totalPages) {
        final response = await _apiClient.get(
          ApiEndpoints.subjects,
          queryParameters: {'page': page, 'limit': 100},
        );
        final data = response.data;
        if (data is! Map || data['success'] != true) {
          throw Exception(_responseMessage(data, 'Unable to load subjects'));
        }
        if (data['subjects'] is! List || data['totalPages'] is! num) {
          throw const FormatException('Invalid subjects response');
        }

        subjects.addAll(
          (data['subjects'] as List).map(
            (item) => DepartmentSubject.fromJson(item as Map<String, dynamic>),
          ),
        );
        totalPages = (data['totalPages'] as num).toInt();
        page++;
      }

      return subjects;
    } catch (e) {
      debugPrint('[DepartmentRepository] getSubjects error: $e');
      rethrow;
    }
  }

  Future<DepartmentTeacher> createTeacher({
    required String teacherName,
    required String employeeId,
    required String email,
    required String phoneNo,
    List<String>? departments,
  }) async {
    final response = await _apiClient.post(
      ApiEndpoints.teachers,
      data: {
        'teacherName': teacherName,
        'employeeId': employeeId,
        'email': email,
        'phoneNo': phoneNo,
        'departments': departments ?? [],
      },
    );
    final data = response.data as Map<String, dynamic>;
    if (data['success'] == true && data['teacher'] != null) {
      return DepartmentTeacher.fromJson(
        data['teacher'] as Map<String, dynamic>,
      );
    }
    throw Exception(data['message'] ?? 'Failed to create teacher');
  }

  Future<DepartmentTeacher> updateTeacher(
    String id,
    Map<String, dynamic> data,
  ) async {
    final response = await _apiClient.put(ApiEndpoints.teacher(id), data: data);
    final resData = response.data as Map<String, dynamic>;
    if (resData['success'] == true && resData['teacher'] != null) {
      return DepartmentTeacher.fromJson(
        resData['teacher'] as Map<String, dynamic>,
      );
    }
    throw Exception(resData['message'] ?? 'Failed to update teacher');
  }

  Future<void> deleteTeacher(String id) async {
    final response = await _apiClient.delete(ApiEndpoints.teacher(id));
    final data = response.data as Map<String, dynamic>;
    if (data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to delete teacher');
    }
  }

  Future<DepartmentStudent> createStudent({
    required String studentName,
    required String registerNo,
    required String email,
    required String phoneNo,
    required String aadhaarNo,
    required String batchId,
    String? apaarId,
  }) async {
    final response = await _apiClient.post(
      ApiEndpoints.students,
      data: {
        'studentName': studentName,
        'registerNo': registerNo,
        'email': email,
        'phoneNo': phoneNo,
        'aadhaarNo': aadhaarNo,
        'batchId': batchId,
        'apaarId': apaarId ?? '',
      },
    );
    final data = response.data as Map<String, dynamic>;
    if (data['success'] == true && data['student'] != null) {
      return DepartmentStudent.fromJson(
        data['student'] as Map<String, dynamic>,
      );
    }
    throw Exception(data['message'] ?? 'Failed to create student');
  }

  Future<DepartmentStudent> updateStudent(
    String id,
    Map<String, dynamic> data,
  ) async {
    final response = await _apiClient.put(ApiEndpoints.student(id), data: data);
    final resData = response.data as Map<String, dynamic>;
    if (resData['success'] == true && resData['student'] != null) {
      return DepartmentStudent.fromJson(
        resData['student'] as Map<String, dynamic>,
      );
    }
    throw Exception(resData['message'] ?? 'Failed to update student');
  }

  Future<void> deleteStudent(String id) async {
    final response = await _apiClient.delete(ApiEndpoints.student(id));
    final data = response.data as Map<String, dynamic>;
    if (data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to delete student');
    }
  }

  Future<DepartmentSubject> createSubject({
    required String subjectName,
    required String subjectCode,
    required int semester,
    int credits = 4,
    List<String>? departments,
    List<String>? teachers,
  }) async {
    final response = await _apiClient.post(
      ApiEndpoints.subjects,
      data: {
        'subjectName': subjectName,
        'subjectCode': subjectCode,
        'semester': semester,
        'credits': credits,
        'departments': departments ?? [],
        'teachers': teachers ?? [],
      },
    );
    final data = response.data as Map<String, dynamic>;
    if (data['success'] == true && data['subject'] != null) {
      return DepartmentSubject.fromJson(
        data['subject'] as Map<String, dynamic>,
      );
    }
    throw Exception(data['message'] ?? 'Failed to create subject');
  }

  Future<DepartmentSubject> updateSubject(
    String id,
    Map<String, dynamic> data,
  ) async {
    final response = await _apiClient.put(ApiEndpoints.subject(id), data: data);
    final resData = response.data as Map<String, dynamic>;
    if (resData['success'] == true && resData['subject'] != null) {
      return DepartmentSubject.fromJson(
        resData['subject'] as Map<String, dynamic>,
      );
    }
    throw Exception(resData['message'] ?? 'Failed to update subject');
  }

  Future<void> deleteSubject(String id) async {
    final response = await _apiClient.delete(ApiEndpoints.subject(id));
    final data = response.data as Map<String, dynamic>;
    if (data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to delete subject');
    }
  }

  Future<void> promoteBatch(String batchId) async {
    final response = await _apiClient.put(ApiEndpoints.promoteBatch(batchId));
    final data = response.data as Map<String, dynamic>;
    if (data['success'] != true) {
      throw Exception(data['message'] ?? 'Failed to promote batch');
    }
  }

  Future<Map<String, dynamic>> getHodDashboard() async {
    final response = await _apiClient.get(ApiEndpoints.hodDashboard);
    if (response.data is Map && response.data['success'] == true) {
      return (response.data['dashboard'] as Map<String, dynamic>?) ?? {};
    }
    return {};
  }

  Future<List<Map<String, dynamic>>> getDefaulters() async {
    final response = await _apiClient.get(ApiEndpoints.defaulters);
    if (response.data is Map && response.data['success'] == true) {
      final list = response.data['defaulters'] as List<dynamic>? ?? [];
      return list.cast<Map<String, dynamic>>();
    }
    return [];
  }

  Future<Map<String, dynamic>> getBatchReport(String batchId) async {
    final response = await _apiClient.get(ApiEndpoints.batchReport(batchId));
    if (response.data is Map && response.data['success'] == true) {
      return (response.data['report'] as Map<String, dynamic>?) ?? {};
    }
    return {};
  }

  Future<Map<String, dynamic>> getStudentReport(String studentId) async {
    final response = await _apiClient.get(
      ApiEndpoints.studentReport(studentId),
    );
    if (response.data is Map && response.data['success'] == true) {
      return (response.data['report'] as Map<String, dynamic>?) ?? {};
    }
    return {};
  }

  Future<Map<String, dynamic>> getSubjectReport(String subjectId) async {
    final response = await _apiClient.get(
      ApiEndpoints.subjectReport(subjectId),
    );
    if (response.data is Map && response.data['success'] == true) {
      return (response.data['report'] as Map<String, dynamic>?) ?? {};
    }
    return {};
  }

  Future<String> getStudentReportPdfUrl(String studentId) async {
    return ApiEndpoints.resolveUrl(ApiEndpoints.studentReportPdf(studentId));
  }

  Future<String> getBatchMonthlyPreviewUrl(
    String batchId,
    int month,
    int year,
  ) async {
    return '${ApiEndpoints.serverBaseUrl}${ApiEndpoints.batchMonthlyPreview(batchId)}?month=$month&year=$year';
  }

  Future<String> getBatchMonthlyPdfUrl(
    String batchId,
    int month,
    int year,
  ) async {
    return '${ApiEndpoints.serverBaseUrl}${ApiEndpoints.batchMonthlyPdf(batchId)}?month=$month&year=$year';
  }

  Future<Uint8List> getBatchMonthlyPreviewBytes(
    String batchId,
    int month,
    int year,
  ) async {
    final response = await _apiClient.get(
      '${ApiEndpoints.batchMonthlyPreview(batchId)}?month=$month&year=$year',
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(response.data);
  }

  Future<Uint8List> getBatchMonthlyPdfBytes(
    String batchId,
    int month,
    int year,
  ) async {
    final response = await _apiClient.get(
      '${ApiEndpoints.batchMonthlyPdf(batchId)}?month=$month&year=$year',
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(response.data);
  }

  Future<Uint8List> getSubjectReportPdfBytes(String subjectId) async {
    final response = await _apiClient.get(
      ApiEndpoints.subjectReportPdf(subjectId),
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(response.data);
  }

  Future<Map<String, dynamic>> getBatchMonthlyPreview(
    String batchId,
    int month,
    int year,
  ) async {
    final response = await _apiClient.get(
      '${ApiEndpoints.batchMonthlyPreview(batchId)}?month=$month&year=$year',
    );
    if (response.data is Map) {
      return response.data as Map<String, dynamic>;
    }
    return {'success': false};
  }
}
