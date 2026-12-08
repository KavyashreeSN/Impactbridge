const express = require('express');
const mongoose = require('mongoose');
const cors = require('cors');
const dotenv = require('dotenv');

dotenv.config();

if (!process.env.JWT_SECRET) {
  if (process.env.NODE_ENV === 'production') {
    throw new Error('JWT_SECRET is required in production');
  }
  console.warn('WARNING: JWT_SECRET is not configured; authentication will fail.');
}

// Check Razorpay configuration (warn but don't fail)
if (!process.env.RAZORPAY_KEY_ID || !process.env.RAZORPAY_KEY_SECRET) {
  console.warn('WARNING: Razorpay credentials not configured.');
} else {
  console.log('Razorpay payment service configured');
}

const app = express();

// Enhanced logging middleware
app.use((req, res, next) => {
  console.log(`${new Date().toISOString()} - ${req.method} ${req.url}`);
  next();
});

// Middleware
const allowedOrigins = (process.env.CORS_ORIGINS || 'http://localhost:3000,http://localhost:5173')
  .split(',')
  .map((origin) => origin.trim())
  .filter(Boolean);
app.use(cors(
  {
  origin: allowedOrigins,
  methods: ['GET', 'POST', 'PUT', 'DELETE', 'OPTIONS'],
  allowedHeaders: ['Content-Type', 'Authorization', 'x-auth-token', 'x-razorpay-signature']
}
));

// Webhook route needs raw body for signature verification - register before express.json()
const paymentRoutes = require('./routes/payments');
app.post('/api/payments/webhook', express.raw({ type: 'application/json' }), paymentRoutes.handleWebhook);

app.use(express.json());

// Handle JSON parsing errors
app.use((err, req, res, next) => {
  if (err instanceof SyntaxError && err.status === 400 && 'body' in err) {
    console.error('JSON parsing error:', err);
    return res.status(400).json({ message: 'Invalid JSON data' });
  }
  next(err);
});

// Connect to MongoDB
if (!process.env.MONGODB_URI) {
  console.warn('MONGODB_URI is not configured. Database-backed routes will be unavailable.');
}

mongoose.connect(process.env.MONGODB_URI || 'mongodb://127.0.0.1:27017/impactbridge')
  .then(() => console.log('Connected to MongoDB'))
  .catch((error) => console.error('MongoDB connection error:', error));

// API test route
app.get('/api/test', (req, res) => {
  res.json({ message: 'API is working correctly' });
});

// Public API Routes
app.use('/api/auth', require('./routes/auth'));
app.use('/api/news', require('./routes/news'));
app.use('/api/volunteers', require('./routes/volunteers'));
app.use('/api/contact', require('./routes/contact'));
app.use('/api/projects', require('./routes/publicProjects'));
app.use('/api/users', require('./routes/users'));
app.use('/api/certificates', require('./routes/certificates'));
app.use('/api/payments', require('./routes/payments'));
app.use('/api', require('./routes/comments'));

// NGO Routes (protected by regular auth)
app.use('/ngo/projects', require('./routes/projects'));
app.use('/ngo/news', require('./routes/news'));
app.use('/ngo/volunteers', require('./routes/volunteers'));
app.use('/ngo/contact', require('./routes/contact'));

// Admin Routes (protected by admin auth)
app.use('/admin', require('./routes/admin'));
app.use('/admin/projects', require('./routes/projects'));
app.use('/admin/news', require('./routes/news'));
app.use('/admin/volunteers', require('./routes/volunteers'));
app.use('/admin/contact', require('./routes/contact'));
app.use('/admin/users', require('./routes/users'));

// Blockchain transparency and funding routes
app.use('/api/blockchain', require('./routes/blockchain'));

// Handle 404 errors
app.use((req, res) => {
  console.log(`404 - Not Found: ${req.method} ${req.originalUrl}`);
  res.status(404).json({ message: 'Resource not found' });
});

// Error handling middleware
app.use((err, req, res, next) => {
  console.error('Unhandled error:', err);
  res.status(500).json({ message: 'Something went wrong!' });
});

// Start server
const PORT = process.env.PORT || 5005;
if (require.main === module) {
  app.listen(PORT, () => {
    console.log(`Server is running on port ${PORT}`);
    console.log(`API URL: http://localhost:${PORT}`);
  });
}

module.exports = app;

// Handle unhandled promise rejections
process.on('unhandledRejection', (error) => {
  console.error('Unhandled Promise Rejection:', error);
});