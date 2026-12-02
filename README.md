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

## QDay Aevum Testnet (`Chain ID 44005`) — Live Deployment
- **RPC**: `https://rpc-test.qday.info` · **Explorer**: `https://explorer-test.qday.info`
- **Live `tUSD8` Token**: [`0x456569838f1d43009A91ebA4263147Afd7233483`](https://explorer-test.qday.info/address/0x456569838f1d43009A91ebA4263147Afd7233483) (FiatTokenV2.2 proxy, `version="2"`, 6 decimals)
- **Live `AevumPayRouter`**: [`0xF7Cbd0ca6c7A7360C9792fE3CE94656a4A01070B`](https://explorer-test.qday.info/address/0xF7Cbd0ca6c7A7360C9792fE3CE94656a4A01070B)
  - Deploy TX: [`0x13f27fbf4d2a076dec010fe4fbcb45a81c36098fd6d394301f40d7f0623d5a7b`](https://explorer-test.qday.info/tx/0x13f27fbf4d2a076dec010fe4fbcb45a81c36098fd6d394301f40d7f0623d5a7b) (Block `#4,171,879`)
  - On-chain verified `tusd8()` = `0x456569838f1d43009A91ebA4263147Afd7233483`
  - On-chain verified `domainSeparator()` = `0x5e3dabfcd4724b6e255cdae5485aadbdfd8f65bb478524900b385327f1436a65`
- **Live Interactive Web Console**: https://z121245017-ai.github.io/aevumpay/

## License
MIT

## Live QDay Aevum Testnet (Chain ID 44005) On-Chain Proof — All 4 Settlement Flows Verified

Executed live on `AevumPayRouter` ([`0xF7Cbd0ca6c7A7360C9792fE3CE94656a4A01070B`](https://explorer-test.qday.info/address/0xF7Cbd0ca6c7A7360C9792fE3CE94656a4A01070B)) against official `tUSD8` ([`0x456569838f1d43009A91ebA4263147Afd7233483`](https://explorer-test.qday.info/address/0x456569838f1d43009A91ebA4263147Afd7233483)) on **2026-12-02 UTC** with exact micro-unit balance conservation (`1,000,000 == 1,000,000` micro `tUSD8`). Full machine-verifiable JSON receipt: [`verification/live_aevum_testnet_proof_20261202.json`](verification/live_aevum_testnet_proof_20261202.json).

| Flow | Action | Amount (tUSD8) | Live QDay Explorer Tx | Block |
| --- | --- | --- | --- | --- |
| **1. Direct Split Checkout** | `approve` + `settleInvoiceDirect` (5% partner split) | `0.500001` (`0.475001` merchant + `0.025000` partner) | [`0x209b4d1e81f8...`](https://explorer-test.qday.info/tx/0x209b4d1e81f8be0cec1fc855f3e49726ea085cb6b6e412bcf4cd2fcb7db5166b) | `4685515` |
| **2. Gasless EIP-3009 Checkout** | `settleInvoiceWithAuthorization` (**zero `approve` tx**) | `0.100001` (`0.095001` merchant + `0.005000` partner) | [`0x548bdfeec622...`](https://explorer-test.qday.info/tx/0x548bdfeec6222b7fda930fc84433d62a0ce6ce7f44805cfa6a5e015733d81e81) | `4685747` |
| **3. Milestone Escrow** | `fundEscrowDirect` (`[0.15, 0.10]`) + `releaseNextMilestone` (#1) | `0.250000` funded, `0.150000` released, `0.100000` escrowed | [`0x04e5a1413856...`](https://explorer-test.qday.info/tx/0x04e5a1413856cca8bebf3143c16b0b9a6b879c734ad382365beba35d586092a9) · [`0x917a451f3ad9...`](https://explorer-test.qday.info/tx/0x917a451f3ad973dcc77a77916e37917ff51d3f9176e5732daa5a3c7711f2ba44) | `4685544` |
| **4. Bounded AI-Agent Voucher** | `createAgentBudgetDirect` (allowlist) → EIP-712 `redeemAgentVoucher` → `revokeAgentBudget` | `0.249999` budget, `0.099999` spent, `0.150000` reclaimed | [`0x406bddebd813...`](https://explorer-test.qday.info/tx/0x406bddebd8138bbcf3b0e8afd4d76ad360626b79034a6e7460fb985d9497c6ce) · [`0xf2f064bd207e...`](https://explorer-test.qday.info/tx/0xf2f064bd207e2931c4034b419b401a86a31b46b32e1f490dd33f3e872d945af6) | `4685569` |
