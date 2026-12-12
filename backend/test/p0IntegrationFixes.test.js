const test = require("node:test");
const assert = require("node:assert/strict");
const Module = require("node:module");
const path = require("node:path");
const jwt = require("jsonwebtoken");
const bcrypt = require("bcryptjs");

process.env.JWT_SECRET = process.env.JWT_SECRET || "p0-test-secret";

const ids = {
  studentUser: "65f1a0000000000000000101",
  student: "65f1a0000000000000000102",
  otherStudentUser: "65f1a0000000000000000103",
  otherStudent: "65f1a0000000000000000104",
  classTeacherUser: "65f1a0000000000000000201",
  classTeacher: "65f1a0000000000000000202",
  otherTeacherUser: "65f1a0000000000000000203",
  otherTeacher: "65f1a0000000000000000204",
  otherDeptTeacher: "65f1a0000000000000000205",
  otherDepartment: "65f1a0000000000000000402",
  hodUser: "65f1a0000000000000000301",
  department: "65f1a0000000000000000401",
  batch: "65f1a0000000000000000501",
  otherBatch: "65f1a0000000000000000502",
  foreignBatch: "65f1a0000000000000000503",
  unassignedBatch: "65f1a0000000000000000504",
  otherBatchStudent: "65f1a0000000000000000105",
  subject: "65f1a0000000000000000801",
  invalidSubject: "65f1a0000000000000000802",
  unassignedSubject: "65f1a0000000000000000803",
  inactiveSubject: "65f1a0000000000000000804",
  leave: "65f1a0000000000000000601",
};

const passwordHash = bcrypt.hashSync("Secret@123", 4);

const users = [
  { _id: ids.studentUser, name: "Student One", email: "student1@mescas.org", role: "STUDENT", department: "Computer Science", password: passwordHash, isActive: true },
  { _id: ids.otherStudentUser, name: "Student Two", email: "student2@mescas.org", role: "STUDENT", department: "Computer Science", password: passwordHash, isActive: true },
  { _id: ids.classTeacherUser, name: "Class Teacher", email: "ct@mescas.org", role: "TEACHER", department: "Computer Science", password: passwordHash, isActive: true },
  { _id: ids.otherTeacherUser, name: "Other Teacher", email: "ot@mescas.org", role: "TEACHER", department: "Computer Science", password: passwordHash, isActive: true },
  { _id: ids.hodUser, name: "HOD User", email: "hod@mescas.org", role: "HOD", department: "Computer Science", password: passwordHash, isActive: true },
];

const students = [
  { _id: ids.student, studentName: "Student One", registerNo: "BCA2024001", email: "student1@mescas.org", batchId: ids.batch, department: "Computer Science" },
  { _id: ids.otherStudent, studentName: "Student Two", registerNo: "BCA2024002", email: "student2@mescas.org", batchId: ids.batch, department: "Computer Science" },
  { _id: ids.otherBatchStudent, studentName: "Other Batch Student", registerNo: "BCA2025001", email: "otherbatch@mescas.org", batchId: ids.otherBatch, department: "Computer Science" },
];

const teachers = [
  { _id: ids.classTeacher, teacherName: "Class Teacher", employeeId: "T101", email: "ct@mescas.org", isActive: true, departments: [ids.department] },
  { _id: ids.otherTeacher, teacherName: "Other Teacher", employeeId: "T102", email: "ot@mescas.org", isActive: true, departments: [ids.department] },
  { _id: ids.otherDeptTeacher, teacherName: "Commerce Teacher", employeeId: "T103", email: "ct2@mescas.org", isActive: true, departments: [ids.otherDepartment] },
];

const batches = [
  { _id: ids.batch, batchName: "S2 BCA", department: "Computer Science", classTeacher: ids.classTeacher, isActive: true },
  { _id: ids.otherBatch, batchName: "S4 BCA", department: "Computer Science", classTeacher: ids.otherTeacher, isActive: true },
  { _id: ids.foreignBatch, batchName: "S2 Commerce", department: "Commerce", classTeacher: ids.otherDeptTeacher, isActive: true },
  { _id: ids.unassignedBatch, batchName: "S6 BCA", department: "Computer Science", classTeacher: null, isActive: true },
];

