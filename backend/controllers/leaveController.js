const Leave = require("../models/Leave");
const Notification = require("../models/Notification");
const Department = require("../models/Department");
const Batch = require("../models/Batch");
const User = require("../models/User");
const Student = require("../models/Student");
const Teacher = require("../models/Teacher");

const findProfileByEmail = async (Model, email, select) => {
    const escapedEmail = email.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    return Model.findOne({ email: new RegExp(`^${escapedEmail}$`, "i") }).select(select);
};

const notifyDepartmentHods = async (departmentName, title, message) => {
    if (!departmentName) return;
    const hods = await User.find({
        role: "HOD",
        department: departmentName,
        isActive: true
    }).select("_id");
    if (!hods.length) return;
    await Notification.insertMany(
        hods.map((hod) => ({
            recipientId: hod._id,
            recipientRole: "HOD",
            title,
            message
        }))
    );
};

const resolveApplicantDepartment = async (leave) => {
    if (leave.applicantType === "STUDENT") {
        const student = await Student.findById(leave.applicantId).select("department studentName");
        return student ? { departmentName: student.department, applicantName: student.studentName } : null;
    }
    if (leave.applicantType === "TEACHER") {
        const teacher = await Teacher.findById(leave.applicantId).select("departments teacherName");
        if (!teacher) return null;
        const dept = teacher.departments && teacher.departments.length
            ? await Department.findById(teacher.departments[0]).select("departmentName")
            : null;
        return {
            departmentName: dept ? dept.departmentName : null,
            applicantName: teacher.teacherName
        };
    }
    return null;
};

// Apply Leave
exports.applyLeave = async (req, res) => {
    try {
        const { reason, fromDate, toDate } = req.body;
        const start = new Date(fromDate);
        const end = new Date(toDate);
        if (!reason || !String(reason).trim() || !Number.isFinite(start.getTime()) ||
            !Number.isFinite(end.getTime()) || start > end) {
            return res.status(400).json({
                success: false,
                message: "Valid reason, fromDate, and toDate are required"
            });
        }

        const user = await User.findById(req.user.userId).select("email role department");
        const Profile = req.user.role === "STUDENT" ? Student : Teacher;
        const profile = user && user.role === req.user.role
            ? await findProfileByEmail(
                Profile,
                user.email,
                req.user.role === "STUDENT" ? "_id studentName batchId department" : "_id teacherName departments"
            )
            : null;
        if (!profile) {
            return res.status(403).json({
                success: false,
                message: "Forbidden"
            });
        }

        const leave = await Leave.create({
            applicantId: profile._id,
            applicantType: req.user.role,
            reason: String(reason).trim(),
            fromDate: start,
            toDate: end
        });

        const dateRange = `${start.toISOString().slice(0, 10)} to ${end.toISOString().slice(0, 10)}`;

        if (req.user.role === "STUDENT") {
            const batch = profile.batchId
                ? await Batch.findById(profile.batchId).select("classTeacher batchName")
                : null;
            if (batch && batch.classTeacher) {
                await Notification.create({
                    recipientId: batch.classTeacher,
                    recipientRole: "TEACHER",
                    title: "Leave Request",
                    message: `${profile.studentName} applied for leave (${dateRange}): ${leave.reason}`
                });
            }
            await notifyDepartmentHods(
                profile.department || user.department,
                "Student Leave Request",
                `${profile.studentName} applied for leave (${dateRange}): ${leave.reason}`
            );
        } else {
            await notifyDepartmentHods(
                user.department,
                "Teacher Leave Request",
                `${profile.teacherName} applied for leave (${dateRange}): ${leave.reason}`
            );
        }

        res.status(201).json({
            success: true,
            message: "Leave applied successfully",
            leave
        });
    } catch (error) {
        res.status(500).json({
            success: false,
            message: "Unable to apply for leave"
        });
    }
};

