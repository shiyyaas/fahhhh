const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const http = require("node:http");
const { after, before, beforeEach, mock, test } = require("node:test");
const Module = require("node:module");
const jwt = require("jsonwebtoken");
const bcrypt = require("bcryptjs");
const { setImmediate: nextTurn } = require("node:timers/promises");


process.env.JWT_SECRET = "audit-fixes-test-secret-key-32-bytes";

const ids = {
  hodUser: "660000000000000000000001",
  teacherUser: "660000000000000000000002",
  studentUser: "660000000000000000000003",
  teacher: "660000000000000000000011",
  teacher2: "660000000000000000000012",
  student: "660000000000000000000021",
  department: "660000000000000000000031",
  otherDepartment: "660000000000000000000032",
  batch: "660000000000000000000041",
  subject: "660000000000000000000051",
  leave: "660000000000000000000061",
  timetable: "660000000000000000000071",
};

const passwordHash = bcrypt.hashSync("Password@123", 4);

let users = [];
let teachers = [];
let students = [];
let batches = [];
let departments = [];
let subjects = [];
let leaves = [];
let notifications = [];
let attendanceRows = [];
let timetableRows = [];
let failNextUserCreate = false;
let failNextUserUpdate = false;
let subjectFindCalls = 0;

const clone = (v) => (v == null ? v : structuredClone(v));

const matchesEmail = (filterVal, docVal) => {
  if (!filterVal) return true;
  if (filterVal instanceof RegExp) return filterVal.test(docVal || "");
  return String(filterVal).toLowerCase() === String(docVal || "").toLowerCase();
};

const matches = (doc, filter = {}) => {
  if (!filter || Object.keys(filter).length === 0) return true;
  if (filter.$or) {
    return filter.$or.some((sub) => matches(doc, sub));
  }
  return Object.entries(filter).every(([k, v]) => {
    if (k === "_id" && v && typeof v === "object" && v.$ne) {
      return String(doc._id) !== String(v.$ne);
    }
    if (v && typeof v === "object" && "$in" in v) {
      const docVal = doc[k];
      if (Array.isArray(docVal)) {
        return docVal.some((item) => v.$in.some((target) => String(target) === String(item)));
      }
      return v.$in.some((target) => String(target) === String(docVal));
    }
    if (v instanceof RegExp) {
      return v.test(String(doc[k] || ""));
    }
    if (Array.isArray(doc[k])) {
      return doc[k].some((item) => String(item) === String(v));
    }
    if (v && typeof v === "object" && "$gt" in v) {
      return new Date(doc[k]) > new Date(v.$gt);
    }
    return String(doc[k]) === String(v);
  });
};

const makeChain = (arrOrItem, isArray = false) => {
  const chain = {
    _data: clone(arrOrItem),
    select() { return chain; },
    session() { return chain; },
    populate() {
      if (!isArray && chain._data && chain._data.batch && chain._data.subject && chain._data.teacher) {
        chain._data = {
          ...chain._data,
          batch: { _id: ids.batch, batchName: "2024-2028", department: "Computer Science" },
          subject: { _id: ids.subject, subjectName: "Algorithms", subjectCode: "CS201" },
          teacher: { _id: ids.teacher, teacherName: "Dr. Ada", employeeId: "EMP01" },
        };
      }
      return chain;
    },
    sort() { return chain; },
    lean() { return chain; },
    skip(n) {
      if (Array.isArray(chain._data)) chain._data = chain._data.slice(n);
      return chain;
    },
    limit(n) {
      if (Array.isArray(chain._data)) chain._data = chain._data.slice(0, n);
      return chain;
    },
    distinct(field) {
      const arr = Array.isArray(chain._data) ? chain._data : [];
      return Promise.resolve(arr.map((item) => item[field]));
    },
    then(resolve, reject) {
      if (chain._data && !Array.isArray(chain._data) && typeof chain._data === "object") {
        chain._data.toObject = () => {
          const copy = { ...chain._data };
          delete copy.toObject;
          delete copy.save;
          return copy;
        };
      }
      return Promise.resolve(chain._data).then(resolve, reject);
    },
  };
  return chain;
};

const withSave = (collection, doc) => {
  const editable = clone(doc);
  editable.save = async () => {
    const idx = collection.findIndex((d) => String(d._id) === String(editable._id));
    const clean = { ...editable };
    delete clean.save;
    delete clean.toObject;
    if (idx >= 0) collection[idx] = clean;
    return clean;
  };
  editable.toObject = () => {
    const clean = { ...editable };
    delete clean.save;
    delete clean.toObject;
    return clean;
  };
  return editable;
};

