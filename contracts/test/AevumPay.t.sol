// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {AevumPayRouter} from "../src/AevumPayRouter.sol";
import {MockTUSD8} from "../src/MockTUSD8.sol";

contract AevumPayTest is Test {
    MockTUSD8 internal tusd8;
    AevumPayRouter internal router;

    uint256 internal payerPk = 0xA11CE;
    address internal payer;
    uint256 internal agentPk = 0xA6E17;
    address internal agentSigner;

    address internal relayer = makeAddr("relayer");
    address internal merchant = makeAddr("merchant");
    address internal partner = makeAddr("partner");
    address internal rogueMerchant = makeAddr("rogueMerchant");

    function setUp() public {
        vm.warp(1_795_000_000);
        payer = vm.addr(payerPk);
        agentSigner = vm.addr(agentPk);

        tusd8 = new MockTUSD8();
        router = new AevumPayRouter(address(tusd8));

        tusd8.mint(payer, 50_000e6); // 50,000 tUSD8
    }

    function _signReceiveAuth(
        uint256 pk,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce
    ) internal view returns (AevumPayRouter.Eip3009Auth memory auth) {
        address from = vm.addr(pk);
        bytes32 structHash = keccak256(
            abi.encode(
                tusd8.RECEIVE_WITH_AUTHORIZATION_TYPEHASH(),
                from,
                to,
                value,
                validAfter,
                validBefore,
                nonce
            )
        );
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", tusd8.DOMAIN_SEPARATOR(), structHash));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(pk, digest);
        auth = AevumPayRouter.Eip3009Auth({
            from: from,
            validAfter: validAfter,
            validBefore: validBefore,
            nonce: nonce,
            v: v,
            r: r,
            s: s
        });
    }

    function test_GaslessCheckoutWithSplit_Eip3009() public {
        bytes32 invoiceId = keccak256("INV-2026-001");
        bytes32 nonce = keccak256("nonce-inv-1");
        uint256 amount = 1_000e6; // $1,000 tUSD8

        AevumPayRouter.Eip3009Auth memory auth =
            _signReceiveAuth(payerPk, address(router), amount, block.timestamp - 60, block.timestamp + 3600, nonce);

        // Relayer pays gas; payer has 0 native gas!
        vm.prank(relayer);
        router.settleInvoiceWithAuthorization(
            invoiceId, merchant, partner, 500, amount, keccak256("SaaS Annual"), auth
        );

        assertEq(tusd8.balanceOf(merchant), 950e6);
        assertEq(tusd8.balanceOf(partner), 50e6);
        assertEq(router.totalInvoicesSettled(), 1);
        assertEq(router.totalVolumeSettled(), 1_000e6);
        assertTrue(tusd8.authorizationState(payer, nonce));

        // Duplicate invoice settlement must revert
        vm.prank(relayer);
        vm.expectRevert(AevumPayRouter.InvoiceAlreadySettled.selector);
        router.settleInvoiceWithAuthorization(invoiceId, merchant, partner, 500, amount, keccak256("dup"), auth);
    }

    function test_CancelledAuthorizationBlocked() public {
        bytes32 nonce = keccak256("nonce-cancel-1");
        uint256 amount = 250e6;
        AevumPayRouter.Eip3009Auth memory auth =
            _signReceiveAuth(payerPk, address(router), amount, block.timestamp - 10, block.timestamp + 3600, nonce);

        // Payer cancels authorization before relayer submits
        bytes32 cDigest = keccak256(
            abi.encodePacked(
                "\x19\x01",
                tusd8.DOMAIN_SEPARATOR(),
                keccak256(abi.encode(tusd8.CANCEL_AUTHORIZATION_TYPEHASH(), payer, nonce))
            )
        );
        (uint8 cv, bytes32 cr, bytes32 cs) = vm.sign(payerPk, cDigest);
        tusd8.cancelAuthorization(payer, nonce, cv, cr, cs);

        vm.prank(relayer);
        vm.expectRevert(bytes("authorization used"));
        router.settleInvoiceWithAuthorization(keccak256("INV-CANCEL"), merchant, address(0), 0, amount, bytes32(0), auth);
    }

    function test_GaslessMilestoneEscrow_ReleaseAndComplete() public {
        uint256[] memory ms = new uint256[](2);
        ms[0] = 400e6;
        ms[1] = 600e6;
        uint64 deadline = uint64(block.timestamp + 7 days);

        AevumPayRouter.Eip3009Auth memory auth = _signReceiveAuth(
            payerPk, address(router), 1_000e6, block.timestamp - 10, block.timestamp + 3600, keccak256("esc-1")
        );

        vm.prank(relayer);
        uint256 eid = router.fundEscrowWithAuthorization(merchant, ms, deadline, keccak256("Audit Scope"), auth);
        assertEq(tusd8.balanceOf(address(router)), 1_000e6);

        // Non-payer cannot release
        vm.prank(merchant);
        vm.expectRevert(AevumPayRouter.NotEscrowPayer.selector);
        router.releaseNextMilestone(eid, keccak256("m1"));

        // Payer releases M1 (400) and M2 (600)
        vm.startPrank(payer);
        router.releaseNextMilestone(eid, keccak256("deliverable-m1"));
        assertEq(tusd8.balanceOf(merchant), 400e6);

        router.releaseNextMilestone(eid, keccak256("deliverable-m2"));
        assertEq(tusd8.balanceOf(merchant), 1_000e6);
        vm.stopPrank();

        (,,,,,,,, AevumPayRouter.EscrowStatus st,) = router.escrows(eid);
        assertEq(uint8(st), uint8(AevumPayRouter.EscrowStatus.COMPLETED));
    }

    function test_EscrowDeadlineAutoRefund() public {
        uint256[] memory ms = new uint256[](2);
        ms[0] = 300e6;
        ms[1] = 700e6;
        uint64 deadline = uint64(block.timestamp + 3 days);

        vm.startPrank(payer);
        tusd8.approve(address(router), 1_000e6);
        uint256 eid = router.fundEscrowDirect(merchant, ms, deadline, keccak256("Design"));
        router.releaseNextMilestone(eid, keccak256("m1"));

        // Before deadline fails
        vm.expectRevert(AevumPayRouter.DeadlineNotReached.selector);
        router.refundExpiredEscrow(eid);

        // After deadline refunds remaining 700 tUSD8
        vm.warp(deadline + 1);
        uint256 balBefore = tusd8.balanceOf(payer);
        router.refundExpiredEscrow(eid);
        assertEq(tusd8.balanceOf(payer) - balBefore, 700e6);
        vm.stopPrank();
    }

    function test_BoundedAgentVoucherRail_CapsAllowlistAndDailyRollover() public {
        address[] memory allowed = new address[](1);
        allowed[0] = merchant;
        uint64 expiry = uint64(block.timestamp + 14 days);

        AevumPayRouter.Eip3009Auth memory auth = _signReceiveAuth(
            payerPk, address(router), 500e6, block.timestamp - 10, block.timestamp + 3600, keccak256("bud-1")
        );

        vm.prank(relayer);
        uint256 bid = router.createAgentBudgetWithAuthorization(
            agentSigner, 500e6, 50e6, 80e6, expiry, true, allowed, auth
        );

        // 1. Valid $45 micro-payment voucher signed by AI agent
        bytes32 n1 = keccak256("v1");
        uint64 dl = uint64(block.timestamp + 600);
        bytes32 d1 = router.getVoucherDigest(bid, merchant, 45e6, keccak256("api-call-1"), dl, n1);
        (uint8 v1, bytes32 r1, bytes32 s1) = vm.sign(agentPk, d1);

        vm.prank(merchant);
        router.redeemAgentVoucher(bid, merchant, 45e6, keccak256("api-call-1"), dl, n1, v1, r1, s1);
        assertEq(tusd8.balanceOf(merchant), 45e6);

        // 2. Replay blocked
        vm.expectRevert(AevumPayRouter.VoucherAlreadyUsed.selector);
        router.redeemAgentVoucher(bid, merchant, 45e6, keccak256("api-call-1"), dl, n1, v1, r1, s1);

        // 3. Exceeds perTxCap ($55 > $50) blocked
        bytes32 n2 = keccak256("v2");
        bytes32 d2 = router.getVoucherDigest(bid, merchant, 55e6, keccak256("big"), dl, n2);
        (uint8 v2, bytes32 r2, bytes32 s2) = vm.sign(agentPk, d2);
        vm.expectRevert(AevumPayRouter.ExceedsPerTxCap.selector);
        router.redeemAgentVoucher(bid, merchant, 55e6, keccak256("big"), dl, n2, v2, r2, s2);

        // 4. Exceeds dailyCap ($45 + $40 = $85 > $80) blocked
        bytes32 n3 = keccak256("v3");
        bytes32 d3 = router.getVoucherDigest(bid, merchant, 40e6, keccak256("over-daily"), dl, n3);
        (uint8 v3, bytes32 r3, bytes32 s3) = vm.sign(agentPk, d3);
        vm.expectRevert(AevumPayRouter.ExceedsDailyCap.selector);
        router.redeemAgentVoucher(bid, merchant, 40e6, keccak256("over-daily"), dl, n3, v3, r3, s3);

        // 5. Unapproved merchant blocked
        bytes32 n4 = keccak256("v4");
        bytes32 d4 = router.getVoucherDigest(bid, rogueMerchant, 10e6, keccak256("rogue"), dl, n4);
        (uint8 v4, bytes32 r4, bytes32 s4) = vm.sign(agentPk, d4);
        vm.expectRevert(AevumPayRouter.MerchantNotAllowed.selector);
        router.redeemAgentVoucher(bid, rogueMerchant, 10e6, keccak256("rogue"), dl, n4, v4, r4, s4);

        // 6. Next day rolls over daily cap -> $40 succeeds!
        uint64 nextDay = uint64(1_795_000_000 + 1 days + 1);
        vm.warp(nextDay);
        uint64 dl2 = nextDay + 600;
        bytes32 d5 = router.getVoucherDigest(bid, merchant, 40e6, keccak256("day2"), dl2, n3);
        (uint8 v5, bytes32 r5, bytes32 s5) = vm.sign(agentPk, d5);
        router.redeemAgentVoucher(bid, merchant, 40e6, keccak256("day2"), dl2, n3, v5, r5, s5);
        assertEq(tusd8.balanceOf(merchant), 85e6);

        // 7. Owner revokes remaining $415 tUSD8 immediately
        uint256 ownerBefore = tusd8.balanceOf(payer);
        vm.prank(payer);
        router.revokeAgentBudget(bid);
        assertEq(tusd8.balanceOf(payer) - ownerBefore, 415e6);

        // 8. Redeeming after revocation fails with BudgetInactive
        bytes32 n6 = keccak256("v6");
        bytes32 d6 = router.getVoucherDigest(bid, merchant, 1e6, keccak256("post-revoke"), dl2, n6);
        (uint8 v6, bytes32 r6, bytes32 s6) = vm.sign(agentPk, d6);
        vm.expectRevert(AevumPayRouter.BudgetInactive.selector);
        router.redeemAgentVoucher(bid, merchant, 1e6, keccak256("post-revoke"), dl2, n6, v6, r6, s6);
    }

    function test_EscrowDisputeBlocksFurtherReleaseAndRefund() public {
        uint256[] memory ms = new uint256[](1);
        ms[0] = 500e6;
        uint64 deadline = uint64(1_795_000_000 + 2 days);
        vm.startPrank(payer);
        tusd8.approve(address(router), 500e6);
        uint256 eid = router.fundEscrowDirect(merchant, ms, deadline, keccak256("Work"));
        router.openDispute(eid, keccak256("spec-mismatch"));
        vm.expectRevert(AevumPayRouter.EscrowNotFunded.selector);
        router.releaseNextMilestone(eid, keccak256("late"));
        vm.stopPrank();
    }

    function test_SplitBpsAboveMaxReverts() public {
        vm.startPrank(payer);
        tusd8.approve(address(router), 100e6);
        vm.expectRevert(AevumPayRouter.SplitTooHigh.selector);
        router.settleInvoiceDirect(keccak256("BAD-SPLIT"), merchant, partner, 3_001, 100e6, bytes32(0));
        vm.stopPrank();
    }

    function testFuzz_InvoiceSplitConservation(uint96 rawAmt, uint16 rawBps) public {
        uint256 amt = bound(uint256(rawAmt), 1, 10_000e6);
        uint16 bps = uint16(bound(uint256(rawBps), 0, 3_000));
        bytes32 inv = keccak256(abi.encode(amt, bps));
        bytes32 nonce = keccak256(abi.encode("n", amt, bps));

        AevumPayRouter.Eip3009Auth memory auth =
            _signReceiveAuth(payerPk, address(router), amt, block.timestamp - 1, block.timestamp + 3600, nonce);

        uint256 mBefore = tusd8.balanceOf(merchant);
        uint256 pBefore = tusd8.balanceOf(partner);
        vm.prank(relayer);
        router.settleInvoiceWithAuthorization(inv, merchant, partner, bps, amt, bytes32(0), auth);

        uint256 gotM = tusd8.balanceOf(merchant) - mBefore;
        uint256 gotP = tusd8.balanceOf(partner) - pBefore;
        assertEq(gotM + gotP, amt);
        assertEq(gotP, (amt * bps) / 10_000);
    }

    function testFuzz_AgentVoucherSignatureRejectsWrongSigner(uint256 wrongPk, uint64 amtRaw) public {
        wrongPk = bound(wrongPk, 1, 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364140);
        vm.assume(wrongPk != agentPk);
        uint256 amt = bound(uint256(amtRaw), 1, 50e6);

        address[] memory allowed = new address[](1);
        allowed[0] = merchant;
        vm.startPrank(payer);
        tusd8.approve(address(router), 200e6);
        uint256 bid = router.createAgentBudgetDirect(
            agentSigner, 200e6, 50e6, 100e6, uint64(block.timestamp + 7 days), true, allowed
        );
        vm.stopPrank();

        bytes32 nonce = keccak256(abi.encode(wrongPk, amt));
        uint64 dl = uint64(block.timestamp + 300);
        bytes32 digest = router.getVoucherDigest(bid, merchant, amt, bytes32(0), dl, nonce);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(wrongPk, digest);

        vm.expectRevert(AevumPayRouter.InvalidVoucherSignature.selector);
        router.redeemAgentVoucher(bid, merchant, amt, bytes32(0), dl, nonce, v, r, s);
    }
}