// Get All Leaves
exports.getLeaves = async (req, res) => {
    try {
        let filter = {};
        const user = await User.findById(req.user.userId)
            .select("email role department");
        if (!user || user.role !== req.user.role) {
            return res.status(403).json({
                success: false,
                message: "Forbidden"
            });
        }
        if (req.user.role === "HOD") {
            const department = await Department.findOne({
                departmentName: user.department
            }).select("_id");
            if (!department) {
                return res.status(403).json({
                    success: false,
                    message: "Forbidden"
                });
            }
            const [studentIds, teacherIds] = await Promise.all([
                Student.find({ department: user.department }).distinct("_id"),
                Teacher.find({ departments: department._id }).distinct("_id")
            ]);
            filter = {
                $or: [
                    { applicantType: "STUDENT", applicantId: { $in: studentIds } },
                    { applicantType: "TEACHER", applicantId: { $in: teacherIds } }
                ]
            };
        } else if (req.user.role === "TEACHER") {
            const profile = await findProfileByEmail(Teacher, user.email, "_id");
            if (!profile) {
                return res.status(403).json({
                    success: false,
                    message: "Forbidden"
                });
            }
            const assignedBatchIds = await Batch.find({
                classTeacher: profile._id,
                isActive: true
            }).distinct("_id");
            const assignedStudentIds = assignedBatchIds.length > 0
                ? await Student.find({ batchId: { $in: assignedBatchIds } }).distinct("_id")
                : [];
            filter = assignedStudentIds.length > 0
                ? {
                    $or: [
                        { applicantId: profile._id },
                        { applicantType: "STUDENT", applicantId: { $in: assignedStudentIds } }
                    ]
                }
                : { applicantId: profile._id };
        } else {
            const profile = await findProfileByEmail(Student, user.email, "_id");
            if (!profile) {
                return res.status(403).json({
                    success: false,
                    message: "Forbidden"
                });
            }
            filter = { applicantId: profile._id };
        }

        const leaves = await Leave.find(filter).sort({ createdAt: -1 });

        const studentApplicantIds = leaves
            .filter((l) => l.applicantType === "STUDENT")
            .map((l) => l.applicantId);
        const teacherApplicantIds = leaves
            .filter((l) => l.applicantType === "TEACHER")
            .map((l) => l.applicantId);

        const [students, teachers] = await Promise.all([
            studentApplicantIds.length
                ? Student.find({ _id: { $in: studentApplicantIds } }).select("studentName registerNo")
                : [],
            teacherApplicantIds.length
                ? Teacher.find({ _id: { $in: teacherApplicantIds } }).select("teacherName employeeId")
                : []
        ]);

        const studentMap = new Map(students.map((s) => [String(s._id), s]));
        const teacherMap = new Map(teachers.map((t) => [String(t._id), t]));

        const enrichedLeaves = leaves.map((leaveDoc) => {
            const obj = typeof leaveDoc.toObject === "function" ? leaveDoc.toObject() : { ...leaveDoc };
            if (obj.applicantType === "STUDENT") {
                const s = studentMap.get(String(obj.applicantId));
                if (s) {
                    obj.applicantName = s.studentName;
                    obj.registerNo = s.registerNo;
                }
            } else if (obj.applicantType === "TEACHER") {
                const t = teacherMap.get(String(obj.applicantId));
                if (t) {
                    obj.applicantName = t.teacherName;
                    obj.employeeId = t.employeeId;
                }
            }
            return obj;
        });

        res.status(200).json({
            success: true,
            leaves: enrichedLeaves
        });
    } catch (error) {
        res.status(500).json({
            success: false,
            message: "Unable to retrieve leave requests"
        });
    }
};

// Teacher Recommendation
exports.recommendLeave = async (req, res) => {
    try {
        const leave = await Leave.findById(req.params.id);
        if (!leave) {
            return res.status(404).json({
                success: false,
                message: "Leave not found"
            });
        }
        if (leave.status !== "PENDING_TEACHER") {
            return res.status(400).json({
                success: false,
                message: "Only pending teacher leaves can be recommended"
            });
        }

        leave.teacherApproval = true;
        leave.status = "PENDING_HOD";
        await leave.save();

        await Notification.create({
            recipientId: leave.applicantId,
            recipientRole: leave.applicantType,
            title: "Leave Recommended",
            message: "Your leave request has been recommended to HOD."
        });

        const applicantInfo = await resolveApplicantDepartment(leave);
        if (applicantInfo && applicantInfo.departmentName) {
            await notifyDepartmentHods(
                applicantInfo.departmentName,
                "Leave Recommended for Approval",
                `${applicantInfo.applicantName || "A student"}'s leave request has been recommended by the Class Teacher.`
            );
        }

        res.status(200).json({
            success: true,
            message: "Leave recommended to HOD",
            leave
        });
    } catch (error) {
        res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

// HOD Approval
exports.approveLeave = async (req, res) => {
    try {
        const leave = await Leave.findById(req.params.id);
        if (!leave) {
            return res.status(404).json({
                success: false,
                message: "Leave not found"
            });
        }

        leave.hodApproval = true;
        leave.status = "APPROVED";
        leave.approvedBy = req.user.userId;
        await leave.save();

        await Notification.create({
            recipientId: leave.applicantId,
            recipientRole: leave.applicantType,
            title: "Leave Approved",
            message: "Your leave request has been approved by HOD."
        });

        res.status(200).json({
            success: true,
            message: "Leave approved",
            leave
        });
    } catch (error) {
        res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

// Reject Leave
exports.rejectLeave = async (req, res) => {
    try {
        const leave = await Leave.findById(req.params.id);
        if (!leave) {
            return res.status(404).json({
                success: false,
                message: "Leave not found"
            });
        }

        leave.status = "REJECTED";
        leave.approvedBy = req.user.userId;
        await leave.save();

        await Notification.create({
            recipientId: leave.applicantId,
            recipientRole: leave.applicantType,
            title: "Leave Rejected",
            message: "Your leave request has been rejected by HOD."
        });

        res.status(200).json({
            success: true,
            message: "Leave rejected",
            leave
        });
    } catch (error) {
        res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};