const mocks = {
  "../config/db": async () => {},
  "./config/db": async () => {},
  "../models/User": {
    async exists(filter) {
      return users.some((user) => matches(user, filter));
    },
    findById(id) {
      const u = users.find((x) => String(x._id) === String(id)) || null;
      if (!u) return makeChain(null);
      const editable = withSave(users, u);
      return {
        select() { return Promise.resolve(editable); },
        then(resolve, reject) { return Promise.resolve(editable).then(resolve, reject); },
      };
    },
    findOne(filter = {}) {
      const found = users.find((u) => {
        if (filter.email && !matchesEmail(filter.email, u.email)) return false;
        if (filter._id && filter._id.$ne && String(u._id) === String(filter._id.$ne)) return false;
        if (filter.resetPasswordToken && u.resetPasswordToken !== filter.resetPasswordToken) return false;
        if (filter.isActive !== undefined && u.isActive !== filter.isActive) return false;
        if (filter.resetPasswordExpires && filter.resetPasswordExpires.$gt && !(new Date(u.resetPasswordExpires) > filter.resetPasswordExpires.$gt)) return false;
        return true;
      }) || null;
      if (!found) return makeChain(null);
      const editable = withSave(users, found);
      return {
        select() { return Promise.resolve(editable); },
        then(resolve, reject) { return Promise.resolve(editable).then(resolve, reject); },
      };
    },
    find(filter = {}) {
      return makeChain(users.filter((u) => matches(u, filter)), true);
    },
    async create(data) {
      if (failNextUserCreate) {
        failNextUserCreate = false;
        throw new Error("Simulated User insert failure");
      }
      const doc = { _id: `6600000000000000000009${users.length + 1}`, tokenVersion: 0, isActive: true, ...data };
      users.push(doc);
      return withSave(users, doc);
    },
    async findByIdAndUpdate(id, update) {
      const idx = users.findIndex((u) => String(u._id) === String(id));
      if (idx < 0) return null;
      users[idx] = { ...users[idx], ...(update.$set || update) };
      return withSave(users, users[idx]);
    },
    async findOneAndUpdate(filter, update) {
      if (failNextUserUpdate) {
        failNextUserUpdate = false;
        throw Object.assign(new Error("Simulated duplicate email"), { code: 11000 });
      }
      const idx = users.findIndex((u) => matches(u, filter));
      if (idx < 0) return null;
      users[idx] = { ...users[idx], ...(update.$set || update) };
      return withSave(users, users[idx]);
    },
    async findOneAndDelete(filter) {
      const idx = users.findIndex((u) => matches(u, filter));
      if (idx < 0) return null;
      return users.splice(idx, 1)[0];
    },
  },
  "../models/Teacher": {
    findById(id) {
      const t = teachers.find((x) => String(x._id) === String(id)) || null;
      return makeChain(t);
    },
    findOne(filter = {}) {
      const found = teachers.find((t) => matches(t, filter)) || null;
      return makeChain(found);
    },
    find(filter = {}) {
      return makeChain(teachers.filter((t) => matches(t, filter)), true);
    },
    async countDocuments(filter = {}) {
      return teachers.filter((t) => matches(t, filter)).length;
    },
    exists(filter = {}) {
      return makeChain(teachers.some((t) => matches(t, filter)));
    },
    async create(data) {
      const doc = { _id: `6600000000000000000008${teachers.length + 1}`, ...data };
      teachers.push(doc);
      return withSave(teachers, doc);
    },
    findByIdAndUpdate(id, update) {
      const idx = teachers.findIndex((t) => String(t._id) === String(id));
      if (idx < 0) return makeChain(null);
      teachers[idx] = { ...teachers[idx], ...(update.$set || update) };
      return makeChain(teachers[idx]);
    },
    findOneAndUpdate(filter, update) {
      const idx = teachers.findIndex((t) => matches(t, filter));
      if (idx < 0) return makeChain(null);
      teachers[idx] = { ...teachers[idx], ...(update.$set || update) };
      for (const key of Object.keys(update.$unset || {})) delete teachers[idx][key];
      return makeChain(teachers[idx]);
    },
    async findByIdAndDelete(id) {
      const idx = teachers.findIndex((t) => String(t._id) === String(id));
      if (idx < 0) return null;
      return teachers.splice(idx, 1)[0];
    },
  },
  "../models/Student": {
    findById(id) {
      const s = students.find((x) => String(x._id) === String(id)) || null;
      return makeChain(s);
    },
    findOne(filter = {}) {
      const found = students.find((s) => matches(s, filter)) || null;
      return makeChain(found);
    },
    find(filter = {}) {
      return makeChain(students.filter((s) => matches(s, filter)), true);
    },
    async countDocuments(filter = {}) {
      return students.filter((s) => matches(s, filter)).length;
    },
    async exists(filter = {}) {
      return students.some((s) => matches(s, filter));
    },
    async create(data) {
      const doc = { _id: `6600000000000000000007${students.length + 1}`, ...data };
      students.push(doc);
      return withSave(students, doc);
    },
    async findByIdAndUpdate(id, update) {
      const idx = students.findIndex((s) => String(s._id) === String(id));
      if (idx < 0) return null;
      students[idx] = { ...students[idx], ...(update.$set || update) };
      return withSave(students, students[idx]);
    },
    async findOneAndUpdate(filter, update) {
      const idx = students.findIndex((s) => matches(s, filter));
      if (idx < 0) return null;
      students[idx] = { ...students[idx], ...(update.$set || update) };
      return clone(students[idx]);
    },
    async findByIdAndDelete(id) {
      const idx = students.findIndex((s) => String(s._id) === String(id));
      if (idx < 0) return null;
      return students.splice(idx, 1)[0];
    },
  },
  "../models/Batch": {
    findById(id) {
      const b = batches.find((x) => String(x._id) === String(id)) || null;
      return makeChain(b);
    },
    findOne(filter = {}) {
      const found = batches.find((b) => matches(b, filter)) || null;
      return makeChain(found);
    },
    find(filter = {}) {
      return makeChain(batches.filter((b) => matches(b, filter)), true);
    },
    async countDocuments(filter = {}) {
      return batches.filter((b) => matches(b, filter)).length;
    },
    async exists(filter = {}) {
      return batches.some((b) => matches(b, filter));
    },
    async create(data) {
      const doc = { _id: `6600000000000000000004${batches.length + 1}`, isActive: true, ...data };
      batches.push(doc);
      return clone(doc);
    },
    async updateMany(filter, update) {
      for (let i = 0; i < batches.length; i++) {
        if (matches(batches[i], filter)) {
          batches[i] = { ...batches[i], ...(update.$set || update) };
        }
      }
    },
  },
  "../models/Department": {
    findById(id) {
      const d = departments.find((x) => String(x._id) === String(id)) || null;
      return makeChain(d);
    },
    findOne(filter = {}) {
      const found = departments.find((d) => matches(d, filter)) || null;
      return makeChain(found);
    },
    find(filter = {}) {
      return makeChain(departments.filter((d) => matches(d, filter)), true);
    },
    async countDocuments(filter = {}) {
      return departments.filter((d) => matches(d, filter)).length;
    },
    async create(data) {
      const doc = { _id: `6600000000000000000003${departments.length + 1}`, ...data };
      departments.push(doc);
      return clone(doc);
    },
    async findByIdAndDelete(id) {
      const idx = departments.findIndex((d) => String(d._id) === String(id));
      if (idx < 0) return null;
      return departments.splice(idx, 1)[0];
    },
  },
  "../models/Subject": {
    findById(id) {
      return makeChain(subjects.find((subject) => String(subject._id) === String(id)) || null);
    },
    findOne(filter = {}) {
      return makeChain(subjects.find((s) => matches(s, filter)) || null);
    },
    find(filter = {}) {
      subjectFindCalls += 1;
      return makeChain(subjects.filter((s) => matches(s, filter)), true);
    },
    async countDocuments(filter = {}) {
      return subjects.filter((s) => matches(s, filter)).length;
    },
    async exists(filter = {}) {
      return subjects.some((s) => matches(s, filter));
    },
    async updateMany(filter, update) {
      if (update.$pull && update.$pull.teachers) {
        const pulled = String(update.$pull.teachers);
        for (const s of subjects) {
          if (matches(s, filter)) {
            s.teachers = (s.teachers || []).filter((id) => String(id) !== pulled);
          }
        }
      }
    },
    async findByIdAndDelete(id) {
      const idx = subjects.findIndex((s) => String(s._id) === String(id));
      if (idx < 0) return null;
      return subjects.splice(idx, 1)[0];
    },
  },
  "../models/Timetable": {
    find(filter = {}) {
      return makeChain(timetableRows.filter((row) => matches(row, filter)), true);
    },
    findOne(filter = {}) {
      return makeChain(timetableRows.find((t) => matches(t, filter)) || null);
    },
    findById(id) {
      return makeChain(timetableRows.find((t) => String(t._id) === String(id)) || null);
    },
    async create(data) {
      const doc = { _id: ids.timetable, isActive: true, ...data };
      timetableRows.push(doc);
      return clone(doc);
    },
    async deleteMany(filter = {}) {
      timetableRows = timetableRows.filter((t) => !matches(t, filter));
    },
  },
  "../models/Attendance": {
    find(filter = {}) {
      return makeChain(attendanceRows.filter((a) => matches(a, filter)), true);
    },
    async countDocuments(filter = {}) {
      return attendanceRows.filter((a) => matches(a, filter)).length;
    },
    async deleteMany(filter = {}) {
      attendanceRows = attendanceRows.filter((a) => !matches(a, filter));
    },
    async aggregate(pipeline) {
      const inIds = pipeline[0]?.$match?.student?.$in?.map((x) => String(x)) || [];
      return inIds.map((sid) => {
        const rows = attendanceRows.filter((a) => String(a.student) === sid);
        return {
          _id: sid,
          totalClasses: rows.length,
          presentClasses: rows.filter((r) => r.status === "Present").length,
          lateClasses: rows.filter((r) => r.status === "Late").length,
          absentClasses: rows.filter((r) => r.status === "Absent").length,
        };
      });
    },
  },
  "../models/Leave": {
    async create(data) {
      const doc = {
        _id: `6600000000000000000006${leaves.length + 1}`,
        status: "PENDING_TEACHER",
        teacherApproval: false,
        hodApproval: false,
        approvedBy: null,
        ...data,
      };
      leaves.push(doc);
      return clone(doc);
    },
    find(filter = {}) {
      return makeChain(leaves.filter((l) => matches(l, filter)), true);
    },
    findById(id) {
      return makeChain(leaves.find((l) => String(l._id) === String(id)) || null);
    },
    async findOneAndUpdate(filter, update) {
      const idx = leaves.findIndex((l) => matches(l, filter));
      if (idx < 0) return null;
      leaves[idx] = { ...leaves[idx], ...(update.$set || update) };
      return clone(leaves[idx]);
    },
    async deleteOne(filter) {
      const index = leaves.findIndex((leave) => matches(leave, filter));
      if (index >= 0) leaves.splice(index, 1);
    },
    async deleteMany(filter = {}) {
      leaves = leaves.filter((l) => !matches(l, filter));
    },
  },
  "../models/Notification": {
    async create(data) {
      const doc = { _id: `6600000000000000000005${notifications.length + 1}`, isRead: false, ...data };
      notifications.push(doc);
      return clone(doc);
    },
    async insertMany(docs) {
      const created = docs.map((d, i) => ({
        _id: `6600000000000000000005${notifications.length + i + 1}`,
        isRead: false,
        ...d,
      }));
      notifications.push(...created);
      return clone(created);
    },
    find(filter = {}) {
      return makeChain(notifications.filter((n) => matches(n, filter)), true);
    },
    async countDocuments(filter = {}) {
      return notifications.filter((n) => matches(n, filter)).length;
    },
    async deleteMany(filter = {}) {
      notifications = notifications.filter((n) => !matches(n, filter));
    },
  },
};

