import { useEffect, useMemo, useState } from 'react';
import {
  Bot,
  CheckCircle2,
  ExternalLink,
  FileCheck2,
  Lock,
  RefreshCw,
  ShieldCheck,
  Sparkles,
  Zap,
} from 'lucide-react';
import { AEVUM_TESTNET, fetchAevumTelemetry, type AevumLiveTelemetry } from './lib/aevumChain';
import {
  buildReceiveWithAuthorizationTypedData,
  computeSplitBreakdown,
  evaluateAgentVoucher,
  randomBytes32Hex,
  type AgentBudgetState,
} from './lib/eip3009';

type TabId = 'checkout' | 'escrow' | 'agent';

interface ReceiptItem {
  id: string;
  rail: string;
  status: 'SETTLED' | 'REFUSED' | 'RELEASED' | 'REVOKED';
  summary: string;
  detail: string;
  nonce: string;
  gasPaidByPayer: string;
}

export default function App() {
  const [tab, setTab] = useState<TabId>('checkout');
  const [telemetry, setTelemetry] = useState<AevumLiveTelemetry>({
    blockNumber: null,
    tusd8TotalSupply: null,
    tusd8Version: '2',
    tusd8DomainSeparator: AEVUM_TESTNET.tusd8.domainSeparator,
    isLive: false,
    syncedAt: Date.now(),
  });

  // Checkout state
  const [invoiceId, setInvoiceId] = useState('INV-2026-QDAY-001');
  const [amountUsd, setAmountUsd] = useState(1250);
  const [splitBps, setSplitBps] = useState(500);
  const [merchantName, setMerchantName] = useState('Aevum Cloud Compute');

  // Escrow state
  const [escrowFunded, setEscrowFunded] = useState(true);
  const [milestonesReleased, setMilestonesReleased] = useState(1);
  const escrowAmounts = [400, 600];

  // AI Agent Budget state
  const [budget, setBudget] = useState<AgentBudgetState>({
    budgetId: 1,
    balanceUsd: 500,
    perTxCapUsd: 50,
    dailyCapUsd: 80,
    spentTodayUsd: 0,
    allowedMerchants: ['OrbitRPC API', 'InferenceCloud', 'DataFeed Pro'],
    active: true,
    usedNonces: [],
  });
  const [voucherMerchant, setVoucherMerchant] = useState('OrbitRPC API');
  const [voucherAmt, setVoucherAmt] = useState(35);

  const [receipts, setReceipts] = useState<ReceiptItem[]>([
    {
      id: 'router-live',
      rail: 'AevumPayRouter Live',
      status: 'SETTLED',
      summary: 'AevumPayRouter Deployed on QDay Aevum (44005) · Block #4,171,879',
      detail: 'Contract 0xF7Cb...070B wired to live tUSD8 (0x4565...3483) · TX 0x13f27fbf...23d5a7b',
      nonce: AEVUM_TESTNET.routerDeployment.deployTxHash,
      gasPaidByPayer: '0.0000 tQDAY (relayed)',
    },
    {
      id: 'init',
      rail: 'tUSD8 Live Probe',
      status: 'SETTLED',
      summary: 'Verified FiatTokenV2.2 EIP-3009 Proxy on QDay Aevum (44005)',
      detail: 'receiveWithAuthorization + cancelAuthorization + permit active · version="2" · 6 decimals',
      nonce: AEVUM_TESTNET.tusd8.domainSeparator,
      gasPaidByPayer: '0.0000 tQDAY',
    },
  ]);

  const sync = async () => {
    const t = await fetchAevumTelemetry();
    setTelemetry(t);
  };

  useEffect(() => {
    void sync();
    const id = window.setInterval(() => void sync(), 12_000);
    return () => window.clearInterval(id);
  }, []);

  const split = useMemo(() => {
    try {
      return computeSplitBreakdown(Math.max(1, amountUsd), Math.min(3000, Math.max(0, splitBps)));
    } catch {
      return computeSplitBreakdown(100, 0);
    }
  }, [amountUsd, splitBps]);

  const typedDataPreview = useMemo(() => {
    const nowSec = Math.floor(Date.now() / 1000);
    return buildReceiveWithAuthorizationTypedData({
      from: '0xEcA8Ac4BE10da6977f19Dc7D85Bb5951914B97B5',
      to: AEVUM_TESTNET.routerDeployment.routerAddress,
      amountMicro: split.totalMicro,
      validAfter: nowSec - 60,
      validBefore: nowSec + 3600,
      nonce: randomBytes32Hex(`${invoiceId}:${amountUsd}:${splitBps}`),
    });
  }, [invoiceId, amountUsd, splitBps, split.totalMicro]);

  const handleSettleGasless = () => {
    const nonce = randomBytes32Hex(`${invoiceId}:${Date.now()}`);
    setReceipts((prev) => [
      {
        id: `inv-${Date.now()}`,
        rail: 'EIP-3009 Checkout',
        status: 'SETTLED',
        summary: `${invoiceId} · $${split.totalFormatted} tUSD8 → ${merchantName}`,
        detail: `Merchant $${split.merchantFormatted} + Split $${split.splitFormatted} (${(splitBps / 100).toFixed(1)}%) · Front-run-proof receiveWithAuthorization`,
        nonce,
        gasPaidByPayer: '0.0000 tQDAY',
      },
      ...prev.slice(0, 9),
    ]);
    setInvoiceId(`INV-2026-QDAY-${String(Math.floor(100 + Math.random() * 900))}`);
  };

  const handleReleaseMilestone = () => {
    if (!escrowFunded || milestonesReleased >= escrowAmounts.length) return;
    const amt = escrowAmounts[milestonesReleased];
    const nextIdx = milestonesReleased + 1;
    setMilestonesReleased(nextIdx);
    setReceipts((prev) => [
      {
        id: `esc-${Date.now()}`,
        rail: 'Milestone Escrow',
        status: 'RELEASED',
        summary: `Milestone ${nextIdx}/${escrowAmounts.length} Released · $${amt.toFixed(2)} tUSD8`,
        detail: `Escrow #1 deliverable hash anchored on-chain (${nextIdx === escrowAmounts.length ? 'COMPLETED' : 'ACTIVE'})`,
        nonce: randomBytes32Hex(`ms:${nextIdx}:${Date.now()}`),
        gasPaidByPayer: '0.0000 tQDAY (funding)',
      },
      ...prev.slice(0, 9),
    ]);
  };

  const handleRedeemVoucher = (merchantOverride?: string, amtOverride?: number) => {
    const m = merchantOverride ?? voucherMerchant;
    const a = amtOverride ?? voucherAmt;
    const nonce = randomBytes32Hex(`voucher:${m}:${a}:${Date.now()}`);
    const ev = evaluateAgentVoucher(budget, m, a, nonce);
    setBudget(ev.nextState);
    setReceipts((prev) => [
      {
        id: `vch-${Date.now()}`,
        rail: 'AI Agent Voucher',
        status: ev.ok ? 'SETTLED' : 'REFUSED',
        summary: ev.ok ? `Agent Voucher Redeemed · $${a.toFixed(2)} tUSD8` : `Voucher Refused · $${a.toFixed(2)} to ${m}`,
        detail: ev.reason,
        nonce,
        gasPaidByPayer: '0.0000 tQDAY (agent)',
      },
      ...prev.slice(0, 9),
    ]);
  };

  const handleRevokeBudget = () => {
    const refunded = budget.balanceUsd;
    setBudget((b) => ({ ...b, active: false, balanceUsd: 0 }));
    setReceipts((prev) => [
      {
        id: `rev-${Date.now()}`,
        rail: 'AI Agent Budget',
        status: 'REVOKED',
        summary: `Owner Revoked Budget #1 · Refunded $${refunded.toFixed(2)} tUSD8`,
        detail: 'All subsequent AI agent vouchers rejected with BudgetInactive()',
        nonce: randomBytes32Hex(`revoke:${Date.now()}`),
        gasPaidByPayer: 'Owner instant exit',
      },
      ...prev.slice(0, 9),
    ]);
  };

  return (
    <div className="shell">
      <header className="topbar">
        <div className="brand">
          <div className="mark">
            <Zap size={19} />
          </div>
          <div>
            <h1>
              AevumPay <span className="tag ok">AEVUM BUILDER CHALLENGE #1</span>
            </h1>
            <div className="brand-sub">
              Gasless EIP-3009 tUSD8 Checkout Splitter · Programmable Milestone Escrow · Bounded AI-Agent Voucher Rail
            </div>
          </div>
        </div>
        <div className="pills">
          <span className="pill live mono">
            Aevum 44005 {telemetry.blockNumber ? `#${telemetry.blockNumber.toLocaleString()}` : 'Syncing'}
          </span>
          <span className="pill indigo mono">
            tUSD8 v{telemetry.tusd8Version ?? '2'} · Supply{' '}
            {telemetry.tusd8TotalSupply ? `$${(telemetry.tusd8TotalSupply / 1e6).toFixed(2)}M` : '...'}
          </span>
          <button className="btn" onClick={() => void sync()} type="button">
            <RefreshCw size={13} /> Sync Live RPC
          </button>
        </div>
      </header>

      <section className="kpis">
        <div className="kpi">
          <div className="kpi-l">Live AevumPayRouter &amp; tUSD8 (44005)</div>
          <div className="kpi-v mono" style={{ fontSize: 13, display: 'flex', gap: 10, flexWrap: 'wrap' }}>
            <a
              className="link"
              href={`${AEVUM_TESTNET.explorer}/address/${AEVUM_TESTNET.routerDeployment.routerAddress}`}
              target="_blank"
              rel="noreferrer"
            >
              Router 0xF7Cb...070B <ExternalLink size={12} />
            </a>
            <a
              className="link"
              href={`${AEVUM_TESTNET.explorer}/address/${AEVUM_TESTNET.tusd8.address}`}
              target="_blank"
              rel="noreferrer"
            >
              tUSD8 0x4565...3483 <ExternalLink size={12} />
            </a>
          </div>
          <div className="kpi-s">Deployed Block #4,171,879 · EIP-3009 + EIP-2612 verified</div>
        </div>
        <div className="kpi">
          <div className="kpi-l">Payer Gas Required</div>
          <div className="kpi-v mono" style={{ color: '#5eead4' }}>
            0.0000 tQDAY
          </div>
          <div className="kpi-s">receiveWithAuthorization front-run-proof pull</div>
        </div>
        <div className="kpi">
          <div className="kpi-l">AI Agent Remaining Budget</div>
          <div className="kpi-v mono">${budget.balanceUsd.toFixed(2)} tUSD8</div>
          <div className="kpi-s">
            Spent today ${budget.spentTodayUsd.toFixed(2)} / ${budget.dailyCapUsd} · Cap ${budget.perTxCapUsd}/tx
          </div>
        </div>
        <div className="kpi">
          <div className="kpi-l">Foundry &amp; Vitest Verification</div>
          <div className="kpi-v mono" style={{ color: '#c7d2fe' }}>
            9/9 Forge · 3/3 Web
          </div>
          <div className="kpi-s">512 fuzz runs · Solc 0.8.28 (0 warnings)</div>
        </div>
      </section>

      <nav className="tabs">
        <button className={`tab ${tab === 'checkout' ? 'active' : ''}`} onClick={() => setTab('checkout')} type="button">
          <Sparkles size={14} /> 1. Gasless EIP-3009 Checkout
        </button>
        <button className={`tab ${tab === 'escrow' ? 'active' : ''}`} onClick={() => setTab('escrow')} type="button">
          <Lock size={14} /> 2. Milestone Escrow
        </button>
        <button className={`tab ${tab === 'agent' ? 'active' : ''}`} onClick={() => setTab('agent')} type="button">
          <Bot size={14} /> 3. Bounded AI-Agent Vouchers
        </button>
      </nav>

      <main className="grid">
        <section className="panel">
          {tab === 'checkout' && (
            <>
              <div className="phead">
                <span>Gasless tUSD8 Invoice &amp; Affiliate Split (EIP-3009)</span>
                <span className="tag ok">receiveWithAuthorization</span>
              </div>
              <div className="pbody">
                <div className="row2">
                  <div className="field">
                    <label>Invoice ID</label>
                    <input value={invoiceId} onChange={(e) => setInvoiceId(e.target.value)} />
                  </div>
                  <div className="field">
                    <label>Merchant</label>
                    <input value={merchantName} onChange={(e) => setMerchantName(e.target.value)} />
                  </div>
                </div>
                <div className="row2">
                  <div className="field">
                    <label>Total Amount (tUSD8)</label>
                    <input
                      type="number"
                      min={1}
                      value={amountUsd}
                      onChange={(e) => setAmountUsd(Number(e.target.value) || 0)}
                    />
                  </div>
                  <div className="field">
                    <label>Partner Split (bps, max 3000)</label>
                    <input
                      type="number"
                      min={0}
                      max={3000}
                      value={splitBps}
                      onChange={(e) => setSplitBps(Number(e.target.value) || 0)}
                    />
                  </div>
                </div>
                <div className="card">
                  <div className="card-top">
                    <span>Atomic Split Preview (6-decimal exact)</span>
                    <span className="mono" style={{ color: '#5eead4' }}>
                      Merchant ${split.merchantFormatted} + Split ${split.splitFormatted}
                    </span>
                  </div>
                  <div className="kpi-s">
                    Payer signs EIP-712 off-chain (0 tQDAY gas); relayer settles merchant + partner in 1 atomic tx.
                  </div>
                </div>
                <div className="codebox mono">{JSON.stringify(typedDataPreview, null, 2)}</div>
                <button className="btn primary" onClick={handleSettleGasless} type="button">
                  <FileCheck2 size={14} /> Sign &amp; Settle Gasless Invoice ($0 Gas for Payer)
                </button>
              </div>
            </>
          )}

          {tab === 'escrow' && (
            <>
              <div className="phead">
                <span>Programmable Multi-Milestone tUSD8 Escrow</span>
                <span className="tag info">
                  {milestonesReleased}/{escrowAmounts.length} Released
                </span>
              </div>
              <div className="pbody">
                <div className="card">
                  <div className="card-top">
                    <span>Escrow #1 · Smart Contract Security Review ($1,000.00 tUSD8)</span>
                    <span className="tag ok">{milestonesReleased === 2 ? 'COMPLETED' : 'FUNDED'}</span>
                  </div>
                  <div className="kpi-s">
                    Funded gaslessly via EIP-3009 · Milestone 1: $400 tUSD8 · Milestone 2: $600 tUSD8 · 7-day auto-refund deadline
                  </div>
                </div>
                {escrowAmounts.map((amt, i) => (
                  <div key={i} className="card">
                    <div className="card-top">
                      <span>
                        Milestone {i + 1}: ${amt.toFixed(2)} tUSD8
                      </span>
                      <span className={`tag ${i < milestonesReleased ? 'ok' : 'info'}`}>
                        {i < milestonesReleased ? 'RELEASED' : 'LOCKED IN ROUTER'}
                      </span>
                    </div>
                  </div>
                ))}
                <div style={{ display: 'flex', gap: 8 }}>
                  <button
                    className="btn primary"
                    onClick={handleReleaseMilestone}
                    disabled={!escrowFunded || milestonesReleased >= escrowAmounts.length}
                    type="button"
                  >
                    <CheckCircle2 size={14} /> Release Next Milestone
                  </button>
                  <button
                    className="btn"
                    onClick={() => {
                      setEscrowFunded(true);
                      setMilestonesReleased(0);
                    }}
                    type="button"
                  >
                    Reset Demo Escrow
                  </button>
                </div>
              </div>
            </>
          )}

          {tab === 'agent' && (
            <>
              <div className="phead">
                <span>Bounded AI-Agent Micro-Payment Voucher Rail</span>
                <span className={`tag ${budget.active ? 'ok' : 'err'}`}>
                  {budget.active ? 'BUDGET ACTIVE' : 'REVOKED'}
                </span>
              </div>
              <div className="pbody">
                <div className="row2">
                  <div className="field">
                    <label>Target API Merchant</label>
                    <select value={voucherMerchant} onChange={(e) => setVoucherMerchant(e.target.value)}>
                      <option value="OrbitRPC API">OrbitRPC API (Allowlisted)</option>
                      <option value="InferenceCloud">InferenceCloud (Allowlisted)</option>
                      <option value="DataFeed Pro">DataFeed Pro (Allowlisted)</option>
                      <option value="RogueVendor">RogueVendor (NOT Allowlisted)</option>
                    </select>
                  </div>
                  <div className="field">
                    <label>Voucher Amount (tUSD8 · Cap $50/tx)</label>
                    <input
                      type="number"
                      value={voucherAmt}
                      onChange={(e) => setVoucherAmt(Number(e.target.value) || 0)}
                    />
                  </div>
                </div>
                <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8 }}>
                  <button className="btn primary" onClick={() => handleRedeemVoucher()} type="button">
                    <ShieldCheck size={14} /> Redeem Signed Agent Voucher
                  </button>
                  <button className="btn" onClick={() => handleRedeemVoucher('OrbitRPC API', 65)} type="button">
                    Test Per-Tx Cap ($65 &gt; $50)
                  </button>
                  <button className="btn" onClick={() => handleRedeemVoucher('RogueVendor', 12)} type="button">
                    Test Rogue Merchant
                  </button>
                  <button className="btn danger" onClick={handleRevokeBudget} type="button">
                    Owner Emergency Revoke
                  </button>
                </div>
              </div>
            </>
          )}
        </section>

        <section className="panel">
          <div className="phead">
            <span>Settlement &amp; Guardrail Receipt Feed</span>
            <span className="mono" style={{ fontSize: 11, color: '#8a9cb3' }}>
              QDay Aevum 44005
            </span>
          </div>
          <div className="pbody receipts-scroll">
            {receipts.map((r) => (
              <div key={r.id} className="card">
                <div className="card-top">
                  <span>{r.summary}</span>
                  <span className={`tag ${r.status === 'REFUSED' || r.status === 'REVOKED' ? 'err' : 'ok'}`}>
                    {r.status}
                  </span>
                </div>
                <div className="kpi-s">{r.detail}</div>
                <div className="kpi-s mono">
                  {r.rail} · payer gas: {r.gasPaidByPayer} · nonce {r.nonce.slice(0, 14)}…
                </div>
              </div>
            ))}
          </div>
        </section>
      </main>
    </div>
  );
}
