const Department = require("../models/Department");
const User = require("../models/User");
const Teacher = require("../models/Teacher");
const Batch = require("../models/Batch");
const Student = require("../models/Student");
const Subject = require("../models/Subject");
const mongoose = require("mongoose");
const { getDepartmentScope } = require("../utils/departmentScope");

// Create Department (initializes the HOD's own department document if not yet created)
exports.createDepartment = async (req, res) => {
    try {
        const {
            departmentName,
            departmentCode,
            hodName
        } = req.body ?? {};

        const creator = await User.findById(req.user.userId)
            .select("role department");
        if (!creator || creator.role !== "HOD" || !creator.department ||
            (typeof departmentName === "string" && departmentName.trim() !== creator.department)) {
            return res.status(403).json({
                success: false,
                message: "Forbidden"
            });
        }

        if (typeof departmentName !== "string" || !departmentName.trim() ||
            typeof departmentCode !== "string" || !departmentCode.trim() ||
            typeof hodName !== "string" || !hodName.trim()) {
            return res.status(400).json({
                success: false,
                message: "Department name, code, and HOD name are required"
            });
        }

        const normalizedName = departmentName.trim();
        const normalizedCode = departmentCode.trim().toUpperCase();

        const existingDepartment = await Department.findOne({
            $or: [
                { departmentName: normalizedName },
                { departmentCode: normalizedCode }
            ]
        });

        if (existingDepartment) {
            return res.status(409).json({
                success: false,
                message: "Department already exists"
            });
        }

        const department = await Department.create({
            departmentName: normalizedName,
            departmentCode: normalizedCode,
            hodName: hodName.trim()
        });

        return res.status(201).json({
            success: true,
            message: "Department created successfully",
            department
        });
    } catch (error) {
        if (error && error.code === 11000) {
            return res.status(409).json({
                success: false,
                message: "Department already exists"
            });
        }
        if (error && error.name === "ValidationError") {
            return res.status(400).json({
                success: false,
                message: "Invalid department data"
            });
        }
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

// Get All Departments
exports.getDepartments = async (req, res) => {
    try {
        const scope = await getDepartmentScope(req);
        if (!scope) {
            return res.status(403).json({
                success: false,
                message: "Forbidden"
            });
        }
        const departments = await Department.find({
            _id: { $in: scope.departmentIds }
        })
            .sort({ createdAt: -1 });

        return res.status(200).json({
            success: true,
            departments
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

// Get Single Department
exports.getDepartment = async (req, res) => {
    try {
        if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
            return res.status(400).json({
                success: false,
                message: "Invalid department ID"
            });
        }
        const scope = await getDepartmentScope(req);
        if (!scope) {
            return res.status(403).json({
                success: false,
                message: "Forbidden"
            });
        }
        if (!scope.departmentIds.some((id) => String(id) === req.params.id)) {
            return res.status(404).json({
                success: false,
                message: "Department not found"
            });
        }
        const department = await Department.findById(req.params.id);

        if (!department) {
            return res.status(404).json({
                success: false,
                message: "Department not found"
            });
        }

        return res.status(200).json({
            success: true,
            department
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

// Update Department
exports.updateDepartment = async (req, res) => {
    try {
        const body = req.body ?? {};
        const user = await User.findById(req.user.userId)
            .select("role department");
        if (!user || user.role !== "HOD" ||
            (Object.hasOwn(body, "departmentName") &&
                (typeof body.departmentName !== "string" || body.departmentName.trim() !== user.department))) {
            return res.status(403).json({
                success: false,
                message: "Department name cannot be changed by this account"
            });
        }

        const updates = {};
        if (Object.hasOwn(body, "departmentCode")) {
            if (typeof body.departmentCode !== "string" || !body.departmentCode.trim()) {
                return res.status(400).json({
                    success: false,
                    message: "Valid department code is required"
                });
            }
            updates.departmentCode = body.departmentCode.trim().toUpperCase();
        }
        if (Object.hasOwn(body, "hodName")) {
            if (typeof body.hodName !== "string" || !body.hodName.trim()) {
                return res.status(400).json({
                    success: false,
                    message: "Valid HOD name is required"
                });
            }
            updates.hodName = body.hodName.trim();
        }

        const department = await Department.findByIdAndUpdate(
            req.params.id,
            { $set: updates },
            { new: true, runValidators: true }
        );

        if (!department) {
            return res.status(404).json({
                success: false,
                message: "Department not found"
            });
        }

        return res.status(200).json({
            success: true,
            message: "Department updated successfully",
            department
        });
    } catch (error) {
        if (error && error.code === 11000) {
            return res.status(409).json({
                success: false,
                message: "Department code already exists"
            });
        }
        if (error && error.name === "ValidationError") {
            return res.status(400).json({
                success: false,
                message: "Invalid department data"
            });
        }
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

// Delete Department
exports.deleteDepartment = async (req, res) => {
    try {
        const department = await Department.findById(req.params.id);
        if (!department) {
            return res.status(404).json({
                success: false,
                message: "Department not found"
            });
        }

        const [hasBatch, hasStudent, hasTeacher, hasSubject, hasHod] = await Promise.all([
            Batch.exists({ department: department.departmentName }),
            Student.exists({ department: department.departmentName }),
            Teacher.exists({ departments: department._id }),
            Subject.exists({ departments: department._id }),
            User.exists({ role: "HOD", department: department.departmentName }),
        ]);

        if (hasBatch || hasStudent || hasTeacher || hasSubject || hasHod) {
            return res.status(409).json({
                success: false,
                message: "Cannot delete department with assigned HODs, teachers, batches, subjects, or students"
            });
        }

        await Department.findByIdAndDelete(req.params.id);

        return res.status(200).json({
            success: true,
            message: "Department deleted successfully"
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};
