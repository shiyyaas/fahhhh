const assert = require("node:assert/strict");
const Module = require("node:module");
const path = require("node:path");
const { afterEach, beforeEach, test } = require("node:test");

const RealLeave = require("../models/Leave");
const RealNotification = require("../models/Notification");

const ids = {
  hodUser: "660000000000000000000001",
  teacherUser: "660000000000000000000002",
  student: "660000000000000000000021",
  teacher: "660000000000000000000011",
  department: "660000000000000000000031",
};

let leaves = [];
let notifications = [];
let users = [];
let students = [];
let teachers = [];
let departments = [];
let failNextNotificationCreate = false;
let failNextNotificationInsertMany = false;
let failNextSetSentFlag = false;
let failRollback = false;
let fakeSession = null;
let txAborted = false;

const clone = (v) => (v == null ? v : structuredClone(v));

const matches = (doc, filter = {}) => {
  if (!filter || Object.keys(filter).length === 0) return true;
  if (filter.$or) {
    return filter.$or.some((sub) => matches(doc, sub));
  }
  return Object.entries(filter).every(([k, v]) => {
    if (v && typeof v === "object" && "$in" in v) {
      return v.$in.some((item) => String(item) === String(doc[k]));
    }
    return String(doc[k]) === String(v);
  });
};

const makeChain = (data) => ({
  _data: clone(data),
  select() { return this; },
  sort() { return this; },
  then(resolve, reject) {
    return Promise.resolve(this._data).then(resolve, reject);
  },
});

const mocks = {
  "../models/Leave": {
    findById(id) {
      return makeChain(leaves.find((l) => String(l._id) === String(id)) || null);
    },
    async findOneAndUpdate(filter, update, opts = {}) {
      const setData = update.$set || update;
      if (failNextSetSentFlag && Object.values(setData).includes(true) && Object.keys(setData).length === 1) {
        failNextSetSentFlag = false;
        throw new Error("Simulated failure setting notification sent flag");
      }
      if (failRollback && setData.status === "PENDING_HOD" && setData.hodApproval === false) {
        failRollback = false;
        throw new Error("Simulated rollback failure");
      }
      const idx = leaves.findIndex((l) => matches(l, filter));
      if (idx < 0) return null;
      leaves[idx] = { ...leaves[idx], ...setData, _lastOpts: opts };
      return clone(leaves[idx]);
    },
  },
  "../models/Notification": {
    find(filter = {}) {
      return makeChain(notifications.filter((n) => matches(n, filter)));
    },
    async create(data, opts) {
      if (failNextNotificationCreate) {
        failNextNotificationCreate = false;
        throw new Error("Simulated notification write failure");
      }
      const docs = Array.isArray(data) ? data : [data];
      const created = docs.map((d) => {
        if (d.eventKey && notifications.some((n) => n.eventKey === d.eventKey)) {
          const err = new Error("Duplicate key");
          err.code = 11000;
          throw err;
        }
        return {
          _id: `6600000000000000000009${notifications.length + 1}`,
          isRead: false,
          ...d,
          _lastOpts: opts,
        };
      });
      notifications.push(...created);
      return Array.isArray(data) ? clone(created) : clone(created[0]);
    },
    async insertMany(docs, opts) {
      if (failNextNotificationInsertMany) {
        failNextNotificationInsertMany = false;
        throw new Error("Simulated HOD notification insertMany failure");
      }
      const created = docs.map((d, i) => ({
        _id: `6600000000000000000008${notifications.length + i + 1}`,
        isRead: false,
        ...d,
        _lastOpts: opts,
      }));
      notifications.push(...created);
      return clone(created);
    },
  },
  "../models/User": {
    find(filter = {}) {
      return makeChain(users.filter((u) => matches(u, filter)));
    },
  },
  "../models/Student": {
    findById(id) {
      return makeChain(students.find((s) => String(s._id) === String(id)) || null);
    },
  },
  "../models/Teacher": {
    findById(id) {
      return makeChain(teachers.find((t) => String(t._id) === String(id)) || null);
    },
  },
  "../models/Department": {
    findById(id) {
      return makeChain(departments.find((d) => String(d._id) === String(id)) || null);
    },
  },
  "../models/Batch": {},
  "../utils/pagination": { paginateQuery: async () => ({ items: [], pagination: {} }) },
  "../utils/runTransaction": {
    async runInTransaction(fn) {
      if (!fakeSession) return fn(null);
      const snapshotLeaves = clone(leaves);
      const snapshotNotifications = clone(notifications);
      txAborted = false;
      try {
        return await fn(fakeSession);
      } catch (err) {
        leaves = snapshotLeaves;
        notifications = snapshotNotifications;
        txAborted = true;
        throw err;
      }
    },
  },
};

