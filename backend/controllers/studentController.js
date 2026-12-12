const mongoose = require("mongoose");
const Student = require("../models/Student");
const bcrypt = require("bcryptjs");
const Batch = require("../models/Batch");
const User = require("../models/User");
const Attendance = require("../models/Attendance");
const Leave = require("../models/Leave");
const Notification = require("../models/Notification");
const crypto = require("crypto");
const { runInTransaction, runCleanupWrites } = require("../utils/runTransaction");
const { hasPaginationParams, paginateQuery } = require("../utils/pagination");

const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

const buildEmailRegex = (email) => {
    const escaped = email.trim().replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    return new RegExp(`^${escaped}$`, "i");
};

exports.createStudent = async (req, res) => {
    try {
        const {
            studentName,
            registerNo,
            email,
            phoneNo,
            apaarId,
            batchId
        } = req.body ?? {};

        if (typeof studentName !== "string" || !studentName.trim()) {
            return res.status(400).json({
                success: false,
                message: "Student name is required"
            });
        }
        if (typeof registerNo !== "string" || !registerNo.trim()) {
            return res.status(400).json({
                success: false,
                message: "Register number is required"
            });
        }
        if (!email || typeof email !== "string" || !EMAIL_REGEX.test(email.trim())) {
            return res.status(400).json({
                success: false,
                message: "Valid email is required"
            });
        }
        if (!batchId || !mongoose.Types.ObjectId.isValid(batchId)) {
            return res.status(400).json({
                success: false,
                message: "Valid batch ID is required"
            });
        }

        const normalizedEmail = email.trim().toLowerCase();
        const normalizedRegisterNo = registerNo.trim();
        const normalizedName = studentName.trim();

        const [existingRegStudent, existingEmailStudent, existingUser] = await Promise.all([
            Student.findOne({ registerNo: normalizedRegisterNo }).select("_id"),
            Student.findOne({ email: buildEmailRegex(normalizedEmail) }).select("_id"),
            User.findOne({ email: normalizedEmail }).select("_id")
        ]);

        if (existingRegStudent) {
            return res.status(409).json({
                success: false,
                message: "Register number already exists"
            });
        }
        if (existingEmailStudent || existingUser) {
            return res.status(409).json({
                success: false,
                message: "An account with this email already exists"
            });
        }

        const batch = await Batch.findById(batchId);
        if (!batch) {
            return res.status(404).json({
                success: false,
                message: "Batch not found"
            });
        }

        const creator = await User.findById(req.user.userId).select("role department");
        if (!creator || creator.role !== "HOD" ||
            !creator.department || batch.department !== creator.department) {
            return res.status(403).json({
                success: false,
                message: "Forbidden"
            });
        }

        const tempPassword = crypto.randomBytes(18).toString("base64url");
        const hashedPassword = await bcrypt.hash(tempPassword, 10);

        const studentData = {
            studentName: normalizedName,
            registerNo: normalizedRegisterNo,
            email: normalizedEmail,
            password: hashedPassword,
            phoneNo: typeof phoneNo === "string" ? phoneNo.trim() : phoneNo,
            apaarId,
            batchId,
            department: batch.department
        };
        const userData = {
            name: normalizedName,
            email: normalizedEmail,
            password: hashedPassword,
            role: "STUDENT",
            phone: typeof phoneNo === "string" ? phoneNo.trim() : phoneNo,
            department: batch.department || "Computer Science",
        };

        const student = await runInTransaction(async (session) => {
            if (session) {
                const [createdStudent] = await Student.create([studentData], { session });
                await User.create([userData], { session });
                return createdStudent;
            }
            const createdStudent = await Student.create(studentData);
            try {
                await User.create(userData);
            } catch (userError) {
                try {
                    await Student.findByIdAndDelete(createdStudent._id);
                } catch (rollbackError) {
                    console.error("Student creation rollback failed", {
                        studentId: String(createdStudent._id),
                        error: rollbackError.code ?? rollbackError.name
                    });
                }
                throw userError;
            }
            return createdStudent;
        });

        const safeStudent = student.toObject();
        delete safeStudent.password;
        delete safeStudent.aadhaarEncrypted;
        delete safeStudent.apaarId;
        return res.status(201).json({
            success: true,
            message: "Student created successfully",
            tempPassword,
            student: safeStudent
        });
    } catch (error) {
        if (error && error.code === 11000) {
            const duplicateField = error.keyPattern && error.keyPattern.registerNo
                ? "Register number already exists"
                : "An account with this email already exists";
            return res.status(409).json({
                success: false,
                message: duplicateField
            });
        }
        if (error && error.name === "ValidationError") {
            return res.status(400).json({
                success: false,
                message: "Invalid student data"
            });
        }
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

exports.getStudents = async (req, res) => {
    try {
        const user = await User.findById(req.user.userId).select("role department");
        if (!user || user.role !== "HOD" || !user.department) {
            return res.status(403).json({
                success: false,
                message: "Forbidden"
            });
        }

        const filter = { department: user.department };
        const { items: students, pagination } = await paginateQuery(
            Student,
            filter,
            (query) => query
                .populate("batchId")
                .select("-password -aadhaarEncrypted -apaarId")
                .sort({ createdAt: -1 }),
            req.query,
            { optional: true }
        );

        return res.status(200).json({
            success: true,
            page: pagination.page,
            ...(hasPaginationParams(req.query) ? { limit: pagination.limit } : {}),
            total: pagination.total,
            totalPages: pagination.totalPages,
            students
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

exports.getStudent = async (req, res) => {
    try {
        const student = await Student.findById(req.params.id)
            .populate("batchId")
            .select("-password -aadhaarEncrypted -apaarId");

        if (!student) {
            return res.status(404).json({
                success: false,
                message: "Student not found"
            });
        }

        return res.status(200).json({
            success: true,
            student
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

exports.updateStudent = async (req, res) => {
    try {
        const body = req.body ?? {};
        const allowedFields = [
            "studentName",
            "registerNo",
            "email",
            "phoneNo",
            "batchId"
        ];
        const updates = Object.fromEntries(
            allowedFields
                .filter((field) => Object.hasOwn(body, field))
                .map((field) => [field, body[field]])
        );

        if (Object.hasOwn(updates, "studentName")) {
            if (typeof updates.studentName !== "string" || !updates.studentName.trim()) {
                return res.status(400).json({
                    success: false,
                    message: "Valid student name is required"
                });
            }
            updates.studentName = updates.studentName.trim();
        }
        if (Object.hasOwn(updates, "registerNo")) {
            if (typeof updates.registerNo !== "string" || !updates.registerNo.trim()) {
                return res.status(400).json({
                    success: false,
                    message: "Valid register number is required"
                });
            }
            updates.registerNo = updates.registerNo.trim();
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

        const currentStudent = await Student.findById(req.params.id);
        if (!currentStudent) {
            return res.status(404).json({
                success: false,
                message: "Student not found"
            });
        }

        const previousEmail = currentStudent.email || "";

        if (updates.registerNo && updates.registerNo !== currentStudent.registerNo) {
            const collidingReg = await Student.findOne({
                registerNo: updates.registerNo,
                _id: { $ne: currentStudent._id }
            }).select("_id");
            if (collidingReg) {
                return res.status(409).json({
                    success: false,
                    message: "Register number already exists"
                });
            }
        }

        if (updates.email && updates.email !== previousEmail.toLowerCase().trim()) {
            const [collidingStudent, collidingUser] = await Promise.all([
                Student.findOne({
                    email: buildEmailRegex(updates.email),
                    _id: { $ne: currentStudent._id }
                }).select("_id"),
                User.findOne({ email: updates.email }).select("_id email")
            ]);
            if (
                collidingStudent ||
                (collidingUser && collidingUser.email.toLowerCase().trim() !== previousEmail.toLowerCase().trim())
            ) {
                return res.status(409).json({
                    success: false,
                    message: "An account with this email already exists"
                });
            }
        }

        if (updates.batchId) {
            if (!mongoose.Types.ObjectId.isValid(updates.batchId)) {
                return res.status(400).json({
                    success: false,
                    message: "Invalid batch ID"
                });
            }
            const user = await User.findById(req.user.userId).select("role department");
            const newBatch = await Batch.findById(updates.batchId).select("department");
            if (!newBatch) {
                return res.status(404).json({
                    success: false,
                    message: "Batch not found"
                });
            }
            if (!user || user.role !== "HOD" ||
                newBatch.department !== user.department) {
                return res.status(403).json({
                    success: false,
                    message: "Forbidden"
                });
            }
            updates.department = newBatch.department;
        }

        const userUpdate = {};
        if (Object.hasOwn(updates, "studentName")) userUpdate.name = updates.studentName;
        if (Object.hasOwn(updates, "email")) userUpdate.email = updates.email;
        if (Object.hasOwn(updates, "phoneNo")) userUpdate.phone = updates.phoneNo;

        const student = await runInTransaction(async (session) => {
            const opts = session
                ? { new: true, runValidators: true, session }
                : { new: true, runValidators: true };

            const updatedStudent = await Student.findByIdAndUpdate(
                req.params.id,
                { $set: updates },
                opts
            );
            if (!updatedStudent) return null;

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
                            const value = currentStudent[key];
                            if (value === undefined) restore.$unset[key] = 1;
                            else restore.$set[key] = value;
                        }
                        const filter = { _id: currentStudent._id, ...updates };
                        if (updatedStudent.updatedAt) filter.updatedAt = updatedStudent.updatedAt;
                        try {
                            if (!await Student.findOneAndUpdate(filter, restore)) {
                                throw new Error("Student changed before rollback");
                            }
                        } catch (rollbackError) {
                            console.error("Student update rollback failed", {
                                studentId: String(currentStudent._id),
                                error: rollbackError.code ?? rollbackError.name,
                            });
                            throw new Error("Student update could not be rolled back", { cause: rollbackError });
                        }
                    }
                    throw error;
                }
            }

            return updatedStudent;
        });

        if (!student) {
            return res.status(404).json({
                success: false,
                message: "Student not found"
            });
        }

        const safeStudent = student.toObject();
        delete safeStudent.password;
        delete safeStudent.aadhaarEncrypted;
        delete safeStudent.apaarId;
        return res.status(200).json({
            success: true,
            student: safeStudent
        });
    } catch (error) {
        if (error && error.code === 11000) {
            const duplicateField = error.keyPattern && error.keyPattern.registerNo
                ? "Register number already exists"
                : "An account with this email already exists";
            return res.status(409).json({
                success: false,
                message: duplicateField
            });
        }
        if (error && error.name === "ValidationError") {
            return res.status(400).json({
                success: false,
                message: "Invalid student data"
            });
        }
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

exports.deleteStudent = async (req, res) => {
    try {
        const deleted = await runInTransaction(async (session) => {
            const opts = session ? { session } : {};
            const student = await Student.findById(req.params.id, "email", opts);
            if (!student) return null;

            const cleanupTasks = [
                ...(student.email
                    ? [() => User.findOneAndDelete({ email: buildEmailRegex(student.email) }, opts)]
                    : []),
                () => Attendance.deleteMany({ student: student._id }, opts),
                () => Leave.deleteMany({ applicantType: "STUDENT", applicantId: student._id }, opts),
                () => Notification.deleteMany({ recipientRole: "STUDENT", recipientId: student._id }, opts),
            ];
            await runCleanupWrites(session, cleanupTasks);

            return Student.findByIdAndDelete(req.params.id, opts);
        });

        if (!deleted) {
            return res.status(404).json({
                success: false,
                message: "Student not found"
            });
        }

        return res.status(200).json({
            success: true,
            message: "Student deleted"
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};
