require('dotenv').config();

const express = require('express');
const cors = require('cors');
const helmet = require('helmet');
const path = require('path');

const connectDB = require('./config/db');

// Route imports
const authRoutes = require('./routes/authRoutes');
const studentRoutes = require('./routes/studentRoutes');
const batchRoutes = require('./routes/batchRoutes');
const departmentRoutes = require('./routes/departmentRoutes');
const teacherRoutes = require('./routes/teacherRoutes');
const subjectRoutes = require('./routes/subjectRoutes');
const attendanceRoutes = require('./routes/attendanceRoutes');
const dashboardRoutes = require('./routes/dashboardRoutes');
const reportRoutes = require('./routes/reportRoutes');
const timetableRoutes = require('./routes/timetableRoutes');
const leaveRoutes = require('./routes/leaveRoutes');
const notificationRoutes = require('./routes/notificationRoutes');
const uploadRoutes = require('./routes/uploadRoutes');
const condonationRoutes = require('./routes/condonationRoutes');

const app = express();

if (typeof process.env.JWT_SECRET !== 'string' || Buffer.byteLength(process.env.JWT_SECRET) < 32) {
  throw new Error('JWT_SECRET must be configured with at least 32 bytes');
}

app.disable('x-powered-by');

const allowedOrigins = (process.env.CORS_ORIGINS || '')
  .split(',')
  .map((origin) => origin.trim())
  .filter(Boolean);

app.use(cors({
  origin(origin, callback) {
    if (!origin || allowedOrigins.includes(origin)) {
      return callback(null, true);
    }
    return callback(null, false);
  },
}));

app.use(helmet({
  hsts: process.env.ENABLE_HSTS === 'true'
    ? { maxAge: 15552000, includeSubDomains: true }
    : false,
  referrerPolicy: { policy: 'no-referrer' },
  frameguard: { action: 'deny' },
}));

app.use((req, res, next) => {
  res.setHeader('Permissions-Policy', 'camera=(), microphone=(), geolocation=()');
  next();
});

app.use(express.json({ limit: '1mb' }));

app.use((req, res, next) => {
  req.body ??= {};
  next();
});

// Avatar URLs are loaded directly by image widgets that cannot attach auth headers.
app.use('/uploads', express.static(path.join(__dirname, 'uploads'), {
  setHeaders: (res) => res.setHeader('Cross-Origin-Resource-Policy', 'cross-origin'),
  dotfiles: 'deny',
  index: false,
  redirect: false,
}));

const resetPagePath = path.join(__dirname, 'public', 'reset-password');
app.get('/reset-password', (req, res) => {
  res.setHeader('Cache-Control', 'no-store');
  res.sendFile('index.html', { root: resetPagePath });
});
app.get('/reset-password/reset.js', (req, res) => {
  res.sendFile('reset.js', { root: resetPagePath });
});

// API routes
app.use('/api/auth', authRoutes);
app.use('/api/students', studentRoutes);
app.use('/api/batches', batchRoutes);
app.use('/api/departments', departmentRoutes);
app.use('/api/teachers', teacherRoutes);
app.use('/api/subjects', subjectRoutes);
app.use('/api/attendance', attendanceRoutes);
app.use('/api/dashboard', dashboardRoutes);
app.use('/api/reports', reportRoutes);
app.use('/api/timetable', timetableRoutes);
app.use('/api/leaves', leaveRoutes);
app.use('/api/notifications', notificationRoutes);
app.use('/api/upload', uploadRoutes);
app.use('/api/condonation', condonationRoutes);

app.get('/', (req, res) => {
  res.send('Attendance ERP API Running');
});

// JSON 404 handler for unknown routes and missing static files
app.use((req, res) => {
  return res.status(404).json({
    success: false,
    message: 'Route not found',
  });
});

// Error handling middleware
app.use((error, req, res, next) => {
  if (res.headersSent) return next(error);
  const message = String(error && error.message ? error.message : '');
  const isTooLarge = error.code === 'LIMIT_FILE_SIZE' || error.type === 'entity.too.large';
  const isBadRequest =
    error.status === 400 ||
    error.statusCode === 400 ||
    error.type === 'entity.parse.failed' ||
    error.name === 'MulterError' ||
    (req.is('multipart/form-data') &&
      ['Multipart: Boundary not found', 'Unexpected end of form', 'Malformed part header'].includes(message));

  const status = isTooLarge ? 413 : isBadRequest ? 400 : 500;
  return res.status(status).json({
    success: false,
    message: status === 413
      ? 'Request payload exceeds the allowed size'
      : status === 400
        ? 'Invalid request'
        : 'Internal server error',
  });
});

module.exports = app;

if (require.main === module) {
  const resetUrl = process.env.RESET_PASSWORD_URL || '';
  if (!URL.canParse(resetUrl) || !['http:', 'https:'].includes(new URL(resetUrl).protocol)) {
    throw new Error('RESET_PASSWORD_URL must be an absolute HTTP or HTTPS URL');
  }

  const PORT = process.env.PORT || 5000;
  connectDB()
    .then(() => {
      app.listen(PORT, () => {
        console.log(`Server running on ${PORT}`);
      });
    })
    .catch((error) => {
      console.error('Failed to start server', error);
      process.exit(1);
    });
}
