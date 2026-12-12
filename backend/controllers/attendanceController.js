const mongoose = require("mongoose");
const Attendance = require("../models/Attendance");
const Student = require("../models/Student");
const Teacher = require("../models/Teacher");
const User = require("../models/User");
const Subject = require("../models/Subject");
const Batch = require("../models/Batch");
const Department = require("../models/Department");
const {
  attendancePercentage,
  formatAttendancePercentage
} = require("../utils/attendanceCalculations");
const { computeAttendanceStats } = require("../utils/attendanceStats");
const { paginateQuery, paginateArray } = require("../utils/pagination");

const respondWithError = (res, error) => {
  console.error("Attendance API request failed");
  if (error.code === 11000) {
    return res.status(409).json({ success: false, message: "Duplicate attendance record" });
  }
  if (error.name === "ValidationError") {
    return res.status(400).json({ success: false, message: "Invalid attendance data" });
  }
  const notFound = error.name === "CastError";
  return res.status(notFound ? 404 : 500).json({
    success: false,
    message: notFound ? "Resource not found" : "Internal server error"
  });
};

const hasAttendanceOnDate = async ({ student, subject, batch, date, excludeId }) => {
  const startOfDay = new Date(date);
  startOfDay.setHours(0, 0, 0, 0);
  const endOfDay = new Date(date);
  endOfDay.setHours(23, 59, 59, 999);
  const filter = {
    student,
    subject,
    batch,
    date: { $gte: startOfDay, $lte: endOfDay }
  };
  if (excludeId) filter._id = { $ne: excludeId };
  return Boolean(await Attendance.exists(filter));
};

const normalizeAttendanceDate = (date) => {
  const attendanceDate = new Date(date);
  attendanceDate.setHours(0, 0, 0, 0);
  return attendanceDate;
};

const findLinkedProfile = async (req, role, Model, select) => {
  const user = await User.findOne({ _id: req.user.userId, role }).select("email");
  if (!user) return null;

  const escapedEmail = user.email.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const profiles = await Model.find({
    email: new RegExp(`^${escapedEmail}$`, "i")
  }).select(select).limit(2);
  return profiles.length === 1 ? profiles[0] : null;
};

const authorizeStudentResource = async (req, res, studentId) => {
  if (req.user.role !== "STUDENT") return true;

  const student = await findLinkedProfile(req, "STUDENT", Student, "_id");
  if (!student || String(student._id) !== String(studentId)) {
    res.status(403).json({ success: false, message: "Forbidden" });
    return false;
  }
  return true;
};

const findTeacherProfile = (req) =>
  findLinkedProfile(req, "TEACHER", Teacher, "_id departments");

const authorizeTeacherTarget = async (teacher, studentId, subjectId, batchId) => {
  const [student, subject, batch] = await Promise.all([
    Student.findById(studentId).select("batchId"),
    Subject.findOne({ _id: subjectId, teachers: teacher._id }).select("departments"),
    Batch.findById(batchId).select("department")
  ]);

  if (!student || !batch) return { notFound: true };
  if (!subject || String(student.batchId) !== String(batch._id)) return { forbidden: true };

  const authorizedDepartments = teacher.departments.filter((departmentId) =>
    subject.departments.some((subjectDepartmentId) =>
      String(subjectDepartmentId) === String(departmentId)
    )
  );
  if (authorizedDepartments.length === 0) return { forbidden: true };

  const matchingDepartment = await Department.exists({
    _id: { $in: authorizedDepartments },
    departmentName: batch.department
  });
  return matchingDepartment ? { authorized: true } : { forbidden: true };
};

const populateAttendanceQuery = (query) => {
  let q = query
    .populate({
      path: "student",
      select: "studentName registerNo department batchId"
    })
    .populate({
      path: "teacher",
      select: "teacherName employeeId"
    })
    .populate({ path: "subject", select: "subjectName subjectCode semester" })
    .populate({ path: "batch", select: "batchName department program" });

  if (typeof q.sort === "function") {
    q = q.sort({ date: -1, createdAt: -1 });
  }
  return q;
};