const transactionConnection = { readyState: 0 };
const transactionMongoose = { connection: transactionConnection, startSession() {} };

const originalStartSession = transactionMongoose.startSession;
const originalLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (
    request === "mongoose" &&
    parent &&
    parent.filename === path.resolve(__dirname, "../utils/runTransaction.js")
  ) {
    return transactionMongoose;
  }
  if (
    parent &&
    parent.filename.includes(`${path.sep}backend${path.sep}`) &&
    !parent.filename.includes(`${path.sep}test${path.sep}`) &&
    mocks[request]
  ) {
    return mocks[request];
  }
  return originalLoad.call(this, request, parent, isMain);
};

const app = require("../server");
const authController = require("../controllers/authController");
const passwordController = require("../controllers/passwordController");
const teacherController = require("../controllers/teacherController");
const studentController = require("../controllers/studentController");
const leaveController = require("../controllers/leaveController");
const batchController = require("../controllers/batchController");
const subjectController = require("../controllers/subjectController");
const departmentController = require("../controllers/departmentController");
const timetableController = require("../controllers/timetableController");
const dashboardController = require("../controllers/dashboardController");
const condonationController = require("../controllers/condonationController");
const notificationController = require("../controllers/notificationController");
const { verifyToken } = require("../middleware/authMiddleware");
const { createRateLimit, resetRateLimits } = require("../middleware/rateLimit");
const BatchModel = require("../models/Batch");

let server;
let baseUrl;

before(async () => {
  server = http.createServer(app);
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  baseUrl = `http://127.0.0.1:${server.address().port}`;
});

after(async () => {
  Module._load = originalLoad;
  if (server) await new Promise((resolve) => server.close(resolve));
});

const makeRes = () => {
  const headers = {};
  return {
    statusCode: 200,
    headers,
    setHeader(k, v) { headers[k.toLowerCase()] = v; },
    status(c) { this.statusCode = c; return this; },
    json(b) { this.body = b; return this; },
  };
};

beforeEach(() => {
  resetRateLimits();
  failNextUserCreate = false;
  failNextUserUpdate = false;
  subjectFindCalls = 0;

  users = [
    { _id: ids.hodUser, name: "HOD User", email: "hod@mescas.org", role: "HOD", department: "Computer Science", password: passwordHash, isActive: true, tokenVersion: 0 },
    { _id: ids.teacherUser, name: "Dr. Ada", email: "ada@mescas.org", role: "TEACHER", department: "Computer Science", phone: "1111111111", password: passwordHash, isActive: true, tokenVersion: 0 },
    { _id: ids.studentUser, name: "Student One", email: "student1@mescas.org", role: "STUDENT", department: "Computer Science", phone: "2222222222", password: passwordHash, isActive: true, tokenVersion: 0 },
  ];
  teachers = [
    { _id: ids.teacher, teacherName: "Dr. Ada", employeeId: "EMP01", email: "ada@mescas.org", phoneNo: "1111111111", departments: [ids.department] },
    { _id: ids.teacher2, teacherName: "Dr. Alan", employeeId: "EMP02", email: "alan@mescas.org", phoneNo: "3333333333", departments: [ids.department] },
  ];
  students = [
    { _id: ids.student, studentName: "Student One", registerNo: "REG001", email: "student1@mescas.org", phoneNo: "2222222222", batchId: ids.batch, department: "Computer Science" },
  ];
  departments = [
    { _id: ids.department, departmentName: "Computer Science", departmentCode: "CS", hodName: "HOD User" },
    { _id: ids.otherDepartment, departmentName: "Commerce", departmentCode: "COM", hodName: "Comm HOD" },
  ];
  batches = [
    { _id: ids.batch, batchName: "2024-2028", department: "Computer Science", startYear: 2024, endYear: 2028, classTeacher: ids.teacher, isActive: true },
  ];
  subjects = [
    { _id: ids.subject, subjectName: "Algorithms", subjectCode: "CS201", departments: [ids.department], teachers: [ids.teacher], isActive: true },
  ];
  leaves = [];
  notifications = [];
  attendanceRows = [];
  timetableRows = [];
});

test("C2: updateTeacher syncs User email/name/phone, normalizes email, and rejects duplicates with 409", async () => {
  const dupRes = makeRes();
  await teacherController.updateTeacher({
    params: { id: ids.teacher },
    user: { userId: ids.hodUser, role: "HOD" },
    body: { email: "student1@mescas.org" },
  }, dupRes);
  assert.equal(dupRes.statusCode, 409);

  const dupEmpRes = makeRes();
  await teacherController.updateTeacher({
    params: { id: ids.teacher },
    user: { userId: ids.hodUser, role: "HOD" },
    body: { employeeId: "EMP02" },
  }, dupEmpRes);
  assert.equal(dupEmpRes.statusCode, 409);

  const okRes = makeRes();
  await teacherController.updateTeacher({
    params: { id: ids.teacher },
    user: { userId: ids.hodUser, role: "HOD" },
    body: { email: "  ADA.NEW@MESCAS.ORG ", teacherName: "Prof. Ada", phoneNo: "9999999999" },
  }, okRes);
  assert.equal(okRes.statusCode, 200);
  assert.equal(okRes.body.teacher.email, "ada.new@mescas.org");

  // User document is synced, so login with new email succeeds and old email fails
  const oldLogin = makeRes();
  await authController.login({ body: { email: "ada@mescas.org", password: "Password@123" } }, oldLogin);
  assert.equal(oldLogin.statusCode, 401);

  const newLogin = makeRes();
  await authController.login({ body: { email: "ada.new@mescas.org", password: "Password@123" } }, newLogin);
  assert.equal(newLogin.statusCode, 200);
  assert.equal(newLogin.body.user.teacherId, ids.teacher);
  assert.equal(newLogin.body.user.name, "Prof. Ada");
  assert.equal(newLogin.body.user.phone, "9999999999");
  assert.equal(teachers[0].phoneNo, "9999999999");
});

