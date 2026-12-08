const express = require('express');
const router = express.Router();
const blockchain = require('../services/blockchain');
const BlockchainTransaction = require('../models/BlockchainTransaction');
const auth = require('../middleware/auth');
const Project = require('../models/Project');
const User = require('../models/User');

function positiveNat(value) {
  if (!/^\d+$/.test(String(value))) return null;
  const number = BigInt(String(value));
  if (number <= 0n) return null;
  return number;
}

function variantKey(value) {
  if (!value || typeof value !== 'object') return null;
  return Object.keys(value)[0] || null;
}

function transactionJson(item) {
  const typeKey = variantKey(item.transactionType);
  const statusKey = variantKey(item.status);
  const milestone = item.milestoneId && item.milestoneId.length ? item.milestoneId[0] : null;
  const fee = item.fee && item.fee.length ? item.fee[0].toString() : null;
  return {
    id: {
      transactionType: variantKey(item.id.transactionType),
      sourceId: item.id.sourceId.toString(),
    },
    projectId: item.projectId.toString(),
    transactionType: typeKey,
    milestoneId: milestone?.toString() || null,
    amount: item.amount.toString(),
    fee,
    blockIndex: item.blockIndex.toString(),
    timestamp: item.timestamp.toString(),
    principal: item.principal.toText(),
    status: statusKey,
  };
}

router.get('/projects/:projectId/transactions', async (req, res) => {
  try {
    const projectId = positiveNat(req.params.projectId);
    if (!projectId) return res.status(400).json({ message: 'Invalid project ID' });
    const limit = Math.min(Math.max(Number(req.query.limit || 20), 1), 20);
    const cursor = req.query.cursor ? BigInt(req.query.cursor) : null;
    const typeFilter = req.query.type === 'deposit' ? { deposit: null } :
      req.query.type === 'release' ? { release: null } : null;
    const statusFilter = req.query.status === 'confirmed' ? { confirmed: null } : null;
    const actor = await blockchain.actor(false);
    const result = await actor.getProjectTransactionHistory(projectId, cursor ? [cursor] : [], BigInt(limit), typeFilter ? [typeFilter] : [], statusFilter ? [statusFilter] : []);
    if (result.err) return res.status(result.err.invalidPage ? 400 : 404).json({ message: 'Invalid transaction page or project' });
    res.json({
      items: result.ok.items.map(transactionJson),
      next: result.ok.next.length ? result.ok.next[0].toString() : null,
    });
  } catch (error) {
    res.status(502).json({ message: 'Blockchain unavailable', detail: error.message });
  }
});

router.get('/projects/:projectId/transactions/:sourceId', async (req, res) => {
  try {
    const projectId = positiveNat(req.params.projectId);
    const sourceId = positiveNat(req.params.sourceId);
    const type = req.query.type === 'release' ? { release: null } : { deposit: null };
    if (!projectId || !sourceId) return res.status(400).json({ message: 'Invalid transaction parameters' });
    const actor = await blockchain.actor(false);
    const result = await actor.getTransactionDetails(projectId, { transactionType: type, sourceId });
    if (result.err) return res.status(404).json({ message: 'Transaction not found' });
    res.json(transactionJson(result.ok));
  } catch (error) {
    res.status(502).json({ message: 'Blockchain unavailable', detail: error.message });
  }
});

router.get('/projects/:projectId/funding', async (req, res) => {
  try {
    const projectId = positiveNat(req.params.projectId);
    if (!projectId) return res.status(400).json({ message: 'Invalid project ID' });
    const actor = await blockchain.actor(false);
    const summary = await actor.getProjectFundingSummary(projectId);
    if (!summary.length) return res.status(404).json({ message: 'Project not found' });
    const value = summary[0];
    res.json({
      projectId: value.projectId.toString(),
      fundingGoal: value.fundingGoal.toString(),
      totalVerifiedDeposits: value.totalVerifiedDeposits.toString(),
      totalEscrowBalance: value.totalEscrowBalance.toString(),
      totalMilestoneAllocation: value.totalMilestoneAllocation.toString(),
      totalReleased: value.totalReleased.toString(),
      remainingAvailableEscrow: value.remainingAvailableEscrow.toString(),
      pendingMilestoneAllocations: value.pendingMilestoneAllocations.toString(),
      fundingStatus: variantKey(value.fundingStatus),
      milestoneCount: value.milestoneCount.toString(),
      completedMilestoneCount: value.completedMilestoneCount.toString(),
      releasedMilestoneCount: value.releasedMilestoneCount.toString(),
    });
  } catch (error) {
    res.status(502).json({ message: 'Blockchain unavailable', detail: error.message });
  }
});