// Update Attendance
exports.updateAttendance = async (req, res) => {
  try {
    const { id } = req.params;
    const body = req.body ?? {};
    const teacher = await findTeacherProfile(req);
    if (!teacher) {
      return res.status(403).json({ success: false, message: "Forbidden" });
    }

    const attendance = await Attendance.findById(id);
    if (!attendance) {
      return res.status(404).json({ success: false, message: "Attendance record not found" });
    }
    if (String(attendance.teacher) !== String(teacher._id)) {
      return res.status(403).json({ success: false, message: "Forbidden" });
    }

    const student = body.student || attendance.student;
    const subject = body.subject || attendance.subject;
    const batch = body.batch || attendance.batch;
    const requestedDate = body.date ? new Date(body.date) : attendance.date;
    if (Number.isNaN(requestedDate.getTime())) {
      return res.status(400).json({ success: false, message: "Invalid attendance date" });
    }
    const date = normalizeAttendanceDate(requestedDate);
    const authorization = await authorizeTeacherTarget(teacher, student, subject, batch);
    if (authorization.notFound) {
      return res.status(404).json({ success: false, message: "Attendance resource not found" });
    }
    if (authorization.forbidden) {
      return res.status(403).json({ success: false, message: "Forbidden" });
    }
    if (body.status && !["Present", "Absent", "Late"].includes(body.status)) {
      return res.status(400).json({ success: false, message: "Invalid attendance status" });
    }
    if (await hasAttendanceOnDate({ student, subject, batch, date, excludeId: attendance._id })) {
      return res.status(409).json({ success: false, message: "Attendance already exists for this date" });
    }

    attendance.status = body.status || attendance.status;
    attendance.date = date;
    attendance.student = student;
    attendance.subject = subject;
    attendance.batch = batch;
    attendance.teacher = teacher._id;
    const updated = await attendance.save();
    return res.status(200).json({ success: true, attendance: updated });
  } catch (error) {
    return respondWithError(res, error);
  }
};

// Delete Attendance
exports.deleteAttendance = async (req, res) => {
  try {
    const { id } = req.params;
    const teacher = await findTeacherProfile(req);
    if (!teacher) {
      return res.status(403).json({ success: false, message: "Forbidden" });
    }

    const attendance = await Attendance.findById(id);
    if (!attendance) {
      return res.status(404).json({ success: false, message: "Attendance record not found" });
    }
    if (String(attendance.teacher) !== String(teacher._id)) {
      return res.status(403).json({ success: false, message: "Forbidden" });
    }
    const authorization = await authorizeTeacherTarget(
      teacher,
      attendance.student,
      attendance.subject,
      attendance.batch
    );
    if (authorization.notFound) {
      return res.status(404).json({ success: false, message: "Attendance resource not found" });
    }
    if (authorization.forbidden) {
      return res.status(403).json({ success: false, message: "Forbidden" });
    }

    const deleted = await Attendance.findByIdAndDelete(id);
    if (!deleted) {
      return res.status(404).json({ success: false, message: "Attendance record not found" });
    }
    return res.status(200).json({ success: true, message: "Attendance deleted" });
  } catch (error) {
    return respondWithError(res, error);
  }
};

// Get Student Report (aggregated)
exports.getStudentReport = async (req, res) => {
  try {
    const studentId = req.params.id;
    const latePolicy = process.env.LATE_AS || "present"; // present | partial | absent
    if (!(await authorizeStudentResource(req, res, studentId))) return;
    const student = await Student.findById(studentId).populate({
      path: "batchId",
      select: "batchName program department admissionYear currentSemester"
    });
    if (!student) {
      return res.status(404).json({ success: false, message: "Student not found" });
    }
    // Subject-wise aggregation
    const subjectAgg = await Attendance.aggregate([
      { $match: { student: student._id } },
      {
        $group: {
          _id: "$subject",
          totalClasses: { $sum: 1 },
          present: { $sum: { $cond: [{ $eq: ["$status", "Present"] }, 1, 0] } },
          late: { $sum: { $cond: [{ $eq: ["$status", "Late"] }, 1, 0] } },
          absent: { $sum: { $cond: [{ $eq: ["$status", "Absent"] }, 1, 0] } }
        }
      },
      {
        $lookup: {
          from: "subjects",
          localField: "_id",
          foreignField: "_id",
          as: "subjectInfo"
        }
      },
      { $unwind: "$subjectInfo" },
      {
        $project: {
          subjectId: "$_id",
          subjectName: "$subjectInfo.subjectName",
          totalClasses: 1,
          present: 1,
          late: 1,
          absent: 1
        }
      }
    ]);
    // Overall aggregation
    const overallAgg = await Attendance.aggregate([
      { $match: { student: student._id } },
      {
        $group: {
          _id: null,
          totalClasses: { $sum: 1 },
          present: { $sum: { $cond: [{ $eq: ["$status", "Present"] }, 1, 0] } },
          late: { $sum: { $cond: [{ $eq: ["$status", "Late"] }, 1, 0] } },
          absent: { $sum: { $cond: [{ $eq: ["$status", "Absent"] }, 1, 0] } }
        }
      }
    ]);
    const overall = overallAgg[0] || { totalClasses: 0, present: 0, late: 0, absent: 0 };
    const overallPercentage = formatAttendancePercentage(
      overall.present,
      overall.late,
      overall.totalClasses,
      latePolicy
    );

    const subjects = subjectAgg.map((s) => ({
      subjectId: s.subjectId,
      subjectName: s.subjectName,
      totalClasses: s.totalClasses,
      present: s.present,
      late: s.late,
      absent: s.absent,
      attendancePercentage: formatAttendancePercentage(s.present, s.late, s.totalClasses, latePolicy)
    }));

    return res.status(200).json({
      success: true,
      student: {
        _id: student._id,
        studentName: student.studentName,
        registerNo: student.registerNo,
        department: student.department,
        batch: student.batchId,
        email: student.email,
        phoneNo: student.phoneNo
      },
      overall: {
        totalClasses: overall.totalClasses,
        present: overall.present,
        late: overall.late,
        absent: overall.absent,
        attendancePercentage: overallPercentage
      },
      subjects
    });
  } catch (error) {
    return respondWithError(res, error);
  }
};

