const mongoose = require("mongoose");

const batchSchema = new mongoose.Schema({

    batchName: {
        type: String,
        required: true,
        trim: true
    },

    program: {
        type: String,
        default: "BCA",
        trim: true
    },

    department: {
        type: String,
        required: true,
        trim: true
    },

    admissionYear: {
        type: Number,
        default: 2024
    },

    currentSemester: {
        type: Number,
        default: 1,
        min: 1,
        max: 8
    },

    startYear: {
        type: Number,
        required: true
    },

    endYear: {
        type: Number,
        required: true
    },

    isActive: {
        type: Boolean,
        default: true
    },

    classTeacher: {
        type: mongoose.Schema.Types.ObjectId,
        ref: "Teacher",
        default: null
    }

}, {
    timestamps: true
});

batchSchema.index({ batchName: 1, department: 1 }, { unique: true });
batchSchema.index({ classTeacher: 1 }, {
    name: "unique_active_class_teacher",
    unique: true,
    partialFilterExpression: {
        isActive: true,
        classTeacher: { $type: "objectId" }
    }
});

module.exports = mongoose.model(
    "Batch",
    batchSchema
);