const departments = [
  { _id: ids.department, departmentName: "Computer Science", departmentCode: "CS", hodName: "HOD User" },
];

const subjects = [
  { _id: ids.subject, subjectName: "Mathematics", teachers: [ids.classTeacher, ids.otherTeacher], departments: [ids.otherDepartment, ids.department], isActive: true },
  { _id: ids.unassignedSubject, subjectName: "Unassigned", teachers: [ids.classTeacher], departments: [ids.department], isActive: true },
  { _id: ids.inactiveSubject, subjectName: "Inactive", teachers: [ids.otherTeacher], departments: [ids.department], isActive: false },
];
let timetableEntries = [];
let lastStudentFindFilter = null;
let lastStudentProjection = null;
let leaves = [];
let notifications = [];
let leaveSeq = 1;
let notifSeq = 1;

const clone = (v) => (v == null ? v : JSON.parse(JSON.stringify(v)));

const query = (result) => ({
  _result: result,
  select() { return this; },
  sort() { return this; },
  limit() { return this; },
  populate() { return this; },
  distinct(field) {
    const arr = Array.isArray(this._result) ? this._result : [];
    return Promise.resolve(arr.map((item) => item[field]));
  },
  then(resolve, reject) {
    return Promise.resolve(clone(this._result)).then(resolve, reject);
  },
});

const matchesEmail = (filterEmail, docEmail) => {
  if (!filterEmail) return true;
  if (filterEmail instanceof RegExp) return filterEmail.test(docEmail);
  return String(filterEmail).toLowerCase() === String(docEmail).toLowerCase();
};

const matches = (doc, filter = {}) => {
  if (filter.$or) {
    return filter.$or.some((sub) => matches(doc, sub));
  }
  return Object.entries(filter).every(([k, v]) => {
    const values = Array.isArray(doc[k]) ? doc[k] : [doc[k]];
    if (v && typeof v === "object" && "$in" in v) {
      return v.$in.some((item) => values.some((value) => String(value) === String(item)));
    }
    return values.some((value) => String(value) === String(v));
  });
};