router.get('/funding/statistics', async (req, res) => {
  try {
    const actor = await blockchain.actor(false);
    const value = await actor.getOverallFundingStatistics();
    res.json({
      projectCount: value.projectCount.toString(),
      totalFundingGoal: value.totalFundingGoal.toString(),
      totalVerifiedDeposits: value.totalVerifiedDeposits.toString(),
      totalEscrowBalance: value.totalEscrowBalance.toString(),
      totalMilestoneAllocation: value.totalMilestoneAllocation.toString(),
      totalReleased: value.totalReleased.toString(),
      remainingAvailableEscrow: value.remainingAvailableEscrow.toString(),
      pendingMilestoneAllocations: value.pendingMilestoneAllocations.toString(),
      milestonePaymentCount: value.milestonePaymentCount.toString(),
      releasedMilestoneCount: value.releasedMilestoneCount.toString(),
      projectSummaries: value.projectSummaries.map((item) => ({
        projectId: item.projectId.toString(),
        fundingGoal: item.fundingGoal.toString(),
        totalVerifiedDeposits: item.totalVerifiedDeposits.toString(),
        totalEscrowBalance: item.totalEscrowBalance.toString(),
        totalReleased: item.totalReleased.toString(),
        remainingAvailableEscrow: item.remainingAvailableEscrow.toString(),
        fundingStatus: variantKey(item.fundingStatus),
      })),
    });
  } catch (error) {
    res.status(502).json({ message: 'Blockchain unavailable', detail: error.message });
  }
});

router.get('/milestones/:milestoneId/payment', async (req, res) => {
  try {
    const milestoneId = positiveNat(req.params.milestoneId);
    if (!milestoneId) return res.status(400).json({ message: 'Invalid milestone ID' });
    const actor = await blockchain.actor(false);
    const result = await actor.getMilestonePaymentStatus(milestoneId);
    if (!result.length) return res.status(404).json({ message: 'Milestone not found' });
    const value = result[0];
    res.json({
      milestoneId: value.milestoneId.toString(),
      projectId: value.projectId.toString(),
      status: variantKey(value.status),
      amount: value.amount.toString(),
      allocatedAmount: value.allocatedAmount.toString(),
      evidenceSubmitted: value.evidenceSubmitted,
      evidenceApproved: value.evidenceApproved,
      releaseStatus: variantKey(value.releaseStatus),
      releaseTransactionId: value.releaseTransactionId.length ? value.releaseTransactionId[0] : null,
      blockIndex: value.blockIndex.length ? value.blockIndex[0].toString() : null,
      fee: value.fee.length ? value.fee[0].toString() : null,
      settledAt: value.settledAt.length ? value.settledAt[0].toString() : null,
    });
  } catch (error) {
    res.status(502).json({ message: 'Blockchain unavailable', detail: error.message });
  }
});

router.get('/audit', async (req, res) => {
  try {
    const projectId = req.query.projectId ? [positiveNat(req.query.projectId)].filter(Boolean) : [];
    if (req.query.projectId && !projectId.length) return res.status(400).json({ message: 'Invalid project ID' });
    const limit = Math.min(Math.max(Number(req.query.limit || 20), 1), 20);
    const cursor = req.query.cursor ? [BigInt(req.query.cursor)] : [];
    const actor = await blockchain.actor(false);
    const result = await actor.getAuditRecords(projectId.length ? projectId : [], cursor, BigInt(limit));
    if (result.err) return res.status(400).json({ message: 'Invalid audit page' });
    res.json({
      items: result.ok.items.map((item) => ({
        id: item.id.toString(),
        eventType: variantKey(item.eventType),
        projectId: item.projectId.toString(),
        milestoneId: item.milestoneId.length ? item.milestoneId[0].toString() : null,
        principal: item.principal.toText(),
        timestamp: item.timestamp.toString(),
        transactionReference: item.transactionReference.length ? item.transactionReference[0] : null,
        details: item.details,
      })),
      next: result.ok.next.length ? result.ok.next[0].toString() : null,
    });
  } catch (error) {
    res.status(502).json({ message: 'Blockchain unavailable', detail: error.message });
  }
});

