const Subject = require("../models/Subject");
const User = require("../models/User");
const Department = require("../models/Department");
const Teacher = require("../models/Teacher");
const Attendance = require("../models/Attendance");
const Timetable = require("../models/Timetable");
const { getDepartmentScope } = require("../utils/departmentScope");
const { runInTransaction } = require("../utils/runTransaction");
const { paginateQuery } = require("../utils/pagination");
const mongoose = require("mongoose");

const validateHodSubjectAssignments = async (req, departments, teachers) => {
    const user = await User.findById(req.user.userId)
        .select("role department");
    const department = user && user.role === "HOD" && user.department
        ? await Department.findOne({ departmentName: user.department }).select("_id")
        : null;
    if (!department || !Array.isArray(departments) ||
        !departments.some((id) => String(id) === String(department._id)) ||
        departments.some((id) => String(id) !== String(department._id))) {
        return false;
    }
    if (teachers && teachers.length > 0) {
        const teacherCount = await Teacher.countDocuments({
            _id: { $in: teachers },
            departments: department._id
        });
        if (teacherCount !== teachers.length) return false;
    }
    return true;
};

// Create Subject
exports.createSubject = async (req, res) => {
    try {
        const {
            subjectName,
            subjectCode,
            departments,
            teachers,
            semester,
            credits
        } = req.body ?? {};

        if (!await validateHodSubjectAssignments(req, departments, teachers)) {
            return res.status(403).json({
                success: false,
                message: "Forbidden"
            });
        }

        if (typeof subjectName !== "string" || !subjectName.trim() ||
            typeof subjectCode !== "string" || !subjectCode.trim()) {
            return res.status(400).json({
                success: false,
                message: "Subject name and code are required"
            });
        }

        const normalizedCode = subjectCode.trim().toUpperCase();
        const existingSubject = await Subject.findOne({
            subjectCode: normalizedCode
        });

        if (existingSubject) {
            return res.status(409).json({
                success: false,
                message: "Subject code already exists"
            });
        }

        const subject = await Subject.create({
            subjectName: subjectName.trim(),
            subjectCode: normalizedCode,
            departments,
            teachers,
            semester,
            credits
        });

        return res.status(201).json({
            success: true,
            message: "Subject created successfully",
            subject
        });
    } catch (error) {
        if (error && error.code === 11000) {
            return res.status(409).json({
                success: false,
                message: "Subject code already exists"
            });
        }
        if (error && (error.name === "ValidationError" || error.name === "CastError")) {
            return res.status(400).json({
                success: false,
                message: "Invalid subject data"
            });
        }
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

// Get All Subjects
exports.getSubjects = async (req, res) => {
    try {
        const scope = await getDepartmentScope(req);
        if (!scope) {
            return res.status(403).json({
                success: false,
                message: "Forbidden"
            });
        }
        const filter = { departments: { $in: scope.departmentIds } };
        if (scope.teacherId) filter.teachers = scope.teacherId;

        const { items: subjects, pagination } = await paginateQuery(
            Subject,
            filter,
            (query) => query
                .populate("departments")
                .populate({
                    path: "teachers",
                    select: "teacherName avatar"
                })
                .sort({ createdAt: -1 }),
            req.query
        );

        return res.status(200).json({
            success: true,
            page: pagination.page,
            limit: pagination.limit,
            total: pagination.total,
            totalPages: pagination.totalPages,
            subjects
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

// Get Single Subject
exports.getSubject = async (req, res) => {
    try {
        if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
            return res.status(400).json({
                success: false,
                message: "Invalid subject ID"
            });
        }
        const scope = await getDepartmentScope(req);
        if (!scope) {
            return res.status(403).json({
                success: false,
                message: "Forbidden"
            });
        }
        const filter = {
            _id: req.params.id,
            departments: { $in: scope.departmentIds }
        };
        if (scope.teacherId) filter.teachers = scope.teacherId;
        const subject = await Subject.findOne(filter)
            .populate("departments")
            .populate({
                path: "teachers",
                select: "teacherName avatar"
            });

        if (!subject) {
            return res.status(404).json({
                success: false,
                message: "Subject not found"
            });
        }

        return res.status(200).json({
            success: true,
            subject
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

// Update Subject
exports.updateSubject = async (req, res) => {
    try {
        const body = req.body ?? {};
        if (Object.hasOwn(body, "departments") ||
            Object.hasOwn(body, "teachers")) {
            const current = await Subject.findById(req.params.id)
                .select("departments teachers");
            if (!current) {
                return res.status(404).json({
                    success: false,
                    message: "Subject not found"
                });
            }
            const departments = Object.hasOwn(body, "departments")
                ? body.departments
                : current.departments;
            const teachers = Object.hasOwn(body, "teachers")
                ? body.teachers
                : current.teachers;
            if (!await validateHodSubjectAssignments(req, departments, teachers)) {
                return res.status(403).json({
                    success: false,
                    message: "Forbidden"
                });
            }
        }

        const subject = await Subject.findByIdAndUpdate(
            req.params.id,
            {
                $set: Object.fromEntries(
                    ["subjectName", "subjectCode", "departments", "teachers", "semester", "credits"]
                        .filter((field) => Object.hasOwn(body, field))
                        .map((field) => [field, body[field]])
                )
            },
            { new: true, runValidators: true }
        )
            .populate("departments")
            .populate({
                path: "teachers",
                select: "teacherName avatar"
            });

        if (!subject) {
            return res.status(404).json({
                success: false,
                message: "Subject not found"
            });
        }

        return res.status(200).json({
            success: true,
            message: "Subject updated successfully",
            subject
        });
    } catch (error) {
        if (error && error.code === 11000) {
            return res.status(409).json({
                success: false,
                message: "Subject code already exists"
            });
        }
        if (error && (error.name === "ValidationError" || error.name === "CastError")) {
            return res.status(400).json({
                success: false,
                message: "Invalid subject data"
            });
        }
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

// Delete Subject
exports.deleteSubject = async (req, res) => {
    try {
        const subject = await runInTransaction(async (session) => {
            const opts = session ? { session } : {};
            const attendanceCount = await Attendance.countDocuments(
                { subject: req.params.id },
                opts
            );
            if (attendanceCount > 0) return { hasAttendance: true };

            if (!await Subject.findById(req.params.id, "_id", opts)) {
                return { notFound: true };
            }

            await Timetable.deleteMany({ subject: req.params.id }, opts);
            const deletedSubject = await Subject.findByIdAndDelete(req.params.id, opts);
            return deletedSubject ? { subject: deletedSubject } : { notFound: true };
        });

        if (subject.notFound) {
            return res.status(404).json({
                success: false,
                message: "Subject not found"
            });
        }
        if (subject.hasAttendance) {
            return res.status(409).json({
                success: false,
                message: "Cannot delete a subject with attendance records"
            });
        }

        return res.status(200).json({
            success: true,
            message: "Subject deleted successfully"
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};