const mocks = {
  "../models/User": {
    findById(id) {
      return query(users.find((u) => String(u._id) === String(id)) || null);
    },
    findOne(filter = {}) {
      return query(users.find((u) => {
        if (filter.email && !matchesEmail(filter.email, u.email)) return false;
        if (filter.role && u.role !== filter.role) return false;
        if (filter.department && u.department !== filter.department) return false;
        return true;
      }) || null);
    },
    find(filter = {}) {
      return query(users.filter((u) => matches(u, filter)));
    },
  },
  "../models/Student": {
    findById(id) {
      return query(students.find((s) => String(s._id) === String(id)) || null);
    },
    findOne(filter = {}) {
      const { email, ...conditions } = filter;
      return query(students.find((student) =>
        matchesEmail(email, student.email) && matches(student, conditions)
      ) || null);
    },
    find(filter = {}) {
      lastStudentFindFilter = filter;
      const result = query(students.filter((s) => matches(s, filter)));
      result.select = (projection) => {
        lastStudentProjection = projection;
        return result;
      };
      return result;
    },
  },
  "../models/Teacher": {
    findById(id) {
      return query(teachers.find((t) => String(t._id) === String(id)) || null);
    },
    findOne(filter = {}) {
      return query(teachers.find((t) =>
        filter.email ? matchesEmail(filter.email, t.email) : matches(t, filter)
      ) || null);
    },
    find(filter = {}) {
      return query(teachers.filter((t) => {
        if (filter.departments) {
          return (t.departments || []).some((d) => String(d) === String(filter.departments));
        }
        return matches(t, filter);
      }));
    },
  },
  "../models/Batch": {
    findById(id) {
      const doc = batches.find((b) => String(b._id) === String(id));
      if (!doc) return query(null);
      const editable = clone(doc);
      editable.save = async () => {
        const idx = batches.findIndex((b) => String(b._id) === String(id));
        batches[idx] = { ...editable };
        delete batches[idx].save;
        return clone(batches[idx]);
      };
      return {
        select() { return Promise.resolve(clone(doc)); },
        then(resolve, reject) { return Promise.resolve(editable).then(resolve, reject); },
      };
    },
    findOne(filter = {}) {
      return query(batches.find((b) => matches(b, filter)) || null);
    },
    find(filter = {}) {
      return query(batches.filter((b) => matches(b, filter)));
    },
  },
  "../models/Department": {
    findById(id) {
      return query(departments.find((d) => String(d._id) === String(id)) || null);
    },
    findOne(filter = {}) {
      return query(departments.find((d) => matches(d, filter)) || null);
    },
  },
  "../models/Subject": {
    findOne(filter = {}) {
      return query(subjects.find((subject) => matches(subject, filter)) || null);
    },
  },
  "../models/Timetable": {
    find(filter = {}) {
      return query(timetableEntries.filter((entry) => matches(entry, filter)));
    },
    findOne(filter = {}) {
      return query(
        timetableEntries.find((entry) => matches(entry, filter)) || null
      );
    },
  },
  "../models/Leave": {
    async create(data) {
      const doc = {
        _id: `65f1a000000000000000060${leaveSeq++}`,
        status: "PENDING_TEACHER",
        teacherApproval: false,
        hodApproval: false,
        approvedBy: null,
        createdAt: new Date(),
        ...data,
      };
      leaves.push(doc);
      return clone(doc);
    },
    find(filter = {}) {
      return query(leaves.filter((l) => matches(l, filter)));
    },
    findById(id) {
      const doc = leaves.find((l) => String(l._id) === String(id));
      if (!doc) return query(null);
      const editable = clone(doc);
      editable.save = async () => {
        const idx = leaves.findIndex((l) => String(l._id) === String(id));
        leaves[idx] = { ...editable };
        delete leaves[idx].save;
        return clone(leaves[idx]);
      };
      return {
        select() { return Promise.resolve(clone(doc)); },
        then(resolve, reject) { return Promise.resolve(editable).then(resolve, reject); },
      };
    },
    async findOneAndUpdate(filter = {}, update = {}) {
      const idx = leaves.findIndex((l) => matches(l, filter));
      if (idx < 0) return null;
      const patch = update.$set ? update.$set : update;
      leaves[idx] = { ...leaves[idx], ...patch };
      return clone(leaves[idx]);
    },
  },
  "../models/Notification": {
    async create(data) {
      const doc = { _id: `65f1a000000000000000070${notifSeq++}`, isRead: false, createdAt: new Date(), ...data };
      notifications.push(doc);
      return clone(doc);
    },
    async insertMany(docs) {
      const created = docs.map((d) => ({ _id: `65f1a000000000000000070${notifSeq++}`, isRead: false, createdAt: new Date(), ...d }));
      notifications.push(...created);
      return clone(created);
    },
    find(filter = {}) {
      return query(notifications.filter((n) => matches(n, filter)));
    },
  },
};

const loadWithMocks = (modulePath) => {
  const originalLoad = Module._load;
  const resolved = path.resolve(__dirname, modulePath);
  delete require.cache[resolved];
  Module._load = function (request, parent, isMain) {
    if (mocks[request]) return mocks[request];
    return originalLoad.call(this, request, parent, isMain);
  };
  try {
    return require(resolved);
  } finally {
    Module._load = originalLoad;
  }
};

const authController = loadWithMocks("../controllers/authController");
const notificationController = loadWithMocks("../controllers/notificationController");
const leaveController = loadWithMocks("../controllers/leaveController");
const batchController = loadWithMocks("../controllers/batchController");
const ownership = loadWithMocks("../middleware/ownership");

const makeRes = () => ({
  statusCode: 200,
  body: null,
  status(code) { this.statusCode = code; return this; },
  json(payload) { this.body = payload; return this; },
});