// Store the Internet Identity principal and map MERN roles to ICP role names.
// Internet Identity itself is established in the browser; this endpoint is authenticated
// by the MERN JWT and records the principal for role/project authorization.
router.post('/identity/link', auth.required, async (req, res) => {
  const principal = typeof req.body.principal === 'string' ? req.body.principal.trim() : '';
  if (!principal || principal.length > 128) return res.status(400).json({ message: 'A valid Internet Identity principal is required' });
  const existing = await User.findOne({ internetIdentityPrincipal: principal, _id: { $ne: req.user._id } });
  if (existing) return res.status(409).json({ message: 'This Internet Identity principal is linked to another account' });
  req.user.internetIdentityPrincipal = principal;
  req.user.blockchainRole = req.user.userType === 'company' ? 'corporate' : req.user.userType;
  await req.user.save();
  res.json({
    principal,
    blockchainRole: req.user.blockchainRole,
  });
});

router.post('/projects/sync/:mongoProjectId', auth.required, async (req, res) => {
  try {
    if (req.user.userType !== 'company') return res.status(403).json({ message: 'Corporate role required to create a blockchain project' });
    const mongoProject = await Project.findById(req.params.mongoProjectId);
    if (!mongoProject) return res.status(404).json({ message: 'MongoDB project not found' });
    if (mongoProject.blockchainProjectId) {
      return res.json({ project: mongoProject, blockchainProjectId: mongoProject.blockchainProjectId, reconciled: true });
    }

    const category = { education: { education: null }, environment: { environment: null }, health: { health: null }, community: { community: null } }[mongoProject.category];
    const fundingGoal = positiveNat(req.body.fundingGoal || mongoProject.budget);
    const start = Math.floor(new Date(req.body.start || mongoProject.startDate).getTime() * 1_000_000);
    const endDate = req.body.end || mongoProject.endDate;
    const end = Math.floor(new Date(endDate || new Date(start / 1_000_000 + 365 * 24 * 60 * 60 * 1000)).getTime() * 1_000_000);
    if (!category || !fundingGoal || !Number.isFinite(start) || !Number.isFinite(end)) {
      return res.status(400).json({ message: 'Valid category, funding goal, start and end values are required' });
    }

    const actor = await blockchain.actor(true);
    const result = await actor.createProject(
      mongoProject.title.slice(0, 120),
      mongoProject.description.slice(0, 2000),
      mongoProject.location.slice(0, 120),
      category,
      fundingGoal,
      BigInt(start),
      BigInt(end),
    );
    if (result.err) return res.status(400).json({ message: 'Blockchain project creation rejected', error: variantKey(result.err) });
    mongoProject.blockchainProjectId = Number(result.ok);
    await mongoProject.save();
    res.status(201).json({ project: mongoProject, blockchainProjectId: result.ok.toString(), reconciled: true });
  } catch (error) {
    res.status(502).json({ message: 'Blockchain project synchronization failed', detail: error.message });
  }
});

router.post('/projects/:projectId/proposals', auth.required, async (req, res) => {
  try {
    if (req.user.userType !== 'ngo') return res.status(403).json({ message: 'NGO role required' });
    const projectId = positiveNat(req.params.projectId);
    const amount = positiveNat(req.body.requestedAmount);
    const category = { education: { education: null }, environment: { environment: null }, health: { health: null }, community: { community: null } }[req.body.category];
    const start = req.body.start ? BigInt(req.body.start) : null;
    const end = req.body.end ? BigInt(req.body.end) : null;
    if (!projectId || !amount || !category || start === null || end === null) {
      return res.status(400).json({ message: 'Valid project, amount, category, start and end values are required' });
    }
    const actor = await blockchain.actor(true);
    const result = await actor.submitProposal(
      projectId,
      req.body.title,
      req.body.description,
      req.body.location,
      category,
      amount,
      start,
      end,
    );
    if (result.err) return res.status(400).json({ message: 'Proposal rejected', error: variantKey(result.err) });
    res.status(201).json({ proposalId: result.ok.toString() });
  } catch (error) {
    res.status(502).json({ message: 'Blockchain proposal submission failed', detail: error.message });
  }
});