exports.markAttendance = async (req, res) => {
  try {
    const {
      student,
      subject,
      batch,
      status,
      date
    } = req.body ?? {};

    if (!student || !subject || !batch || !status) {
      return res.status(400).json({ success: false, message: "Student, subject, batch and status are required" });
    }
    if (!["Present", "Absent", "Late"].includes(status)) {
      return res.status(400).json({ success: false, message: "Invalid attendance status" });
    }

    const teacherProfile = await findTeacherProfile(req);
    if (!teacherProfile) {
      return res.status(403).json({ success: false, message: "Forbidden" });
    }
    const authorization = await authorizeTeacherTarget(teacherProfile, student, subject, batch);
    if (authorization.notFound) {
      return res.status(404).json({ success: false, message: "Attendance resource not found" });
    }
    if (authorization.forbidden) {
      return res.status(403).json({ success: false, message: "Forbidden" });
    }

    const targetDate = date ? new Date(date) : new Date();
    if (Number.isNaN(targetDate.getTime())) {
      return res.status(400).json({ success: false, message: "Invalid attendance date" });
    }
    const attendanceDate = normalizeAttendanceDate(targetDate);
    const startOfDay = new Date(targetDate);
    startOfDay.setHours(0, 0, 0, 0);
    const endOfDay = new Date(targetDate);
    endOfDay.setHours(23, 59, 59, 999);

    const attendance = await Attendance.findOneAndUpdate(
      {
        student,
        subject,
        batch,
        date: { $gte: startOfDay, $lte: endOfDay }
      },
      {
        student,
        subject,
        teacher: teacherProfile._id,
        batch,
        status,
        date: attendanceDate
      },
      { new: true, upsert: true, setDefaultsOnInsert: true, runValidators: true }
    );

    return res.status(200).json({
      success: true,
      message: "Attendance marked successfully",
      attendance
    });
  } catch (error) {
    return respondWithError(res, error);
  }
};

// Get Student Attendance
exports.getStudentAttendance = async (req, res) => {
  try {
    if (!(await authorizeStudentResource(req, res, req.params.id))) return;

    const filter = { student: req.params.id };
    const { items: attendance, pagination } = await paginateQuery(
      Attendance,
      filter,
      populateAttendanceQuery,
      req.query
    );

    return res.status(200).json({
      success: true,
      page: pagination.page,
      limit: pagination.limit,
      total: pagination.total,
      totalPages: pagination.totalPages,
      attendance
    });
  } catch (error) {
    return respondWithError(res, error);
  }
};

// Get List (<75%)
exports.getDefaulters = async (req, res) => {
  try {
    const latePolicy = process.env.LATE_AS || "present";

    const user = await User.findById(req.user.userId).select("role department");
    if (!user || user.role !== "HOD" || !user.department) {
      return res.status(403).json({ success: false, message: "Forbidden" });
    }
    const students = await Student.find({ department: user.department });
    const statsMap = await computeAttendanceStats(Attendance, students.map((s) => s._id));

    const defaulters = [];

    for (const student of students) {
      const s = statsMap[String(student._id)] || {
        totalClasses: 0,
        presentClasses: 0,
        lateClasses: 0,
        absentClasses: 0
      };
      const totalClasses = s.totalClasses || (s.presentClasses + s.lateClasses + s.absentClasses);
      const percentage =
        totalClasses === 0
          ? 0
          : attendancePercentage(s.presentClasses, s.lateClasses, totalClasses, latePolicy);

      if (percentage < 75) {
        defaulters.push({
          studentId: student._id,
          studentName: student.studentName,
          registerNo: student.registerNo,
          attendancePercentage: percentage.toFixed(2)
        });
      }
    }

    const { items: pagedDefaulters, pagination } = paginateArray(defaulters, req.query);

    return res.status(200).json({
      success: true,
      page: pagination.page,
      limit: pagination.limit,
      total: pagination.total,
      totalPages: pagination.totalPages,
      totalDefaulters: defaulters.length,
      defaulters: pagedDefaulters
    });
  } catch (error) {
    return respondWithError(res, error);
  }
};

