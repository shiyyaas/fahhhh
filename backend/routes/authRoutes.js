const express = require("express");
const router = express.Router();

const { login, getProfile, updateProfile } = require("../controllers/authController");

const {
  forgotPassword,
  resetPassword,
} = require("../controllers/passwordController");

const { updateAvatar } = require("../controllers/avatarController");
const { verifyToken } = require("../middleware/authMiddleware");
const upload = require("../middleware/upload");
const { authRateLimit } = require("../middleware/rateLimit");

router.post("/login", authRateLimit, login);
router.post("/forgot-password", authRateLimit, forgotPassword);
router.post("/reset-password", authRateLimit, resetPassword);

// Authenticated self-service profile & avatar
router.get("/profile", verifyToken, getProfile);
router.put("/profile", verifyToken, updateProfile);
router.put("/avatar", verifyToken, upload.single("avatar"), updateAvatar);

module.exports = router;
