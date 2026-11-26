import { describe, expect, it } from 'vitest';
import {
  buildReceiveWithAuthorizationTypedData,
  computeSplitBreakdown,
  evaluateAgentVoucher,
  randomBytes32Hex,
} from './eip3009';

describe('AevumPay EIP-3009 & Agent Voucher Engine', () => {
  it('conserves exact 6-decimal tUSD8 micro-units across invoice splits', () => {
    const b = computeSplitBreakdown(1250, 500); // 5% split
    expect(b.totalMicro).toBe(1_250_000_000n);
    expect(b.splitMicro).toBe(62_500_000n);
    expect(b.merchantMicro).toBe(1_187_500_000n);
    expect(b.splitMicro + b.merchantMicro).toBe(b.totalMicro);
    expect(() => computeSplitBreakdown(100, 3500)).toThrow();
  });

  it('constructs exact QDay Aevum 44005 tUSD8 v2 EIP-3009 ReceiveWithAuthorization typed data', () => {
    const td = buildReceiveWithAuthorizationTypedData({
      from: '0x1111111111111111111111111111111111111111',
      to: '0x2222222222222222222222222222222222222222',
      amountMicro: 250_000_000n,
      validAfter: 1795000000,
      validBefore: 1795003600,
      nonce: randomBytes32Hex('inv-1'),
    });
    expect(td.domain.name).toBe('tUSD8');
    expect(td.domain.version).toBe('2');
    expect(td.domain.chainId).toBe(44005);
    expect(td.domain.verifyingContract).toBe('0x456569838f1d43009A91ebA4263147Afd7233483');
    expect(td.primaryType).toBe('ReceiveWithAuthorization');
    expect(td.message.value).toBe('250000000');
  });

  it('enforces per-tx cap, daily cap, merchant allowlist, replay protection, and revocation', () => {
    const base = {
      budgetId: 1,
      balanceUsd: 500,
      perTxCapUsd: 50,
      dailyCapUsd: 80,
      spentTodayUsd: 0,
      allowedMerchants: ['OrbitRPC API', 'InferenceCloud'],
      active: true,
      usedNonces: [],
    };
    const r1 = evaluateAgentVoucher(base, 'OrbitRPC API', 45, '0xn1');
    expect(r1.ok).toBe(true);
    expect(r1.nextState.balanceUsd).toBe(455);

    expect(evaluateAgentVoucher(r1.nextState, 'OrbitRPC API', 45, '0xn1').ok).toBe(false);
    expect(evaluateAgentVoucher(r1.nextState, 'OrbitRPC API', 55, '0xn2').reason).toContain('ExceedsPerTxCap');
    expect(evaluateAgentVoucher(r1.nextState, 'OrbitRPC API', 40, '0xn3').reason).toContain('ExceedsDailyCap');
    expect(evaluateAgentVoucher(r1.nextState, 'UnknownDEX', 10, '0xn4').reason).toContain('MerchantNotAllowed');
    expect(evaluateAgentVoucher({ ...r1.nextState, active: false }, 'OrbitRPC API', 10, '0xn5').reason).toContain('BudgetInactive');
  });
});
