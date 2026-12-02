const mongoose = require("mongoose");

const notificationSchema = new mongoose.Schema({

    recipientId: {
        type: mongoose.Schema.Types.ObjectId,
        required: true
    },

    recipientRole: {
        type: String,
        enum: [
            "STUDENT",
            "TEACHER",
            "HOD"
        ],
        required: true
    },

    title: {
        type: String,
        required: true
    },

    message: {
        type: String,
        required: true
    },

    isRead: {
        type: Boolean,
        default: false
    },

    eventKey: {
        type: String,
        default: undefined
    }

}, {
    timestamps: true
});

notificationSchema.index(
    { eventKey: 1 },
    {
        unique: true,
        partialFilterExpression: { eventKey: { $type: "string" } }
    }
);

module.exports = mongoose.model(
    "Notification",
    notificationSchema
);