const loadLeaveController = () => {
  const originalLoad = Module._load;
  const target = path.resolve(__dirname, "../controllers/leaveController.js");
  delete require.cache[target];
  Module._load = function (request, parent, isMain) {
    if (
      parent &&
      parent.filename === target &&
      mocks[request]
    ) {
      return mocks[request];
    }
    return originalLoad.call(this, request, parent, isMain);
  };
  try {
    return require(target);
  } finally {
    Module._load = originalLoad;
  }
};

const makeRes = () => ({
  statusCode: 200,
  body: null,
  status(c) { this.statusCode = c; return this; },
  json(b) { this.body = b; return this; },
});

const leaveController = loadLeaveController();

beforeEach(() => {
  leaves = [];
  notifications = [];
  users = [
    { _id: ids.hodUser, role: "HOD", department: "Computer Science", isActive: true },
  ];
  students = [
    { _id: ids.student, studentName: "Ada Student", department: "Computer Science" },
  ];
  teachers = [
    { _id: ids.teacher, teacherName: "Alan Teacher", departments: [ids.department] },
  ];
  departments = [
    { _id: ids.department, departmentName: "Computer Science" },
  ];
  failNextNotificationCreate = false;
  failNextNotificationInsertMany = false;
  failNextSetSentFlag = false;
  failRollback = false;
  fakeSession = null;
  txAborted = false;
});

afterEach(() => {
  fakeSession = null;
});

test("approveLeave rolls back on notification failure and succeeds on retry without duplicates", async () => {
  const leaveId = "660000000000000000000601";
  leaves.push({
    _id: leaveId,
    applicantId: ids.student,
    applicantType: "STUDENT",
    status: "PENDING_HOD",
    teacherApproval: true,
    hodApproval: false,
    approvedBy: null,
  });

  failNextNotificationCreate = true;
  const failRes = makeRes();
  await leaveController.approveLeave(
    { params: { id: leaveId }, user: { userId: ids.hodUser, role: "HOD" } },
    failRes
  );
  assert.equal(failRes.statusCode, 500);
  assert.equal(leaves[0].status, "PENDING_HOD");
  assert.equal(leaves[0].hodApproval, false);
  assert.equal(leaves[0].approvedBy, null);
  assert.equal(notifications.length, 0);

  // Retry succeeds and delivers notification
  const retryRes = makeRes();
  await leaveController.approveLeave(
    { params: { id: leaveId }, user: { userId: ids.hodUser, role: "HOD" } },
    retryRes
  );
  assert.equal(retryRes.statusCode, 200);
  assert.equal(retryRes.body.leave.status, "APPROVED");
  assert.equal(retryRes.body.leave.approvalNotificationSent, true);
  assert.equal(notifications.length, 1);
  assert.equal(notifications[0].title, "Leave Approved");

  // Subsequent call returns 409 with no duplicate notification
  const dupRes = makeRes();
  await leaveController.approveLeave(
    { params: { id: leaveId }, user: { userId: ids.hodUser, role: "HOD" } },
    dupRes
  );
  assert.equal(dupRes.statusCode, 409);
  assert.equal(notifications.length, 1);
});

