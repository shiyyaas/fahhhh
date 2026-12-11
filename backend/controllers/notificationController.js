const Notification = require("../models/Notification");
const User = require("../models/User");
const Student = require("../models/Student");
const Teacher = require("../models/Teacher");
const Department = require("../models/Department");
const { paginateQuery } = require("../utils/pagination");

// Create Notification
exports.createNotification = async (req, res) => {
    try {
        const {
            recipientId,
            recipientRole,
            title,
            message
        } = req.body ?? {};
        if (!["STUDENT", "TEACHER"].includes(recipientRole)) {
            return res.status(400).json({
                success: false,
                message: "Invalid recipient role"
            });
        }
        const sender = await User.findById(req.user.userId)
            .select("role department");
        const department = sender && sender.role === "HOD"
            ? await Department.findOne({
                departmentName: sender.department
            }).select("_id")
            : null;
        const Recipient = recipientRole === "STUDENT" ? Student : Teacher;
        const recipientFilter = recipientRole === "STUDENT"
            ? { _id: recipientId, department: sender && sender.department }
            : { _id: recipientId, departments: department && department._id };
        const recipient = department
            ? await Recipient.findOne(recipientFilter).select("_id")
            : null;
        if (!recipient) {
            return res.status(403).json({
                success: false,
                message: "Forbidden"
            });
        }
        const notification = await Notification.create(
            { recipientId, recipientRole, title, message }
        );

        return res.status(201).json({
            success: true,
            notification
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Unable to create notification"
        });
    }
};

// Get User Notifications
exports.getNotifications = async (req, res) => {
    try {
        const recipientIds =
            Array.isArray(req.notificationRecipientIds) &&
            req.notificationRecipientIds.length > 0
                ? req.notificationRecipientIds
                : [req.params.userId];

        const filter = {
            recipientId: {
                $in: recipientIds
            }
        };

        const { items: notifications, pagination } = await paginateQuery(
            Notification,
            filter,
            (query) => query.sort({ createdAt: -1 }),
            req.query,
            { optional: true }
        );

        return res.status(200).json({
            success: true,
            page: pagination.page,
            limit: pagination.limit,
            total: pagination.total,
            totalPages: pagination.totalPages,
            notifications
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Unable to retrieve notifications"
        });
    }
};

// Mark Read
exports.markAsRead = async (req, res) => {
    try {
        const notification = await Notification.findOneAndUpdate(
            {
                _id: req.params.id,
                recipientId: { $in: req.notificationRecipientIds }
            },
            {
                isRead: true
            },
            {
                new: true
            }
        );

        if (!notification) {
            return res.status(404).json({
                success: false,
                message: "Notification not found"
            });
        }
        return res.status(200).json({
            success: true,
            notification
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: "Unable to update notification"
        });
    }
};
