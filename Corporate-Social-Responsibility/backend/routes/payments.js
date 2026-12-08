const express = require('express');
const router = express.Router();
const Razorpay = require('razorpay');
const crypto = require('crypto');
const Donation = require('../models/Donation');
const Project = require('../models/Project');
const auth = require('../middleware/auth');
const Payout = require('../models/Payout');
const blockchain = require('../services/blockchain');

// Lazy initialization of Razorpay instance
let razorpayInstance = null;

const getRazorpayInstance = () => {
  if (!razorpayInstance) {
    const keyId = process.env.RAZORPAY_KEY_ID;
    const keySecret = process.env.RAZORPAY_KEY_SECRET;

    if (!keyId || !keySecret) {
      throw new Error('Razorpay credentials not configured. Please set RAZORPAY_KEY_ID and RAZORPAY_KEY_SECRET in environment variables.');
    }

    razorpayInstance = new Razorpay({
      key_id: keyId,
      key_secret: keySecret,
    });
  }

  return razorpayInstance;
};

// Check Razorpay configuration
const isRazorpayConfigured = () => {
  return !!(process.env.RAZORPAY_KEY_ID && process.env.RAZORPAY_KEY_SECRET);
};

const variantKeySafe = (value) => {
  if (!value || typeof value !== 'object') return null;
  if (typeof value === 'string') return value;
  return Object.keys(value)[0] || null;
};

// Helper function to verify Razorpay signature
const verifySignature = (orderId, paymentId, signature, secret) => {
  const payload = `${orderId}|${paymentId}`;
  const generatedSignature = crypto
    .createHmac('sha256', secret)
    .update(payload.toString())
    .digest('hex');
  try {
    return crypto.timingSafeEqual(Buffer.from(generatedSignature), Buffer.from(String(signature)));
  } catch {
    return false;
  }
};

// Export webhook handler separately for raw body parsing
const handleWebhook = async (req, res) => {
  try {
    const webhookSignature = req.headers['x-razorpay-signature'];
    const webhookSecret = process.env.RAZORPAY_WEBHOOK_SECRET;

    // Webhook secret is optional - webhooks are not required for basic payment functionality
    if (!webhookSecret) {
      console.warn('⚠️  Webhook secret not configured. Webhook events will not be processed.');
      console.warn('   To enable webhooks, set RAZORPAY_WEBHOOK_SECRET in your .env file.');
      return res.status(503).json({ 
        message: 'Webhook not configured. This is optional and not required for basic payments.' 
      });
    }

    // Verify webhook signature
    const expectedSignature = crypto
      .createHmac('sha256', webhookSecret)
      .update(req.body.toString())
      .digest('hex');

    if (webhookSignature !== expectedSignature) {
      console.error('Invalid webhook signature');
      return res.status(400).json({ message: 'Invalid signature' });
    }

    const event = JSON.parse(req.body);
    const eventId = event.id;
    if (eventId) {
      const alreadyProcessed = await Donation.findOne({ webhookEventId: eventId });
      if (alreadyProcessed) return res.json({ received: true, duplicate: true });
    }

    // Handle different webhook events
    switch (event.event) {
      case 'payment.captured':
        await handlePaymentCaptured(event);
        break;
      case 'payment.failed':
        await handlePaymentFailed(event);
        break;
      case 'subscription.created':
        await handleSubscriptionCreated(event);
        break;
      case 'subscription.charged':
        await handleSubscriptionCharged(event);
        break;
      case 'payout.processed':
      case 'payout.failed':
      case 'payout.reversed':
        await handlePayoutEvent(event);
        break;
      default:
        console.log(`Unhandled event: ${event.event}`);
    }

    res.json({ received: true });
  } catch (error) {
    console.error('Webhook error:', error);
    res.status(500).json({ message: 'Webhook processing failed' });
  }
};

// Helper functions for webhook events
async function handlePayoutEvent(event) {
  try {
    const payoutEntity = event.payload?.payout?.entity;
    if (!payoutEntity?.id) return;
    const payout = await Payout.findOne({ razorpayPayoutId: payoutEntity.id });
    if (!payout) return;
    payout.status = event.event === 'payout.processed' ? 'processed'
      : event.event === 'payout.reversed' ? 'reversed' : 'failed';
    payout.failureReason = payoutEntity.failure_reason || payoutEntity.status_details || null;
    payout.reconciledAt = new Date();
    await payout.save();
  } catch (error) {
    console.error('Error handling payout webhook:', error);
  }
}