test.beforeEach(() => {
  leaves = [];
  notifications = [];
  timetableEntries = [];
  lastStudentFindFilter = null;
  lastStudentProjection = null;
  leaveSeq = 1;
  notifSeq = 1;
});

test("Task 1: login returns linked profileId, studentId, teacherId, and classTeacher info while preserving User._id", async () => {
  const studentRes = makeRes();
  await authController.login({ body: { email: "student1@mescas.org", password: "Secret@123" } }, studentRes);
  assert.equal(studentRes.statusCode, 200);
  assert.equal(studentRes.body.user.id, ids.studentUser);
  assert.equal(studentRes.body.user.studentId, ids.student);
  assert.equal(studentRes.body.user.profileId, ids.student);
  assert.equal(studentRes.body.user.batchId, ids.batch);

  const teacherRes = makeRes();
  await authController.login({ body: { email: "ct@mescas.org", password: "Secret@123" } }, teacherRes);
  assert.equal(teacherRes.statusCode, 200);
  assert.equal(teacherRes.body.user.id, ids.classTeacherUser);
  assert.equal(teacherRes.body.user.teacherId, ids.classTeacher);
  assert.equal(teacherRes.body.user.profileId, ids.classTeacher);
  assert.equal(teacherRes.body.user.isClassTeacher, true);
  assert.equal(teacherRes.body.user.assignedClassId, ids.batch);
  assert.equal(teacherRes.body.user.assignedClassName, "S2 BCA");

  const hodRes = makeRes();
  await authController.login({ body: { email: "hod@mescas.org", password: "Secret@123" } }, hodRes);
  assert.equal(hodRes.statusCode, 200);
  assert.equal(hodRes.body.user.id, ids.hodUser);
  assert.equal(hodRes.body.user.role, "HOD");
  assert.equal(hodRes.body.user.department, "Computer Science");
});

test("Task 4: notifications stored with Student._id are returned when queried with User._id and ownership is enforced", async () => {
  notifications.push({
    _id: "65f1a0000000000000000799",
    recipientId: ids.student,
    recipientRole: "STUDENT",
    title: "Leave Approved",
    message: "Approved",
    isRead: false,
  });

  const req = {
    params: { userId: ids.studentUser },
    user: { userId: ids.studentUser, role: "STUDENT" },
  };
  const res = makeRes();
  let nextCalled = false;
  await ownership.requireOwnNotificationRecipient("userId")(req, res, () => { nextCalled = true; });
  assert.equal(nextCalled, true);

  await notificationController.getNotifications(req, res);
  assert.equal(res.statusCode, 200);
  assert.equal(res.body.notifications.length, 1);
  assert.equal(res.body.notifications[0].recipientId, ids.student);

  // Other student cannot read Student One's notifications
  const forbiddenReq = {
    params: { userId: ids.student },
    user: { userId: ids.otherStudentUser, role: "STUDENT" },
  };
  const forbiddenRes = makeRes();
  let forbiddenNext = false;
  await ownership.requireOwnNotificationRecipient("userId")(forbiddenReq, forbiddenRes, () => { forbiddenNext = true; });
  assert.equal(forbiddenNext, false);
  assert.equal(forbiddenRes.statusCode, 403);
});

