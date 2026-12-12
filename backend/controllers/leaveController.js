const Leave = require("../models/Leave");
const Notification = require("../models/Notification");
const Department = require("../models/Department");
const Batch = require("../models/Batch");
const User = require("../models/User");
const Student = require("../models/Student");
const Teacher = require("../models/Teacher");
const { paginateQuery } = require("../utils/pagination");
const { runInTransaction } = require("../utils/runTransaction");

const findProfileByEmail = async (Model, email, select) => {
    const profile = await Model.findOne({ email }).select(select);
    if (profile) return profile;

    // Existing profiles created before email normalization may differ in case.
    const escapedEmail = email.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    return Model.findOne({ email: new RegExp(`^${escapedEmail}$`, "i") }).select(select);
};

const isDuplicateKeyError = (error) => {
    if (!error) return false;
    if (error.code === 11000) return true;
    if (Array.isArray(error.writeErrors) && error.writeErrors.length > 0) {
        return error.writeErrors.every((err) => err && err.code === 11000);
    }
    return false;
};

const ensureNotification = async ({
    recipientId,
    recipientRole,
    title,
    message,
    eventKey,
    session = null
}) => {
    const findOpts = session ? { session } : {};
    if (eventKey) {
        const existing = await Notification.find({ eventKey }, "_id", findOpts);
        if (existing.length > 0) {
            return { created: false };
        }
    }

    const doc = {
        recipientId,
        recipientRole,
        title,
        message,
        ...(eventKey ? { eventKey } : {})
    };

    try {
        if (session) {
            await Notification.create([doc], { session });
        } else {
            await Notification.create(doc);
        }
        return { created: true };
    } catch (error) {
        if (!session && eventKey && isDuplicateKeyError(error)) {
            return { created: false };
        }
        throw error;
    }
};

const notifyDepartmentHods = async (
    departmentName,
    title,
    message,
    { session = null, eventKeyPrefix = null } = {}
) => {
    if (!departmentName) return;
    const hods = await User.find({
        role: "HOD",
        department: departmentName,
        isActive: true
    }).select("_id");
    if (!hods.length) return;

    const docs = hods.map((hod) => ({
        recipientId: hod._id,
        recipientRole: "HOD",
        title,
        message,
        ...(eventKeyPrefix ? { eventKey: `${eventKeyPrefix}:${hod._id}` } : {})
    }));

    let docsToInsert = docs;
    if (eventKeyPrefix) {
        const eventKeys = docs.map((d) => d.eventKey);
        const existing = await Notification.find(
            { eventKey: { $in: eventKeys } },
            "eventKey",
            session ? { session } : {}
        );
        const existingKeys = new Set(existing.map((n) => n.eventKey));
        docsToInsert = docs.filter((d) => !existingKeys.has(d.eventKey));
        if (!docsToInsert.length) return;
    }

    try {
        if (session) {
            await Notification.insertMany(docsToInsert, { session });
        } else if (eventKeyPrefix) {
            await Notification.insertMany(docsToInsert, { ordered: false });
        } else {
            await Notification.insertMany(docsToInsert);
        }
    } catch (error) {
        if (!session && eventKeyPrefix && isDuplicateKeyError(error)) {
            return;
        }
        throw error;
    }
};

