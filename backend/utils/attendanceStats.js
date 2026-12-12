const mongoose = require("mongoose");
const DefaultAttendance = require("../models/Attendance");

/**
 * Computes per-student attendance counts in a single aggregation query.
 * Accepts `(AttendanceModel, studentIds)` so callers can pass their module-scoped
 * Attendance model (preserving unit-test mocks), or `(studentIds)` directly.
 */
async function computeAttendanceStats(AttendanceModelOrIds, maybeStudentIds) {
  const AttendanceModel = Array.isArray(AttendanceModelOrIds)
    ? DefaultAttendance
    : AttendanceModelOrIds;
  const studentIds = Array.isArray(AttendanceModelOrIds)
    ? AttendanceModelOrIds
    : maybeStudentIds;

  if (!Array.isArray(studentIds) || studentIds.length === 0) return {};

  const normalizedIds = studentIds.map((id) =>
    typeof id === "string" && mongoose.Types.ObjectId.isValid(id)
      ? new mongoose.Types.ObjectId(id)
      : id
  );

  if (typeof AttendanceModel.aggregate === "function") {
    const stats = await AttendanceModel.aggregate([
      { $match: { student: { $in: normalizedIds } } },
      {
        $group: {
          _id: "$student",
          totalClasses: { $sum: 1 },
          presentClasses: { $sum: { $cond: [{ $eq: ["$status", "Present"] }, 1, 0] } },
          lateClasses: { $sum: { $cond: [{ $eq: ["$status", "Late"] }, 1, 0] } },
          absentClasses: { $sum: { $cond: [{ $eq: ["$status", "Absent"] }, 1, 0] } },
        },
      },
    ]);

    const map = Object.fromEntries(normalizedIds.map((id) => [
      String(id),
      { _id: id, totalClasses: 0, presentClasses: 0, lateClasses: 0, absentClasses: 0 },
    ]));
    if (Array.isArray(stats)) {
      for (const entry of stats) {
        if (entry && entry._id) {
          map[String(entry._id)] = {
            _id: entry._id,
            totalClasses: entry.totalClasses || 0,
            presentClasses: entry.presentClasses || 0,
            lateClasses: entry.lateClasses || 0,
            absentClasses: entry.absentClasses || 0,
          };
        }
      }
    }
    return Object.fromEntries(studentIds.map((id, index) => [
      String(id),
      map[String(normalizedIds[index])],
    ]));
  }

  // Fallback for model mocks that do not implement aggregate
  const map = {};
  for (const sid of studentIds) {
    const records = await AttendanceModel.find({ student: sid });
    const totalClasses = records.length;
    const presentClasses = records.filter((r) => r.status === "Present").length;
    const lateClasses = records.filter((r) => r.status === "Late").length;
    const absentClasses = records.filter((r) => r.status === "Absent").length;
    map[String(sid)] = {
      _id: sid,
      totalClasses,
      presentClasses,
      lateClasses,
      absentClasses,
    };
  }
  return map;
}

module.exports = { computeAttendanceStats };
