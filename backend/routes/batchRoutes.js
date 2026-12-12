const express = require("express");

const router = express.Router();
const { verifyToken, authorizeRoles } = require("../middleware/authMiddleware");
const {
    requireBatchRosterScope,
    requireHodDepartmentResource
} = require("../middleware/ownership");
const Batch = require("../models/Batch");

const {
    createBatch,
    getBatches,
    getBatchStudents,
    assignClassTeacher,
    promoteBatch
} = require("../controllers/batchController");

router.post("/", verifyToken, authorizeRoles("HOD"), createBatch);

router.get("/", verifyToken, authorizeRoles("HOD", "TEACHER", "STUDENT"), getBatches);

router.get("/:id/students", verifyToken, authorizeRoles("HOD", "TEACHER"), requireBatchRosterScope("id"), getBatchStudents);

router.put("/:id/class-teacher", verifyToken, authorizeRoles("HOD"), requireHodDepartmentResource(Batch, "id", "batch"), assignClassTeacher);

router.put("/:id/promote", verifyToken, authorizeRoles("HOD"), requireHodDepartmentResource(Batch, "id", "batch"), promoteBatch);

module.exports = router;