test("standalone teacher update rolls back when user sync hits a duplicate email", async () => {
  const response = makeRes();
  delete teachers[0].phoneNo;
  failNextUserUpdate = true;
  await teacherController.updateTeacher({
    params: { id: ids.teacher },
    user: { userId: ids.hodUser, role: "HOD" },
    body: { email: "ada.new@mescas.org", teacherName: "Prof. Ada", phoneNo: "9999999999" },
  }, response);

  assert.equal(response.statusCode, 409);
  assert.equal(teachers[0].email, "ada@mescas.org");
  assert.equal(teachers[0].teacherName, "Dr. Ada");
  assert.equal(Object.hasOwn(teachers[0], "phoneNo"), false);
  assert.equal(users.find((user) => user._id === ids.teacherUser).email, "ada@mescas.org");
});

test("H1: self-service PUT /api/auth/profile updates own profile and syncs Student/Teacher", async () => {
  const token = jwt.sign({ userId: ids.studentUser, role: "STUDENT", tokenVersion: 0 }, process.env.JWT_SECRET);

  const res = await fetch(`${baseUrl}/api/auth/profile`, {
    method: "PUT",
    headers: {
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      userId: ids.hodUser,
      role: "HOD",
      name: "Updated Student",
      phone: "8888888888",
      email: "student1.new@mescas.org",
      currentPassword: "Password@123",
    }),
  });
  assert.equal(res.status, 200);
  const data = await res.json();
  assert.equal(data.user.role, "STUDENT");
  assert.equal(data.user.name, "Updated Student");
  assert.equal(data.user.email, "student1.new@mescas.org");
  assert.equal(students[0].studentName, "Updated Student");
  assert.equal(students[0].email, "student1.new@mescas.org");
  assert.equal(students[0].phoneNo, "8888888888");
});

test("profile email changes require the current password and clear old reset links", async () => {
  const user = users.find((entry) => entry._id === ids.studentUser);
  user.resetPasswordToken = "old-reset-token";
  user.resetPasswordExpires = new Date(Date.now() + 60_000);

  for (const currentPassword of [undefined, "incorrect", "Password@123"]) {
    const response = makeRes();
    await authController.updateProfile({
      user: { userId: user._id },
      body: { email: "updated@mescas.org", currentPassword },
    }, response);
    const correct = currentPassword === "Password@123";
    assert.equal(response.statusCode, correct ? 200 : 403);
    const saved = users.find((entry) => entry._id === user._id);
    assert.equal(saved.email, correct ? "updated@mescas.org" : user.email);
    assert.equal(saved.resetPasswordToken, correct ? null : "old-reset-token");
  }

  const response = makeRes();
  await authController.updateProfile({
    user: { userId: user._id },
    body: { email: "updated@mescas.org", phone: "8888888888" },
  }, response);
  assert.equal(response.statusCode, 200);
});

test("profile password checks are throttled per user across new email addresses", async (t) => {
  let now = Date.now();
  t.mock.method(Date, "now", () => now);
  const student = users.find((entry) => entry._id === ids.studentUser);
  const update = async (userId, body) => {
    const response = makeRes();
    await authController.updateProfile({ user: { userId }, body }, response);
    return response;
  };

  const attempts = await Promise.all(Array.from({ length: 6 }, (_, i) =>
    update(student._id, { email: `new-${i}@mescas.org`, currentPassword: "wrong" })
  ));
  assert.equal(attempts.filter((response) => response.statusCode === 403).length, 5);
  const limited = attempts.find((response) => response.statusCode === 429);
  assert.equal(limited.headers["retry-after"], "900");
  assert.equal(users.find((entry) => entry._id === student._id).email, student.email);
  assert.equal((await update(student._id, { name: "Updated Student" })).statusCode, 200);
  assert.equal((await update(ids.teacherUser, {
    email: "new-teacher@mescas.org", currentPassword: "Password@123",
  })).statusCode, 200);

  now += 15 * 60 * 1000;
  assert.equal((await update(student._id, {
    email: "new-student@mescas.org", currentPassword: "Password@123",
  })).statusCode, 200);
});

test("teacher update rejects an obsolete snapshot on transaction retry", async (t) => {
  const before = new Date("2026-12-01T00:00:00Z");
  const after = new Date("2026-12-01T00:00:01Z");
  teachers[0].updatedAt = before;
  transactionConnection.readyState = 1;
  t.after(() => { transactionConnection.readyState = 0; });
  t.mock.method(transactionMongoose, "startSession", async () => ({
    async withTransaction(operation) {
      await operation();
      // The first attempt aborts, then a concurrent update commits before retry.
      teachers[0].teacherName = "Concurrent update";
      teachers[0].updatedAt = after;
      await operation();
    },
    async endSession() {},
  }));

  const response = makeRes();
  await teacherController.updateTeacher({
    params: { id: ids.teacher },
    user: { userId: ids.hodUser, role: "HOD" },
    body: { teacherName: "Outdated update" },
  }, response);
  assert.equal(response.statusCode, 409);
  assert.equal(teachers[0].teacherName, "Concurrent update");
});

test("H3: resetPassword increments tokenVersion and invalidates previously issued JWTs", async () => {
  const crypto = require("node:crypto");
  const rawToken = crypto.randomBytes(32).toString("hex");
  users[2].resetPasswordToken = crypto.createHash("sha256").update(rawToken).digest("hex");
  users[2].resetPasswordExpires = new Date(Date.now() + 60_000);

  const loginRes = makeRes();
  await authController.login({ body: { email: "student1@mescas.org", password: "Password@123" } }, loginRes);
  assert.equal(loginRes.statusCode, 200);
  const oldJwt = loginRes.body.token;

  // Before reset, oldJwt passes verifyToken
  let nextBefore = false;
  await verifyToken({ headers: { authorization: `Bearer ${oldJwt}` } }, makeRes(), () => { nextBefore = true; });
  assert.equal(nextBefore, true);

  // Reset password
  const resetRes = makeRes();
  await passwordController.resetPassword({ body: { token: rawToken, newPassword: "NewPassword@123" } }, resetRes);
  assert.equal(resetRes.statusCode, 200);
  assert.equal(users[2].tokenVersion, 1);

  // Old JWT is now rejected with 401
  const rejectedRes = makeRes();
  let nextAfter = false;
  await verifyToken({ headers: { authorization: `Bearer ${oldJwt}` } }, rejectedRes, () => { nextAfter = true; });
  assert.equal(nextAfter, false);
  assert.equal(rejectedRes.statusCode, 401);
});

test("M1: rate limiter scopes exponential backoff to the requesting IP and email", () => {
  const limiter = createRateLimit({
    windowMs: 60_000,
    maxPerIpEmail: 3,
    maxPerIp: 50,
    accountBackoffThreshold: 2,
    baseBackoffMs: 5_000,
    maxBackoffMs: 60_000,
  });

  // Three requests from one IP/email pair: the third is rate-limited.
  for (let i = 0; i < 3; i++) {
    const res = makeRes();
    let called = false;

    limiter(
      { path: "/login", method: "POST", ip: "10.0.0.1", body: { email: "usera@mescas.org" } },
      res,
      () => { called = true; },
    );

    if (i < 2) {
      assert.equal(called, true);
    } else {
      assert.equal(called, false);
      assert.equal(res.statusCode, 429);
    }
  }

  // Another student behind the same NAT IP is not locked out.
  const userBRes = makeRes();
  let userBCalled = false;

  limiter(
    { path: "/login", method: "POST", ip: "10.0.0.1", body: { email: "userb@mescas.org" } },
    userBRes,
    () => { userBCalled = true; },
  );

  assert.equal(userBCalled, true);

  // The same email from a different IP is not globally locked out.
  const otherIpRes = makeRes();
  let otherIpCalled = false;

  limiter(
    { path: "/login", method: "POST", ip: "198.51.100.42", body: { email: "usera@mescas.org" } },
    otherIpRes,
    () => { otherIpCalled = true; },
  );

  assert.equal(otherIpCalled, true);
});