router.post('/proposals/:proposalId/approve', auth.required, async (req, res) => {
  try {
    if (req.user.userType !== 'company') return res.status(403).json({ message: 'Corporate role required' });
    const proposalId = positiveNat(req.params.proposalId);
    if (!proposalId) return res.status(400).json({ message: 'Invalid proposal ID' });
    const actor = await blockchain.actor(true);
    const result = await actor.approveProposal(proposalId);
    if (result.err) return res.status(400).json({ message: 'Proposal approval rejected', error: variantKey(result.err) });
    res.json({ approved: true, proposalId: proposalId.toString() });
  } catch (error) {
    res.status(502).json({ message: 'Blockchain proposal approval failed', detail: error.message });
  }
});

router.post('/milestones', auth.required, async (req, res) => {
  try {
    if (req.user.userType !== 'ngo') return res.status(403).json({ message: 'NGO role required' });
    const proposalId = positiveNat(req.body.proposalId);
    const amount = positiveNat(req.body.amount);
    const sequence = positiveNat(req.body.sequence);
    if (!proposalId || !amount || !sequence) return res.status(400).json({ message: 'Valid proposal, amount and sequence are required' });
    const actor = await blockchain.actor(true);
    const result = await actor.createMilestone(proposalId, req.body.title, req.body.description, amount, sequence);
    if (result.err) return res.status(400).json({ message: 'Milestone creation rejected', error: variantKey(result.err) });
    res.status(201).json({ milestoneId: result.ok.toString() });
  } catch (error) {
    res.status(502).json({ message: 'Blockchain milestone creation failed', detail: error.message });
  }
});

router.post('/milestones/:milestoneId/evidence', auth.required, async (req, res) => {
  try {
    if (req.user.userType !== 'ngo') return res.status(403).json({ message: 'NGO role required' });
    const milestoneId = positiveNat(req.params.milestoneId);
    const references = Array.isArray(req.body.references) ? req.body.references.filter((item) => typeof item === 'string' && item.trim()).slice(0, 20) : [];
    if (!milestoneId || !references.length) return res.status(400).json({ message: 'Milestone ID and at least one evidence reference are required' });
    const actor = await blockchain.actor(true);
    const result = await actor.submitMilestoneEvidence(milestoneId, references, req.body.details ? [req.body.details] : []);
    if (result.err) return res.status(400).json({ message: 'Evidence submission rejected', error: variantKey(result.err) });
    res.json({ submitted: true, milestoneId: milestoneId.toString() });
  } catch (error) {
    res.status(502).json({ message: 'Evidence submission failed', detail: error.message });
  }
});

router.post('/milestones/:milestoneId/evidence/decision', auth.required, async (req, res) => {
  try {
    if (req.user.userType !== 'company') return res.status(403).json({ message: 'Corporate role required' });
    if (!['approved', 'rejected'].includes(req.body.outcome)) return res.status(400).json({ message: 'outcome must be approved or rejected' });
    const milestoneId = positiveNat(req.params.milestoneId);
    if (!milestoneId) return res.status(400).json({ message: 'Invalid milestone ID' });
    const actor = await blockchain.actor(true);
    const remarks = req.body.remarks ? [req.body.remarks] : [];
    const result = req.body.outcome === 'approved'
      ? await actor.approveMilestoneEvidence(milestoneId, remarks)
      : await actor.rejectMilestoneEvidence(milestoneId, remarks);
    if (result.err) return res.status(400).json({ message: 'Evidence decision rejected', error: variantKey(result.err) });
    res.json({ decided: true, outcome: req.body.outcome, milestoneId: milestoneId.toString() });
  } catch (error) {
    res.status(502).json({ message: 'Evidence decision failed', detail: error.message });
  }
});