const transitionAndNotify = async ({
    leaveId,
    initialFilter,
    recoveryFilter,
    transitionSet,
    rollbackSet,
    sentField,
    conflictMessage,
    notify
}) => {
    return runInTransaction(async (session) => {
        const updateOpts = session ? { new: true, session } : { new: true };

        let transitionedFromInitial = false;
        let leave = await Leave.findOneAndUpdate(
            { _id: leaveId, ...initialFilter },
            { $set: { ...transitionSet, [sentField]: false } },
            updateOpts
        );

        if (leave) {
            transitionedFromInitial = true;
        } else if (recoveryFilter) {
            leave = await Leave.findOneAndUpdate(
                { _id: leaveId, ...recoveryFilter, [sentField]: false },
                { $set: { [sentField]: false } },
                updateOpts
            );
        }

        if (!leave) {
            const existing = await Leave.findById(leaveId).select("status");
            if (!existing) {
                return { statusCode: 404, message: "Leave not found" };
            }
            return { statusCode: 409, message: conflictMessage };
        }

        let notificationStarted = false;
        const markNotificationDelivered = () => {
            notificationStarted = true;
        };

        try {
            await notify(leave, session, markNotificationDelivered);
            notificationStarted = true;

            const updatedLeave = await Leave.findOneAndUpdate(
                { _id: leave._id, status: leave.status },
                { $set: { [sentField]: true } },
                updateOpts
            );
            return {
                statusCode: 200,
                leave: updatedLeave || leave
            };
        } catch (error) {
            if (!session && transitionedFromInitial && !notificationStarted) {
                const rollbackValues = typeof rollbackSet === "function" ? rollbackSet(leave) : rollbackSet;
                await Leave.findOneAndUpdate(
                    { _id: leave._id, status: leave.status, [sentField]: false },
                    { $set: { ...rollbackValues, [sentField]: false } },
                    { new: true }
                ).catch(() => {});
            }
            throw error;
        }
    });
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
        const { reason, fromDate, toDate } = req.body ?? {};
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

        const initialStatus = req.user.role === "TEACHER" ? "PENDING_HOD" : "PENDING_TEACHER";

        const leaveData = {
            applicantId: profile._id,
            applicantType: req.user.role,
            reason: String(reason).trim(),
            fromDate: start,
            toDate: end,
            status: initialStatus
        };
        const dateRange = `${start.toISOString().slice(0, 10)} to ${end.toISOString().slice(0, 10)}`;

        const leave = await runInTransaction(async (session) => {
            const created = session
                ? (await Leave.create([leaveData], { session }))[0]
                : await Leave.create(leaveData);
            const eventKeyPrefix = `leave-applied:${created._id}`;

            try {
                if (req.user.role === "STUDENT") {
                    const batch = profile.batchId
                        ? await Batch.findById(profile.batchId, "classTeacher", session ? { session } : {})
                        : null;
                    const message = `${profile.studentName} applied for leave (${dateRange}): ${created.reason}`;
                    if (batch?.classTeacher) {
                        await ensureNotification({
                            recipientId: batch.classTeacher,
                            recipientRole: "TEACHER",
                            title: "Leave Request",
                            message,
                            eventKey: `${eventKeyPrefix}:teacher`,
                            session
                        });
                    }
                    await notifyDepartmentHods(
                        profile.department || user.department,
                        "Student Leave Request",
                        message,
                        { session, eventKeyPrefix }
                    );
                } else {
                    const departments = await Department.find(
                        { _id: { $in: profile.departments ?? [] } },
                        "departmentName",
                        session ? { session } : {}
                    );
                    const names = new Set(departments.map((department) => department.departmentName));
                    for (const departmentName of names) {
                        await notifyDepartmentHods(
                            departmentName,
                            "Teacher Leave Request",
                            `${profile.teacherName} applied for leave (${dateRange}): ${created.reason}`,
                            { session, eventKeyPrefix }
                        );
                    }
                }
                return created;
            } catch (error) {
                if (!session) {
                    await Leave.deleteOne({ _id: created._id });
                    await Notification.deleteMany({ eventKey: new RegExp(`^${eventKeyPrefix}:`) });
                }
                throw error;
            }
        });

        return res.status(201).json({
            success: true,
            message: "Leave applied successfully",
            leave
        });
    } catch (error) {
        return res.status(500).json({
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

        const { items: leaves, pagination } = await paginateQuery(
            Leave,
            filter,
            (query) => query.sort({ createdAt: -1 }),
            req.query
        );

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

        return res.status(200).json({
            success: true,
            page: pagination.page,
            limit: pagination.limit,
            total: pagination.total,
            totalPages: pagination.totalPages,
            leaves: enrichedLeaves
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Unable to retrieve leave requests"
        });
    }
};

// Teacher Recommendation
exports.recommendLeave = async (req, res) => {
    try {
        const result = await transitionAndNotify({
            leaveId: req.params.id,
            initialFilter: { status: "PENDING_TEACHER" },
            recoveryFilter: { status: "PENDING_HOD", teacherApproval: true },
            transitionSet: { teacherApproval: true, status: "PENDING_HOD" },
            rollbackSet: { teacherApproval: false, status: "PENDING_TEACHER" },
            sentField: "recommendationNotificationSent",
            conflictMessage: "Only pending teacher leaves can be recommended",
            notify: async (leave, session, markNotificationDelivered) => {
                await ensureNotification({
                    recipientId: leave.applicantId,
                    recipientRole: leave.applicantType,
                    title: "Leave Recommended",
                    message: "Your leave request has been recommended to HOD.",
                    eventKey: `LEAVE_RECOMMENDED_APPLICANT:${leave._id}`,
                    session
                });
                markNotificationDelivered();

                const applicantInfo = await resolveApplicantDepartment(leave);
                if (applicantInfo && applicantInfo.departmentName) {
                    await notifyDepartmentHods(
                        applicantInfo.departmentName,
                        "Leave Recommended for Approval",
                        `${applicantInfo.applicantName || "A student"}'s leave request has been recommended by the Class Teacher.`,
                        { session, eventKeyPrefix: `LEAVE_RECOMMENDED_HOD:${leave._id}` }
                    );
                }
            }
        });

        if (result.statusCode !== 200) {
            return res.status(result.statusCode).json({
                success: false,
                message: result.message
            });
        }

        return res.status(200).json({
            success: true,
            message: "Leave recommended to HOD",
            leave: result.leave
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

// HOD Approval
exports.approveLeave = async (req, res) => {
    try {
        const result = await transitionAndNotify({
            leaveId: req.params.id,
            initialFilter: { status: "PENDING_HOD" },
            recoveryFilter: { status: "APPROVED" },
            transitionSet: { hodApproval: true, status: "APPROVED", approvedBy: req.user.userId },
            rollbackSet: { hodApproval: false, status: "PENDING_HOD", approvedBy: null },
            sentField: "approvalNotificationSent",
            conflictMessage: "Only leaves pending HOD approval can be approved",
            notify: async (leave, session) => {
                await ensureNotification({
                    recipientId: leave.applicantId,
                    recipientRole: leave.applicantType,
                    title: "Leave Approved",
                    message: "Your leave request has been approved by HOD.",
                    eventKey: `LEAVE_APPROVED:${leave._id}`,
                    session
                });
            }
        });

        if (result.statusCode !== 200) {
            return res.status(result.statusCode).json({
                success: false,
                message: result.message
            });
        }

        return res.status(200).json({
            success: true,
            message: "Leave approved",
            leave: result.leave
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};

// Reject Leave
exports.rejectLeave = async (req, res) => {
    try {
        const result = await transitionAndNotify({
            leaveId: req.params.id,
            initialFilter: { status: { $in: ["PENDING_TEACHER", "PENDING_HOD"] } },
            recoveryFilter: { status: "REJECTED" },
            transitionSet: { status: "REJECTED", approvedBy: req.user.userId },
            rollbackSet: (leave) => ({
                status: leave.applicantType === "TEACHER" || leave.teacherApproval
                    ? "PENDING_HOD"
                    : "PENDING_TEACHER",
                approvedBy: null
            }),
            sentField: "rejectionNotificationSent",
            conflictMessage: "Only pending leaves can be rejected",
            notify: async (leave, session) => {
                await ensureNotification({
                    recipientId: leave.applicantId,
                    recipientRole: leave.applicantType,
                    title: "Leave Rejected",
                    message: "Your leave request has been rejected by HOD.",
                    eventKey: `LEAVE_REJECTED:${leave._id}`,
                    session
                });
            }
        });

        if (result.statusCode !== 200) {
            return res.status(result.statusCode).json({
                success: false,
                message: result.message
            });
        }

        return res.status(200).json({
            success: true,
            message: "Leave rejected",
            leave: result.leave
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Internal server error"
        });
    }
};
