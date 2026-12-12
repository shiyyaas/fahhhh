const mongoose = require("mongoose");
const Teacher = require("../models/Teacher");
const Department = require("../models/Department");
const User = require("../models/User");
const Subject = require("../models/Subject");
const Batch = require("../models/Batch");
const Timetable = require("../models/Timetable");
const Leave = require("../models/Leave");
const Notification = require("../models/Notification");
const bcrypt = require("bcryptjs");
const crypto = require("crypto");
const { runInTransaction, runCleanupWrites } = require("../utils/runTransaction");
const { paginateQuery } = require("../utils/pagination");

const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

const buildEmailRegex = (email) => {
    const escaped = email.trim().replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    return new RegExp(`^${escaped}$`, "i");
};

// Create Teacher
exports.createTeacher = async (req, res) => {
    try {
        const {
            teacherName,
            employeeId,
            email,
            phoneNo,
            departments
        } = req.body ?? {};

        const creator = await User.findById(req.user.userId)
            .select("role department");
        const ownDepartment = creator && creator.role === "HOD" && creator.department
            ? await Department.findOne({ departmentName: creator.department }).select("_id")
            : null;

        if (typeof teacherName !== "string" || !teacherName.trim()) {
            return res.status(400).json({
                success: false,
                message: "Teacher name is required"
            });
        }
        if (typeof employeeId !== "string" || !employeeId.trim()) {
            return res.status(400).json({
                success: false,
                message: "Employee ID is required"
            });
        }
        if (!email || typeof email !== "string" || !EMAIL_REGEX.test(email.trim())) {
            return res.status(400).json({
                success: false,
                message: "Valid email is required"
            });
        }

        const normalizedEmail = email.trim().toLowerCase();
        const normalizedEmployeeId = employeeId.trim();
        const normalizedName = teacherName.trim();

        const [existingEmailTeacher, existingEmployeeTeacher, existingUser] = await Promise.all([
            Teacher.findOne({ email: buildEmailRegex(normalizedEmail) }).select("_id"),
            Teacher.findOne({ employeeId: normalizedEmployeeId }).select("_id"),
            User.findOne({ email: normalizedEmail }).select("_id")
        ]);

        if (existingEmployeeTeacher) {
            return res.status(409).json({
                success: false,
                message: "Employee ID already exists"
            });
        }
        if (existingEmailTeacher || existingUser) {
            return res.status(409).json({
                success: false,
                message: "An account with this email already exists"
            });
        }

        if (!Array.isArray(departments) || departments.length === 0) {
            return res.status(400).json({
                success: false,
                message: "At least one department is required"
            });
        }
        if (departments.some((id) => !mongoose.Types.ObjectId.isValid(id))) {
            return res.status(400).json({
                success: false,
                message: "Invalid department ID"
            });
        }
        if (!ownDepartment ||
            departments.some((id) => String(id) !== String(ownDepartment._id))) {
            return res.status(403).json({
                success: false,
                message: "Forbidden"
            });
        }

        const departmentCount = await Department.countDocuments({
            _id: { $in: departments }
        });

        if (departmentCount !== departments.length) {
            return res.status(404).json({
                success: false,
                message: "One or more departments not found"
            });
        }

        const tempPassword = crypto.randomBytes(18).toString("base64url");
        const hashedPassword = await bcrypt.hash(tempPassword, 10);

        const teacherData = {
            teacherName: normalizedName,
            employeeId: normalizedEmployeeId,
            email: normalizedEmail,
            password: hashedPassword,
            phoneNo: typeof phoneNo === "string" ? phoneNo.trim() : phoneNo,
            departments
        };
        const userData = {
            name: normalizedName,
            email: normalizedEmail,
            password: hashedPassword,
            role: "TEACHER",
            phone: typeof phoneNo === "string" ? phoneNo.trim() : phoneNo,
            department: creator.department,
        };

        const teacher = await runInTransaction(async (session) => {
            if (session) {
                const [createdTeacher] = await Teacher.create([teacherData], { session });
                await User.create([userData], { session });
                return createdTeacher;
            }
            const createdTeacher = await Teacher.create(teacherData);
            try {
                await User.create(userData);
            } catch (userError) {
                await Teacher.findByIdAndDelete(createdTeacher._id).catch(() => {});
                throw userError;
            }
            return createdTeacher;
        });

        const safeTeacher = teacher.toObject();
        delete safeTeacher.password;
        return res.status(201).json({
            success: true,
            message: "Teacher created successfully",
            tempPassword,
            teacher: safeTeacher
        });
    } catch (error) {
        if (error && error.code === 11000) {
            const duplicateField = error.keyPattern && error.keyPattern.employeeId
                ? "Employee ID already exists"
                : "An account with this email already exists";
            return res.status(409).json({
                success: false,
                message: duplicateField
            });
        }
        if (error && error.name === "ValidationError") {
            return res.status(400).json({
                success: false,
                message: "Invalid teacher data"
            });
        }
        return res.status(500).json({
            success: false,
            message: "Unable to create teacher"
        });
    }
};

