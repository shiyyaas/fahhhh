import 'user_role.dart';

class CurrentUser {
  /// The `User` document id returned by `POST /api/auth/login`.
  ///
  /// This is the authentication record, not the Student/Teacher profile.
  /// Endpoints under `/api/students/:id` and `/api/teachers/:id` expect
  /// [profileId] instead.
  final String? id;
  /// The linked Student or Teacher document ID returned at sign-in.
  final String? profileId;

  /// Student document ID for student profile and attendance endpoints.
  final String? studentId;

  /// Teacher document ID for teacher profile and timetable endpoints.
  final String? teacherId;

  /// The student's Batch document ID for class roster and timetable lookups.
  final String? batchId;
  final String? employeeId;
  final String email;
  final String name;
  final UserRole role;

  // Overlapping Boolean Flags for Teachers:
  final bool isClassTeacher;
  final String? assignedClassId;
  final String? assignedClassName;
  final bool isHOD;
  final String? departmentId;

  // Additional fields for Unified Model:
  final String phone;
  final String? imageUrl;
  final String? rollNumber;
  final String? semester;
  final String? className;
  final String? designation;
  final List<String>? activeSubjects;

  const CurrentUser({
    this.id,
    this.profileId,
    this.studentId,
    this.teacherId,
    this.batchId,
    this.employeeId,
    required this.email,
    required this.name,
    required this.role,
    this.isClassTeacher = false,
    this.assignedClassId,
    this.assignedClassName,
    this.isHOD = false,
    this.departmentId,
    this.phone = "",
    this.imageUrl,
    this.rollNumber,
    this.semester,
    this.className,
    this.designation,
    this.activeSubjects,
  });

  /// Returns the role-linked profile ID (Student._id or Teacher._id) when
  /// available, falling back to User._id for HOD accounts.
  String? get effectiveProfileId {
    if (role == UserRole.student) {
      return studentId ?? profileId;
    }
    if (role == UserRole.teacher) {
      return teacherId ?? profileId ?? (isHOD ? id : null);
    }
    return profileId ?? id;
  }

  CurrentUser copyWith({
    String? id,
    String? profileId,
    String? studentId,
    String? teacherId,
    String? batchId,
    String? employeeId,
    String? email,
    String? name,
    UserRole? role,
    bool? isClassTeacher,
    String? assignedClassId,
    String? assignedClassName,
    bool? isHOD,
    String? departmentId,
    String? phone,
    String? imageUrl,
    String? rollNumber,
    String? semester,
    String? className,
    String? designation,
    List<String>? activeSubjects,
  }) {
    return CurrentUser(
      id: id ?? this.id,
      profileId: profileId ?? this.profileId,
      studentId: studentId ?? this.studentId,
      teacherId: teacherId ?? this.teacherId,
      batchId: batchId ?? this.batchId,
      employeeId: employeeId ?? this.employeeId,
      email: email ?? this.email,
      name: name ?? this.name,
      role: role ?? this.role,
      isClassTeacher: isClassTeacher ?? this.isClassTeacher,
      assignedClassId: assignedClassId ?? this.assignedClassId,
      assignedClassName: assignedClassName ?? this.assignedClassName,
      isHOD: isHOD ?? this.isHOD,
      departmentId: departmentId ?? this.departmentId,
      phone: phone ?? this.phone,
      imageUrl: imageUrl ?? this.imageUrl,
      rollNumber: rollNumber ?? this.rollNumber,
      semester: semester ?? this.semester,
      className: className ?? this.className,
      designation: designation ?? this.designation,
      activeSubjects: activeSubjects ?? this.activeSubjects,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'profileId': profileId,
      'studentId': studentId,
      'teacherId': teacherId,
      'batchId': batchId,
      'employeeId': employeeId,
      'email': email,
      'name': name,
      'role': role.name,
      'isClassTeacher': isClassTeacher,
      'assignedClassId': assignedClassId,
      'assignedClassName': assignedClassName,
      'isHOD': isHOD,
      'departmentId': departmentId,
      'phone': phone,
      'avatar': imageUrl,
      'rollNumber': rollNumber,
      'semester': semester,
      'className': className,
      'designation': designation,
      'activeSubjects': activeSubjects,
    };
  }

  factory CurrentUser.fromJson(Map<String, dynamic> json) {
    return CurrentUser(
      id: json['id'] as String? ?? json['_id'] as String?,
      profileId: json['profileId'] as String?,
      studentId: json['studentId'] as String?,
      teacherId: json['teacherId'] as String?,
      batchId: json['batchId'] as String?,
      employeeId: json['employeeId'] as String?,
      email: json['email'] as String,
      name: json['name'] as String,
      role: UserRole.values.byName(json['role'] as String),
      isClassTeacher: json['isClassTeacher'] as bool? ?? false,
      assignedClassId: json['assignedClassId'] as String?,
      assignedClassName: json['assignedClassName'] as String?,
      isHOD: json['isHOD'] as bool? ?? false,
      departmentId: json['departmentId'] as String?,
      phone: json['phone'] as String? ?? "",
      imageUrl: json['avatar'] as String? ?? json['imageUrl'] as String?,
      rollNumber: json['rollNumber'] as String?,
      semester: json['semester'] as String?,
      className: json['className'] as String?,
      designation: json['designation'] as String?,
      activeSubjects: (json['activeSubjects'] as List<dynamic>?)
          ?.map((e) => e as String)
          .toList(),
    );
  }
}