test("Task 5: full student -> class teacher -> HOD leave workflow and notifications with authorization", async () => {
  // 1. Student applies for leave
  const applyRes = makeRes();
  await leaveController.applyLeave({
    user: { userId: ids.studentUser, role: "STUDENT" },
    body: { reason: "Medical checkup", fromDate: "2026-11-29", toDate: "2026-11-30" },
  }, applyRes);
  assert.equal(applyRes.statusCode, 201);
  const leaveId = applyRes.body.leave._id;
  assert.equal(applyRes.body.leave.applicantId, ids.student);
  assert.equal(applyRes.body.leave.status, "PENDING_TEACHER");
  // Notifications created for Class Teacher and HOD
  assert.ok(notifications.some((n) => n.recipientId === ids.classTeacher && n.recipientRole === "TEACHER"));
  assert.ok(notifications.some((n) => n.recipientId === ids.hodUser && n.recipientRole === "HOD"));

  // 2. Assigned Class Teacher sees the leave; unassigned teacher does NOT
  const ctLeavesRes = makeRes();
  await leaveController.getLeaves({ user: { userId: ids.classTeacherUser, role: "TEACHER" } }, ctLeavesRes);
  assert.equal(ctLeavesRes.statusCode, 200);
  assert.equal(ctLeavesRes.body.leaves.length, 1);
  assert.equal(ctLeavesRes.body.leaves[0].applicantName, "Student One");

  const otLeavesRes = makeRes();
  await leaveController.getLeaves({ user: { userId: ids.otherTeacherUser, role: "TEACHER" } }, otLeavesRes);
  assert.equal(otLeavesRes.statusCode, 200);
  assert.equal(otLeavesRes.body.leaves.length, 0);

  // 3. Unassigned teacher cannot recommend the leave
  const otRecRes = makeRes();
  let otNext = false;
  await ownership.requireClassTeacherOrHodLeaveScope({
    params: { id: leaveId },
    user: { userId: ids.otherTeacherUser, role: "TEACHER" },
  }, otRecRes, () => { otNext = true; });
  assert.equal(otNext, false);
  assert.equal(otRecRes.statusCode, 403);

  // 4. Assigned Class Teacher recommends the leave
  const ctScopeRes = makeRes();
  let ctNext = false;
  await ownership.requireClassTeacherOrHodLeaveScope({
    params: { id: leaveId },
    user: { userId: ids.classTeacherUser, role: "TEACHER" },
  }, ctScopeRes, () => { ctNext = true; });
  assert.equal(ctNext, true);

  const recRes = makeRes();
  await leaveController.recommendLeave({
    params: { id: leaveId },
    user: { userId: ids.classTeacherUser, role: "TEACHER" },
  }, recRes);
  assert.equal(recRes.statusCode, 200);
  assert.equal(recRes.body.leave.teacherApproval, true);
  assert.equal(recRes.body.leave.status, "PENDING_HOD");
  assert.ok(notifications.some((n) => n.recipientId === ids.student && n.title === "Leave Recommended"));

  // 5. HOD sees and approves the leave
  const hodLeavesRes = makeRes();
  await leaveController.getLeaves({ user: { userId: ids.hodUser, role: "HOD" } }, hodLeavesRes);
  assert.equal(hodLeavesRes.statusCode, 200);
  assert.equal(hodLeavesRes.body.leaves.length, 1);

  const approveRes = makeRes();
  await leaveController.approveLeave({
    params: { id: leaveId },
    user: { userId: ids.hodUser, role: "HOD" },
  }, approveRes);
  assert.equal(approveRes.statusCode, 200);
  assert.equal(approveRes.body.leave.hodApproval, true);
  assert.equal(approveRes.body.leave.status, "APPROVED");
  assert.ok(notifications.some((n) => n.recipientId === ids.student && n.title === "Leave Approved"));

  // 6. Student sees updated status
  const studentLeavesRes = makeRes();
  await leaveController.getLeaves({ user: { userId: ids.studentUser, role: "STUDENT" } }, studentLeavesRes);
  assert.equal(studentLeavesRes.statusCode, 200);
  assert.equal(studentLeavesRes.body.leaves[0].status, "APPROVED");

  // 7. HOD rejection creates notification
  const apply2 = makeRes();
  await leaveController.applyLeave({
    user: { userId: ids.studentUser, role: "STUDENT" },
    body: { reason: "Trip", fromDate: "2026-12-01", toDate: "2026-12-02" },
  }, apply2);
  const rejectRes = makeRes();
  await leaveController.rejectLeave({
    params: { id: apply2.body.leave._id },
    user: { userId: ids.hodUser, role: "HOD" },
  }, rejectRes);
  assert.equal(rejectRes.statusCode, 200);
  assert.equal(rejectRes.body.leave.status, "REJECTED");
  assert.ok(notifications.some((n) => n.recipientId === ids.student && n.title === "Leave Rejected"));
});