async function handlePaymentCaptured(event) {
  try {
    const payment = event.payload.payment.entity;
    const webhookEventId = event.id;
    const donation = await Donation.findOne({ 
      razorpayOrderId: payment.order_id 
    });

    if (donation && donation.status !== 'completed') {
      donation.razorpayPaymentId = payment.id;
      donation.status = 'completed';
      donation.paidAt = new Date();
      donation.providerStatus = payment.status || 'captured';
      donation.providerMethod = payment.method || null;
      donation.failureReason = null;
      donation.reconciliation = 'reconciled';
      if (webhookEventId) donation.webhookEventId = webhookEventId;
      await donation.save();
    }
  } catch (error) {
    console.error('Error handling payment captured:', error);
  }
}

async function handlePaymentFailed(event) {
  try {
    const payment = event.payload.payment.entity;
    const webhookEventId = event.id;
    const donation = await Donation.findOne({ 
      razorpayOrderId: payment.order_id 
    });

    if (donation) {
      donation.status = 'failed';
      donation.razorpayPaymentId = payment.id;
      donation.providerStatus = payment.status || 'failed';
      donation.providerMethod = payment.method || null;
      donation.failureReason = payment.error_description || payment.error_reason || 'Payment failed';
      if (webhookEventId) donation.webhookEventId = webhookEventId;
      await donation.save();
    }
  } catch (error) {
    console.error('Error handling payment failed:', error);
  }
}

async function handleSubscriptionCreated(event) {
  try {
    const subscription = event.payload.subscription.entity;
    // Handle subscription creation if needed
    console.log('Subscription created:', subscription.id);
  } catch (error) {
    console.error('Error handling subscription created:', error);
  }
}

async function handleSubscriptionCharged(event) {
  try {
    const payment = event.payload.payment.entity;
    // Create new donation record for recurring payment
    const newDonation = new Donation({
      donorName: payment.notes?.donorName || 'Recurring Donor',
      donorEmail: payment.notes?.donorEmail || '',
      amount: payment.amount,
      currency: payment.currency,
      donationType: 'monthly',
      razorpayOrderId: payment.order_id,
      razorpayPaymentId: payment.id,
      subscriptionId: payment.subscription_id,
      status: 'completed',
      paidAt: new Date()
    });
    await newDonation.save();
  } catch (error) {
    console.error('Error handling subscription charged:', error);
  }
}

// Create Razorpay order
router.post('/create-order', auth.optional, async (req, res) => {
  try {
    // Check if Razorpay is configured
    if (!isRazorpayConfigured()) {
      return res.status(503).json({ 
        message: 'Payment service is not configured. Please contact administrator.' 
      });
    }

    const { amount, donationType, donorName, donorEmail, donorPhone, projectId, blockchainProjectId } = req.body;

    // Validation
    if (!amount || amount < 1) {
      return res.status(400).json({ 
        message: 'Invalid donation amount. Minimum amount is ₹1' 
      });
    }

    if (!donationType || !['one-time', 'monthly'].includes(donationType)) {
      return res.status(400).json({ 
        message: 'Invalid donation type' 
      });
    }

    if (!donorName || !donorEmail) {
      return res.status(400).json({ 
        message: 'Donor name and email are required' 
      });
    }

    let project = null;
    if (projectId) {
      project = await Project.findById(projectId);
      if (!project) return res.status(404).json({ message: 'CSR project not found' });
    }
    if (blockchainProjectId && (!project || Number(project.blockchainProjectId) !== Number(blockchainProjectId))) {
      return res.status(400).json({ message: 'MongoDB project and blockchain project ID do not match' });
    }
    if (req.user && req.user.userType !== 'company') {
      return res.status(403).json({ message: 'Corporate role required for corporate contributions' });
    }

    // Convert rupees to paise (Razorpay uses paise for INR)
    const amountInPaise = Math.round(amount * 100);

    // Create Razorpay order options
    const orderOptions = {
      amount: amountInPaise,
      currency: 'INR',
      receipt: `donation_${Date.now()}`,
      notes: {
        donationType,
        donorName,
        donorEmail,
        donorPhone: donorPhone || '',
        projectId: projectId || '',
        blockchainProjectId: blockchainProjectId ? String(blockchainProjectId) : ''
      }
    };

    // Get Razorpay instance and create order
    let razorpay;
    try {
      razorpay = getRazorpayInstance();
    } catch (error) {
      return res.status(503).json({ 
        message: 'Payment service is not available. Please contact administrator.' 
      });
    }
    const razorpayOrder = await razorpay.orders.create(orderOptions);

    // Save donation record in database
    const donation = new Donation({
      donorName,
      donorEmail,
      donorPhone,
      amount: amountInPaise,
      currency: 'INR',
      donationType,
      razorpayOrderId: razorpayOrder.id,
      project: project ? project._id : null,
      blockchainProjectId: blockchainProjectId ? Number(blockchainProjectId) : (project?.blockchainProjectId || null),
      corporateUser: req.user?.userType === 'company' ? req.user._id : null,
      reconciliation: 'pending',
      status: 'pending'
    });

    await donation.save();

    // Return order details to frontend
    res.json({
      success: true,
      orderId: razorpayOrder.id,
      amount: razorpayOrder.amount,
      currency: razorpayOrder.currency,
      key: process.env.RAZORPAY_KEY_ID // Frontend needs this for checkout
    });
  } catch (error) {
    console.error('Error creating Razorpay order:', error);
    res.status(500).json({ 
      message: 'Failed to create payment order',
      error: error.message 
    });
  }
});

