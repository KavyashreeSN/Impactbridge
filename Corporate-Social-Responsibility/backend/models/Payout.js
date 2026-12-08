const mongoose = require('mongoose');

const payoutSchema = new mongoose.Schema({
  milestoneId: { type: Number, required: true, index: true },
  projectId: { type: Number, required: true, index: true },
  amount: { type: Number, required: true, min: 1 },
  currency: { type: String, default: 'INR', enum: ['INR'] },
  fundAccountId: { type: String, required: true },
  razorpayPayoutId: { type: String, default: null, unique: true, sparse: true },
  status: {
    type: String,
    enum: ['pending', 'queued', 'processing', 'processed', 'reversed', 'failed', 'cancelled'],
    default: 'pending'
  },
  purpose: { type: String, default: 'payout' },
  mode: { type: String, enum: ['NEFT', 'RTGS', 'IMPS', 'UPI'], default: 'IMPS' },
  narration: { type: String, trim: true },
  icpReleaseBlockIndex: { type: String, default: null },
  initiatedBy: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
  failureReason: { type: String, default: null },
  reconciledAt: { type: Date, default: null }
}, { timestamps: true });

payoutSchema.index({ projectId: 1, milestoneId: 1 }, { unique: true });

module.exports = mongoose.model('Payout', payoutSchema);
