const mongoose = require("mongoose");
const Batch = require("../models/Batch");
const Teacher = require("../models/Teacher");
const Department = require("../models/Department");
const User = require("../models/User");
const Student = require("../models/Student");
const { getDepartmentScope } = require("../utils/departmentScope");
const { paginateQuery } = require("../utils/pagination");

const isClassTeacherConflict = require("../utils/classTeacherConflict");

const classTeacherConflict = "Teacher is already assigned to an active class";

const validateDepartmentTeacher = async (teacherId, departmentName) => {
    if (!mongoose.Types.ObjectId.isValid(teacherId)) {
        return { status: 400, message: "Invalid teacher ID" };
    }
    const [teacher, department] = await Promise.all([
        Teacher.findOne({ _id: teacherId, isActive: true }).select("_id departments"),
        Department.findOne({ departmentName }).select("_id"),
    ]);
    if (!teacher) {
        return { status: 404, message: "Teacher not found" };
    }
    if (!department || !(teacher.departments || []).some((d) => String(d) === String(department._id))) {
        return { status: 403, message: "Teacher does not belong to this department" };
    }
    return { teacher };
};

const hasOtherActiveClass = async (teacherId, batchId) => {
    const assignedBatch = await Batch.findOne({ classTeacher: teacherId, isActive: true }).select("_id");
    return assignedBatch && String(assignedBatch._id) !== String(batchId);
};

exports.createBatch = async (req, res) => {
    try {
        const {
            batchName,
            department,
            startYear,
            endYear,
            classTeacher
        } = req.body ?? {};

        const creator = await User.findById(req.user.userId)
            .select("role department");
        if (!creator || creator.role !== "HOD" ||
            creator.department !== department) {
            return res.status(403).json({
                success: false,
                message: "Forbidden"
            });
        }

        const normalizedBatchName = typeof batchName === "string" ? batchName.trim() : "";
        if (!normalizedBatchName || !startYear || !endYear) {
            return res.status(400).json({
                success: false,
                message: "Batch name, start year, and end year are required"
            });
        }

        const existingBatch = await Batch.findOne({
            batchName: normalizedBatchName,
            department
        });

        if (existingBatch) {
            return res.status(409).json({
                success: false,
                message: "Batch already exists in this department"
            });
        }

        let resolvedClassTeacher = null;
        if (classTeacher) {
            const check = await validateDepartmentTeacher(classTeacher, department);
            if (check.status) {
                return res.status(check.status).json({
                    success: false,
                    message: check.message
                });
            }
            resolvedClassTeacher = check.teacher._id;
            if (await hasOtherActiveClass(resolvedClassTeacher)) {
                return res.status(409).json({ success: false, message: classTeacherConflict });
            }
        }

        const batch = await Batch.create({
            batchName: normalizedBatchName,
            department,
            startYear,
            endYear,
            classTeacher: resolvedClassTeacher
        });

        return res.status(201).json({
            success: true,
            batch
        });
    } catch (error) {
        if (error && error.code === 11000) {
            return res.status(409).json({
                success: false,
                message: isClassTeacherConflict(error)
                    ? classTeacherConflict
                    : "Batch already exists in this department"
            });
        }
        if (error && error.name === "ValidationError") {
            return res.status(400).json({
                success: false,
                message: "Invalid batch data"
            });
        }
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

exports.getBatches = async (req, res) => {
    try {
        const scope = await getDepartmentScope(req);
        if (!scope) {
            return res.status(403).json({
                success: false,
                message: "Forbidden"
            });
        }
        const filter = scope.batchIds
            ? { _id: { $in: scope.batchIds } }
            : { department: { $in: scope.departmentNames } };

        const { items: batches, pagination } = await paginateQuery(
            Batch,
            filter,
            (query) => query
                .populate({ path: "classTeacher", select: "teacherName" })
                .sort({ startYear: -1, _id: 1 }),
            req.query
        );

        return res.status(200).json({
            success: true,
            page: pagination.page,
            limit: pagination.limit,
            total: pagination.total,
            totalPages: pagination.totalPages,
            batches
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

exports.getBatchStudents = async (req, res) => {
    try {
        const batchId = req.batchRosterScope?.batchId || req.params.id;
        const batch = await Batch.findById(batchId).select("_id department");
        if (!batch) {
            return res.status(404).json({
                success: false,
                message: "Batch not found"
            });
        }

        const { items: students, pagination } = await paginateQuery(
            Student,
            { batchId: batch._id, department: batch.department },
            (query) => query
                .select("studentName registerNo avatar batchId")
                .populate({ path: "batchId", select: "batchName" })
                .sort({ studentName: 1, _id: 1 }),
            req.query
        );

        return res.status(200).json({
            success: true,
            students,
            ...pagination
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Unable to retrieve batch students"
        });
    }
};

exports.assignClassTeacher = async (req, res) => {
    try {
        const body = req.body ?? {};
        const teacherId = body.teacherId || body.classTeacher;
        if (!teacherId) {
            return res.status(400).json({
                success: false,
                message: "Teacher ID is required"
            });
        }

        const user = await User.findById(req.user.userId).select("role department");
        const batch = await Batch.findById(req.params.id);
        if (!batch) {
            return res.status(404).json({
                success: false,
                message: "Batch not found"
            });
        }
        if (!user || user.role !== "HOD" ||
            !user.department || batch.department !== user.department) {
            return res.status(403).json({
                success: false,
                message: "Forbidden"
            });
        }

        const check = await validateDepartmentTeacher(teacherId, batch.department);
        if (check.status) {
            return res.status(check.status).json({
                success: false,
                message: check.message
            });
        }

        if (batch.isActive && await hasOtherActiveClass(check.teacher._id, batch._id)) {
            return res.status(409).json({ success: false, message: classTeacherConflict });
        }

        batch.classTeacher = check.teacher._id;
        await batch.save();

        return res.status(200).json({
            success: true,
            message: "Class teacher assigned successfully",
            batch
        });
    } catch (error) {
        if (isClassTeacherConflict(error)) {
            return res.status(409).json({ success: false, message: classTeacherConflict });
        }
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

exports.promoteBatch = async (req, res) => {
    try {
        const user = await User.findById(req.user.userId)
            .select("role department");
        const batch = await Batch.findById(req.params.id);

        if (!batch) {
            return res.status(404).json({
                success: false,
                message: "Batch not found"
            });
        }
        if (!user || user.role !== "HOD" ||
            !user.department || batch.department !== user.department) {
            return res.status(403).json({
                success: false,
                message: "Forbidden"
            });
        }

        if (batch.currentSemester >= 6) {
            return res.status(400).json({
                success: false,
                message: "Batch already completed"
            });
        }

        batch.currentSemester += 1;
        await batch.save();

        return res.status(200).json({
            success: true,
            message: "Semester promoted",
            batch
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};