// Verify payment and update donation record
router.post('/verify', async (req, res) => {
  try {
    // Check if Razorpay is configured
    if (!isRazorpayConfigured()) {
      return res.status(503).json({ 
        message: 'Payment service is not configured. Please contact administrator.' 
      });
    }

    const { razorpay_order_id, razorpay_payment_id, razorpay_signature } = req.body;

    if (!razorpay_order_id || !razorpay_payment_id || !razorpay_signature) {
      return res.status(400).json({ 
        message: 'Missing payment verification data' 
      });
    }

    // Find donation record
    const donation = await Donation.findOne({ 
      razorpayOrderId: razorpay_order_id 
    });

    if (!donation) {
      return res.status(404).json({ 
        message: 'Donation record not found' 
      });
    }

    // Verify signature
    const isValidSignature = verifySignature(
      razorpay_order_id,
      razorpay_payment_id,
      razorpay_signature,
      process.env.RAZORPAY_KEY_SECRET
    );

    if (!isValidSignature) {
      // Update donation status to failed
      donation.status = 'failed';
      await donation.save();
      
      return res.status(400).json({ 
        message: 'Payment verification failed: Invalid signature' 
      });
    }

    if (donation.status === 'completed' && donation.razorpayPaymentId === razorpay_payment_id) {
      return res.json({
        success: true,
        message: 'Payment already verified',
        duplicate: true,
        donation: {
          id: donation._id,
          amount: donation.amount / 100,
          status: donation.status,
          paymentId: donation.razorpayPaymentId
        }
      });
    }

    let providerStatus = 'verified';
    let providerMethod = null;
    try {
      const payment = await getRazorpayInstance().payments.fetch(razorpay_payment_id);
      providerStatus = payment.status;
      providerMethod = payment.method || null;
      if (!['authorized', 'captured'].includes(payment.status)) {
        donation.status = 'failed';
        donation.razorpayPaymentId = razorpay_payment_id;
        donation.providerStatus = payment.status;
        donation.providerMethod = providerMethod;
        donation.failureReason = 'Razorpay payment was not captured';
        await donation.save();
        return res.status(400).json({ message: 'Payment was not captured' });
      }
    } catch (error) {
      return res.status(502).json({ message: 'Unable to reconcile payment with Razorpay', detail: error.message });
    }

    // Update donation record
    donation.razorpayPaymentId = razorpay_payment_id;
    donation.razorpaySignature = razorpay_signature;
    donation.status = 'completed';
    donation.paidAt = new Date();
    donation.providerStatus = providerStatus;
    donation.providerMethod = providerMethod;
    donation.reconciliation = 'reconciled';
    
    await donation.save();

    res.json({
      success: true,
      message: 'Payment verified successfully',
      donation: {
        id: donation._id,
        amount: donation.amount / 100, // Convert paise to rupees
        status: donation.status,
        paymentId: donation.razorpayPaymentId
      }
    });
  } catch (error) {
    console.error('Error verifying payment:', error);
    res.status(500).json({ 
      message: 'Payment verification failed',
      error: error.message 
    });
  }
});

