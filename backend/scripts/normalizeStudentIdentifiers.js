const mongoose = require("mongoose");
const Student = require("../models/Student");

async function normalizeStudentIdentifiers() {
    const students = Student.collection;
    const emails = new Map();
    const registers = new Map();
    const changes = [];

    for await (const student of students.find({}, { projection: { email: 1, registerNo: 1 } })) {
        const email = typeof student.email === "string" ? student.email.trim().toLowerCase() : "";
        const registerNo = typeof student.registerNo === "string" ? student.registerNo.trim() : "";
        if (!email || !registerNo) {
            throw new Error(`Student ${student._id} has an empty email or register number. Correct it before migrating.`);
        }
        if (emails.has(email)) {
            throw new Error(`Student email collision between records ${emails.get(email)} and ${student._id}`);
        }
        if (registers.has(registerNo)) {
            throw new Error(`Student register number collision between records ${registers.get(registerNo)} and ${student._id}`);
        }
        emails.set(email, student._id);
        registers.set(registerNo, student._id);
        if (email !== student.email || registerNo !== student.registerNo) {
            changes.push({
                updateOne: {
                    filter: { _id: student._id, email: student.email, registerNo: student.registerNo },
                    update: { $set: { email, registerNo, updatedAt: new Date() } },
                },
            });
        }
    }

    if (!process.argv.includes("--apply")) {
        console.log(`Checked student identifiers. ${changes.length} document(s) would change.`);
        return;
    }

    for (let offset = 0; offset < changes.length; offset += 500) {
        const batch = changes.slice(offset, offset + 500);
        let result;
        try {
            result = await students.bulkWrite(batch);
        } catch (error) {
            if (error.code === 11000) {
                const writeErrors = Array.isArray(error.writeErrors)
                    ? error.writeErrors
                    : error.writeErrors ? [error.writeErrors] : [];
                const recordIds = writeErrors
                    .map(({ index }) => batch[index]?.updateOne.filter._id)
                    .filter(Boolean);
                const detail = recordIds.length ? ` for student records ${recordIds.join(", ")}` : "";
                throw new Error(`A unique index rejected the migration${detail}. Resolve the conflict and rerun the dry run.`);
            }
            throw error;
        }
        if (result.matchedCount !== batch.length) {
            throw new Error("Students changed during migration. Pause writes and run the migration again.");
        }
    }
    console.log(`Normalized identifiers on ${changes.length} student document(s).`);
}

async function main() {
    require("dotenv").config({ quiet: true });
    if (!process.env.MONGO_URI) throw new Error("MONGO_URI is required");
    await mongoose.connect(process.env.MONGO_URI, { autoIndex: false, autoCreate: false });
    try {
        await normalizeStudentIdentifiers();
    } finally {
        await mongoose.disconnect();
    }
}

main().catch((error) => {
    console.error(error.message);
    process.exitCode = 1;
});