test("M1: rate limiter bounds email keys and only clears auth buckets after login", () => {
  const limiter = createRateLimit({
    windowMs: 60_000,
    maxPerIpEmail: 1,
    maxPerIp: 10,
    accountBackoffThreshold: 1,
    baseBackoffMs: 60_000,
    maxBackoffMs: 60_000,
    resetOnSuccessPath: "/login",
  });
  const email = "user@mescas.org";
  const makeRequest = (path, requestEmail = email) => {
    const res = makeRes();
    let finish;
    res.on = (event, listener) => {
      if (event === "finish") finish = listener;
      return res;
    };
    let called = false;
    limiter(
      { path, ip: "192.0.2.1", body: { email: requestEmail } },
      res,
      () => { called = true; },
    );
    return {
      called,
      res,
      finish: () => finish?.(),
    };
  };

  const oversizedEmail = "a".repeat(100_000);
  assert.equal(makeRequest("/login", oversizedEmail).called, true);
  assert.equal(makeRequest("/login", oversizedEmail).called, true);

  resetRateLimits();
  const forgotPassword = makeRequest("/forgot-password");
  assert.equal(forgotPassword.called, true);
  forgotPassword.res.statusCode = 200;
  forgotPassword.finish();
  assert.equal(makeRequest("/login").called, false);

  resetRateLimits();
  const successfulLogin = makeRequest("/login");
  assert.equal(successfulLogin.called, true);
  successfulLogin.res.statusCode = 200;
  successfulLogin.finish();
  assert.equal(makeRequest("/login").called, true);
});

test("M1: per-account backoff doubles Retry-After each time a block expires and the account is attempted again", () => {
  const limiter = createRateLimit({
    windowMs: 600_000,
    maxPerIpEmail: 50,
    maxPerIp: 50,
    accountBackoffThreshold: 2,
    baseBackoffMs: 5_000,
    maxBackoffMs: 60_000,
  });
  let now = 1_000_000;
  const clock = mock.method(Date, "now", () => now);

  const attempt = () => {
    const res = makeRes();
    let allowed = false;
    limiter({ ip: "203.0.113.7", body: { email: "userc@mescas.org" } }, res, () => { allowed = true; });
    return { res, allowed };
  };

  try {
    assert.equal(attempt().allowed, true);
    assert.equal(attempt().allowed, true);

    const retryAfterSeconds = [];
    for (let block = 0; block < 3; block++) {
      const blocked = attempt();
      assert.equal(blocked.allowed, false);
      assert.equal(blocked.res.statusCode, 429);
      const retryAfter = Number(blocked.res.headers["retry-after"]);
      retryAfterSeconds.push(retryAfter);

      now += retryAfter * 1000 + 1;
      assert.equal(attempt().allowed, true);
    }

    assert.deepEqual(retryAfterSeconds, [5, 10, 20]);
  } finally {
    clock.mock.restore();
  }
});

test("M2 & M3: leave state machine prevents skipping recommendation, double approval, and approves teacher leaves", async () => {
  // Student leave starts at PENDING_TEACHER
  const applyRes = makeRes();
  await leaveController.applyLeave({
    user: { userId: ids.studentUser, role: "STUDENT" },
    body: { reason: "Fever", fromDate: "2026-12-01", toDate: "2026-12-02" },
  }, applyRes);
  assert.equal(applyRes.statusCode, 201);
  const leaveId = applyRes.body.leave._id;
  assert.equal(applyRes.body.leave.status, "PENDING_TEACHER");

  // Cannot approve directly without teacher recommendation -> 409
  const skipRes = makeRes();
  await leaveController.approveLeave({ params: { id: leaveId }, user: { userId: ids.hodUser, role: "HOD" } }, skipRes);
  assert.equal(skipRes.statusCode, 409);

  // Recommend -> PENDING_HOD
  const recRes = makeRes();
  await leaveController.recommendLeave({ params: { id: leaveId }, user: { userId: ids.teacherUser, role: "TEACHER" } }, recRes);
  assert.equal(recRes.statusCode, 200);
  assert.equal(recRes.body.leave.status, "PENDING_HOD");

  // Approve -> APPROVED
  const app1 = makeRes();
  await leaveController.approveLeave({ params: { id: leaveId }, user: { userId: ids.hodUser, role: "HOD" } }, app1);
  assert.equal(app1.statusCode, 200);

  // Second approval -> 409 (no duplicate notification)
  const notifCountBefore = notifications.length;
  const app2 = makeRes();
  await leaveController.approveLeave({ params: { id: leaveId }, user: { userId: ids.hodUser, role: "HOD" } }, app2);
  assert.equal(app2.statusCode, 409);
  assert.equal(notifications.length, notifCountBefore);

  // Teacher leave starts directly at PENDING_HOD
  const teacherApply = makeRes();
  await leaveController.applyLeave({
    user: { userId: ids.teacherUser, role: "TEACHER" },
    body: { reason: "Conference", fromDate: "2026-12-05", toDate: "2026-12-06" },
  }, teacherApply);
  assert.equal(teacherApply.statusCode, 201);
  assert.equal(teacherApply.body.leave.status, "PENDING_HOD");
});

test("the sample reset URL serves the password reset form and script", async () => {
  const response = await fetch(`${baseUrl}/reset-password?token=${"a".repeat(64)}`);
  assert.equal(response.status, 200);
  assert.equal(response.redirected, false);
  assert.equal(response.headers.get("cache-control"), "no-store");
  const html = await response.text();
  assert.match(html, /id="new-password"/);
  assert.match(html, /id="confirm-password"/);
  assert.match(html, /src="\/reset-password\/reset\.js"/);

  const script = await fetch(`${baseUrl}/reset-password/reset.js`);
  assert.equal(script.status, 200);
  assert.match(await script.text(), /\/api\/auth\/reset-password/);
});

test("reset form checks confirmation and handles only invalid links as terminal", async () => {
  const { runInNewContext } = require("node:vm");
  const form = {
    hidden: true,
    querySelector: () => ({}),
    addEventListener(event, listener) { this.submit = listener; },
    reset() {},
  };
  const password = { value: "Password@123" };
  const confirmation = { value: "different", focus() {} };
  const status = {};
  const elements = {
    "reset-form": form,
    "new-password": password,
    "confirm-password": confirmation,
    "reset-status": status,
  };
  let requests = 0;
  let result = { message: "Password must be at least 8 characters long." };
  runInNewContext(fs.readFileSync(path.join(__dirname, "../public/reset-password/reset.js"), "utf8"), {
    document: { getElementById: (id) => elements[id] },
    window: {
      location: { search: `?token=${"a".repeat(64)}` },
      history: { replaceState() {} },
    },
    URLSearchParams,
    fetch: async () => {
      requests++;
      return { ok: false, json: async () => result };
    },
  });
  const event = { preventDefault() {} };
  await form.submit(event);
  assert.equal(requests, 0);
  assert.equal(status.textContent, "Passwords do not match.");

  confirmation.value = password.value;
  await form.submit(event);
  assert.equal(requests, 1);
  assert.equal(form.hidden, false);

  result = { code: "INVALID_RESET_TOKEN" };
  await form.submit(event);
  assert.equal(requests, 2);
  assert.equal(form.hidden, true);
  assert.match(status.textContent, /Request a new link/);
});

