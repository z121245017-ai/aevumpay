// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ITUSD8} from "./interfaces/ITUSD8.sol";

/// @title AevumPayRouter
/// @notice Gasless EIP-3009 tUSD8 checkout splitter, programmable milestone escrow,
///         and bounded AI-agent micro-payment voucher rail for QDay Aevum Testnet (Chain ID 44005).
contract AevumPayRouter {
    // -------------------------------------------------------------------------
    // Constants & EIP-712 Domain (for Agent Micro-Payment Vouchers)
    // -------------------------------------------------------------------------
    uint16 public constant MAX_SPLIT_BPS = 3_000; // max 30% affiliate / partner split
    bytes32 public constant EIP712_DOMAIN_TYPEHASH = keccak256(
        "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"
    );
    bytes32 public constant AGENT_VOUCHER_TYPEHASH = keccak256(
        "AgentVoucher(uint256 budgetId,address merchant,uint256 amount,bytes32 receiptRef,uint64 deadline,bytes32 nonce)"
    );

    ITUSD8 public immutable tusd8;
    bytes32 public immutable domainSeparator;

    // -------------------------------------------------------------------------
    // Data Structures
    // -------------------------------------------------------------------------
    struct Eip3009Auth {
        address from;
        uint256 validAfter;
        uint256 validBefore;
        bytes32 nonce;
        uint8 v;
        bytes32 r;
        bytes32 s;
    }

    struct InvoiceReceipt {
        bytes32 invoiceId;
        address payer;
        address merchant;
        address splitRecipient;
        uint256 totalAmount;
        uint256 splitAmount;
        uint64 settledAt;
        bytes32 memoHash;
    }

    enum EscrowStatus {
        NONE,
        FUNDED,
        COMPLETED,
        REFUNDED,
        DISPUTED
    }

    struct MilestoneEscrow {
        uint256 escrowId;
        address payer;
        address payee;
        uint256 totalAmount;
        uint256 releasedAmount;
        uint64 deadline;
        uint8 milestonesTotal;
        uint8 milestonesReleased;
        EscrowStatus status;
        bytes32 scopeHash;
    }

    struct AgentBudget {
        uint256 budgetId;
        address owner;
        address agentSigner;
        uint256 balance;
        uint256 perTxCap;
        uint256 dailyCap;
        uint256 spentToday;
        uint64 lastDayEpoch;
        uint64 expiry;
        bool active;
        bool restrictMerchants;
    }

    // -------------------------------------------------------------------------
    // Storage
    // -------------------------------------------------------------------------
    uint256 private _locked = 1;
    uint256 public nextEscrowId = 1;
    uint256 public nextBudgetId = 1;

    uint256 public totalInvoicesSettled;
    uint256 public totalVolumeSettled;
    uint256 public totalAgentVouchersRedeemed;

    mapping(bytes32 => InvoiceReceipt) public invoices;
    mapping(uint256 => MilestoneEscrow) public escrows;
    mapping(uint256 => uint256[]) private _escrowMilestones;
    mapping(uint256 => AgentBudget) public budgets;
    mapping(uint256 => mapping(address => bool)) public budgetAllowedMerchant;
    mapping(uint256 => mapping(bytes32 => bool)) public budgetVoucherUsed;

    // -------------------------------------------------------------------------
    // Errors
    // -------------------------------------------------------------------------
    error ReentrancyBlocked();
    error ZeroAddress();
    error ZeroAmount();
    error SplitTooHigh();
    error InvoiceAlreadySettled();
    error InvalidMilestones();
    error MilestoneSumMismatch();
    error InvalidDeadline();
    error NotEscrowPayer();
    error NotEscrowParty();
    error EscrowNotFunded();
    error DeadlineNotReached();
    error AllMilestonesReleased();
    error NotBudgetOwner();
    error BudgetInactive();
    error BudgetExpired();
    error MerchantNotAllowed();
    error ExceedsPerTxCap();
    error ExceedsDailyCap();
    error InsufficientBudgetBalance();
    error VoucherAlreadyUsed();
    error InvalidVoucherSignature();
    error TransferFailed();

    // -------------------------------------------------------------------------
    // Events
    // -------------------------------------------------------------------------
    event InvoiceSettled(
        bytes32 indexed invoiceId,
        address indexed payer,
        address indexed merchant,
        address splitRecipient,
        uint256 totalAmount,
        uint256 splitAmount,
        bytes32 memoHash,
        bool gaslessEip3009
    );

    event EscrowFunded(
        uint256 indexed escrowId,
        address indexed payer,
        address indexed payee,
        uint256 totalAmount,
        uint8 milestonesTotal,
        uint64 deadline,
        bytes32 scopeHash,
        bool gaslessEip3009
    );

    event MilestoneReleased(
        uint256 indexed escrowId,
        uint8 indexed milestoneIndex,
        address indexed payee,
        uint256 amount,
        bytes32 deliverableHash
    );

    event EscrowRefunded(uint256 indexed escrowId, address indexed payer, uint256 refundedAmount);
    event EscrowDisputed(uint256 indexed escrowId, address indexed initiator, bytes32 reasonHash);

    event AgentBudgetCreated(
        uint256 indexed budgetId,
        address indexed owner,
        address indexed agentSigner,
        uint256 initialFunding,
        uint256 perTxCap,
        uint256 dailyCap,
        uint64 expiry,
        bool restrictMerchants
    );

    event AgentBudgetMerchantUpdated(uint256 indexed budgetId, address indexed merchant, bool allowed);
    event AgentBudgetRevoked(uint256 indexed budgetId, address indexed owner, uint256 returnedAmount);

    event AgentVoucherRedeemed(
        uint256 indexed budgetId,
        address indexed merchant,
        uint256 amount,
        bytes32 indexed receiptRef,
        bytes32 nonce
    );

    // -------------------------------------------------------------------------
    // Modifiers
    // -------------------------------------------------------------------------
    modifier nonReentrant() {
        if (_locked != 1) revert ReentrancyBlocked();
        _locked = 2;
        _;
        _locked = 1;
    }

    constructor(address tusd8Address) {
        if (tusd8Address == address(0)) revert ZeroAddress();
        tusd8 = ITUSD8(tusd8Address);
        domainSeparator = keccak256(
            abi.encode(
                EIP712_DOMAIN_TYPEHASH,
                keccak256(bytes("AevumPayRouter")),
                keccak256(bytes("1")),
                block.chainid,
                address(this)
            )
        );
    }

    // =========================================================================
    // 1. Gasless EIP-3009 Merchant Checkout & Split Settlement
    // =========================================================================

    /// @notice Settles an invoice with ZERO gas required from the payer via tUSD8 EIP-3009 receiveWithAuthorization.
    function settleInvoiceWithAuthorization(
        bytes32 invoiceId,
        address merchant,
        address splitRecipient,
        uint16 splitBps,
        uint256 totalAmount,
        bytes32 memoHash,
        Eip3009Auth calldata auth
    ) external nonReentrant {
        _validateInvoiceParams(invoiceId, merchant, splitRecipient, splitBps, totalAmount);

        // Front-run-proof EIP-3009 pull: only this contract (to == address(this)) can execute this signature
        tusd8.receiveWithAuthorization(
            auth.from,
            address(this),
            totalAmount,
            auth.validAfter,
            auth.validBefore,
            auth.nonce,
            auth.v,
            auth.r,
            auth.s
        );

        _finalizeInvoice(invoiceId, auth.from, merchant, splitRecipient, splitBps, totalAmount, memoHash, true);
    }

    /// @notice Standard ERC-20 approval fallback for payers holding gas who prefer approve+pay.
    function settleInvoiceDirect(
        bytes32 invoiceId,
        address merchant,
        address splitRecipient,
        uint16 splitBps,
        uint256 totalAmount,
        bytes32 memoHash
    ) external nonReentrant {
        _validateInvoiceParams(invoiceId, merchant, splitRecipient, splitBps, totalAmount);
        if (!tusd8.transferFrom(msg.sender, address(this), totalAmount)) revert TransferFailed();
        _finalizeInvoice(invoiceId, msg.sender, merchant, splitRecipient, splitBps, totalAmount, memoHash, false);
    }

    function _validateInvoiceParams(
        bytes32 invoiceId,
        address merchant,
        address splitRecipient,
        uint16 splitBps,
        uint256 totalAmount
    ) internal view {
        if (merchant == address(0)) revert ZeroAddress();
        if (totalAmount == 0) revert ZeroAmount();
        if (splitBps > MAX_SPLIT_BPS) revert SplitTooHigh();
        if (splitBps > 0 && splitRecipient == address(0)) revert ZeroAddress();
        if (invoices[invoiceId].settledAt != 0) revert InvoiceAlreadySettled();
    }

    function _finalizeInvoice(
        bytes32 invoiceId,
        address payer,
        address merchant,
        address splitRecipient,
        uint16 splitBps,
        uint256 totalAmount,
        bytes32 memoHash,
        bool gasless
    ) internal {
        uint256 splitAmount = splitBps > 0 ? (totalAmount * splitBps) / 10_000 : 0;
        uint256 merchantAmount = totalAmount - splitAmount;

        invoices[invoiceId] = InvoiceReceipt({
            invoiceId: invoiceId,
            payer: payer,
            merchant: merchant,
            splitRecipient: splitRecipient,
            totalAmount: totalAmount,
            splitAmount: splitAmount,
            settledAt: uint64(block.timestamp),
            memoHash: memoHash
        });

        totalInvoicesSettled += 1;
        totalVolumeSettled += totalAmount;

        if (!tusd8.transfer(merchant, merchantAmount)) revert TransferFailed();
        if (splitAmount > 0) {
            if (!tusd8.transfer(splitRecipient, splitAmount)) revert TransferFailed();
        }

        emit InvoiceSettled(invoiceId, payer, merchant, splitRecipient, totalAmount, splitAmount, memoHash, gasless);
    }

    // =========================================================================
    // 2. Programmable Multi-Milestone Escrow (Gasless EIP-3009 or Direct)
    // =========================================================================

    function fundEscrowWithAuthorization(
        address payee,
        uint256[] calldata milestoneAmounts,
        uint64 deadline,
        bytes32 scopeHash,
        Eip3009Auth calldata auth
    ) external nonReentrant returns (uint256 escrowId) {
        uint256 totalAmount = _validateEscrowParams(payee, milestoneAmounts, deadline);

        tusd8.receiveWithAuthorization(
            auth.from,
            address(this),
            totalAmount,
            auth.validAfter,
            auth.validBefore,
            auth.nonce,
            auth.v,
            auth.r,
            auth.s
        );

        escrowId = _createEscrow(auth.from, payee, milestoneAmounts, totalAmount, deadline, scopeHash, true);
    }

    function fundEscrowDirect(
        address payee,
        uint256[] calldata milestoneAmounts,
        uint64 deadline,
        bytes32 scopeHash
    ) external nonReentrant returns (uint256 escrowId) {
        uint256 totalAmount = _validateEscrowParams(payee, milestoneAmounts, deadline);
        if (!tusd8.transferFrom(msg.sender, address(this), totalAmount)) revert TransferFailed();
        escrowId = _createEscrow(msg.sender, payee, milestoneAmounts, totalAmount, deadline, scopeHash, false);
    }

    function releaseNextMilestone(uint256 escrowId, bytes32 deliverableHash) external nonReentrant {
        MilestoneEscrow storage esc = escrows[escrowId];
        if (esc.status != EscrowStatus.FUNDED) revert EscrowNotFunded();
        if (msg.sender != esc.payer) revert NotEscrowPayer();
        if (esc.milestonesReleased >= esc.milestonesTotal) revert AllMilestonesReleased();

        uint8 idx = esc.milestonesReleased;
        uint256 amt = _escrowMilestones[escrowId][idx];
        esc.milestonesReleased = idx + 1;
        esc.releasedAmount += amt;
        totalVolumeSettled += amt;

        if (esc.milestonesReleased == esc.milestonesTotal) {
            esc.status = EscrowStatus.COMPLETED;
        }

        if (!tusd8.transfer(esc.payee, amt)) revert TransferFailed();
        emit MilestoneReleased(escrowId, idx, esc.payee, amt, deliverableHash);
    }

    function refundExpiredEscrow(uint256 escrowId) external nonReentrant {
        MilestoneEscrow storage esc = escrows[escrowId];
        if (esc.status != EscrowStatus.FUNDED) revert EscrowNotFunded();
        if (msg.sender != esc.payer) revert NotEscrowPayer();
        if (block.timestamp < esc.deadline) revert DeadlineNotReached();

        uint256 remaining = esc.totalAmount - esc.releasedAmount;
        esc.status = EscrowStatus.REFUNDED;
        if (remaining > 0) {
            if (!tusd8.transfer(esc.payer, remaining)) revert TransferFailed();
        }
        emit EscrowRefunded(escrowId, esc.payer, remaining);
    }

    function openDispute(uint256 escrowId, bytes32 reasonHash) external {
        MilestoneEscrow storage esc = escrows[escrowId];
        if (esc.status != EscrowStatus.FUNDED) revert EscrowNotFunded();
        if (msg.sender != esc.payer && msg.sender != esc.payee) revert NotEscrowParty();
        esc.status = EscrowStatus.DISPUTED;
        emit EscrowDisputed(escrowId, msg.sender, reasonHash);
    }

    function getEscrowMilestones(uint256 escrowId) external view returns (uint256[] memory) {
        return _escrowMilestones[escrowId];
    }

    function _validateEscrowParams(
        address payee,
        uint256[] calldata milestoneAmounts,
        uint64 deadline
    ) internal view returns (uint256 totalAmount) {
        if (payee == address(0)) revert ZeroAddress();
        if (milestoneAmounts.length == 0 || milestoneAmounts.length > 10) revert InvalidMilestones();
        if (deadline <= block.timestamp) revert InvalidDeadline();
        for (uint256 i = 0; i < milestoneAmounts.length; i++) {
            if (milestoneAmounts[i] == 0) revert ZeroAmount();
            totalAmount += milestoneAmounts[i];
        }
        if (totalAmount == 0) revert MilestoneSumMismatch();
    }

    function _createEscrow(
        address payer,
        address payee,
        uint256[] calldata milestoneAmounts,
        uint256 totalAmount,
        uint64 deadline,
        bytes32 scopeHash,
        bool gasless
    ) internal returns (uint256 escrowId) {
        escrowId = nextEscrowId++;
        escrows[escrowId] = MilestoneEscrow({
            escrowId: escrowId,
            payer: payer,
            payee: payee,
            totalAmount: totalAmount,
            releasedAmount: 0,
            deadline: deadline,
            milestonesTotal: uint8(milestoneAmounts.length),
            milestonesReleased: 0,
            status: EscrowStatus.FUNDED,
            scopeHash: scopeHash
        });
        for (uint256 i = 0; i < milestoneAmounts.length; i++) {
            _escrowMilestones[escrowId].push(milestoneAmounts[i]);
        }
        emit EscrowFunded(
            escrowId,
            payer,
            payee,
            totalAmount,
            uint8(milestoneAmounts.length),
            deadline,
            scopeHash,
            gasless
        );
    }

    // =========================================================================
    // 3. Bounded AI-Agent Micro-Payment Voucher Rail (Zero Gas for Agent!)
    // =========================================================================

    function createAgentBudgetWithAuthorization(
        address agentSigner,
        uint256 fundingAmount,
        uint256 perTxCap,
        uint256 dailyCap,
        uint64 expiry,
        bool restrictMerchants,
        address[] calldata initialMerchants,
        Eip3009Auth calldata auth
    ) external nonReentrant returns (uint256 budgetId) {
        _validateBudgetParams(agentSigner, fundingAmount, perTxCap, dailyCap, expiry);

        tusd8.receiveWithAuthorization(
            auth.from,
            address(this),
            fundingAmount,
            auth.validAfter,
            auth.validBefore,
            auth.nonce,
            auth.v,
            auth.r,
            auth.s
        );

        budgetId = _initBudget(
            auth.from,
            agentSigner,
            fundingAmount,
            perTxCap,
            dailyCap,
            expiry,
            restrictMerchants,
            initialMerchants
        );
    }

    function createAgentBudgetDirect(
        address agentSigner,
        uint256 fundingAmount,
        uint256 perTxCap,
        uint256 dailyCap,
        uint64 expiry,
        bool restrictMerchants,
        address[] calldata initialMerchants
    ) external nonReentrant returns (uint256 budgetId) {
        _validateBudgetParams(agentSigner, fundingAmount, perTxCap, dailyCap, expiry);
        if (!tusd8.transferFrom(msg.sender, address(this), fundingAmount)) revert TransferFailed();
        budgetId = _initBudget(
            msg.sender,
            agentSigner,
            fundingAmount,
            perTxCap,
            dailyCap,
            expiry,
            restrictMerchants,
            initialMerchants
        );
    }

    function setBudgetMerchant(uint256 budgetId, address merchant, bool allowed) external {
        AgentBudget storage b = budgets[budgetId];
        if (msg.sender != b.owner) revert NotBudgetOwner();
        if (merchant == address(0)) revert ZeroAddress();
        budgetAllowedMerchant[budgetId][merchant] = allowed;
        emit AgentBudgetMerchantUpdated(budgetId, merchant, allowed);
    }

    function revokeAgentBudget(uint256 budgetId) external nonReentrant {
        AgentBudget storage b = budgets[budgetId];
        if (msg.sender != b.owner) revert NotBudgetOwner();
        if (!b.active) revert BudgetInactive();

        uint256 refund = b.balance;
        b.balance = 0;
        b.active = false;
        if (refund > 0) {
            if (!tusd8.transfer(b.owner, refund)) revert TransferFailed();
        }
        emit AgentBudgetRevoked(budgetId, b.owner, refund);
    }

    function getVoucherDigest(
        uint256 budgetId,
        address merchant,
        uint256 amount,
        bytes32 receiptRef,
        uint64 deadline,
        bytes32 nonce
    ) public view returns (bytes32) {
        bytes32 structHash = keccak256(
            abi.encode(AGENT_VOUCHER_TYPEHASH, budgetId, merchant, amount, receiptRef, deadline, nonce)
        );
        return keccak256(abi.encodePacked("\x19\x01", domainSeparator, structHash));
    }

    /// @notice Merchant or relayer redeems a gasless EIP-712 voucher signed by the bounded AI agent.
    function redeemAgentVoucher(
        uint256 budgetId,
        address merchant,
        uint256 amount,
        bytes32 receiptRef,
        uint64 deadline,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external nonReentrant {
        AgentBudget storage b = budgets[budgetId];
        if (!b.active) revert BudgetInactive();
        if (block.timestamp > b.expiry || block.timestamp > deadline) revert BudgetExpired();
        if (merchant == address(0)) revert ZeroAddress();
        if (amount == 0) revert ZeroAmount();
        if (b.restrictMerchants && !budgetAllowedMerchant[budgetId][merchant]) revert MerchantNotAllowed();
        if (amount > b.perTxCap) revert ExceedsPerTxCap();
        if (amount > b.balance) revert InsufficientBudgetBalance();
        if (budgetVoucherUsed[budgetId][nonce]) revert VoucherAlreadyUsed();

        uint64 today = uint64(block.timestamp / 1 days);
        if (today != b.lastDayEpoch) {
            b.lastDayEpoch = today;
            b.spentToday = 0;
        }
        if (b.spentToday + amount > b.dailyCap) revert ExceedsDailyCap();

        bytes32 digest = getVoucherDigest(budgetId, merchant, amount, receiptRef, deadline, nonce);
        address recovered = ecrecover(digest, v, r, s);
        if (recovered == address(0) || recovered != b.agentSigner) revert InvalidVoucherSignature();

        budgetVoucherUsed[budgetId][nonce] = true;
        b.balance -= amount;
        b.spentToday += amount;
        totalAgentVouchersRedeemed += 1;
        totalVolumeSettled += amount;

        if (!tusd8.transfer(merchant, amount)) revert TransferFailed();
        emit AgentVoucherRedeemed(budgetId, merchant, amount, receiptRef, nonce);
    }

    function _validateBudgetParams(
        address agentSigner,
        uint256 fundingAmount,
        uint256 perTxCap,
        uint256 dailyCap,
        uint64 expiry
    ) internal view {
        if (agentSigner == address(0)) revert ZeroAddress();
        if (fundingAmount == 0 || perTxCap == 0 || dailyCap == 0) revert ZeroAmount();
        if (expiry <= block.timestamp) revert InvalidDeadline();
    }

    function _initBudget(
        address owner,
        address agentSigner,
        uint256 fundingAmount,
        uint256 perTxCap,
        uint256 dailyCap,
        uint64 expiry,
        bool restrictMerchants,
        address[] calldata initialMerchants
    ) internal returns (uint256 budgetId) {
        budgetId = nextBudgetId++;
        budgets[budgetId] = AgentBudget({
            budgetId: budgetId,
            owner: owner,
            agentSigner: agentSigner,
            balance: fundingAmount,
            perTxCap: perTxCap,
            dailyCap: dailyCap,
            spentToday: 0,
            lastDayEpoch: uint64(block.timestamp / 1 days),
            expiry: expiry,
            active: true,
            restrictMerchants: restrictMerchants
        });
        for (uint256 i = 0; i < initialMerchants.length; i++) {
            if (initialMerchants[i] != address(0)) {
                budgetAllowedMerchant[budgetId][initialMerchants[i]] = true;
                emit AgentBudgetMerchantUpdated(budgetId, initialMerchants[i], true);
            }
        }
        emit AgentBudgetCreated(
            budgetId,
            owner,
            agentSigner,
            fundingAmount,
            perTxCap,
            dailyCap,
            expiry,
            restrictMerchants
        );
    }
}
