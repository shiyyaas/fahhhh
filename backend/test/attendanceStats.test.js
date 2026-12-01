const assert = require("node:assert/strict");
const { test } = require("node:test");
const { computeAttendanceStats } = require("../utils/attendanceStats");

test("aggregation failures propagate instead of falling back to per-student reads", async () => {
  let findCalls = 0;
  const Attendance = {
    async aggregate() {
      throw new Error("aggregation unavailable");
    },
    async find() {
      findCalls += 1;
      return [];
    },
  };

  await assert.rejects(
    computeAttendanceStats(Attendance, ["student-1", "student-2"]),
    /aggregation unavailable/
  );
  assert.equal(findCalls, 0);
});

test("models without aggregate fall back to per-student reads", async () => {
  const records = {
    "student-1": [{ status: "Present" }, { status: "Late" }, { status: "Absent" }],
    "student-2": [],
  };
  const Attendance = {
    async find({ student }) {
      return records[student];
    },
  };

  const stats = await computeAttendanceStats(Attendance, ["student-1", "student-2"]);

  assert.deepEqual(
    {
      total: stats["student-1"].totalClasses,
      present: stats["student-1"].presentClasses,
      late: stats["student-1"].lateClasses,
      absent: stats["student-1"].absentClasses,
    },
    { total: 3, present: 1, late: 1, absent: 1 }
  );
  assert.equal(stats["student-2"].totalClasses, 0);
});