// Attendance Percentage
exports.getAttendancePercentage = async (req, res) => {
  try {
    const studentId = req.params.studentId;
    if (!(await authorizeStudentResource(req, res, studentId))) return;
    const latePolicy = process.env.LATE_AS || "present";

    const statsMap = await computeAttendanceStats(Attendance, [studentId]);
    const s = statsMap[String(studentId)] || {
      totalClasses: 0,
      presentClasses: 0,
      lateClasses: 0,
      absentClasses: 0
    };
    const presentClasses = s.presentClasses;
    const lateClasses = s.lateClasses;
    const absentClasses = s.absentClasses;
    const totalClasses = s.totalClasses || (presentClasses + lateClasses + absentClasses);

    const percentage =
      totalClasses === 0
        ? 0
        : formatAttendancePercentage(presentClasses, lateClasses, totalClasses, latePolicy);

    return res.status(200).json({
      success: true,
      totalClasses,
      presentClasses,
      lateClasses,
      absentClasses,
      latePolicy,
      attendancePercentage: percentage
    });
  } catch (error) {
    return respondWithError(res, error);
  }
};

// Batch Attendance
exports.getBatchAttendance = async (req, res) => {
  try {
    const filter = { batch: req.params.id };
    const { items: attendance, pagination } = await paginateQuery(
      Attendance,
      filter,
      populateAttendanceQuery,
      req.query
    );

    return res.status(200).json({
      success: true,
      page: pagination.page,
      limit: pagination.limit,
      total: pagination.total,
      totalPages: pagination.totalPages,
      attendance
    });
  } catch (error) {
    return respondWithError(res, error);
  }
};

// Get Subject Attendance
exports.getSubjectAttendance = async (req, res) => {
  try {
    const query = { subject: req.params.id };
    const { batchId, date } = req.query ?? {};
    if (batchId !== undefined) {
      if (typeof batchId !== "string" || !mongoose.Types.ObjectId.isValid(batchId)) {
        return res.status(400).json({ success: false, message: "Invalid batch ID" });
      }
      query.batch = batchId;

    }
    if (date !== undefined) {
      if (typeof date !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(date)) {
        return res.status(400).json({ success: false, message: "Invalid attendance date" });
      }
      const validationDate = new Date(`${date}T00:00:00Z`);
      if (!Number.isFinite(validationDate.getTime()) || validationDate.toISOString().slice(0, 10) !== date) {
        return res.status(400).json({ success: false, message: "Invalid attendance date" });
      }
      const start = new Date(`${date}T00:00:00`);
      const end = new Date(start);
      end.setDate(end.getDate() + 1);
      query.date = { $gte: start, $lt: end };
    }

    if (req.user.role === "HOD") {
      const user = await User.findById(req.user.userId).select("role department");
      if (!user || user.role !== "HOD" || !user.department) {
        return res.status(403).json({ success: false, message: "Forbidden" });
      }
      const batches = await Batch.find({ department: user.department }).select("_id");
      const ids = batches.map((batch) => batch._id);
      if (batchId && !ids.some((id) => String(id) === batchId)) {
        return res.status(403).json({ success: false, message: "Forbidden" });
      }
      query.batch = batchId ?? { $in: ids };
    } else if (req.user.role === "TEACHER") {
      const teacher = await findTeacherProfile(req);
      if (!teacher) {
        return res.status(403).json({ success: false, message: "Forbidden" });
      }
      const subject = await Subject.findOne({
        _id: req.params.id,
        teachers: teacher._id
      }).select("departments");
      if (!subject) {
        return res.status(403).json({ success: false, message: "Forbidden" });
      }

      const authorizedDepartments = teacher.departments.filter((departmentId) =>
        subject.departments.some((subjectDepartmentId) =>
          String(subjectDepartmentId) === String(departmentId)
        )
      );
      if (authorizedDepartments.length === 0) {
        return res.status(403).json({ success: false, message: "Forbidden" });
      }
      const departments = await Department.find({
        _id: { $in: authorizedDepartments }
      }).select("departmentName");
      const batches = await Batch.find({
        department: { $in: departments.map((department) => department.departmentName) }
      }).select("_id");
      const authorizedBatchIds = batches.map((batch) => batch._id);
      if (batchId && !authorizedBatchIds.some((id) => String(id) === batchId)) {
        return res.status(403).json({ success: false, message: "Forbidden" });
      }
      query.batch = batchId ?? { $in: authorizedBatchIds };
    }

    const { items: attendance, pagination } = await paginateQuery(
      Attendance,
      query,
      populateAttendanceQuery,
      req.query
    );

    return res.status(200).json({
      success: true,
      page: pagination.page,
      limit: pagination.limit,
      total: pagination.total,
      totalPages: pagination.totalPages,
      attendance
    });
  } catch (error) {
    return respondWithError(res, error);
  }
};
