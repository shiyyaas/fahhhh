const User = require("../models/User");
const Student = require("../models/Student");
const Teacher = require("../models/Teacher");
const Batch = require("../models/Batch");
const bcrypt = require("bcryptjs");
const jwt = require("jsonwebtoken");
const { runInTransaction } = require("../utils/runTransaction");
const {
  reserveProfilePasswordAttempt,
  clearProfilePasswordAttempts,
} = require("../middleware/rateLimit");

const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

const buildEmailRegex = (email) => {
  const escapedEmail = email.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  return new RegExp(`^${escapedEmail}$`, "i");
};

const buildUserPayload = async (user) => {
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

  const emailRegex = buildEmailRegex(user.email);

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

  return {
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
  };
};

exports.login = async (req, res) => {
  try {
    const { email, password } = req.body ?? {};

    if (
      typeof email !== "string" ||
      typeof password !== "string" ||
      !email.trim() ||
      !password ||
      email.length > 254 ||
      password.length > 128
    ) {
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

    const isMatch = await bcrypt.compare(password, user.password);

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
        tokenVersion: typeof user.tokenVersion === "number" ? user.tokenVersion : 0,
      },
      process.env.JWT_SECRET,
      {
        expiresIn: "7d",
      }
    );

    const userPayload = await buildUserPayload(user);

    return res.status(200).json({
      success: true,
      message: "Login successful",
      token,
      user: userPayload,
    });
  } catch (error) {
    console.error("Login request failed");

    return res.status(500).json({
      success: false,
      message: "Login failed",
    });
  }
};

exports.getProfile = async (req, res) => {
  try {
    const user = await User.findById(req.user.userId).select("-password -resetPasswordToken -resetPasswordExpires");
    if (!user || user.isActive === false) {
      return res.status(404).json({
        success: false,
        message: "User not found",
      });
    }

    const userPayload = await buildUserPayload(user);
    return res.status(200).json({
      success: true,
      user: userPayload,
    });
  } catch (error) {
    console.error("Get profile request failed");
    return res.status(500).json({
      success: false,
      message: "Unable to retrieve profile",
    });
  }
};

exports.updateProfile = async (req, res) => {
  try {
    const body = req.body ?? {};
    const rawName = body.name ?? body.studentName ?? body.teacherName;
    const rawPhone = body.phone ?? body.phoneNo;
    const rawEmail = body.email;

    const hasName = rawName !== undefined;
    const hasPhone = rawPhone !== undefined;
    const hasEmail = rawEmail !== undefined;

    if (!hasName && !hasPhone && !hasEmail) {
      return res.status(400).json({
        success: false,
        message: "At least one profile field is required",
      });
    }

    const userUpdates = {};
    const studentUpdates = {};
    const teacherUpdates = {};

    if (hasName) {
      if (typeof rawName !== "string" || !rawName.trim() || rawName.trim().length > 120) {
        return res.status(400).json({
          success: false,
          message: "Valid name is required",
        });
      }
      const cleanName = rawName.trim();
      userUpdates.name = cleanName;
      studentUpdates.studentName = cleanName;
      teacherUpdates.teacherName = cleanName;
    }

    if (hasPhone) {
      if (typeof rawPhone !== "string" || rawPhone.trim().length > 20) {
        return res.status(400).json({
          success: false,
          message: "Valid phone number is required",
        });
      }
      const cleanPhone = rawPhone.trim();
      userUpdates.phone = cleanPhone;
      studentUpdates.phoneNo = cleanPhone;
      teacherUpdates.phoneNo = cleanPhone;
    }

    if (hasEmail) {
      if (
        typeof rawEmail !== "string" ||
        !rawEmail.trim() ||
        rawEmail.trim().length > 254 ||
        !EMAIL_REGEX.test(rawEmail.trim())
      ) {
        return res.status(400).json({
          success: false,
          message: "Valid email is required",
        });
      }
      const normalizedEmail = rawEmail.trim().toLowerCase();
      userUpdates.email = normalizedEmail;
      studentUpdates.email = normalizedEmail;
      teacherUpdates.email = normalizedEmail;
    }

    const user = await User.findById(req.user.userId);
    if (!user || user.isActive === false) {
      return res.status(404).json({
        success: false,
        message: "User not found",
      });
    }

    const previousEmail = user.email;
    const previousEmailRegex = buildEmailRegex(previousEmail);

    if (userUpdates.email && userUpdates.email !== previousEmail.toLowerCase().trim()) {
      const { currentPassword } = body;
      const validPasswordInput =
        typeof currentPassword === "string" && currentPassword.length > 0 && currentPassword.length <= 128;
      if (validPasswordInput && !reserveProfilePasswordAttempt(user._id, res)) return;

      if (!validPasswordInput || !await bcrypt.compare(currentPassword, user.password)) {
        return res.status(403).json({
          success: false,
          message: "Enter your current password to change your email",
        });
      }
      clearProfilePasswordAttempts(user._id);
      userUpdates.resetPasswordToken = null;
      userUpdates.resetPasswordExpires = null;

      const existingUser = await User.findOne({
        email: userUpdates.email,
        _id: { $ne: user._id },
      }).select("_id");
      if (existingUser) {
        return res.status(409).json({
          success: false,
          message: "An account with this email already exists",
        });
      }

      if (user.role === "STUDENT") {
        const collidingStudent = await Student.findOne({
          email: buildEmailRegex(userUpdates.email),
        }).select("_id email");
        if (
          collidingStudent &&
          collidingStudent.email.toLowerCase().trim() !== previousEmail.toLowerCase().trim()
        ) {
          return res.status(409).json({
            success: false,
            message: "An account with this email already exists",
          });
        }
      } else if (user.role === "TEACHER" || user.role === "HOD") {
        const collidingTeacher = await Teacher.findOne({
          email: buildEmailRegex(userUpdates.email),
        }).select("_id email");
        if (
          collidingTeacher &&
          collidingTeacher.email.toLowerCase().trim() !== previousEmail.toLowerCase().trim()
        ) {
          return res.status(409).json({
            success: false,
            message: "An account with this email already exists",
          });
        }
      }
    }

    const updatedUser = await runInTransaction(async (session) => {
      const opts = session ? { new: true, runValidators: true, session } : { new: true, runValidators: true };
      const savedUser = await User.findByIdAndUpdate(
        user._id,
        { $set: userUpdates },
        opts
      );

      if (user.role === "STUDENT" && Object.keys(studentUpdates).length > 0) {
        await Student.findOneAndUpdate(
          { email: previousEmailRegex },
          { $set: studentUpdates },
          opts
        );
      } else if ((user.role === "TEACHER" || user.role === "HOD") && Object.keys(teacherUpdates).length > 0) {
        await Teacher.findOneAndUpdate(
          { email: previousEmailRegex },
          { $set: teacherUpdates },
          opts
        );
      }

      return savedUser;
    });

    const userPayload = await buildUserPayload(updatedUser || { ...user.toObject(), ...userUpdates });

    return res.status(200).json({
      success: true,
      message: "Profile updated successfully",
      user: userPayload,
    });
  } catch (error) {
    if (error && error.code === 11000) {
      return res.status(409).json({
        success: false,
        message: "An account with this email already exists",
      });
    }
    if (error && error.name === "ValidationError") {
      return res.status(400).json({
        success: false,
        message: "Invalid profile data",
      });
    }
    console.error("Update profile request failed");
    return res.status(500).json({
      success: false,
      message: "Unable to update profile",
    });
  }
};