router.post('/projects/:projectId/deposit', auth.required, async (req, res) => {
  try {
    if (req.user.userType !== 'company') return res.status(403).json({ message: 'Corporate role required' });
    const projectId = positiveNat(req.params.projectId);
    const amount = positiveNat(req.body.amount);
    if (!projectId || !amount) return res.status(400).json({ message: 'Amount and project ID must be positive integers' });
    const keyText = req.body.idempotencyKey;
    if (typeof keyText !== 'string' || keyText.length < 1 || keyText.length > 32) {
      return res.status(400).json({ message: 'idempotencyKey must contain 1 to 32 characters' });
    }
    const duplicate = await BlockchainTransaction.findOne({ projectId: Number(projectId), transactionId: keyText, transactionType: 'deposit' });
    if (duplicate) return res.status(200).json({ confirmed: true, reconciled: true, transaction: duplicate });

    const actor = await blockchain.actor(true);
    const key = Array.from(Buffer.from(keyText));
    const result = await actor.deposit(projectId, amount, key);
    if (result.err) return res.status(400).json({ message: 'Deposit rejected', error: variantKey(result.err) });

    const blockIndex = result.ok.blockIndex.toString();
    const record = await BlockchainTransaction.findOneAndUpdate(
      { projectId: Number(projectId), transactionId: keyText },
      {
        projectId: Number(projectId),
        transactionId: keyText,
        blockIndex,
        transactionType: 'deposit',
        amount: amount.toString(),
        timestamp: Date.now().toString(),
        userReference: req.user._id.toString(),
        transactionStatus: 'confirmed',
        reconciledAt: new Date(),
      },
      { upsert: true, new: true, setDefaultsOnInsert: true },
    );
    res.status(201).json({ confirmed: true, depositId: result.ok.depositId.toString(), blockIndex, transaction: record });
  } catch (error) {
    if (error.code === 11000) return res.status(200).json({ confirmed: true, reconciled: true, message: 'Duplicate operation reconciled' });
    res.status(502).json({ message: 'Blockchain or reconciliation failure', detail: error.message });
  }
});

router.post('/milestones/:milestoneId/release', auth.required, async (req, res) => {
  try {
    if (req.user.userType !== 'company' && req.user.userType !== 'admin') {
      return res.status(403).json({ message: 'Authorized corporate or admin role required' });
    }
    const milestoneId = positiveNat(req.params.milestoneId);
    if (!milestoneId) return res.status(400).json({ message: 'Invalid milestone ID' });
    const actor = await blockchain.actor(true);
    const result = await actor.releaseMilestone(milestoneId);
    if (result.err) return res.status(400).json({ message: 'Release rejected', error: variantKey(result.err) });

    const status = await actor.getMilestonePaymentStatus(milestoneId);
    if (!status.length) throw new Error('Release confirmed but milestone status unavailable');
    const milestone = status[0];
    const projectId = Number(milestone.projectId);
    const blockIndex = result.ok.blockIndex.toString();
    const record = await BlockchainTransaction.findOneAndUpdate(
      { projectId, transactionId: `release-${milestoneId}-${blockIndex}` },
      {
        projectId,
        transactionId: `release-${milestoneId}-${blockIndex}`,
        blockIndex,
        transactionType: 'release',
        amount: milestone.amount.toString(),
        fee: milestone.fee.length ? milestone.fee[0].toString() : null,
        timestamp: milestone.settledAt.length ? milestone.settledAt[0].toString() : Date.now().toString(),
        userReference: req.user._id.toString(),
        transactionStatus: 'confirmed',
        milestoneId: Number(milestoneId),
        reconciledAt: new Date(),
      },
      { upsert: true, new: true, setDefaultsOnInsert: true },
    );
    res.status(201).json({ confirmed: true, milestoneId: result.ok.milestoneId.toString(), blockIndex, transaction: record });
  } catch (error) {
    if (error.code === 11000) return res.status(200).json({ confirmed: true, reconciled: true, message: 'Duplicate release reconciled' });
    res.status(502).json({ message: 'Blockchain or reconciliation failure', detail: error.message });
  }
});

module.exports = router;
