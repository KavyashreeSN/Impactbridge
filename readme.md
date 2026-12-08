1. Open VS Code
Open your ImpactBridge project folder.
2. Open Ubuntu terminal
Go to your blockchain folder:
cd /mnt/c/Users/Kavyashravya/OneDrive/Attachments/ImpactBridge/blockchain


3. Start the local ICP network
icp network start -d


4. Check whether the network is running
icp network ping


You should see:
"replica_health_status": "healthy"


5. Check your canisters
icp canister list


Then check:
icp canister status backend
icp canister status icrc1_ledger

Deploy again
Run this exact command from your blockchain folder:
icp deploy --environment local --identity csr-dev

## MERN application setup

The MERN application is in `Corporate-Social-Responsibility/`.

```bash
cd Corporate-Social-Responsibility/backend
cp .env.example .env
npm install
npm test
npm start

cd ../frontend
cp .env.example .env
npm install
npm run dev
```

The backend uses `VITE_API_URL`-equivalent API configuration and defaults to port `5005`. Set `MONGODB_URI`, `JWT_SECRET`, Razorpay credentials, and ICP variables before using database or blockchain workflows.

## Architecture and custody

- MongoDB stores application users, projects, Razorpay orders/payments, payout records, and reconciled blockchain transaction references.
- The Motoko canister is authoritative for approved proposals, ICRC-2 project escrow, milestone evidence/approval, and ICRC-1 releases.
- Razorpay Checkout collects INR. Razorpay custody is payment collection; it is not ICP escrow.
- ICP project escrow is funded only through ICRC-2 allowance/deposit workflows at project subaccounts derived from the blockchain project ID.
- Milestone release sends ledger funds from the canister escrow. A RazorpayX payout is a separate, manually authorized INR payout workflow and must not be represented as an ICP transfer.
- MongoDB `blockchainProjectId` values must match the Motoko project ID. The `/api/blockchain/projects/sync/:mongoProjectId` endpoint performs that controlled synchronization.

## Internet Identity

MERN login establishes the application JWT and role. A logged-in user can link the browser Internet Identity principal through the Funding Transparency UI. The MERN role maps to `admin`, `corporate`, or `ngo`; the backend private identity performs server-authorized canister calls and must be registered with the corresponding ICP role.

Set `VITE_INTERNET_IDENTITY_URL=https://identity.ic0.app` for mainnet. For local development, configure the local Internet Identity canister URL and matching derivation origin.

## Razorpay configuration

Set `RAZORPAY_KEY_ID`, `RAZORPAY_KEY_SECRET`, and `RAZORPAY_WEBHOOK_SECRET`. Configure the webhook URL:

```text
POST https://<public-backend-host>/api/payments/webhook
```

The webhook uses the raw JSON body and verifies `x-razorpay-signature`. Payment verification also checks the captured status with the Razorpay API and stores idempotent reconciliation data.

RazorpayX payouts require activated Payouts access, a verified account number, a fund account, `RAZORPAY_ACCOUNT_NUMBER`, and supported payout permissions. The payout endpoint is `/api/payments/payouts/milestone` and requires a confirmed ICP milestone release. Supply the approved INR amount in paise (`amountPaise`) explicitly; it is never inferred from ICP ledger units.

## Docker deployment

```bash
cd Corporate-Social-Responsibility
export JWT_SECRET="$(openssl rand -hex 32)"
export BACKEND_CANISTER_ID="<deployed canister id>"
export ICP_PRIVATE_KEY_HEX="<authorized 32-byte Ed25519 private key>"
export RAZORPAY_KEY_ID="<key id>"
export RAZORPAY_KEY_SECRET="<key secret>"
export RAZORPAY_WEBHOOK_SECRET="<webhook secret>"
docker compose up --build
```

Frontend: `http://localhost:5173`
Backend: `http://localhost:5005`
MongoDB: internal Compose service

For production, replace local host values with public HTTPS origins, restrict CORS, use a managed MongoDB deployment, configure ICP host/canister/mainnet identity values, and configure a public Razorpay webhook.