test("M4, M8, M11, L1, L2, L9: server middleware handles request errors and public avatar URLs", async () => {
  // M4: POST with no body / no Content-Type -> 400 (not 500)
  const noBodyLogin = await fetch(`${baseUrl}/api/auth/login`, { method: "POST" });
  assert.equal(noBodyLogin.status, 400);

  // L1: Malformed JSON -> 400 JSON
  const badJson = await fetch(`${baseUrl}/api/auth/login`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: "{bad-json",
  });
  assert.equal(badJson.status, 400);
  assert.equal((await badJson.json()).success, false);

  // L1: Non-multipart / missing boundary -> 400 JSON
  const token = jwt.sign({ userId: ids.studentUser, role: "STUDENT", tokenVersion: 0 }, process.env.JWT_SECRET);
  const badMultipart = await fetch(`${baseUrl}/api/upload/avatar`, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${token}`,
      "Content-Type": "multipart/form-data",
    },
    body: "not-multipart",
  });
  assert.equal(badMultipart.status, 400);

  // L2: Unknown route -> 404 JSON
  const notFound = await fetch(`${baseUrl}/api/non-existent-route`);
  assert.equal(notFound.status, 404);
  const nfJson = await notFound.json();
  assert.equal(nfJson.success, false);
  assert.equal(nfJson.message, "Route not found");

  // M8: Security headers & no X-Powered-By
  assert.equal(notFound.headers.get("x-powered-by"), null);
  assert.equal(notFound.headers.get("x-content-type-options"), "nosniff");
  assert.equal(notFound.headers.get("x-frame-options"), "DENY");
  assert.equal(notFound.headers.get("referrer-policy"), "no-referrer");
  assert.ok(notFound.headers.get("content-security-policy"));
  assert.ok(notFound.headers.get("permissions-policy"));

  // Avatar image URLs are public because image widgets cannot attach auth headers.
  const uploadsUnauth = await fetch(`${baseUrl}/uploads/test.png`);
  assert.equal(uploadsUnauth.status, 404);
});

test("M5 & M7: getTeachers avoids N+1 Subject queries and list endpoints return pagination metadata", async () => {
  const res = makeRes();
  await teacherController.getTeachers({
    user: { userId: ids.hodUser, role: "HOD" },
    query: { page: "1", limit: "1" },
  }, res);
  assert.equal(res.statusCode, 200);
  assert.equal(subjectFindCalls, 1);
  assert.equal(res.body.teachers.length, 1);
  assert.equal(res.body.total, 2);
  assert.equal(res.body.totalPages, 2);

  // condonation limit is capped at 100
  const condRes = makeRes();
  await condonationController.getEligibleStudents({
    user: { userId: ids.hodUser, role: "HOD" },
    query: { limit: "100000" },
  }, condRes);
  assert.equal(condRes.statusCode, 200);
  assert.equal(condRes.body.limit, 100);
});

test("M6: createStudent rolls back on User failure and deletes cascade cleanly", async () => {
  failNextUserCreate = true;
  const failRes = makeRes();
  await studentController.createStudent({
    user: { userId: ids.hodUser, role: "HOD" },
    body: {
      studentName: "Rollback Student",
      registerNo: "REG999",
      email: "rollback@mescas.org",
      batchId: ids.batch,
    },
  }, failRes);
  assert.equal(failRes.statusCode, 500);
  assert.equal(students.some((s) => s.email === "rollback@mescas.org"), false);

  // Cascade delete student
  attendanceRows.push({ _id: "att1", student: ids.student, subject: ids.subject, batch: ids.batch, status: "Present" });
  leaves.push({ _id: "lv1", applicantType: "STUDENT", applicantId: ids.student, status: "PENDING_TEACHER" });
  notifications.push({ _id: "n1", recipientRole: "STUDENT", recipientId: ids.student, title: "Hi", message: "Msg" });

  const delStudentRes = makeRes();
  await studentController.deleteStudent({ params: { id: ids.student } }, delStudentRes);
  assert.equal(delStudentRes.statusCode, 200);
  assert.equal(users.some((u) => u.email === "student1@mescas.org"), false);
  assert.equal(attendanceRows.length, 0);
  assert.equal(leaves.length, 0);
  assert.equal(notifications.length, 0);

  // deleteDepartment blocks when teachers/batches/subjects still exist -> 409
  const delDeptRes = makeRes();
  await departmentController.deleteDepartment({ params: { id: ids.department } }, delDeptRes);
  assert.equal(delDeptRes.statusCode, 409);

  // Subject deletion preserves attendance history by blocking deletion.
  attendanceRows.push({ _id: "att2", student: "other", subject: ids.subject, batch: ids.batch, status: "Absent" });
  timetableRows.push({ _id: "tt1", subject: ids.subject, batch: ids.batch, teacher: ids.teacher });
  const delSubRes = makeRes();
  await subjectController.deleteSubject({ params: { id: ids.subject } }, delSubRes);
  assert.equal(delSubRes.statusCode, 409);
  assert.equal(attendanceRows.length, 1);
  assert.equal(subjects.some((subject) => subject._id === ids.subject), true);

  attendanceRows = [];
  const delSubWithoutHistoryRes = makeRes();
  await subjectController.deleteSubject({ params: { id: ids.subject } }, delSubWithoutHistoryRes);
  assert.equal(delSubWithoutHistoryRes.statusCode, 200);
  assert.equal(timetableRows.length, 0);
});

for (const [model, id, handler, relatedWrites] of [
  ["Student", ids.student, studentController.deleteStudent, 4],
  ["Teacher", ids.teacher, teacherController.deleteTeacher, 6],
  ["Subject", ids.subject, subjectController.deleteSubject, 1],
]) {
  test(`deleting a ${model} serializes all writes on the transaction session`, async (t) => {
    const session = { withTransaction: async (fn) => fn(), endSession: async () => {} };
    transactionConnection.readyState = 1;
    t.after(() => { transactionConnection.readyState = 0; });
    t.mock.method(transactionMongoose, "startSession", async () => session);

    let inFlight = 0;
    let peakInFlight = 0;
    let completed = 0;
    for (const [name, methods] of Object.entries(mocks)) {
      if (!name.startsWith("../models/")) continue;
      for (const method of ["findByIdAndDelete", "findOneAndDelete", "deleteMany", "updateMany"]) {
        if (!methods[method]) continue;
        const write = methods[method];
        t.mock.method(methods, method, async (...args) => {
          assert.equal(args.at(-1)?.session, session);
          peakInFlight = Math.max(peakInFlight, ++inFlight);
          try {
            await nextTurn();
            const result = await write(...args);
            completed++;
            return result;
          } finally {
            inFlight--;
          }
        });
      }
    }

    const res = makeRes();
    await handler({ params: { id } }, res);
    assert.equal(res.statusCode, 200);
    assert.equal(completed, 1 + relatedWrites);
    assert.equal(peakInFlight, 1, "writes on the same session must not overlap");
  });
}

test("M9: Batch names are unique per department, not globally", async () => {
  // Check Batch schema indexes
  const indexes = BatchModel.schema.indexes();
  assert.ok(indexes.some(([keys, opts]) => opts.unique && keys.batchName === 1 && keys.department === 1));
  assert.equal(BatchModel.schema.path("batchName").options.unique, undefined);

  // Same batchName in Commerce HOD succeeds even though Computer Science already has "2024-2028"
  users.push({ _id: "660000000000000000000099", role: "HOD", department: "Commerce", isActive: true });
  const commRes = makeRes();
  await batchController.createBatch({
    user: { userId: "660000000000000000000099", role: "HOD" },
    body: { batchName: "2024-2028", department: "Commerce", startYear: 2024, endYear: 2028 },
  }, commRes);
  assert.equal(commRes.statusCode, 201);

  // Duplicate in same department -> 409
  const dupCsRes = makeRes();
  await batchController.createBatch({
    user: { userId: ids.hodUser, role: "HOD" },
    body: { batchName: "2024-2028", department: "Computer Science", startYear: 2024, endYear: 2028 },
  }, dupCsRes);
  assert.equal(dupCsRes.statusCode, 409);
});

test("M12, L3, L4, L5, L6, L7: dead code removed, validation 400/409, and timetable create returns populated doc", async () => {
  assert.equal(fs.existsSync(path.join(__dirname, "../controllers/uploadController.js")), false);
  assert.equal(dashboardController.getDashboardStats, undefined);

  // L3: createStudent without registerNo -> 400
  const missingReg = makeRes();
  await studentController.createStudent({
    user: { userId: ids.hodUser, role: "HOD" },
    body: { studentName: "No Reg", email: "noreg@mescas.org", batchId: ids.batch },
  }, missingReg);
  assert.equal(missingReg.statusCode, 400);

  // L4: duplicate registerNo -> 409 specific message
  const dupReg = makeRes();
  await studentController.createStudent({
    user: { userId: ids.hodUser, role: "HOD" },
    body: { studentName: "Dup Reg", registerNo: "REG001", email: "new@mescas.org", batchId: ids.batch },
  }, dupReg);
  assert.equal(dupReg.statusCode, 409);
  assert.equal(dupReg.body.message, "Register number already exists");

  // L5: createTimetable returns populated batch/subject/teacher
  const ttRes = makeRes();
  await timetableController.createTimetable({
    user: { userId: ids.hodUser, role: "HOD" },
    body: {
      batch: ids.batch,
      subject: ids.subject,
      teacher: ids.teacher,
      day: "Monday",
      startTime: "09:00",
      endTime: "10:00",
    },
  }, ttRes);
  assert.equal(ttRes.statusCode, 201);
  assert.equal(ttRes.body.timetable.batch.batchName, "2024-2028");
  assert.equal(ttRes.body.timetable.subject.subjectCode, "CS201");
  assert.equal(ttRes.body.timetable.teacher.teacherName, "Dr. Ada");

  // L7: createDepartment initializes HOD's own department cleanly
  users.push({ _id: "660000000000000000000088", role: "HOD", department: "Physics", isActive: true });
  const deptBad = makeRes();
  await departmentController.createDepartment({
    user: { userId: "660000000000000000000088", role: "HOD" },
    body: { departmentName: "Physics" },
  }, deptBad);
  assert.equal(deptBad.statusCode, 400);

  const deptOk = makeRes();
  await departmentController.createDepartment({
    user: { userId: "660000000000000000000088", role: "HOD" },
    body: { departmentName: "Physics", departmentCode: "phy", hodName: "Dr. Bohr" },
  }, deptOk);
  assert.equal(deptOk.statusCode, 201);
  assert.equal(deptOk.body.department.departmentCode, "PHY");
});

test("getNotifications defaults to 20 notifications and accepts custom paging", async () => {
  for (let i = 1; i <= 25; i++) {
    notifications.push({
      _id: `6600000000000000000009${String(i).padStart(2, "0")}`,
      recipientId: ids.student,
      recipientRole: "STUDENT",
      title: `Alert ${i}`,
      message: `Message ${i}`,
      isRead: false,
    });
  }

  // The default page is bounded even when the caller omits paging parameters.
  const fullRes = makeRes();
  await notificationController.getNotifications({
    params: { userId: ids.student },
    notificationRecipientIds: [ids.studentUser, ids.student],
    query: {},
  }, fullRes);
  assert.equal(fullRes.statusCode, 200);
  assert.equal(fullRes.body.notifications.length, 20);
  assert.equal(fullRes.body.total, 25);
  assert.equal(fullRes.body.totalPages, 2);
  assert.equal(fullRes.body.page, 1);
  assert.equal(fullRes.body.limit, 20);

  // Explicit pagination params still return the requested slice
  const pagedRes = makeRes();
  await notificationController.getNotifications({
    params: { userId: ids.student },
    notificationRecipientIds: [ids.studentUser, ids.student],
    query: { page: "2", limit: "10" },
  }, pagedRes);
  assert.equal(pagedRes.statusCode, 200);
  assert.equal(pagedRes.body.notifications.length, 10);
  assert.equal(pagedRes.body.total, 25);
  assert.equal(pagedRes.body.totalPages, 3);
  assert.equal(pagedRes.body.page, 2);
  assert.equal(pagedRes.body.limit, 10);
});

test("getStudents defaults to 20 students and accepts custom paging", async () => {
  for (let i = 1; i <= 25; i++) {
    students.push({
      _id: `6600000000000000000008${String(i).padStart(2, "0")}`,
      studentName: `Student ${i}`,
      registerNo: `REG${String(i).padStart(3, "0")}`,
      email: `student${i}@mescas.org`,
      batchId: ids.batch,
      department: "Computer Science",
    });
  }

  // The total still includes the seeded student and all 25 additional records.
  const fullRes = makeRes();
  await studentController.getStudents({
    user: { userId: ids.hodUser, role: "HOD" },
    query: {},
  }, fullRes);
  assert.equal(fullRes.statusCode, 200);
  assert.equal(fullRes.body.students.length, 20);
  assert.equal(fullRes.body.total, 26);
  assert.equal(fullRes.body.totalPages, 2);
  assert.equal(fullRes.body.page, 1);
  assert.equal(fullRes.body.limit, 20);

  // Explicit pagination params still return the requested slice
  const pagedRes = makeRes();
  await studentController.getStudents({
    user: { userId: ids.hodUser, role: "HOD" },
    query: { page: "2", limit: "10" },
  }, pagedRes);
  assert.equal(pagedRes.statusCode, 200);
  assert.equal(pagedRes.body.students.length, 10);
  assert.equal(pagedRes.body.total, 26);
  assert.equal(pagedRes.body.totalPages, 3);
  assert.equal(pagedRes.body.page, 2);
  assert.equal(pagedRes.body.limit, 10);
});


test("deleteStudent preserves concurrent cleanup on standalone fallback when attendance delete rejects", async (t) => {
  transactionConnection.readyState = 0;
  attendanceRows.push({ _id: "att1", student: ids.student, subject: ids.subject, batch: ids.batch, status: "Present" });
  leaves.push({ _id: "lv1", applicantType: "STUDENT", applicantId: ids.student, status: "PENDING_TEACHER" });
  notifications.push({ _id: "n1", recipientRole: "STUDENT", recipientId: ids.student, title: "Hi", message: "Msg" });

  let inFlight = 0;
  let peakInFlight = 0;
  for (const [name, method] of [
    ["../models/User", "findOneAndDelete"],
    ["../models/Leave", "deleteMany"],
    ["../models/Notification", "deleteMany"],
  ]) {
    const orig = mocks[name][method];
    t.mock.method(mocks[name], method, async (...args) => {
      peakInFlight = Math.max(peakInFlight, ++inFlight);
      try {
        await nextTurn();
        return await orig(...args);
      } finally {
        inFlight--;
      }
    });
  }

  t.mock.method(mocks["../models/Attendance"], "deleteMany", async () => {
    peakInFlight = Math.max(peakInFlight, ++inFlight);
    try {
      await nextTurn();
      throw new Error("Simulated attendance delete failure");
    } finally {
      inFlight--;
    }
  });

  const res = makeRes();
  await studentController.deleteStudent({ params: { id: ids.student } }, res);

  assert.equal(res.statusCode, 500);
  assert.ok(peakInFlight > 1, "standalone cleanup writes should run concurrently");
  assert.ok(students.some((student) => student._id === ids.student), "failed cleanup must leave the parent available for retry");
  assert.equal(users.some((u) => u.email === "student1@mescas.org"), false);
  assert.equal(leaves.length, 0);
  assert.equal(notifications.length, 0);
});

test("teacher updates reject a non-array departments value", async () => {
  const originalDepartments = [...teachers[0].departments];
  const res = makeRes();
  await teacherController.updateTeacher({
    params: { id: ids.teacher },
    user: { userId: ids.hodUser, role: "HOD" },
    body: { departments: null },
  }, res);
  assert.equal(res.statusCode, 400);
  assert.deepEqual(teachers[0].departments, originalDepartments);
});

test("student profile is restored when account synchronization fails on standalone", async () => {
  const name = students[0].studentName;
  failNextUserUpdate = true;
  const res = makeRes();
  await studentController.updateStudent({
    params: { id: ids.student },
    user: { userId: ids.hodUser, role: "HOD" },
    body: { studentName: "Name that must be rolled back" },
  }, res);
  assert.equal(res.statusCode, 409);
  assert.equal(students[0].studentName, name);
});

test("subject survives a failed timetable cleanup on standalone", async (t) => {
  t.mock.method(mocks["../models/Timetable"], "deleteMany", async () => {
    throw new Error("Simulated cleanup failure");
  });
  const res = makeRes();
  await subjectController.deleteSubject({ params: { id: ids.subject } }, res);
  assert.equal(res.statusCode, 500);
  assert.ok(subjects.some((subject) => subject._id === ids.subject));
});

test("leave application rolls back standalone writes after a notification failure", async (t) => {
  const insert = mocks["../models/Notification"].insertMany;
  t.mock.method(mocks["../models/Notification"], "insertMany", async (docs) => {
    await insert(docs);
    throw new Error("Simulated failure after notification write");
  });
  const existingLeaves = leaves.length;
  const existingNotifications = notifications.length;
  const res = makeRes();
  await leaveController.applyLeave({
    user: { userId: ids.studentUser, role: "STUDENT" },
    body: { reason: "Medical appointment", fromDate: "2026-12-01", toDate: "2026-12-01" },
  }, res);
  assert.equal(res.statusCode, 500);
  assert.equal(leaves.length, existingLeaves);
  assert.equal(notifications.length, existingNotifications);
});

test("standalone transaction fallback never repeats a completed callback", async (t) => {
  const { runInTransaction } = require("../utils/runTransaction");
  const standalone = Object.assign(new Error(
    "Transaction numbers are only allowed on a replica set member or mongos"
  ), { name: "MongoServerError", code: 20 });
  transactionConnection.readyState = 1;
  t.after(() => { transactionConnection.readyState = 0; });
  const session = {
    async withTransaction(operation) {
      await operation();
      throw standalone;
    },
    async endSession() {},
  };
  t.mock.method(transactionMongoose, "startSession", async () => session);
  const attempts = [];
  const result = await runInTransaction((current) => {
    attempts.push(current);
    if (current) throw standalone;
    return "fallback";
  });
  assert.equal(result, "fallback");
  assert.deepEqual(attempts, [session, null]);

  attempts.length = 0;
  await assert.rejects(runInTransaction((current) => attempts.push(current)), standalone);
  assert.deepEqual(attempts, [session]);
});

test("teacher batch timetable route verifies roster scope", async () => {
  const token = jwt.sign({ userId: ids.teacherUser, role: "TEACHER" }, process.env.JWT_SECRET);
  const otherBatch = "660000000000000000000099";
  batches.push({ _id: otherBatch, department: "Computer Science", isActive: true });
  const read = (id) => fetch(`${baseUrl}/api/timetable/batch/${id}`, {
    headers: { Authorization: `Bearer ${token}` },
  });
  assert.equal((await read(ids.batch)).status, 200);
  assert.equal((await read(otherBatch)).status, 403);
});

test("self-service profile rolls back the account when profile synchronization fails", async (t) => {
  t.mock.method(mocks["../models/Student"], "findOneAndUpdate", async () => {
    throw new Error("Simulated profile update failure");
  });
  const oldName = users.find((user) => user._id === ids.studentUser).name;
  const res = makeRes();
  await authController.updateProfile({
    user: { userId: ids.studentUser, role: "STUDENT" },
    body: { name: "Unsaved profile name" },
  }, res);
  assert.equal(res.statusCode, 500);
  assert.equal(users.find((user) => user._id === ids.studentUser).name, oldName);
});

test("HOD subject attendance is scoped even without a batch filter", async () => {
  const foreignBatch = "660000000000000000000098";
  batches.push({ _id: foreignBatch, department: "Commerce", isActive: true });
  attendanceRows.push(
    { _id: "local", subject: ids.subject, batch: ids.batch, status: "Present" },
    { _id: "foreign", subject: ids.subject, batch: foreignBatch, status: "Absent" }
  );
  const token = jwt.sign({ userId: ids.hodUser, role: "HOD" }, process.env.JWT_SECRET);
  const response = await fetch(`${baseUrl}/api/attendance/subject/${ids.subject}`, {
    headers: { Authorization: `Bearer ${token}` },
  });
  assert.equal(response.status, 200);
  const { attendance } = await response.json();
  assert.deepEqual(attendance.map((record) => record._id), ["local"]);
});

test("batch-scoped subject PDF counts attendance only for the requested batch", async (t) => {
  const filters = [];
  t.mock.method(mocks["../models/Attendance"], "countDocuments", async (filter) => {
    filters.push(filter);
    return 0;
  });
  const token = jwt.sign({ userId: ids.hodUser, role: "HOD" }, process.env.JWT_SECRET);
  const response = await fetch(`${baseUrl}/api/reports/subject/${ids.subject}/pdf?batchId=${ids.batch}`, {
    headers: { Authorization: `Bearer ${token}` },
  });
  assert.equal(response.status, 200);
  assert.equal(response.headers.get("content-type"), "application/pdf");
  await response.arrayBuffer();
  assert.equal(filters.length, 4);
  assert.ok(filters.every((filter) => filter.subject === ids.subject && filter.batch === ids.batch));
});

test("standalone cleanup retains both failures and keeps the parent", async (t) => {
  const { runCleanupWrites } = require("../utils/runTransaction");
  const attendanceError = new Error("Attendance cleanup failed");
  const leaveError = new Error("Leave cleanup failed");
  t.mock.method(console, "error", () => {});
  const reject = (error) => async () => { throw error; };
  await assert.rejects(
    runCleanupWrites(null, [reject(attendanceError), reject(leaveError)]),
    (error) => {
      assert.ok(error instanceof AggregateError);
      assert.deepEqual(error.errors, [attendanceError, leaveError]);
      return true;
    }
  );

  t.mock.method(mocks["../models/Attendance"], "deleteMany", reject(attendanceError));
  t.mock.method(mocks["../models/Leave"], "deleteMany", reject(leaveError));
  const response = makeRes();
  await studentController.deleteStudent({ params: { id: ids.student } }, response);
  assert.equal(response.statusCode, 500);
  assert.ok(students.some((student) => student._id === ids.student));
});

test("self-service student profile rolls back if the linked document is missing", async (t) => {
  t.mock.method(mocks["../models/Student"], "findOneAndUpdate", async () => null);
  const oldName = users.find((user) => user._id === ids.studentUser).name;
  const response = makeRes();
  await authController.updateProfile({
    user: { userId: ids.studentUser, role: "STUDENT" },
    body: { name: "Name with no linked profile" },
  }, response);
  assert.equal(response.statusCode, 409);
  assert.equal(users.find((user) => user._id === ids.studentUser).name, oldName);
});
