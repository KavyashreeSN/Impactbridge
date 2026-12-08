const mongoose = require('mongoose');

const blockchainTransactionSchema = new mongoose.Schema({
  projectId: { type: Number, required: true, index: true },
  transactionId: { type: String, required: true },
  blockIndex: { type: String, required: true, index: true },
  transactionType: { type: String, enum: ['deposit', 'release'], required: true },
  amount: { type: String, required: true },
  fee: { type: String, default: null },
  timestamp: { type: String, required: true },
  userReference: { type: String, default: null, index: true },
  transactionStatus: { type: String, enum: ['confirmed', 'pending', 'rejected'], default: 'confirmed' },
  milestoneId: { type: Number, default: null },
  reconciledAt: { type: Date, default: null }
}, { timestamps: true });

blockchainTransactionSchema.index({ projectId: 1, transactionId: 1 }, { unique: true });
blockchainTransactionSchema.index({ projectId: 1, transactionType: 1, blockIndex: 1 });

module.exports = mongoose.model('BlockchainTransaction', blockchainTransactionSchema);