// Get All Teachers
exports.getTeachers = async (req, res) => {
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

        const filter = { departments: department._id };
        const { items: teachers, pagination } = await paginateQuery(
            Teacher,
            filter,
            (query) => query
                .populate("departments")
                .select("-password")
                .sort({ createdAt: -1 })
                .lean(),
            req.query
        );

        const teacherIds = teachers.map((t) => t._id);
        const subjects = teacherIds.length > 0
            ? await Subject.find({ teachers: { $in: teacherIds }, isActive: true })
                .select("subjectName subjectCode teachers")
                .lean()
            : [];

        const subjectsByTeacher = new Map();
        for (const subject of subjects) {
            for (const tid of subject.teachers || []) {
                const key = String(tid);
                if (!subjectsByTeacher.has(key)) {
                    subjectsByTeacher.set(key, []);
                }
                subjectsByTeacher.get(key).push({
                    subjectName: subject.subjectName,
                    subjectCode: subject.subjectCode
                });
            }
        }

        const teachersWithSubjects = teachers.map((teacher) => ({
            ...teacher,
            subjects: subjectsByTeacher.get(String(teacher._id)) || []
        }));

        return res.status(200).json({
            success: true,
            page: pagination.page,
            limit: pagination.limit,
            total: pagination.total,
            totalPages: pagination.totalPages,
            teachers: teachersWithSubjects
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

// Get Single Teacher
exports.getTeacher = async (req, res) => {
    try {
        const teacher = await Teacher.findById(req.params.id)
            .populate("departments")
            .select("-password");

        if (!teacher) {
            return res.status(404).json({
                success: false,
                message: "Teacher not found"
            });
        }

        return res.status(200).json({
            success: true,
            teacher
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

// Update Teacher
exports.updateTeacher = async (req, res) => {
    try {
        const body = req.body ?? {};
        const allowedFields = ["teacherName", "employeeId", "email", "phoneNo", "departments"];
        const updates = Object.fromEntries(
            allowedFields
                .filter((field) => Object.hasOwn(body, field))
                .map((field) => [field, body[field]])
        );

        if (Object.hasOwn(updates, "teacherName")) {
            if (typeof updates.teacherName !== "string" || !updates.teacherName.trim()) {
                return res.status(400).json({
                    success: false,
                    message: "Valid teacher name is required"
                });
            }
            updates.teacherName = updates.teacherName.trim();
        }

        if (Object.hasOwn(updates, "employeeId")) {
            if (typeof updates.employeeId !== "string" || !updates.employeeId.trim()) {
                return res.status(400).json({
                    success: false,
                    message: "Valid employee ID is required"
                });
            }
            updates.employeeId = updates.employeeId.trim();
        }

        if (Object.hasOwn(updates, "email")) {
            if (typeof updates.email !== "string" || !EMAIL_REGEX.test(updates.email.trim())) {
                return res.status(400).json({
                    success: false,
                    message: "Valid email is required"
                });
            }
            updates.email = updates.email.trim().toLowerCase();
        }

        if (Object.hasOwn(updates, "phoneNo") && typeof updates.phoneNo === "string") {
            updates.phoneNo = updates.phoneNo.trim();
        }

        if (Object.hasOwn(updates, "departments")) {
            if (!Array.isArray(updates.departments) || updates.departments.length === 0) {
                return res.status(400).json({
                    success: false,
                    message: "At least one department is required"
                });
            }
            const user = await User.findById(req.user.userId)
                .select("role department");
            const department = user && user.role === "HOD" && user.department
                ? await Department.findOne({ departmentName: user.department }).select("_id")
                : null;
            if (!department ||
                updates.departments.some((id) => String(id) !== String(department._id))) {
                return res.status(403).json({
                    success: false,
                    message: "Forbidden"
                });
            }
        }

        const currentTeacher = await Teacher.findById(req.params.id);
        if (!currentTeacher) {
            return res.status(404).json({
                success: false,
                message: "Teacher not found"
            });
        }

        const previousEmail = currentTeacher.email || "";

        if (updates.employeeId && updates.employeeId !== currentTeacher.employeeId) {
            const collidingEmployee = await Teacher.findOne({
                employeeId: updates.employeeId,
                _id: { $ne: currentTeacher._id }
            }).select("_id");
            if (collidingEmployee) {
                return res.status(409).json({
                    success: false,
                    message: "Employee ID already exists"
                });
            }
        }

        if (updates.email && updates.email !== previousEmail.toLowerCase().trim()) {
            const [collidingTeacher, collidingUser] = await Promise.all([
                Teacher.findOne({
                    email: buildEmailRegex(updates.email),
                    _id: { $ne: currentTeacher._id }
                }).select("_id"),
                User.findOne({
                    email: updates.email
                }).select("_id email")
            ]);
            if (
                collidingTeacher ||
                (collidingUser && collidingUser.email.toLowerCase().trim() !== previousEmail.toLowerCase().trim())
            ) {
                return res.status(409).json({
                    success: false,
                    message: "An account with this email already exists"
                });
            }
        }

        const userUpdate = {};
        if (Object.hasOwn(updates, "teacherName")) userUpdate.name = updates.teacherName;
        if (Object.hasOwn(updates, "email")) userUpdate.email = updates.email;
        if (Object.hasOwn(updates, "phoneNo")) userUpdate.phone = updates.phoneNo;

        const teacher = await runInTransaction(async (session) => {
            const opts = session
                ? { new: true, runValidators: true, session }
                : { new: true, runValidators: true };

            const filter = { _id: currentTeacher._id };
            if (currentTeacher.updatedAt) filter.updatedAt = currentTeacher.updatedAt;
            const updatedTeacher = await Teacher.findOneAndUpdate(
                filter,
                { $set: updates },
                opts
            )
                .populate("departments")
                .select("-password");

            if (!updatedTeacher && await Teacher.exists({ _id: currentTeacher._id }).session(session)) {
                throw Object.assign(
                    new Error("Teacher was updated by another request"),
                    { code: "TEACHER_UPDATE_CONFLICT" }
                );
            }
            if (!updatedTeacher) return null;

            if (Object.keys(userUpdate).length > 0 && previousEmail) {
                try {
                    await User.findOneAndUpdate(
                        { email: buildEmailRegex(previousEmail) },
                        { $set: userUpdate },
                        session ? { session } : {}
                    );
                } catch (error) {
                    if (!session) {
                        const restore = { $set: {}, $unset: {} };
                        for (const key of Object.keys(updates)) {
                            const value = currentTeacher[key];
                            if (value === undefined) restore.$unset[key] = 1;
                            else restore.$set[key] = value;
                        }
                        const filter = { _id: currentTeacher._id, ...updates };
                        if (updatedTeacher.updatedAt) filter.updatedAt = updatedTeacher.updatedAt;
                        try {
                            const restored = await Teacher.findOneAndUpdate(filter, restore);
                            if (!restored) throw new Error("Teacher rollback matched no document");
                        } catch (rollbackError) {
                            console.error("Teacher update rollback failed", {
                                teacherId: String(currentTeacher._id),
                                userUpdateError: error.code ?? error.name,
                                rollbackError: rollbackError.code ?? rollbackError.name,
                                matchedNoTeacher: rollbackError.message === "Teacher rollback matched no document"
                            });
                            throw new Error("Teacher update could not be rolled back", { cause: rollbackError });
                        }
                    }
                    throw error;
                }
            }

            return updatedTeacher;
        });

        if (!teacher) {
            return res.status(404).json({
                success: false,
                message: "Teacher not found"
            });
        }

        return res.status(200).json({
            success: true,
            message: "Teacher updated successfully",
            teacher
        });
    } catch (error) {
        if (error?.code === "TEACHER_UPDATE_CONFLICT") {
            return res.status(409).json({ success: false, message: error.message });
        }
        if (error && error.code === 11000) {
            const duplicateField = error.keyPattern && error.keyPattern.employeeId
                ? "Employee ID already exists"
                : "An account with this email already exists";
            return res.status(409).json({
                success: false,
                message: duplicateField
            });
        }
        if (error && error.name === "ValidationError") {
            return res.status(400).json({
                success: false,
                message: "Invalid teacher data"
            });
        }
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

// Delete Teacher
exports.deleteTeacher = async (req, res) => {
    try {
        const deleted = await runInTransaction(async (session) => {
            const opts = session ? { session } : {};
            const teacher = await Teacher.findById(req.params.id, "email", opts);
            if (!teacher) return null;

            const cleanupTasks = [
                ...(teacher.email
                    ? [() => User.findOneAndDelete({ email: buildEmailRegex(teacher.email) }, opts)]
                    : []),
                () => Subject.updateMany(
                    { teachers: teacher._id },
                    { $pull: { teachers: teacher._id } },
                    opts
                ),
                () => Batch.updateMany(
                    { classTeacher: teacher._id },
                    { $set: { classTeacher: null } },
                    opts
                ),
                () => Timetable.deleteMany({ teacher: teacher._id }, opts),
                () => Leave.deleteMany({ applicantType: "TEACHER", applicantId: teacher._id }, opts),
                () => Notification.deleteMany({ recipientRole: "TEACHER", recipientId: teacher._id }, opts),
            ];
            await runCleanupWrites(session, cleanupTasks);

            return Teacher.findByIdAndDelete(req.params.id, opts);
        });

        if (!deleted) {
            return res.status(404).json({
                success: false,
                message: "Teacher not found"
            });
        }

        return res.status(200).json({
            success: true,
            message: "Teacher deleted successfully"
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};
