import { useEffect, useState } from 'react';
import { blockchainAPI, paymentsAPI } from '../../services/api';
import { useAuth } from '../../context/AuthContext';

export default function FundingTransparency({ project }) {
  const { user } = useAuth();
  const blockchainProjectId = project?.blockchainProjectId;
  const [funding, setFunding] = useState(null);
  const [transactions, setTransactions] = useState([]);
  const [audit, setAudit] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [success, setSuccess] = useState('');
  const [amount, setAmount] = useState('');
  const [idempotencyKey, setIdempotencyKey] = useState('');
  const [checkoutAmount, setCheckoutAmount] = useState('');
  const [checkoutLoading, setCheckoutLoading] = useState(false);
  const { loginWithInternetIdentity, internetIdentityPrincipal } = useAuth();

  const load = async () => {
    if (!blockchainProjectId) {
      setLoading(false);
      return;
    }
    setLoading(true);
    setError('');
    try {
      const [fundingResponse, transactionResponse, auditResponse] = await Promise.all([
        blockchainAPI.funding(blockchainProjectId),
        blockchainAPI.transactions(blockchainProjectId, { limit: 20 }),
        blockchainAPI.audit({ projectId: blockchainProjectId, limit: 20 }),
      ]);
      setFunding(fundingResponse.data);
      setTransactions(transactionResponse.data.items || []);
      setAudit(auditResponse.data.items || []);
    } catch (err) {
      setError(err.response?.data?.message || 'Failed to load blockchain transparency data');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    load();
  }, [blockchainProjectId]);

  const deposit = async (event) => {
    event.preventDefault();
    setError('');
    setSuccess('');
    try {
      if (!idempotencyKey) throw new Error('Enter an idempotency key');
      await blockchainAPI.deposit(blockchainProjectId, amount, idempotencyKey);
      setSuccess('Deposit confirmed on the blockchain.');
      setAmount('');
      await load();
    } catch (err) {
      setError(err.response?.data?.message || err.message || 'Deposit failed');
    }
  };

  const startRazorpayCheckout = async (event) => {
    event.preventDefault();
    setError('');
    setSuccess('');
    if (!window.Razorpay) {
      setError('Razorpay Checkout is unavailable. Check network access and retry.');
      return;
    }
    const amount = Number(checkoutAmount);
    if (!Number.isFinite(amount) || amount < 1) {
      setError('Enter a valid INR contribution amount.');
      return;
    }
    setCheckoutLoading(true);
    try {
      const order = await paymentsAPI.createOrder({
        amount,
        donationType: 'one-time',
        donorName: user.name,
        donorEmail: user.email,
        projectId: project._id,
        blockchainProjectId,
      });
      const options = {
        key: order.data.key,
        amount: order.data.amount,
        currency: order.data.currency,
        name: 'ImpactBridge CSR',
        description: `Corporate contribution for ${project.title}`,
        order_id: order.data.orderId,
        prefill: { name: user.name, email: user.email },
        handler: async (payment) => {
          try {
            await paymentsAPI.verifyPayment({
              razorpay_order_id: payment.razorpay_order_id,
              razorpay_payment_id: payment.razorpay_payment_id,
              razorpay_signature: payment.razorpay_signature,
            });
            setSuccess('Razorpay payment captured and reconciled. This is payment collection, not ICP escrow.');
          } catch (verifyError) {
            setError(verifyError.response?.data?.message || 'Payment verification failed');
          } finally {
            setCheckoutLoading(false);
          }
        },
        modal: { ondismiss: () => setCheckoutLoading(false) },
      };
      const checkout = new window.Razorpay(options);
      checkout.on('payment.failed', (payment) => {
        setError(payment.error?.description || 'Razorpay payment failed');
        setCheckoutLoading(false);
      });
      checkout.open();
    } catch (checkoutError) {
      setError(checkoutError.response?.data?.message || 'Failed to create Razorpay order');
      setCheckoutLoading(false);
    }
  };

  if (!blockchainProjectId) {
    return (
      <div className="mt-8 p-6 border border-gray-200 dark:border-gray-700">
        <h2 className="text-xl font-bold mb-2">Blockchain Funding Transparency</h2>
        <p className="text-gray-600 dark:text-gray-400">This project is not linked to a blockchain project ID.</p>
      </div>
    );
  }

  if (loading) {
    return <div className="mt-8 p-6 border border-gray-200 dark:border-gray-700">Loading blockchain data...</div>;
  }

  return (
    <div className="mt-8 space-y-6">
      {error && <div className="p-3 bg-red-100 text-red-700 rounded">{error}</div>}
      {success && <div className="p-3 bg-green-100 text-green-700 rounded">{success}</div>}
      {funding && (
        <div className="p-6 border border-gray-200 dark:border-gray-700">
          <h2 className="text-xl font-bold mb-4">Blockchain Funding Transparency</h2>
          <div className="grid grid-cols-2 md:grid-cols-4 gap-4">
            <div><span className="text-sm text-gray-500">Deposited</span><p className="font-semibold">{funding.totalVerifiedDeposits}</p></div>
            <div><span className="text-sm text-gray-500">Escrow balance</span><p className="font-semibold">{funding.totalEscrowBalance}</p></div>
            <div><span className="text-sm text-gray-500">Allocated</span><p className="font-semibold">{funding.totalMilestoneAllocation}</p></div>
            <div><span className="text-sm text-gray-500">Released</span><p className="font-semibold">{funding.totalReleased}</p></div>
            <div><span className="text-sm text-gray-500">Available escrow</span><p className="font-semibold">{funding.remainingAvailableEscrow}</p></div>
            <div><span className="text-sm text-gray-500">Pending allocations</span><p className="font-semibold">{funding.pendingMilestoneAllocations}</p></div>
            <div><span className="text-sm text-gray-500">Funding status</span><p className="font-semibold">{funding.fundingStatus}</p></div>
          </div>
        </div>
      )}

      {user?.userType === 'company' && (
        <div className="grid md:grid-cols-2 gap-6">
          <form onSubmit={startRazorpayCheckout} className="p-6 border border-gray-200 dark:border-gray-700">
            <h3 className="font-bold mb-2">Razorpay INR Collection</h3>
            <p className="text-sm text-gray-500 mb-3">Payment collection is held by Razorpay and is separate from ICP project escrow.</p>
            <div className="grid md:grid-cols-2 gap-3">
              <input className="border p-2" type="number" min="1" placeholder="Amount (INR)" value={checkoutAmount} onChange={(e) => setCheckoutAmount(e.target.value)} />
              <button className="btn-primary" type="submit" disabled={checkoutLoading}>{checkoutLoading ? 'Opening checkout...' : 'Pay with Razorpay'}</button>
            </div>
          </form>
          <form onSubmit={deposit} className="p-6 border border-gray-200 dark:border-gray-700">
            <h3 className="font-bold mb-2">ICRC-2 Blockchain Deposit</h3>
            <p className="text-sm text-gray-500 mb-3">This pull transfers eligible ledger tokens into the project escrow subaccount.</p>
            <div className="grid md:grid-cols-3 gap-3">
              <input className="border p-2" type="number" min="1" placeholder="Amount (e8s)" value={amount} onChange={(e) => setAmount(e.target.value)} />
              <input className="border p-2" maxLength="32" placeholder="Idempotency key" value={idempotencyKey} onChange={(e) => setIdempotencyKey(e.target.value)} />
              <button className="btn-primary" type="submit">Approve and Deposit</button>
            </div>
          </form>
        </div>
      )}

      {user && (
        <div className="p-6 border border-gray-200 dark:border-gray-700">
          <h3 className="font-bold mb-2">Internet Identity</h3>
          {internetIdentityPrincipal ? (
            <p className="text-sm">Linked principal: <code>{internetIdentityPrincipal}</code></p>
          ) : (
            <button type="button" className="btn-primary" onClick={async () => {
              try {
                await loginWithInternetIdentity();
                setSuccess('Internet Identity principal linked and MERN role mapped.');
              } catch (iiError) {
                setError(iiError.message || 'Internet Identity linking failed');
              }
            }}>Link Internet Identity</button>
          )}
        </div>
      )}

      <div className="p-6 border border-gray-200 dark:border-gray-700">
        <h3 className="font-bold mb-3">Blockchain Transactions</h3>
        {transactions.length === 0 ? <p className="text-gray-500">No confirmed transactions.</p> : (
          <div className="overflow-x-auto">
            <table className="w-full text-sm">
              <thead><tr><th className="text-left">Type</th><th className="text-left">Amount</th><th className="text-left">Block</th><th className="text-left">Status</th></tr></thead>
              <tbody>{transactions.map((item) => (
                <tr key={`${item.id.transactionType}-${item.id.sourceId}`}>
                  <td>{item.transactionType}</td><td>{item.amount}</td><td>{item.blockIndex}</td><td>{item.status}</td>
                </tr>
              ))}</tbody>
            </table>
          </div>
        )}
      </div>

      <div className="p-6 border border-gray-200 dark:border-gray-700">
        <h3 className="font-bold mb-3">Audit Records</h3>
        {audit.length === 0 ? <p className="text-gray-500">No audit records.</p> : (
          <ul className="space-y-2">{audit.map((item) => <li key={item.id}><b>{item.eventType}</b>: {item.details}</li>)}</ul>
        )}
      </div>
    </div>
  );
}
