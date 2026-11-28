const User = require("../models/User");
const Student = require("../models/Student");
const Teacher = require("../models/Teacher");
const Batch = require("../models/Batch");
const bcrypt = require("bcryptjs");
const jwt = require("jsonwebtoken");

exports.login = async (req, res) => {
  try {
    const { email, password } = req.body;

    if (typeof email !== "string" ||
        typeof password !== "string" ||
        !email.trim() ||
        !password ||
        email.length > 254 ||
        password.length > 128) {
      return res.status(400).json({
        success: false,
        message: "Valid email and password are required",
      });
    }

    const user = await User.findOne({
      email: email.toLowerCase().trim(),
    });

    if (!user || !user.isActive) {
      return res.status(401).json({
        success: false,
        message: "Invalid email or password",
      });
    }

    const isMatch = await bcrypt.compare(
      password,
      user.password
    );

    if (!isMatch) {
      return res.status(401).json({
        success: false,
        message: "Invalid email or password",
      });
    }

    const token = jwt.sign(
      {
        userId: user._id,
        role: user.role,
      },
      process.env.JWT_SECRET,
      {
        expiresIn: "7d",
      }
    );

    let profileId = null;
    let studentId = null;
    let teacherId = null;
    let batchId = null;
    let registerNo = null;
    let employeeId = null;
    let department = user.department;
    let isClassTeacher = false;
    let assignedClassId = null;
    let assignedClassName = null;

    const escapedEmail = user.email.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    const emailRegex = new RegExp(`^${escapedEmail}$`, "i");

    if (user.role === "STUDENT") {
      const studentProfile = await Student.findOne({ email: emailRegex })
        .select("_id batchId registerNo department");
      if (studentProfile) {
        profileId = studentProfile._id;
        studentId = studentProfile._id;
        batchId = studentProfile.batchId || null;
        registerNo = studentProfile.registerNo || null;
        department = department || studentProfile.department;
      }
    } else if (user.role === "TEACHER" || user.role === "HOD") {
      const teacherProfile = await Teacher.findOne({ email: emailRegex })
        .select("_id employeeId departments");
      if (teacherProfile) {
        teacherId = teacherProfile._id;
        employeeId = teacherProfile.employeeId || null;
        if (user.role === "TEACHER") {
          profileId = teacherProfile._id;
        }
        const assignedBatch = await Batch.findOne({
          classTeacher: teacherProfile._id,
          isActive: true,
        }).select("_id batchName");
        if (assignedBatch) {
          isClassTeacher = true;
          assignedClassId = assignedBatch._id;
          assignedClassName = assignedBatch.batchName;
        }
      }
    }

    return res.status(200).json({
      success: true,
      message: "Login successful",
      token,
      user: {
        id: user._id,
        userId: user._id,
        profileId,
        studentId,
        teacherId,
        batchId,
        registerNo,
        employeeId,
        isClassTeacher,
        assignedClassId,
        assignedClassName,
        name: user.name,
        email: user.email,
        role: user.role,
        department,
        phone: user.phone,
        avatar: user.avatar,
      },
    });
  } catch (error) {
    console.error("Login request failed");

    return res.status(500).json({
      success: false,
      message: "Login failed",
    });
  }
};