// Webhook handler - registered separately in server.js with raw body parsing
router.post('/webhook', handleWebhook);

// Get donation history (public endpoint)
router.post('/payouts/milestone', auth.required, async (req, res) => {
  try {
    if (!['company', 'admin'].includes(req.user.userType)) {
      return res.status(403).json({ message: 'Corporate or admin role required' });
    }
    const milestoneId = Number(req.body.milestoneId);
    const projectId = Number(req.body.projectId);
    const fundAccountId = typeof req.body.fundAccountId === 'string' ? req.body.fundAccountId.trim() : '';
    const amountInPaise = Number(req.body.amountPaise);
    if (!Number.isInteger(milestoneId) || milestoneId < 1 || !Number.isInteger(projectId) || projectId < 1 || !fundAccountId || !Number.isInteger(amountInPaise) || amountInPaise < 100) {
      return res.status(400).json({ message: 'Valid milestoneId, projectId, fundAccountId and amountPaise are required' });
    }
    if (!process.env.RAZORPAY_ACCOUNT_NUMBER) {
      return res.status(503).json({ message: 'Razorpay Payouts account is not configured' });
    }

    const existing = await Payout.findOne({ projectId, milestoneId });
    if (existing) return res.status(200).json({ duplicate: true, payout: existing });

    const actor = await blockchain.actor(false);
    const status = await actor.getMilestonePaymentStatus(BigInt(milestoneId));
    if (!status.length) return res.status(404).json({ message: 'Milestone not found on ICP' });
    const milestone = status[0];
    const released = variantKeySafe(milestone.releaseStatus);
    if (released !== 'released') return res.status(409).json({ message: 'Payout is allowed only after the ICP milestone release is confirmed' });
    if (Number(milestone.projectId) !== projectId) return res.status(400).json({ message: 'Milestone and project IDs do not match' });

    const payout = await Payout.create({
      milestoneId,
      projectId,
      amount: amountInPaise,
      fundAccountId,
      purpose: 'payout',
      mode: req.body.mode || 'IMPS',
      narration: req.body.narration || `ImpactBridge milestone ${milestoneId}`,
      icpReleaseBlockIndex: milestone.blockIndex.length ? milestone.blockIndex[0].toString() : null,
      initiatedBy: req.user._id,
      status: 'pending',
    });

    try {
      const result = await getRazorpayInstance().payouts.create({
        account_number: process.env.RAZORPAY_ACCOUNT_NUMBER,
        fund_account_id: fundAccountId,
        amount: amountInPaise,
        currency: 'INR',
        mode: req.body.mode || 'IMPS',
        purpose: 'payout',
        queue_if_low_balance: true,
        narration: payout.narration,
      });
      payout.razorpayPayoutId = result.id;
      payout.status = result.status || 'queued';
      payout.reconciledAt = new Date();
      await payout.save();
      res.status(201).json({ payout });
    } catch (error) {
      payout.status = 'failed';
      payout.failureReason = error.error?.description || error.message;
      await payout.save();
      return res.status(502).json({ message: 'Razorpay payout failed', detail: payout.failureReason });
    }
  } catch (error) {
    res.status(500).json({ message: 'Payout reconciliation failed', detail: error.message });
  }
});

router.get('/history', async (req, res) => {
  try {
    const page = parseInt(req.query.page) || 1;
    const limit = parseInt(req.query.limit) || 10;
    const skip = (page - 1) * limit;

    const donations = await Donation.find({ status: 'completed' })
      .select('donorName amount currency donationType createdAt paidAt')
      .sort({ createdAt: -1 })
      .skip(skip)
      .limit(limit);

    const totalCount = await Donation.countDocuments({ status: 'completed' });

    // Convert amount from paise to rupees
    const donationsWithRupees = donations.map(donation => ({
      ...donation.toObject(),
      amount: donation.amount / 100
    }));

    res.json({
      donations: donationsWithRupees,
      pagination: {
        currentPage: page,
        totalPages: Math.ceil(totalCount / limit),
        totalCount,
        limit
      }
    });
  } catch (error) {
    console.error('Error fetching donation history:', error);
    res.status(500).json({ 
      message: 'Failed to fetch donation history',
      error: error.message 
    });
  }
});

module.exports = router;
module.exports.handleWebhook = handleWebhook;
