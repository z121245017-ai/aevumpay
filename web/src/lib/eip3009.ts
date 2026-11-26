import { AEVUM_TESTNET } from './aevumChain';

export interface SplitBreakdown {
  totalMicro: bigint;
  splitMicro: bigint;
  merchantMicro: bigint;
  totalFormatted: string;
  splitFormatted: string;
  merchantFormatted: string;
}

export function computeSplitBreakdown(amountUsd: number, splitBps: number): SplitBreakdown {
  if (amountUsd <= 0) throw new Error('Amount must be > 0');
  if (splitBps < 0 || splitBps > 3000) throw new Error('Split bps must be between 0 and 3000');
  const totalMicro = BigInt(Math.round(amountUsd * 1e6));
  const splitMicro = (totalMicro * BigInt(splitBps)) / 10_000n;
  const merchantMicro = totalMicro - splitMicro;
  const fmt = (v: bigint) => (Number(v) / 1e6).toFixed(2);
  return {
    totalMicro,
    splitMicro,
    merchantMicro,
    totalFormatted: fmt(totalMicro),
    splitFormatted: fmt(splitMicro),
    merchantFormatted: fmt(merchantMicro),
  };
}

export function buildReceiveWithAuthorizationTypedData(params: {
  from: string;
  to: string;
  amountMicro: bigint;
  validAfter: number;
  validBefore: number;
  nonce: string;
}) {
  return {
    types: {
      EIP712Domain: [
        { name: 'name', type: 'string' },
        { name: 'version', type: 'string' },
        { name: 'chainId', type: 'uint256' },
        { name: 'verifyingContract', type: 'address' },
      ],
      ReceiveWithAuthorization: [
        { name: 'from', type: 'address' },
        { name: 'to', type: 'address' },
        { name: 'value', type: 'uint256' },
        { name: 'validAfter', type: 'uint256' },
        { name: 'validBefore', type: 'uint256' },
        { name: 'nonce', type: 'bytes32' },
      ],
    },
    primaryType: 'ReceiveWithAuthorization' as const,
    domain: {
      name: AEVUM_TESTNET.tusd8.name,
      version: AEVUM_TESTNET.tusd8.version,
      chainId: AEVUM_TESTNET.chainId,
      verifyingContract: AEVUM_TESTNET.tusd8.address,
    },
    message: {
      from: params.from,
      to: params.to,
      value: params.amountMicro.toString(),
      validAfter: String(params.validAfter),
      validBefore: String(params.validBefore),
      nonce: params.nonce,
    },
  };
}

export interface AgentBudgetState {
  budgetId: number;
  balanceUsd: number;
  perTxCapUsd: number;
  dailyCapUsd: number;
  spentTodayUsd: number;
  allowedMerchants: string[];
  active: boolean;
  usedNonces: string[];
}

export interface VoucherEvaluation {
  ok: boolean;
  reason: string;
  nextState: AgentBudgetState;
}

export function evaluateAgentVoucher(
  state: AgentBudgetState,
  merchant: string,
  amountUsd: number,
  nonce: string,
): VoucherEvaluation {
  if (!state.active) return { ok: false, reason: 'BudgetInactive (owner revoked)', nextState: state };
  if (amountUsd <= 0) return { ok: false, reason: 'ZeroAmount', nextState: state };
  if (!state.allowedMerchants.includes(merchant)) {
    return { ok: false, reason: `MerchantNotAllowed (${merchant})`, nextState: state };
  }
  if (amountUsd > state.perTxCapUsd) {
    return {
      ok: false,
      reason: `ExceedsPerTxCap ($${amountUsd.toFixed(2)} > $${state.perTxCapUsd.toFixed(2)})`,
      nextState: state,
    };
  }
  if (state.spentTodayUsd + amountUsd > state.dailyCapUsd) {
    return {
      ok: false,
      reason: `ExceedsDailyCap ($${(state.spentTodayUsd + amountUsd).toFixed(2)} > $${state.dailyCapUsd.toFixed(2)})`,
      nextState: state,
    };
  }
  if (amountUsd > state.balanceUsd) {
    return { ok: false, reason: 'InsufficientBudgetBalance', nextState: state };
  }
  if (state.usedNonces.includes(nonce)) {
    return { ok: false, reason: 'VoucherAlreadyUsed (replay blocked)', nextState: state };
  }
  return {
    ok: true,
    reason: `Redeemed $${amountUsd.toFixed(2)} tUSD8 to ${merchant} (0 tQDAY agent gas)`,
    nextState: {
      ...state,
      balanceUsd: Number((state.balanceUsd - amountUsd).toFixed(2)),
      spentTodayUsd: Number((state.spentTodayUsd + amountUsd).toFixed(2)),
      usedNonces: [...state.usedNonces, nonce],
    },
  };
}

export function randomBytes32Hex(seed: string): string {
  let h1 = 0x811c9dc5;
  let h2 = 0x9e3779b9;
  for (let i = 0; i < seed.length; i++) {
    h1 = Math.imul(h1 ^ seed.charCodeAt(i), 0x01000193) >>> 0;
    h2 = Math.imul(h2 ^ (seed.charCodeAt(i) + i * 17), 0x85ebca6b) >>> 0;
  }
  const hx = (n: number) => n.toString(16).padStart(8, '0');
  return `0x${hx(h1)}${hx(h2)}${hx(h1 ^ 0x5a5a5a5a)}${hx(h2 ^ 0xa5a5a5a5)}${hx((h1 + h2) >>> 0)}${hx(
    (h1 * 31) >>> 0,
  )}${hx((h2 * 17) >>> 0)}${hx((h1 ^ h2) >>> 0)}`;
}