test("Task 1 (Batch Class Teacher): HOD can assign/reassign department teacher; invalid/cross-department/unauthorized rejected", async () => {
  const createConflict = makeRes();
  await batchController.createBatch({
    user: { userId: ids.hodUser, role: "HOD" },
    body: {
      batchName: "New class",
      department: "Computer Science",
      startYear: 2026,
      endYear: 2029,
      classTeacher: ids.classTeacher,
    },
  }, createConflict);
  assert.equal(createConflict.statusCode, 409);

  const conflict = makeRes();
  await batchController.assignClassTeacher({
    params: { id: ids.batch },
    user: { userId: ids.hodUser, role: "HOD" },
    body: { teacherId: ids.otherTeacher },
  }, conflict);
  assert.equal(conflict.statusCode, 409);
  assert.equal(batches.find((batch) => batch._id === ids.batch).classTeacher, ids.classTeacher);

  // An archived assignment does not prevent assigning the teacher to a new class.
  const otherBatch = batches.find((batch) => batch._id === ids.otherBatch);
  otherBatch.isActive = false;
  const assignRes = makeRes();
  await batchController.assignClassTeacher({
    params: { id: ids.batch },
    user: { userId: ids.hodUser, role: "HOD" },
    body: { teacherId: ids.otherTeacher },
  }, assignRes);
  assert.equal(assignRes.statusCode, 200);
  assert.equal(assignRes.body.batch.classTeacher, ids.otherTeacher);

  // 2. HOD reassigns classTeacher back to batch
  const reassignRes = makeRes();
  await batchController.assignClassTeacher({
    params: { id: ids.batch },
    user: { userId: ids.hodUser, role: "HOD" },
    body: { teacherId: ids.classTeacher },
  }, reassignRes);
  assert.equal(reassignRes.statusCode, 200);
  assert.equal(reassignRes.body.batch.classTeacher, ids.classTeacher);
  otherBatch.isActive = true;

  // 3. Invalid teacher ID -> 400
  const invalidRes = makeRes();
  await batchController.assignClassTeacher({
    params: { id: ids.batch },
    user: { userId: ids.hodUser, role: "HOD" },
    body: { teacherId: "not-a-valid-id" },
  }, invalidRes);
  assert.equal(invalidRes.statusCode, 400);

  // 4. Non-existent teacher ID -> 404
  const missingRes = makeRes();
  await batchController.assignClassTeacher({
    params: { id: ids.batch },
    user: { userId: ids.hodUser, role: "HOD" },
    body: { teacherId: "65f1a0000000000000000999" },
  }, missingRes);
  assert.equal(missingRes.statusCode, 404);

  // 5. Cross-department teacher -> 403
  const crossDeptRes = makeRes();
  await batchController.assignClassTeacher({
    params: { id: ids.batch },
    user: { userId: ids.hodUser, role: "HOD" },
    body: { teacherId: ids.otherDeptTeacher },
  }, crossDeptRes);
  assert.equal(crossDeptRes.statusCode, 403);

  // 6. Non-HOD user -> 403
  const unauthRes = makeRes();
  await batchController.assignClassTeacher({
    params: { id: ids.batch },
    user: { userId: ids.classTeacherUser, role: "TEACHER" },
    body: { teacherId: ids.classTeacher },
  }, unauthRes);
  assert.equal(unauthRes.statusCode, 403);
});

