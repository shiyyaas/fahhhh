const mongoose = require("mongoose");
const Batch = require("../models/Batch");
const Teacher = require("../models/Teacher");
const Department = require("../models/Department");
const User = require("../models/User");
const { getDepartmentScope } = require("../utils/departmentScope");

const validateDepartmentTeacher = async (teacherId, departmentName) => {
    if (!mongoose.Types.ObjectId.isValid(teacherId)) {
        return { status: 400, message: "Invalid teacher ID" };
    }
    const [teacher, department] = await Promise.all([
        Teacher.findById(teacherId).select("_id teacherName departments isActive"),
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

exports.createBatch = async (req, res) => {
    try {
        const {
            batchName,
            department,
            startYear,
            endYear,
            classTeacher
        } = req.body;
        const creator = await User.findById(req.user.userId)
            .select("role department");
        if (!creator || creator.role !== "HOD" ||
            creator.department !== department) {
            return res.status(403).json({
                success: false,
                message: "Forbidden"
            });
        }

        const existingBatch =
            await Batch.findOne({ batchName });

        if (existingBatch) {
            return res.status(400).json({
                success: false,
                message: "Batch already exists"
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
        }

        const batch = await Batch.create({
            batchName,
            department,
            startYear,
            endYear,
            classTeacher: resolvedClassTeacher
        });

        res.status(201).json({
            success: true,
            batch
        });

    } catch (error) {
        res.status(500).json({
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
        const batches =
            await Batch.find(filter)
                .populate({ path: "classTeacher", select: "teacherName employeeId email" })
                .sort({ startYear: -1 });

        res.status(200).json({
            success: true,
            batches
        });

    } catch (error) {
        res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

exports.assignClassTeacher = async (req, res) => {
    try {
        const teacherId = req.body.teacherId || req.body.classTeacher;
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

        batch.classTeacher = check.teacher._id;
        await batch.save();

        res.status(200).json({
            success: true,
            message: "Class teacher assigned successfully",
            batch
        });
    } catch (error) {
        res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

exports.promoteBatch = async (req, res) => {
    try {
        const user = await User.findById(req.user.userId)
            .select("role department");
        const batch = await Batch.findById(
            req.params.id
        );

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

        res.status(200).json({
            success: true,
            message: "Semester promoted",
            batch
        });

    } catch (error) {
        res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};
