const Student = require("../models/Student");
const Teacher = require("../models/Teacher");
const Department = require("../models/Department");
const Subject = require("../models/Subject");
const Batch = require("../models/Batch");
const Attendance = require("../models/Attendance");
const User = require("../models/User");
const Timetable = require("../models/Timetable");
const {
    attendancePercentage,
    formatAttendancePercentage
} = require("../utils/attendanceCalculations");
const { computeAttendanceStats } = require("../utils/attendanceStats");

// HOD Dashboard
exports.getHodDashboard = async (req, res) => {
    try {
        const user = await User.findById(req.user.userId)
            .select("role department");
        const department = user && user.role === "HOD" && user.department
            ? await Department.findOne({ departmentName: user.department }).select("_id")
            : null;
        if (!department) {
            return res.status(403).json({
                success: false,
                message: "Forbidden"
            });
        }

        const [
            totalStudents,
            totalTeachers,
            totalSubjects,
            totalBatches,
            students
        ] = await Promise.all([
            Student.countDocuments({ department: user.department }),
            Teacher.countDocuments({ departments: department._id }),
            Subject.countDocuments({ departments: department._id }),
            Batch.countDocuments({ department: user.department }),
            Student.find({ department: user.department }).select("_id")
        ]);

        const statsMap = await computeAttendanceStats(
            Attendance,
            students.map((s) => s._id)
        );
        const latePolicy = process.env.LATE_AS || "present";
        let totalDefaulters = 0;

        for (const student of students) {
            const s = statsMap[String(student._id)] || {
                totalClasses: 0,
                presentClasses: 0,
                lateClasses: 0,
                absentClasses: 0
            };
            const totalClasses = s.totalClasses || (s.presentClasses + s.lateClasses + s.absentClasses);
            const percentage = attendancePercentage(
                s.presentClasses,
                s.lateClasses,
                totalClasses,
                latePolicy
            );
            if (totalClasses > 0 && percentage < 75) {
                totalDefaulters++;
            }
        }

        return res.status(200).json({
            success: true,
            dashboard: {
                totalStudents,
                totalTeachers,
                totalSubjects,
                totalBatches,
                totalDefaulters
            }
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

// Teacher Dashboard
exports.getTeacherDashboard = async (req, res) => {
    try {
        const teacherId = req.params.teacherId;
        const teacher = await Teacher.findById(teacherId);

        if (!teacher) {
            return res.status(404).json({
                success: false,
                message: "Teacher not found"
            });
        }

        const [subjectsAssigned, timetableEntries, departments] = await Promise.all([
            Subject.countDocuments({ teachers: teacher._id }),
            Timetable.countDocuments({ teacher: teacherId }),
            Department.find({ _id: { $in: teacher.departments } }).select("departmentName")
        ]);

        const departmentNames = departments.map((department) => department.departmentName);
        const totalStudents = departmentNames.length
            ? await Student.countDocuments({
                department: { $in: departmentNames }
            })
            : 0;

        return res.status(200).json({
            success: true,
            dashboard: {
                teacherName: teacher.teacherName,
                subjectsAssigned,
                timetableEntries,
                totalStudents
            }
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

// Student Dashboard
exports.getStudentDashboard = async (req, res) => {
    try {
        const studentId = req.params.studentId;
        const student = await Student.findById(studentId).populate("batchId");

        if (!student) {
            return res.status(404).json({
                success: false,
                message: "Student not found"
            });
        }

        const statsMap = await computeAttendanceStats(
            Attendance,
            [student._id]
        );
        const s = statsMap[String(student._id)] || {
            totalClasses: 0,
            presentClasses: 0,
            lateClasses: 0,
            absentClasses: 0
        };
        const totalClasses = s.totalClasses || (s.presentClasses + s.lateClasses + s.absentClasses);

        const attendancePercentageValue = formatAttendancePercentage(
            s.presentClasses,
            s.lateClasses,
            totalClasses,
            process.env.LATE_AS || "present"
        );

        return res.status(200).json({
            success: true,
            dashboard: {
                studentName: student.studentName,
                registerNo: student.registerNo,
                batch: student.batchId ? student.batchId.batchName : null,
                currentSemester: student.batchId ? student.batchId.currentSemester : null,
                presentClasses: s.presentClasses,
                lateClasses: s.lateClasses,
                absentClasses: s.absentClasses,
                attendancePercentage: attendancePercentageValue
            }
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};