test("batch roster access is restricted to the assigned class or scheduled teacher and batch", async () => {
  const classTeacherReq = {
    params: { id: ids.batch },
    user: { userId: ids.classTeacherUser, role: "TEACHER" },
  };
  const classTeacherRes = makeRes();
  let classTeacherNext = false;
  await ownership.requireBatchRosterScope("id")(
    classTeacherReq,
    classTeacherRes,
    () => { classTeacherNext = true; }
  );
  assert.equal(classTeacherNext, true);
  assert.equal(classTeacherReq.batchRosterScope.batchId, ids.batch);

  const rosterRes = makeRes();
  await batchController.getBatchStudents(classTeacherReq, rosterRes);
  assert.equal(rosterRes.statusCode, 200);
  assert.deepEqual(
    rosterRes.body.students.map((student) => student._id),
    [ids.student, ids.otherStudent]
  );
  assert.deepEqual(lastStudentFindFilter, {
    batchId: ids.batch,
    department: "Computer Science",
  });
  assert.equal(lastStudentProjection, "studentName registerNo avatar batchId");

  const wrongBatchRes = makeRes();
  let wrongBatchNext = false;
  await ownership.requireBatchRosterScope("id")({
    params: { id: ids.otherBatch },
    user: { userId: ids.classTeacherUser, role: "TEACHER" },
  }, wrongBatchRes, () => { wrongBatchNext = true; });
  assert.equal(wrongBatchNext, false);
  assert.equal(wrongBatchRes.statusCode, 403);

  const studentRes = makeRes();
  let studentNext = false;
  await ownership.requireBatchRosterScope("id")({
    params: { id: ids.batch },
    user: { userId: ids.studentUser, role: "STUDENT" },
  }, studentRes, () => { studentNext = true; });
  assert.equal(studentNext, false);
  assert.equal(studentRes.statusCode, 403);

  const checkSubjectTeacherAccess = async (entries) => {
    timetableEntries = entries;
    const req = {
      params: { id: ids.batch },
      user: { userId: ids.otherTeacherUser, role: "TEACHER" },
    };
    const res = makeRes();
    let nextCalled = false;
    await ownership.requireBatchRosterScope("id")(
      req,
      res,
      () => { nextCalled = true; }
    );
    return { req, res, nextCalled };
  };
  const validEntry = {
    batch: ids.batch,
    teacher: ids.otherTeacher,
    subject: ids.subject,
    isActive: true,
  };

  const singleValidAssignment = await checkSubjectTeacherAccess([validEntry]);
  assert.equal(singleValidAssignment.nextCalled, true);
  assert.equal(singleValidAssignment.req.batchRosterScope.batchId, ids.batch);

  const multipleEntriesWithValidAssignment = await checkSubjectTeacherAccess([
    { ...validEntry, subject: ids.invalidSubject },
    validEntry,
  ]);
  assert.equal(multipleEntriesWithValidAssignment.nextCalled, true);
  assert.equal(
    multipleEntriesWithValidAssignment.req.batchRosterScope.batchId,
    ids.batch
  );

  const noValidAssignment = await checkSubjectTeacherAccess([
    { ...validEntry, subject: ids.unassignedSubject },
    { ...validEntry, subject: ids.inactiveSubject },
  ]);
  assert.equal(noValidAssignment.nextCalled, false);
  assert.equal(noValidAssignment.res.statusCode, 403);

  const outOfScopeRes = makeRes();
  let outOfScopeNext = false;
  await ownership.requireBatchRosterScope("id")({
    params: { id: ids.unassignedBatch },
    user: { userId: ids.otherTeacherUser, role: "TEACHER" },
  }, outOfScopeRes, () => { outOfScopeNext = true; });
  assert.equal(outOfScopeNext, false);
  assert.equal(outOfScopeRes.statusCode, 403);

  const hodReq = {
    params: { id: ids.batch },
    user: { userId: ids.hodUser, role: "HOD" },
  };
  const hodRes = makeRes();
  let hodNext = false;
  await ownership.requireBatchRosterScope("id")(
    hodReq,
    hodRes,
    () => { hodNext = true; }
  );
  assert.equal(hodNext, true);
  const hodRosterRes = makeRes();
  await batchController.getBatchStudents(hodReq, hodRosterRes);
  assert.equal(hodRosterRes.statusCode, 200);
  assert.equal(hodRosterRes.body.students.length, 2);

  const foreignHodRes = makeRes();
  let foreignHodNext = false;
  await ownership.requireBatchRosterScope("id")({
    params: { id: ids.foreignBatch },
    user: { userId: ids.hodUser, role: "HOD" },
  }, foreignHodRes, () => { foreignHodNext = true; });
  assert.equal(foreignHodNext, false);
  assert.equal(foreignHodRes.statusCode, 403);
});