test("approveLeave recovers missing notification when leave was committed APPROVED with approvalNotificationSent=false", async () => {
  const leaveId = "660000000000000000000602";
  leaves.push({
    _id: leaveId,
    applicantId: ids.student,
    applicantType: "STUDENT",
    status: "PENDING_HOD",
    teacherApproval: true,
    hodApproval: false,
    approvedBy: null,
  });

  // Simulate notification failure AND rollback failure (leaving APPROVED + approvalNotificationSent: false)
  failNextNotificationCreate = true;
  failRollback = true;
  const failRes = makeRes();
  await leaveController.approveLeave(
    { params: { id: leaveId }, user: { userId: ids.hodUser, role: "HOD" } },
    failRes
  );
  assert.equal(failRes.statusCode, 500);
  assert.equal(leaves[0].status, "APPROVED");
  assert.equal(leaves[0].approvalNotificationSent, false);
  assert.equal(notifications.length, 0);

  // Retry recovers and sends the missing notification
  const recoverRes = makeRes();
  await leaveController.approveLeave(
    { params: { id: leaveId }, user: { userId: ids.hodUser, role: "HOD" } },
    recoverRes
  );
  assert.equal(recoverRes.statusCode, 200);
  assert.equal(recoverRes.body.leave.status, "APPROVED");
  assert.equal(recoverRes.body.leave.approvalNotificationSent, true);
  assert.equal(notifications.length, 1);

  // Next retry gets 409 with no duplicate notification
  const dupRes = makeRes();
  await leaveController.approveLeave(
    { params: { id: leaveId }, user: { userId: ids.hodUser, role: "HOD" } },
    dupRes
  );
  assert.equal(dupRes.statusCode, 409);
  assert.equal(notifications.length, 1);
});

test("approveLeave is idempotent when notification already exists before sent flag was persisted", async () => {
  const leaveId = "660000000000000000000603";
  leaves.push({
    _id: leaveId,
    applicantId: ids.student,
    applicantType: "STUDENT",
    status: "PENDING_HOD",
    teacherApproval: true,
    hodApproval: false,
    approvedBy: null,
  });

  // Notification succeeds, but persisting approvalNotificationSent=true fails
  failNextSetSentFlag = true;
  const partialRes = makeRes();
  await leaveController.approveLeave(
    { params: { id: leaveId }, user: { userId: ids.hodUser, role: "HOD" } },
    partialRes
  );
  assert.equal(partialRes.statusCode, 500);
  assert.equal(leaves[0].status, "APPROVED");
  assert.equal(leaves[0].approvalNotificationSent, false);
  assert.equal(notifications.length, 1);

  // Retry marks approvalNotificationSent=true without creating a second notification
  const retryRes = makeRes();
  await leaveController.approveLeave(
    { params: { id: leaveId }, user: { userId: ids.hodUser, role: "HOD" } },
    retryRes
  );
  assert.equal(retryRes.statusCode, 200);
  assert.equal(retryRes.body.leave.approvalNotificationSent, true);
  assert.equal(notifications.length, 1);
});

test("approveLeave rejects legacy APPROVED leaves without approvalNotificationSent as 409", async () => {
  const leaveId = "660000000000000000000604";
  leaves.push({
    _id: leaveId,
    applicantId: ids.student,
    applicantType: "STUDENT",
    status: "APPROVED",
    teacherApproval: true,
    hodApproval: true,
    approvedBy: ids.hodUser,
  });

  const res = makeRes();
  await leaveController.approveLeave(
    { params: { id: leaveId }, user: { userId: ids.hodUser, role: "HOD" } },
    res
  );
  assert.equal(res.statusCode, 409);
  assert.equal(notifications.length, 0);
});

test("approveLeave executes inside transaction session when replica-set session is available", async () => {
  const leaveId = "660000000000000000000605";
  leaves.push({
    _id: leaveId,
    applicantId: ids.student,
    applicantType: "STUDENT",
    status: "PENDING_HOD",
    teacherApproval: true,
    hodApproval: false,
    approvedBy: null,
  });

  fakeSession = { id: "tx-session-1" };
  failNextNotificationCreate = true;

  const failRes = makeRes();
  await leaveController.approveLeave(
    { params: { id: leaveId }, user: { userId: ids.hodUser, role: "HOD" } },
    failRes
  );
  assert.equal(failRes.statusCode, 500);
  assert.equal(txAborted, true);
  assert.equal(leaves[0].status, "PENDING_HOD");
  assert.equal(notifications.length, 0);

  const okRes = makeRes();
  await leaveController.approveLeave(
    { params: { id: leaveId }, user: { userId: ids.hodUser, role: "HOD" } },
    okRes
  );
  assert.equal(okRes.statusCode, 200);
  assert.equal(leaves[0].status, "APPROVED");
  assert.equal(leaves[0]._lastOpts.session, fakeSession);
  assert.equal(notifications.length, 1);
  assert.equal(notifications[0]._lastOpts.session, fakeSession);
});

