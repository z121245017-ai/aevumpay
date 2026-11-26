# AevumPay — Gasless EIP-3009 `tUSD8` Checkout, Milestone Escrow & Bounded AI-Agent Voucher Rail

> **Aevum Builder Challenge #1 (QDay Aevum Testnet · Chain ID `44005`)**

AevumPay is a stablecoin payment protocol built directly on QDay Aevum's live **`tUSD8`** FiatTokenV2.2 proxy (`0x456569838f1d43009A91ebA4263147Afd7233483`, implementation `0xd6be708f41b07b2f4a7b48889b8e16626e317597`, `version="2"`, 6 decimals, live EIP-3009 `receiveWithAuthorization` + `cancelAuthorization` + EIP-2612 `permit`).

## Core Capabilities
1. **Gasless Merchant Checkout & Affiliate Split (`settleInvoiceWithAuthorization`)**: Payers hold `0 tQDAY` gas and sign an off-chain EIP-712 `ReceiveWithAuthorization` payload; relayers/merchants settle atomically with front-run protection (`to == address(AevumPayRouter)`) and exact 6-decimal partner splits (capped at 30%).
2. **Programmable Multi-Milestone Escrow (`fundEscrowWithAuthorization`, `releaseNextMilestone`, `refundExpiredEscrow`, `openDispute`)**: Gasless EIP-3009 funding into multi-stage release milestones with deadline auto-refund and dispute lock.
3. **Bounded AI-Agent Micro-Payment Vouchers (`createAgentBudgetWithAuthorization`, `redeemAgentVoucher`, `revokeAgentBudget`)**: Owners fund a capped `tUSD8` budget with `perTxCap`, `dailyCap` (UTC daily rollover), merchant allowlist, and expiry; autonomous agents sign zero-gas EIP-712 micro-vouchers redeemable by allowlisted API merchants.

## Verification
```bash
# Smart contracts (9/9 unit + 512 fuzz runs, Solc 0.8.28, 0 warnings)
cd contracts && forge test -vv

# Web engine & UI (3/3 Vitest + clean Vite production bundle)
cd web && npm test && npm run build
```

## QDay Aevum Testnet (`Chain ID 44005`)
- **RPC**: `https://rpc-test.qday.info` · **Explorer**: `https://explorer-test.qday.info`
- **Live `tUSD8` Token**: `0x456569838f1d43009A91ebA4263147Afd7233483`
- **`AevumPayRouter`**: `[Pending free tQDAY faucet claim on https://faucet.qday.info — ready via contracts/script/DeployAevumTestnet.s.sol]`

## License
MIT