test("recommendLeave handles partial notification failure idempotently and blocks teacher leaves", async () => {
  const studentLeaveId = "660000000000000000000606";
  const teacherLeaveId = "660000000000000000000607";
  leaves.push(
    {
      _id: studentLeaveId,
      applicantId: ids.student,
      applicantType: "STUDENT",
      status: "PENDING_TEACHER",
      teacherApproval: false,
    },
    {
      _id: teacherLeaveId,
      applicantId: ids.teacher,
      applicantType: "TEACHER",
      status: "PENDING_HOD",
      teacherApproval: false,
    }
  );

  // Applicant notification succeeds, HOD notification fails
  failNextNotificationInsertMany = true;
  const partialRes = makeRes();
  await leaveController.recommendLeave(
    { params: { id: studentLeaveId }, user: { userId: ids.teacherUser, role: "TEACHER" } },
    partialRes
  );
  assert.equal(partialRes.statusCode, 500);
  assert.equal(leaves[0].status, "PENDING_HOD");
  assert.equal(leaves[0].recommendationNotificationSent, false);
  assert.equal(notifications.length, 1);

  // Retry delivers HOD notification without duplicating applicant notification
  const retryRes = makeRes();
  await leaveController.recommendLeave(
    { params: { id: studentLeaveId }, user: { userId: ids.teacherUser, role: "TEACHER" } },
    retryRes
  );
  assert.equal(retryRes.statusCode, 200);
  assert.equal(retryRes.body.leave.recommendationNotificationSent, true);
  assert.equal(notifications.length, 2);

  // Duplicate recommendation returns 409
  const dupRes = makeRes();
  await leaveController.recommendLeave(
    { params: { id: studentLeaveId }, user: { userId: ids.teacherUser, role: "TEACHER" } },
    dupRes
  );
  assert.equal(dupRes.statusCode, 409);

  // Teacher leave already at PENDING_HOD cannot be recommended -> 409
  const teacherRecRes = makeRes();
  await leaveController.recommendLeave(
    { params: { id: teacherLeaveId }, user: { userId: ids.teacherUser, role: "TEACHER" } },
    teacherRecRes
  );
  assert.equal(teacherRecRes.statusCode, 409);
});

test("rejectLeave rolls back to prior pending status on notification failure and retries cleanly", async () => {
  const leaveId = "660000000000000000000608";
  leaves.push({
    _id: leaveId,
    applicantId: ids.student,
    applicantType: "STUDENT",
    status: "PENDING_TEACHER",
    teacherApproval: false,
    approvedBy: null,
  });

  failNextNotificationCreate = true;
  const failRes = makeRes();
  await leaveController.rejectLeave(
    { params: { id: leaveId }, user: { userId: ids.hodUser, role: "HOD" } },
    failRes
  );
  assert.equal(failRes.statusCode, 500);
  assert.equal(leaves[0].status, "PENDING_TEACHER");
  assert.equal(leaves[0].approvedBy, null);
  assert.equal(notifications.length, 0);

  const retryRes = makeRes();
  await leaveController.rejectLeave(
    { params: { id: leaveId }, user: { userId: ids.hodUser, role: "HOD" } },
    retryRes
  );
  assert.equal(retryRes.statusCode, 200);
  assert.equal(retryRes.body.leave.status, "REJECTED");
  assert.equal(retryRes.body.leave.rejectionNotificationSent, true);
  assert.equal(notifications.length, 1);

  const dupRes = makeRes();
  await leaveController.rejectLeave(
    { params: { id: leaveId }, user: { userId: ids.hodUser, role: "HOD" } },
    dupRes
  );
  assert.equal(dupRes.statusCode, 409);
  assert.equal(notifications.length, 1);
});

test("Leave and Notification Mongoose schemas define notification recovery and eventKey index", () => {
  assert.ok(RealLeave.schema.path("approvalNotificationSent"));
  assert.ok(RealLeave.schema.path("recommendationNotificationSent"));
  assert.ok(RealLeave.schema.path("rejectionNotificationSent"));
  assert.ok(RealNotification.schema.path("eventKey"));

  const indexes = RealNotification.schema.indexes();
  const eventKeyIndex = indexes.find(([fields]) => fields.eventKey === 1);
  assert.ok(eventKeyIndex);
  assert.equal(eventKeyIndex[1].unique, true);
});
