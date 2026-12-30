// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

/*
 * =================================================================================================
 *                                         GAIN PROTOCOL
 *                      Immutable Decentralized USDT Yield & Network Protocol
 *                                    https://gainprotocol.ai
 * =================================================================================================
 *
 *  TRUSTLESS & IMMUTABLE GUARANTEES:
 *   - Ownership Permanently Renounced : Transferred to 0x0000000000000000000000000000000000000000
 *                                       at deployment. Zero admin keys, zero backdoors, non-pausable.
 *   - 100% Staked Principal Credited  : Zero entry fee deducted from user deposits ($1 - $100,000).
 *   - Bounded Resumable Settlement    : Fixed 13-bucket bit-scanned scheduler with persistent
 *                                       cursors; per-tx work strictly bounded by fixed constants.
 *   - 100% Pull-Claimed Rewards       : All referral, deposit bonus, Growth Booster, and rank
 *                                       earnings accrue to on-chain user balances for safe claiming.
 *
 *  INVESTMENT PLANS:
 *   - Plan 0 (30 Days)  : 0.6% Daily ROI (18% Total)  | Principal + ROI unlocked at 30-day maturity
 *   - Plan 1 (60 Days)  : 0.7% Daily ROI (42% Total)  | Principal + ROI unlocked at 60-day maturity
 *   - Plan 2 (90 Days)  : 0.8% Daily ROI (72% Total)  | Weekly ROI every 7 days; Principal at 90d
 *   - Plan 3 (120 Days) : 1.0% Daily ROI (120% Total) | Weekly ROI every 7 days; Principal at 120d
 *
 *  COMMUNITY REWARD STREAMS:
 *   1. Instant Deposit Bonus (5%)     : 1% per qualified level across Levels 1 to 5 on every deposit.
 *   2. 20-Level Daily ROI (42.5%)     : Paid daily across 8 qualification tiers (8.0% L1 to 0.5% L16-L20).
 *   3. 1% Growth Booster Fee (100%)   : 1% claim fee (99% net paid to user); 100% of the 1% fee is
 *                                       shared equally (5% per level) across qualified L1-L20 uplines.
 *   4. Cosmic Leadership Ranks (2-10%): Nebula (2%), Star (4%), Supergiant (6%), Supernova (8%),
 *                                       and Black Hole (10%) paid daily (requires all 20 levels open)
 *                                       with Rank Differential rules.
 * =================================================================================================
 */

/**
 * @title GainProtocol
 * @author Gain Protocol Engineering (https://gainprotocol.ai)
 * @notice Fully autonomous, immutable USDT yield vault featuring 4 fixed-term staking plans,
 *         L1-L5 instant deposit bonuses, 20-level daily ROI referrals, 1% Growth Booster fee
 *         redistribution, and 5 Cosmic Leadership Ranks.
 * @dev Built on Solidity 0.8.24 and OpenZeppelin v5 (`SafeERC20`, `ReentrancyGuard`, `Ownable`, `Math`).
 *      Ownership is irreversibly renounced in the constructor, leaving zero privileged functions.
 * @custom:website https://gainprotocol.ai
 * @custom:security-contact security@gainprotocol.ai
 */
contract GainProtocol is Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    // =========================================================================
    //                               CUSTOM ERRORS
    // =========================================================================

    /// @notice Thrown when a required address parameter is zero, non-contract, or duplicated.
    error InvalidAddress();
    /// @notice Thrown when `paymentToken` reports fewer than 6 or more than 24 decimals.
    error InvalidTokenDecimals(uint8 decimals);
    /// @notice Thrown when `planId` is outside the valid `0..3` range.
    error InvalidPlanId(uint8 planId);
    /// @notice Thrown when `level` is outside the valid `1..20` referral range.
    error InvalidLevel(uint8 level);
    /// @notice Thrown when `rank` is outside the valid `1..5` Cosmic Rank range.
    error InvalidRank(uint8 rank);
    /// @notice Thrown when a deposit amount falls outside `[MIN_DEPOSIT, MAX_DEPOSIT]`.
    error InvalidDepositAmount(uint256 amount, uint256 minAllowed, uint256 maxAllowed);
    /// @notice Thrown on first deposit when `referrer` is zero, self, or not yet registered.
    error InvalidReferrer(address referrer);
    /// @notice Thrown if the token contract deducts a transfer fee instead of delivering 1:1 units.
    error FeeOnTransferNotSupported(uint256 expected, uint256 received);
    /// @notice Thrown when a wallet reaches `MAX_ACTIVE_POSITIONS` concurrent open positions.
    error MaxActivePositionsReached(uint256 maxAllowed);
    /// @notice Thrown when `[startIdx, endIdx)` is empty or exceeds the caller's position count.
    error InvalidRange(uint256 startIdx, uint256 endIdx);
    /// @notice Thrown when a requested batch range exceeds `MAX_POSITIONS_PER_TX`.
    error BatchLimitExceeded(uint256 requested, uint256 maxAllowed);
    /// @notice Thrown when `positionId` does not exist for the target account.
    error PositionNotFound(uint256 positionId);
    /// @notice Thrown when a claim or withdrawal call finds zero unlocked balance.
    error NothingToWithdraw();
    /// @notice Thrown if unencumbered pool liquidity is temporarily below the requested net payout.
    error InsufficientPoolLiquidity(uint256 required, uint256 available);
    /// @notice Thrown when an unregistered wallet attempts to claim a vanity referral handle.
    error UserNotRegistered();
    /// @notice Thrown when a vanity username violates length or character formatting rules.
    error InvalidUsername();
    /// @notice Thrown when the normalized vanity username is already owned by another member.
    error UsernameTaken(string username);
    /// @notice Thrown when remaining transaction gas is below the minimum threshold required for safe fee transfer.
    error InsufficientTransferGas();
    /// @notice Thrown when `paymentToken.transfer` returns malformed non-empty data shorter than 32 bytes.
    error MalformedTokenReturnData();

    // =========================================================================
    //                                  EVENTS
    // =========================================================================

    /// @notice Emitted once when a wallet permanently binds to its upline `referrer`.
    event UserRegistered(address indexed user, address indexed referrer, uint256 timestamp);
    /// @notice Emitted when a registered member sets or updates their vanity referral username.
    event UsernameRegistered(address indexed user, string username);
    /// @notice Emitted whenever a member opens a new staking position in `planId` (`0..3`).
    event Deposited(
        address indexed user,
        uint256 indexed positionId,
        uint8 indexed planId,
        uint256 amount,
        uint256 startTime,
        uint256 endTime
    );
    /// @notice Emitted on deposit for the 3% + 3% + 1% protocol service and ecosystem allocations.
    event ServiceFeesPaid(uint256 service1Fee, uint256 service2Fee, uint256 supportMarketingFee);
    /// @notice Emitted for each active upline (`L1..L5`) credited with a 1% Instant Deposit Bonus.
    event InstantDepositBonusCredited(
        address indexed depositor,
        address indexed upline,
        uint8 indexed level,
        uint256 amount
    );
    /// @notice Emitted when a member crosses the `$25` active self-stake threshold upward or downward.
    event ActiveDirectStatusChanged(
        address indexed member,
        address indexed referrer,
        bool isActiveDirect,
        uint32 referrerActiveDirects
    );
    /// @notice Emitted when a leader unlocks a higher Cosmic Leadership Rank (`1..5`).
    event RankUnlocked(
        address indexed user,
        uint8 oldRank,
        uint8 newRank,
        uint64 teamCount,
        uint256 teamBusiness
    );
    /// @notice Emitted when `user`'s daily ROI referral and rank rewards are settled through `upToDay`.
    event DailyRewardsSettled(
        address indexed user,
        uint256 upToDay,
        uint256 roiReferralAccrued,
        uint256 rankRewardAccrued
    );
    /// @notice Emitted whenever bounded settlement advances `user`'s persistent `lastSettledDay` cursor.
    event SettlementProgressed(
        address indexed user,
        uint256 settledUpToDay,
        uint256 targetDay,
        bool fullySettled
    );
    /// @notice Emitted when `withdrawAllPositions()` or `withdrawAll()` advances the paginated position cursor.
    event PositionScanProgressed(
        address indexed user,
        uint32 nextCursor,
        uint256 totalPositions
    );
    /// @notice Emitted if an in-flight deposit exhausts `MAX_MIGRATION_STEPS_PER_TX`; completable via `syncRankUpgrade()`.
    event RankUpgradeDeferred(address indexed user, uint8 currentRank, uint8 eligibleRank);
    /// @notice Emitted when unlocked ROI and/or matured principal is claimed from `positionId`.
    event PositionWithdrawn(
        address indexed user,
        uint256 indexed positionId,
        uint256 roiGross,
        uint256 principalGross
    );
    /// @notice Emitted when accrued referral, deposit bonus, Growth Booster, and rank rewards are claimed.
    event RewardsClaimed(
        address indexed user,
        uint256 depositBonusGross,
        uint256 roiReferralGross,
        uint256 growthBoosterGross,
        uint256 rankRewardGross
    );
    /// @notice Emitted for each qualified upline (`L1..L20`) credited with 5% of the 1% Growth Booster fee.
    event GrowthBoosterCredited(
        address indexed withdrawer,
        address indexed upline,
        uint8 indexed level,
        uint256 amount
    );
    /// @notice Emitted upon completion of any claim, recording gross, 99% net payout, and Growth Booster fee.
    event WithdrawalExecuted(
        address indexed user,
        uint256 grossAmount,
        uint256 netAmount,
        uint256 growthBoosterFee,
        uint256 distributedBoosterFee
    );
    /// @notice Emitted when external yield liquidity is injected into the reserve via `fundPool()`.
    event PoolFunded(address indexed funder, uint256 amount);
    /// @notice Emitted if an external fee transfer falls back to on-chain escrow.
    event TransferEscrowed(address indexed beneficiary, uint256 amount);
    /// @notice Emitted when `beneficiary` claims escrowed tokens to `recipient`.
    event EscrowedRewardsClaimed(address indexed beneficiary, address indexed recipient, uint256 amount);
    /// @notice Emitted if defensive saturating settlement clamps a bucket subtraction at zero.
    event BucketUnderflowClamped(address indexed user, uint256 upToDay);

    // =========================================================================
    //                                 CONSTANTS
    // =========================================================================

    uint256 public constant BPS_DENOMINATOR = 10_000;
    uint8 public constant NUM_PLANS = 4;
    uint8 public constant MAX_REFERRAL_LEVELS = 20;
    uint8 public constant INSTANT_BONUS_LEVELS = 5;
    uint8 public constant NUM_TIERS = 8;
    uint8 public constant NUM_RANKS = 5;
    uint8 private constant NUM_BUCKETS = 13; // 0..7 = 8 referral tiers; 8..12 = 5 direct leg ranks
    uint32 public constant MAX_ACTIVE_POSITIONS = 200;
    uint32 public constant MAX_POSITIONS_PER_TX = 50;
    uint256 public constant DEFAULT_SETTLEMENT_STEPS = 32;
    uint256 public constant MAX_SETTLEMENT_STEPS = 128;
    uint256 public constant MAX_MIGRATION_STEPS_PER_TX = 128;
    uint256 private constant DEPOSIT_MIGRATION_BUDGET = 24; // Keeps inline deposit() gas bounded; larger upgrades defer to syncRankUpgrade()
    uint256 private constant MAX_PREVIEW_STEPS = 128;
    uint256 private constant MAX_BITMAP_WORDS_PER_STEP = 8; // 8 * 256 = 2,048 days per step
    uint256 private constant SAFE_TRANSFER_GAS_LIMIT = 200_000;
    uint256 private constant MAX_INSTANT_BONUS_USD = 50;

    uint256 public constant SERVICE_EACH_FEE_BPS = 300;      // 3.00% per service address (6.00% total across 2 addresses)
    uint256 public constant SUPPORT_MARKETING_FEE_BPS = 100; // 1.00% ecosystem & marketing allocation
    uint256 public constant INSTANT_DEPOSIT_BONUS_BPS = 100; // 1.00% per level across L1-L5 (5.00% total)
    uint256 public constant WITHDRAWAL_FEE_BPS = 100;        // 1.00% Growth Booster claim fee (99.00% net payout)
    uint256 public constant GROWTH_BOOSTER_LEVEL_BPS = 500;  // 5.00% of the 1% fee per level across L1-L20 (100% of fee)

    uint256 public constant SECONDS_PER_DAY = 1 days;
    uint256 public constant SECONDS_PER_WEEK = 7 days;

    // =========================================================================
    //                                IMMUTABLES
    // =========================================================================

    /// @notice ERC-20 stablecoin accepted for staking and rewards (e.g., USDT).
    IERC20 public immutable paymentToken;
    /// @notice Decimals of `paymentToken` queried at deployment (supports 6 to 24 decimals).
    uint8 public immutable tokenDecimals;
    /// @notice Single whole-dollar unit in token base units (`10 ** tokenDecimals`).
    uint256 public immutable TOKEN_UNIT;
    /// @notice Minimum stake per position (`$1` in `paymentToken` units).
    uint256 public immutable MIN_DEPOSIT;
    /// @notice Maximum stake per position (`$100,000` in `paymentToken` units).
    uint256 public immutable MAX_DEPOSIT;
    /// @notice Minimum active self-stake (`$25`) required to qualify as an Active Direct.
    uint256 public immutable ACTIVE_DIRECT_MIN_DEPOSIT;
    /// @notice Unix timestamp when the protocol was deployed (epoch for `currentDay()`).
    uint256 public immutable launchTime;
    /// @notice Immutable recipient of the first 3% protocol service allocation.
    address public immutable serviceAddress1;
    /// @notice Immutable recipient of the second 3% protocol service allocation.
    address public immutable serviceAddress2;
    /// @notice Immutable recipient of the 1% marketing & ecosystem allocation.
    address public immutable supportMarketingAddress;
    /// @notice Pre-registered genesis root referrer address.
    address public immutable defaultReferrer;

    // =========================================================================
    //                               DATA STRUCTURES
    // =========================================================================

    struct Position {
        uint8 planId;
        bool principalWithdrawn;
        uint64 startTime;
        uint64 endTime;
        uint256 principal;
        uint256 roiClaimed;
    }

    struct QualSnapshot {
        bool hasMaskChange;
        bool hasRankChange;
        uint8 tierMask;
        uint8 rank;
    }

    struct User {
        // Slot 0 (31 bytes): hot referrer + live/settled qualification flags & active position count
        address referrer;
        bool registered;
        bool countedInTeam;    // True once member reaches >= $25 active stake (qualifies toward upline rank team count)
        bool isActiveDirect;   // True while activeSelfDeposit >= $25
        uint8 rank;            // Live Cosmic Leadership Rank (0 = Unranked, 1 = Nebula .. 5 = Black Hole)
        uint8 liveTierMask;    // Live 8-tier qualification bitmask synchronized on every self-deposit / active-direct change
        uint8 settledTierMask; // Persistent tier qualification bitmask at `lastSettledDay`
        uint8 settledRank;     // Persistent leadership rank at `lastSettledDay`
        uint32 activePositionsCount;
        // Slot 1 (32 bytes): pagination cursors, direct/team counts & packed uint32 day watermarks (valid >11M years)
        uint32 firstActivePositionIndex;
        uint32 positionScanCursor; // Persistent pagination cursor for `withdrawAllPositions()` / `withdrawAll()`
        uint32 activeDirectsCount;
        uint32 totalDirectsCount;
        uint64 teamCount;      // Unique qualified (>= $25) members across Levels 1 to 20
        uint32 maxScheduledDay;
        uint32 parentLegMaxDay;
        // Slot 2+: full-width accounting balances
        uint256 activeSelfDeposit;
        uint256 totalSelfDeposited;
        uint256 teamBusiness;
        uint256 lastSettledDay;
        uint256 pendingDepositBonus;
        uint256 pendingRoiReferralReward;
        uint256 pendingGrowthBooster;
        uint256 pendingRankReward;
        uint256 totalDepositBonusEarned;
        uint256 totalDepositBonusClaimed;
        uint256 totalRoiReferralClaimed;
        uint256 totalGrowthBoosterEarned;
        uint256 totalGrowthBoosterClaimed;
        uint256 totalRankRewardClaimed;
        uint256 totalPlanRoiClaimed;
        uint256 totalPrincipalWithdrawn;
        uint256[NUM_BUCKETS] activeRoiBuckets;
    }

    struct UserSummary {
        address referrer;
        bool registered;
        bool isActiveDirect;
        uint8 rank;
        uint32 activeDirectsCount;
        uint32 totalDirectsCount;
        uint64 teamCount;
        uint256 activeSelfDeposit;
        uint256 totalSelfDeposited;
        uint256 teamBusiness;
        uint256 pendingDepositBonus;
        uint256 pendingRoiReferralReward;
        uint256 pendingGrowthBooster;
        uint256 pendingRankReward;
        uint256 totalDepositBonusEarned;
        uint256 totalRoiReferralClaimed;
        uint256 totalGrowthBoosterEarned;
        uint256 totalRankRewardClaimed;
        uint256 totalPlanRoiClaimed;
        uint256 totalPrincipalWithdrawn;
        uint256 positionsCount;
    }

    struct ClaimPreview {
        uint256 positionsRoi;
        uint256 positionsPrincipal;
        uint256 depositBonus;
        uint256 dailyRoiReferral;
        uint256 growthBooster;
        uint256 dailyRankReward;
        uint256 grossTotal;
        uint256 growthBoosterFee;
        uint256 netPayout;
    }

    struct RankedLegInfo {
        address leg;
        uint8 legRank;
        uint64 legTeamCount;
        uint256 legTeamBusiness;
        uint256 differentialBps;
    }

    struct DirectMemberInfo {
        address member;
        string username;
        bool isActiveDirect;
        uint8 rank;
        uint32 activeDirectsCount;
        uint32 totalDirectsCount;
        uint64 teamCount;
        uint256 activeSelfDeposit;
        uint256 totalSelfDeposited;
        uint256 teamBusiness;
    }

    // =========================================================================
    //                                  STORAGE
    // =========================================================================

    /// @notice Total registered member wallets (including the genesis root referrer).
    uint256 public totalUsers;
    /// @notice Cumulative `paymentToken` volume staked across all positions since launch.
    uint256 public totalValueDeposited;
    /// @notice Aggregate principal currently locked across active staking positions.
    uint256 public totalActivePrincipal;
    /// @notice Cumulative gross payouts claimed by members across all income streams.
    uint256 public totalWithdrawnGross;
    /// @notice Cumulative L1-L5 Instant Deposit Bonuses credited to active uplines.
    uint256 public totalInstantBonusPaid;
    /// @notice Cumulative L1-L20 Growth Booster shares credited from the 1% claim fee.
    uint256 public totalGrowthBoosterPaid;
    /// @notice Total `paymentToken` segregated in fallback escrow awaiting `claimEscrowedRewards()`.
    uint256 public totalEscrowedBalances;

    mapping(address => User) private _users;
    mapping(address => Position[]) private _positions;
    /// @notice Fallback escrowed balance claimable by each beneficiary address.
    mapping(address => uint256) public escrowedBalances;
    /// @notice Normalized lowercase referral handle registered by each wallet address.
    mapping(address => string) public usernames;
    mapping(bytes32 => address) private _usernameOwner;

    // Unified 13-slot day-bucketed ROI delta scheduling for bounded resumable bit-scanned settlement:
    // Indices 0..7  = net daily ROI delta across the 8 referral tiers
    // Indices 8..12 = net daily ROI delta across direct legs at Rank 1..5 (for Rank Differential)
    mapping(address => mapping(uint256 => int256[NUM_BUCKETS])) private _roiDelta;
    mapping(address => mapping(uint256 => uint256)) private _deltaDayBitmap;
    // Day-stamped qualification & rank transitions (`effectDay = today + 1`), decoupling deposits/withdrawals from historical settlement:
    mapping(address => mapping(uint256 => QualSnapshot)) private _qualChangeOnDay;

    // Per-leg L0..L19 daily ROI schedule (scanned only on `[today + 1, parentLegMaxDay]` <= 121 future days during rank upgrades):
    mapping(address => mapping(uint256 => int256)) private _parentLegRoiDelta;
    mapping(address => mapping(uint256 => uint256)) private _parentLegBitmap;
    // Append-only UI registry of ranked direct L1 legs (used exclusively by view queries; never iterated in settlement)
    mapping(address => address[]) private _rankedDirects;

    // Permanent paginated Direct Referrals & L1..L20 per-level team size & volume breakdown:
    mapping(address => address[]) private _directReferrals;
    mapping(address => uint32[MAX_REFERRAL_LEVELS]) private _levelTotalMembers;
    mapping(address => uint32[MAX_REFERRAL_LEVELS]) private _levelQualMembers;
    mapping(address => uint256[MAX_REFERRAL_LEVELS]) private _levelBusiness;

    // =========================================================================
    //                                CONSTRUCTOR
    // =========================================================================

    /**
     * @notice Initializes Gain Protocol, configures the 4 staking plans, registers the genesis
     *         root referrer, and permanently renounces contract ownership to `address(0)`.
     * @param paymentToken_            ERC-20 staking token contract address (e.g., USDT).
     * @param serviceAddress1_         Immutable address for the first 3% protocol service share.
     * @param serviceAddress2_         Immutable address for the second 3% protocol service share.
     * @param supportMarketingAddress_ Immutable address for the 1% marketing & support share.
     * @param defaultReferrer_         Genesis root referrer wallet pre-registered at launch.
     */
    constructor(
        address paymentToken_,
        address serviceAddress1_,
        address serviceAddress2_,
        address supportMarketingAddress_,
        address defaultReferrer_
    ) Ownable(msg.sender) {
        if (
            paymentToken_ == address(0) ||
            paymentToken_.code.length == 0 ||
            serviceAddress1_ == address(0) ||
            serviceAddress2_ == address(0) ||
            serviceAddress1_ == serviceAddress2_ ||
            supportMarketingAddress_ == address(0) ||
            defaultReferrer_ == address(0)
        ) {
            revert InvalidAddress();
        }

        paymentToken = IERC20(paymentToken_);
        uint8 dec = _tryGetDecimals(paymentToken_);
        if (dec < 6 || dec > 24) revert InvalidTokenDecimals(dec);
        tokenDecimals = dec;
        uint256 unit = 10 ** dec;
        TOKEN_UNIT = unit;

        MIN_DEPOSIT = 1 * unit;                // $1
        MAX_DEPOSIT = 100_000 * unit;          // $100,000
        ACTIVE_DIRECT_MIN_DEPOSIT = 25 * unit; // $25 active direct requirement

        serviceAddress1 = serviceAddress1_;
        serviceAddress2 = serviceAddress2_;
        supportMarketingAddress = supportMarketingAddress_;
        defaultReferrer = defaultReferrer_;
        launchTime = block.timestamp;

        // Pre-register defaultReferrer as root node
        User storage root = _users[defaultReferrer_];
        root.registered = true;
        root.lastSettledDay = 0;
        totalUsers = 1;

        emit UserRegistered(defaultReferrer_, address(0), block.timestamp);

        // Permanently renounce ownership to 0x0000000000000000000000000000000000000000
        // Contract is 100% immutable, non-pausable, and has zero admin/owner functions.
        _transferOwnership(address(0));
    }

    // =========================================================================
    //                        PERMISSIONLESS POOL FUNDING
    // =========================================================================

    /**
     * @notice Permissionlessly contribute `paymentToken` liquidity into the yield reserve pool.
     * @param amount Amount of `paymentToken` to transfer into the contract reserve.
     */
    function fundPool(uint256 amount) external nonReentrant {
        if (amount == 0) revert InvalidDepositAmount(0, 1, type(uint256).max);
        uint256 received = _pullTokens(_noInline(amount));
        if (received == 0) revert InvalidDepositAmount(0, 1, type(uint256).max);
        emit PoolFunded(msg.sender, received);
    }

    // =========================================================================
    //                            USER CORE ACTIONS
    // =========================================================================

    /**
     * @notice Stake `amount` of paymentToken into `planId` (0..3).
     * @param planId   0 = 30d (0.6%/d locked), 1 = 60d (0.7%/d locked),
     *                 2 = 90d (0.8%/d weekly), 3 = 120d (1.0%/d weekly).
     * @param amount   Deposit amount ($1 to $100,000; 100% credited to principal).
     * @param referrer Referrer address (required on first deposit for non-root users;
     *                 ignored if user is already registered).
     */
    function deposit(
        uint8 planId,
        uint256 amount,
        address referrer
    ) external nonReentrant {
        if (planId >= NUM_PLANS) revert InvalidPlanId(planId);
        if (amount < MIN_DEPOSIT || amount > MAX_DEPOSIT) {
            revert InvalidDepositAmount(amount, MIN_DEPOSIT, MAX_DEPOSIT);
        }

        uint256 today = currentDay();
        User storage u = _users[msg.sender];

        if (u.activePositionsCount >= MAX_ACTIVE_POSITIONS) {
            revert MaxActivePositionsReached(MAX_ACTIVE_POSITIONS);
        }

        // 1. Bind immutable upline referrer upon user's first deposit
        bool isNewRegistration = false;
        if (!u.registered) {
            if (referrer == address(0) || referrer == msg.sender || !_users[referrer].registered) {
                revert InvalidReferrer(referrer);
            }
            isNewRegistration = true;
            u.registered = true;
            u.referrer = referrer;
            u.lastSettledDay = today;
            _directReferrals[referrer].push(msg.sender);
            unchecked {
                ++totalUsers;
                ++_users[referrer].totalDirectsCount;
            }
            emit UserRegistered(msg.sender, referrer, block.timestamp);
        }

        // 2. Transfer stake into reserve pool and verify exact 1:1 token receipt
        uint256 received = _pullTokens(_noInline(amount));
        if (received != amount) {
            revert FeeOnTransferNotSupported(amount, received);
        }

        // 3. Create investment position with 100% principal (Zero Deposit Fee)
        (uint16 dailyRateBps, uint16 durationDays, ) = _getPlan(planId);
        uint64 startTs = uint64(block.timestamp);
        uint64 endTs = uint64(block.timestamp + uint256(durationDays) * SECONDS_PER_DAY);

        uint256 positionId = _positions[msg.sender].length;
        _positions[msg.sender].push(
            Position({
                planId: planId,
                principalWithdrawn: false,
                startTime: startTs,
                endTime: endTs,
                principal: amount,
                roiClaimed: 0
            })
        );

        unchecked {
            ++u.activePositionsCount;
        }
        u.activeSelfDeposit += amount;
        u.totalSelfDeposited += amount;
        totalValueDeposited += amount;
        totalActivePrincipal += amount;
        _recordTierMaskChange(msg.sender, today);

        emit Deposited(msg.sender, positionId, planId, amount, startTs, endTs);

        // 4. Update $25 Active Direct qualification & $25 Team Count milestone when crossed
        address directRef = u.referrer;
        if (!u.isActiveDirect && u.activeSelfDeposit >= ACTIVE_DIRECT_MIN_DEPOSIT) {
            u.isActiveDirect = true;
            if (directRef != address(0)) {
                uint32 newActiveDirects = ++_users[directRef].activeDirectsCount;
                _recordTierMaskChange(directRef, today);
                emit ActiveDirectStatusChanged(msg.sender, directRef, true, newActiveDirects);
            }
        }

        bool newlyCountedInTeam = false;
        if (!u.countedInTeam && u.activeSelfDeposit >= ACTIVE_DIRECT_MIN_DEPOSIT) {
            u.countedInTeam = true;
            newlyCountedInTeam = true;
        }

        // 5. Propagate team count, team business, rank upgrades, and scheduled daily ROI across L1..L20
        uint256 dailyRoi = (amount * uint256(dailyRateBps)) / BPS_DENOMINATOR;
        _propagateToTeam(
            msg.sender,
            amount,
            dailyRoi,
            durationDays,
            isNewRegistration,
            newlyCountedInTeam,
            today
        );

        // 6. Effects: Instant Deposit Bonus (1% each for active Levels 1 to 5 credited to claimable balance)
        _distributeInstantDepositBonus(msg.sender, amount);

        // 7. Effects + Interactions: Service & Ecosystem Allocation (3% + 3% + 1% = 7%; escrow-protected)
        uint256 serviceEachFee = (amount * SERVICE_EACH_FEE_BPS) / BPS_DENOMINATOR;
        uint256 supportFee = (amount * SUPPORT_MARKETING_FEE_BPS) / BPS_DENOMINATOR;
        emit ServiceFeesPaid(serviceEachFee, serviceEachFee, supportFee);

        _safeTransferOrEscrow(serviceAddress1, serviceEachFee);
        _safeTransferOrEscrow(serviceAddress2, serviceEachFee);
        _safeTransferOrEscrow(supportMarketingAddress, supportFee);
    }

    /**
     * @notice Claim unlocked ROI and matured principal from a single staking position.
     * @dev Deducts the 1% Growth Booster fee (99% net sent to caller; up to 100% of the 1% fee
     *      credited equally across qualified L1-L20 uplines).
     * @param positionId Index of the position in the caller's position array.
     */
    function withdrawPosition(uint256 positionId) external nonReentrant {
        if (positionId >= _positions[msg.sender].length) revert PositionNotFound(positionId);
        _withdrawRange(positionId, positionId + 1);
    }

    /**
     * @notice Claim unlocked ROI and matured principal across up to `MAX_POSITIONS_PER_TX` positions,
     *         advancing a persistent scan cursor across large position histories.
     */
    function withdrawAllPositions() external nonReentrant {
        (
            uint256 roiGross,
            uint256 principalGross,
            bool cursorProgressed
        ) = _claimUserPositionsBounded(msg.sender);
        _finishWithdrawal(
            roiGross + principalGross,
            principalGross,
            cursorProgressed,
            currentDay()
        );
    }

    /**
     * @notice Reset the caller's paginated position scan cursor back to `firstActivePositionIndex`.
     */
    function resetPositionScanCursor() external nonReentrant {
        User storage u = _users[msg.sender];
        uint32 firstActive = u.firstActivePositionIndex;
        u.positionScanCursor = firstActive;
        emit PositionScanProgressed(msg.sender, firstActive, _positions[msg.sender].length);
    }

    /**
     * @notice Claim unlocked ROI and matured principal across a bounded position slice `[startIdx, endIdx)`.
     * @dev Enforces `endIdx - startIdx <= MAX_POSITIONS_PER_TX` and runs independently of referral settlement.
     * @param startIdx Inclusive starting position index.
     * @param endIdx   Exclusive ending position index.
     */
    function withdrawPositionsRange(
        uint256 startIdx,
        uint256 endIdx
    ) external nonReentrant {
        uint256 len = _positions[msg.sender].length;
        if (startIdx >= endIdx || endIdx > len) revert InvalidRange(startIdx, endIdx);
        uint256 count = endIdx - startIdx;
        if (count > MAX_POSITIONS_PER_TX) {
            revert BatchLimitExceeded(count, MAX_POSITIONS_PER_TX);
        }
        _withdrawRange(startIdx, endIdx);
    }

    /**
     * @notice Claim all accrued network & referral earnings (Instant Deposit Bonus, 20-Level
     *         Daily ROI Referral, Growth Booster, and Cosmic Leadership Rank rewards).
     * @dev Processes up to `DEFAULT_SETTLEMENT_STEPS` scheduled event spans per call. Instant Deposit
     *      Bonus and Growth Booster balances are always claimable immediately; daily referral/rank
     *      rewards release once `fullySettled` reaches `true`.
     */
    function withdrawDailyRewards() external nonReentrant {
        uint256 today = currentDay();
        bool fullySettled = _settleUserBounded(
            msg.sender,
            today,
            _noInline(DEFAULT_SETTLEMENT_STEPS)
        );
        _finishWithdrawal(
            _claimAccruedRewards(msg.sender, fullySettled),
            _noInline(0),
            !fullySettled,
            today
        );
    }

    /**
     * @notice Claim unlocked staking payouts (up to `MAX_POSITIONS_PER_TX` positions) together with
     *         accrued referral, deposit bonus, Growth Booster, and rank rewards.
     * @dev Position principal/ROI, Instant Deposit Bonus, and Growth Booster are always claimable
     *      immediately; daily referral/rank rewards release once `fullySettled` reaches `true`.
     */
    function withdrawAll() external nonReentrant {
        uint256 today = currentDay();
        bool fullySettled = _settleUserBounded(
            msg.sender,
            today,
            _noInline(DEFAULT_SETTLEMENT_STEPS)
        );

        (
            uint256 roiGross,
            uint256 principalGross,
            bool cursorProgressed
        ) = _claimUserPositionsBounded(msg.sender);
        uint256 rewardsGross = _claimAccruedRewards(msg.sender, fullySettled);

        _finishWithdrawal(
            roiGross + principalGross + rewardsGross,
            principalGross,
            !fullySettled || cursorProgressed,
            today
        );
    }

    /**
     * @notice Withdraw tokens held in fallback escrow for `msg.sender` to a chosen `recipient` address.
     * @param recipient Non-zero destination wallet to receive the escrowed balance.
     */
    function claimEscrowedRewards(address recipient) external nonReentrant {
        if (recipient == address(0)) revert InvalidAddress();
        uint256 amount = escrowedBalances[msg.sender];
        if (amount == 0) revert NothingToWithdraw();

        escrowedBalances[msg.sender] = 0;
        totalEscrowedBalances -= amount;

        _pushTokens(recipient, _noInline(amount));
        emit EscrowedRewardsClaimed(msg.sender, recipient, amount);
    }

    /**
     * @notice Register or update a unique, case-insensitive on-chain referral username.
     * @dev Available exclusively to registered protocol members. Allowed format: 3-20 characters
     *      using `a-z`, `0-9`, `_`, or `-` (cannot start/end with `_`/`-` or begin with `0x`).
     * @param rawUsername Desired referral handle (automatically normalized to lowercase).
     */
    function registerUsername(string calldata rawUsername) external nonReentrant {
        if (!_users[msg.sender].registered) revert UserNotRegistered();

        (bool ok, bytes memory normBytes) = _tryNormalizeUsername(bytes(rawUsername));
        if (!ok) revert InvalidUsername();
        string memory norm = string(normBytes);
        bytes32 key = keccak256(normBytes);
        address existing = _usernameOwner[key];
        if (existing != address(0) && existing != msg.sender) {
            revert UsernameTaken(norm);
        }

        bytes memory prevBytes = bytes(usernames[msg.sender]);
        if (prevBytes.length > 0) {
            bytes32 prevKey = keccak256(prevBytes);
            if (prevKey != key) {
                delete _usernameOwner[prevKey];
            }
        }

        _usernameOwner[key] = msg.sender;
        usernames[msg.sender] = norm;
        emit UsernameRegistered(msg.sender, norm);
    }

    /**
     * @notice Advance daily ROI referral and leadership rank settlement for `account` by up to
     *         `DEFAULT_SETTLEMENT_STEPS` scheduled event spans.
     * @param account Member wallet address to checkpoint.
     * @return fullySettled True once all scheduled events through `currentDay()` have been processed.
     */
    function settleDailyRewards(address account) external nonReentrant returns (bool fullySettled) {
        return _settleUserBounded(account, currentDay(), _noInline(DEFAULT_SETTLEMENT_STEPS));
    }

    /**
     * @notice Resumable bounded settlement advancing up to `maxSteps` (capped at `MAX_SETTLEMENT_STEPS`)
     *         scheduled event spans for `account`.
     * @param account  Member wallet address to checkpoint.
     * @param maxSteps Maximum scheduled event spans to process in this transaction (`1..128`).
     * @return fullySettled True once all scheduled events through `currentDay()` have been processed.
     */
    function settleDailyRewardsBatch(
        address account,
        uint256 maxSteps
    ) external nonReentrant returns (bool fullySettled) {
        uint256 today = currentDay();
        if (maxSteps == 0) {
            return _isUserSettled(account, _noInline(today));
        }
        uint256 cap = maxSteps > MAX_SETTLEMENT_STEPS ? MAX_SETTLEMENT_STEPS : maxSteps;
        return _settleUserBounded(account, today, cap);
    }

    /**
     * @notice Finalize a deferred leadership rank upgrade for `account` in bounded time (`<= 121` future days).
     * @param account Member wallet eligible for a higher rank based on `teamCount` and `teamBusiness`.
     */
    function syncRankUpgrade(address account) external nonReentrant {
        User storage up = _users[account];
        if (!up.registered) revert UserNotRegistered();
        uint8 computedRank = _computeRank(up.teamCount, up.teamBusiness);
        if (computedRank > up.rank) {
            _tryUpgradeRank(
                account,
                computedRank,
                currentDay(),
                _noInline(MAX_MIGRATION_STEPS_PER_TX)
            );
        }
    }

    // =========================================================================
    //                            INTERNAL LOGIC
    // =========================================================================

    function _pullTokens(uint256 amount) internal returns (uint256 received) {
        uint256 balBefore = paymentToken.balanceOf(address(this));
        paymentToken.safeTransferFrom(msg.sender, address(this), amount);
        received = paymentToken.balanceOf(address(this)) - balBefore;
    }

    function _pushTokens(address to, uint256 amount) internal {
        paymentToken.safeTransfer(to, amount);
    }

    /**
     * @dev Gas-bounded, return-bomb-safe token transfer with automatic on-chain escrow fallback.
     *      Enforces minimum caller gas to prevent low-gas escrow griefing and rejects malformed 1..31-byte returndata.
     */
    function _safeTransferOrEscrow(address to, uint256 amount) internal {
        if (amount == 0) return;
        if (gasleft() < SAFE_TRANSFER_GAS_LIMIT + 50_000) {
            revert InsufficientTransferGas();
        }
        address token = address(paymentToken);
        bool ok;
        uint256 rds;
        uint256 retWord;

        assembly ("memory-safe") {
            let ptr := mload(0x40)
            mstore(ptr, 0xa9059cbb00000000000000000000000000000000000000000000000000000000) // transfer(address,uint256)
            mstore(add(ptr, 0x04), and(to, 0xffffffffffffffffffffffffffffffffffffffff))
            mstore(add(ptr, 0x24), amount)
            mstore(0x00, 0)
            ok := call(SAFE_TRANSFER_GAS_LIMIT, token, 0, ptr, 0x44, 0x00, 0x20)
            rds := returndatasize()
            retWord := mload(0x00)
        }

        if (ok) {
            if (rds == 0) return;
            if (rds >= 32) {
                if (retWord != 0) return;
            } else {
                revert MalformedTokenReturnData();
            }
        }

        escrowedBalances[to] += amount;
        totalEscrowedBalances += amount;
        emit TransferEscrowed(to, amount);
    }

    function _distributeInstantDepositBonus(address depositor, uint256 depositAmount) internal {
        uint256 perLevelBonus = (depositAmount * INSTANT_DEPOSIT_BONUS_BPS) / BPS_DENOMINATOR;
        if (perLevelBonus == 0) return;
        uint256 maxBonus = MAX_INSTANT_BONUS_USD * TOKEN_UNIT;
        if (perLevelBonus > maxBonus) {
            perLevelBonus = maxBonus;
        }

        address upline = _users[depositor].referrer;
        uint256 totalBonusCredited = 0;

        for (uint8 level = 1; level <= INSTANT_BONUS_LEVELS && upline != address(0); ) {
            User storage up = _users[upline];
            // Upline must have unlocked this referral level (active self-stake + active directs)
            if (_isTierQualified(up, _levelToTier(level))) {
                up.pendingDepositBonus += perLevelBonus;
                up.totalDepositBonusEarned += perLevelBonus;
                totalBonusCredited += perLevelBonus;
                emit InstantDepositBonusCredited(depositor, upline, level, perLevelBonus);
            }

            upline = up.referrer;
            unchecked {
                ++level;
            }
        }

        if (totalBonusCredited > 0) {
            totalInstantBonusPaid += totalBonusCredited;
        }
    }

    function _withdrawRange(uint256 startIdx, uint256 endIdx) internal {
        (uint256 roiGross, uint256 principalGross) = _claimPositionSlice(msg.sender, startIdx, endIdx);
        _finishWithdrawal(
            roiGross + principalGross,
            principalGross,
            _noInline(0) != 0,
            currentDay()
        );
    }

    function _finishWithdrawal(
        uint256 grossAmount,
        uint256 principalGross,
        bool allowEmpty,
        uint256 today
    ) internal {
        if (grossAmount == 0) {
            if (allowEmpty) return;
            revert NothingToWithdraw();
        }
        _finalizeWithdrawal(msg.sender, grossAmount, principalGross, today);
    }

    function _propagateToTeam(
        address depositor,
        uint256 depositAmount,
        uint256 dailyRoi,
        uint16 durationDays,
        bool isNewRegistration,
        bool isFirstQualDeposit,
        uint256 today
    ) internal {
        uint256 startDay = today + 1;
        uint256 endDay = startDay + uint256(durationDays);
        uint256 startWord = startDay >> 8;
        uint256 startBit = uint256(1) << (startDay & 255);
        uint256 endWord = endDay >> 8;
        uint256 endBit = uint256(1) << (endDay & 255);
        int256 signedRoi = int256(dailyRoi);

        address leg = depositor;
        address upline = _users[depositor].referrer;

        uint256 migrationStepsUsed = 0;

        for (uint8 level = 1; level <= MAX_REFERRAL_LEVELS && upline != address(0); ) {
            User storage up = _users[upline];
            uint8 lvlIdx;
            unchecked {
                lvlIdx = level - 1;
            }

            if (isNewRegistration) {
                unchecked {
                    ++_levelTotalMembers[upline][lvlIdx];
                }
            }
            if (isFirstQualDeposit) {
                unchecked {
                    ++up.teamCount;
                    ++_levelQualMembers[upline][lvlIdx];
                }
            }
            up.teamBusiness += depositAmount;
            _levelBusiness[upline][lvlIdx] += depositAmount;

            // Check if upline unlocked a higher leadership rank (tightly bounded inside deposit(); larger migrations defer to syncRankUpgrade())
            uint8 computedRank = _computeRank(up.teamCount, up.teamBusiness);
            if (computedRank > up.rank) {
                migrationStepsUsed += _tryUpgradeRank(
                    upline,
                    computedRank,
                    today,
                    DEPOSIT_MIGRATION_BUDGET - migrationStepsUsed
                );
            }

            // Schedule daily ROI delta on [startDay, endDay - 1] (dailyRoi > 0 guaranteed by MIN_DEPOSIT >= 10^6 and rate >= 60 bps)
            uint8 tier = _levelToTier(level);
            _roiDelta[upline][startDay][tier] += signedRoi;
            _roiDelta[upline][endDay][tier] -= signedRoi;
            _markBit(_deltaDayBitmap[upline], startWord, startBit);
            _markBit(_deltaDayBitmap[upline], endWord, endBit);

            if (endDay > up.maxScheduledDay) {
                up.maxScheduledDay = uint32(endDay);
            }

            // Track `leg`'s individual L0..L19 ROI schedule (used only on rank-up transitions)
            User storage legUser = _users[leg];
            _parentLegRoiDelta[leg][startDay] += signedRoi;
            _parentLegRoiDelta[leg][endDay] -= signedRoi;
            _markBit(_parentLegBitmap[leg], startWord, startBit);
            _markBit(_parentLegBitmap[leg], endWord, endBit);

            if (endDay > legUser.parentLegMaxDay) {
                legUser.parentLegMaxDay = uint32(endDay);
            }

            // If direct child `leg` is ranked (1..5), schedule directly into `upline`'s sub-rank slot (8..12)
            uint8 legRank = legUser.rank;
            if (legRank > 0) {
                uint8 bIdx;
                unchecked {
                    bIdx = 7 + legRank;
                }
                _roiDelta[upline][startDay][bIdx] += signedRoi;
                _roiDelta[upline][endDay][bIdx] -= signedRoi;
            }

            leg = upline;
            upline = up.referrer;
            unchecked {
                ++level;
            }
        }
    }

    function _markBit(
        mapping(uint256 => uint256) storage bitmap,
        uint256 wordIdx,
        uint256 bit
    ) internal {
        uint256 cur = bitmap[wordIdx];
        if ((cur & bit) == 0) {
            bitmap[wordIdx] = cur | bit;
        }
    }

    function _claimSinglePosition(
        address account,
        uint256 positionId,
        Position storage pos
    ) internal returns (uint256 roiToClaim, uint256 principalToClaim) {
        (roiToClaim, principalToClaim) = _computePositionClaimable(pos);
        if (roiToClaim == 0 && principalToClaim == 0) {
            return (0, 0);
        }

        User storage u = _users[account];
        if (roiToClaim > 0) {
            pos.roiClaimed += roiToClaim;
            u.totalPlanRoiClaimed += roiToClaim;
        }
        if (principalToClaim > 0) {
            pos.principalWithdrawn = true;
            if (u.activePositionsCount > 0) {
                unchecked {
                    --u.activePositionsCount;
                }
            }
            u.totalPrincipalWithdrawn += principalToClaim;
            totalActivePrincipal -= principalToClaim;
        }

        emit PositionWithdrawn(account, positionId, roiToClaim, principalToClaim);
    }

    function _claimPositionSlice(
        address account,
        uint256 start,
        uint256 end
    ) internal returns (uint256 totalRoi, uint256 totalPrincipal) {
        User storage u = _users[account];
        Position[] storage userPositions = _positions[account];
        uint256 firstActive = u.firstActivePositionIndex;
        bool advancingFirst = (start <= firstActive);

        for (uint256 i = start; i < end; ) {
            Position storage pos = userPositions[i];
            if (!pos.principalWithdrawn) {
                (uint256 r, uint256 p) = _claimSinglePosition(account, i, pos);
                totalRoi += r;
                totalPrincipal += p;
            }
            if (advancingFirst && i >= firstActive) {
                if (pos.principalWithdrawn) {
                    unchecked {
                        ++firstActive;
                    }
                } else {
                    advancingFirst = false;
                }
            }
            unchecked {
                ++i;
            }
        }

        if (firstActive > u.firstActivePositionIndex) {
            u.firstActivePositionIndex = uint32(firstActive);
        }
    }

    function _effectiveScanCursor(
        User storage u,
        uint256 len
    ) internal view returns (uint32 start) {
        start = u.positionScanCursor;
        uint32 firstActive = u.firstActivePositionIndex;
        if (start < firstActive || start >= len) {
            start = firstActive;
        }
    }

    function _claimUserPositionsBounded(
        address account
    ) internal returns (uint256 totalRoi, uint256 totalPrincipal, bool cursorProgressed) {
        User storage u = _users[account];
        uint256 len = _positions[account].length;
        if (u.firstActivePositionIndex >= len) {
            return (0, 0, false);
        }

        uint256 start = _effectiveScanCursor(u, len);
        uint256 end = start + MAX_POSITIONS_PER_TX;
        if (end > len) {
            end = len;
        }

        (totalRoi, totalPrincipal) = _claimPositionSlice(account, start, end);

        uint32 nextCursor = end < len ? uint32(end) : u.firstActivePositionIndex;
        u.positionScanCursor = nextCursor;
        cursorProgressed = (nextCursor != start);
        if (cursorProgressed) {
            emit PositionScanProgressed(account, nextCursor, len);
        }
    }

    function _claimAccruedRewards(
        address account,
        bool includeDailySettled
    ) internal returns (uint256 totalRewards) {
        User storage u = _users[account];
        uint256 depBonus = u.pendingDepositBonus;
        uint256 roiRef = includeDailySettled ? u.pendingRoiReferralReward : 0;
        uint256 booster = u.pendingGrowthBooster;
        uint256 rankRew = includeDailySettled ? u.pendingRankReward : 0;
        totalRewards = depBonus + roiRef + booster + rankRew;

        if (totalRewards > 0) {
            u.pendingDepositBonus = 0;
            u.totalDepositBonusClaimed += depBonus;
            u.pendingGrowthBooster = 0;
            u.totalGrowthBoosterClaimed += booster;
            if (includeDailySettled) {
                u.pendingRoiReferralReward = 0;
                u.totalRoiReferralClaimed += roiRef;
                u.pendingRankReward = 0;
                u.totalRankRewardClaimed += rankRew;
            }
            emit RewardsClaimed(account, depBonus, roiRef, booster, rankRew);
        }
    }

    /**
     * @dev Finalizes withdrawal: credits L1..L20 Growth Booster shares on the 1% fee to uplines'
     *      claimable balances, updates user's activeSelfDeposit & referrer's activeDirectsCount
     *      if principal exited, verifies pool liquidity, and transfers net payout to caller (strict CEI).
     */
    function _finalizeWithdrawal(
        address account,
        uint256 grossAmount,
        uint256 principalReturned,
        uint256 today
    ) internal {
        uint256 fee = (grossAmount * WITHDRAWAL_FEE_BPS) / BPS_DENOMINATOR;
        uint256 netAmount = grossAmount - fee;

        // Credit equal 5% Growth Booster shares of the 1% fee across qualified L1..L20 uplines (20 * 5% = 100% of fee)
        uint256 distributedFee = 0;
        if (fee > 0) {
            uint256 perLevelShare = (fee * GROWTH_BOOSTER_LEVEL_BPS) / BPS_DENOMINATOR;
            if (perLevelShare > 0) {
                address upline = _users[account].referrer;
                for (uint8 level = 1; level <= MAX_REFERRAL_LEVELS && upline != address(0); ) {
                    User storage up = _users[upline];
                    uint8 tier = _levelToTier(level);
                    if (_isTierQualified(up, tier)) {
                        up.pendingGrowthBooster += perLevelShare;
                        up.totalGrowthBoosterEarned += perLevelShare;
                        distributedFee += perLevelShare;
                        emit GrowthBoosterCredited(account, upline, level, perLevelShare);
                    }
                    upline = up.referrer;
                    unchecked {
                        ++level;
                    }
                }
            }
        }

        // Update activeSelfDeposit & $25 Active Direct status if principal was withdrawn
        if (principalReturned > 0) {
            User storage u = _users[account];
            u.activeSelfDeposit -= principalReturned;
            _recordTierMaskChange(account, today);

            if (u.isActiveDirect && u.activeSelfDeposit < ACTIVE_DIRECT_MIN_DEPOSIT) {
                u.isActiveDirect = false;
                address directRef = u.referrer;
                if (directRef != address(0)) {
                    uint32 newActiveDirects = --_users[directRef].activeDirectsCount;
                    _recordTierMaskChange(directRef, today);
                    emit ActiveDirectStatusChanged(account, directRef, false, newActiveDirects);
                }
            }
        }

        totalWithdrawnGross += grossAmount;
        if (distributedFee > 0) {
            totalGrowthBoosterPaid += distributedFee;
        }

        (, uint256 availablePool, ) = _poolLiquidity();
        if (availablePool < netAmount) {
            revert InsufficientPoolLiquidity(netAmount, availablePool);
        }

        // Interactions: transfer net withdrawal to claiming user (zero third-party push transfers to users)
        if (netAmount > 0) {
            _pushTokens(account, _noInline(netAmount));
        }

        emit WithdrawalExecuted(account, grossAmount, netAmount, fee, distributedFee);
    }

    /**
     * @dev Branchless identity preventing Solidity's viaIR `FullInliner` from cloning large shared
     *      settlement/slice routines across callers (keeps runtime bytecode strictly < 24,576B EIP-170).
     *      Every external EVM function call includes a 4-byte selector (`calldatasize() >= 4`), so
     *      `lt(calldatasize(), 4)` is identically `0` with zero conditional branches.
     */
    function _noInline(uint256 v) internal pure returns (uint256 out) {
        assembly ("memory-safe") {
            out := add(v, lt(calldatasize(), 4))
        }
    }

    function _recordTierMaskChange(address account, uint256 today) internal {
        User storage u = _users[account];
        uint8 mask = _computeQualifiedTierMask(u.activeDirectsCount, u.activeSelfDeposit);
        if (mask == u.liveTierMask) return;
        u.liveTierMask = mask;

        uint256 effectDay = today + 1;
        QualSnapshot storage qs = _qualChangeOnDay[account][effectDay];
        qs.hasMaskChange = true;
        qs.tierMask = mask;
        _markBit(_deltaDayBitmap[account], effectDay >> 8, uint256(1) << (effectDay & 255));
        if (effectDay > u.maxScheduledDay) {
            u.maxScheduledDay = uint32(effectDay);
        }
    }

    /**
     * @dev Constant-bounded parent-leg rank handoff (`<= 121` future days, `0` historical days scanned).
     *      Scans `_parentLegBitmap[upline]` once across `[today + 1, maxDay]`; if the count exceeds
     *      `remainingBudget`, defers cleanly to `syncRankUpgrade()` with zero storage mutations.
     */
    function _tryUpgradeRank(
        address upline,
        uint8 computedRank,
        uint256 today,
        uint256 remainingBudget
    ) internal returns (uint256 stepsUsed) {
        User storage up = _users[upline];
        uint8 oldRank = up.rank;
        address parent = up.referrer;
        uint256 effectDay = today + 1;

        if (parent != address(0)) {
            uint256 maxDay = up.parentLegMaxDay;
            if (maxDay >= effectDay) {
                uint256[122] memory daysBuf;
                uint256 d = _nextBitmapDayBounded(_parentLegBitmap[upline], effectDay, maxDay);
                while (d <= maxDay) {
                    if (stepsUsed == remainingBudget || stepsUsed >= 122) {
                        emit RankUpgradeDeferred(upline, oldRank, computedRank);
                        return 0;
                    }
                    daysBuf[stepsUsed] = d;
                    unchecked {
                        ++stepsUsed;
                    }
                    d = _nextBitmapDayBounded(_parentLegBitmap[upline], d + 1, maxDay);
                }

                User storage p = _users[parent];
                if (maxDay > p.maxScheduledDay) {
                    p.maxScheduledDay = uint32(maxDay);
                }
                uint8 newBucket = 7 + computedRank;
                int256 netFutureDelta = 0;

                for (uint256 i = 0; i < stepsUsed; ) {
                    uint256 dayIdx = daysBuf[i];
                    int256 dt = _parentLegRoiDelta[upline][dayIdx];
                    if (dt != 0) {
                        netFutureDelta += dt;
                        if (oldRank > 0) {
                            _roiDelta[parent][dayIdx][7 + oldRank] -= dt;
                        }
                        _roiDelta[parent][dayIdx][newBucket] += dt;
                        _markBit(_deltaDayBitmap[parent], dayIdx >> 8, uint256(1) << (dayIdx & 255));
                    }
                    unchecked {
                        ++i;
                    }
                }

                if (netFutureDelta < 0) {
                    int256 activeHandoff = -netFutureDelta;
                    if (oldRank > 0) {
                        _roiDelta[parent][effectDay][7 + oldRank] -= activeHandoff;
                    }
                    _roiDelta[parent][effectDay][newBucket] += activeHandoff;
                    _markBit(_deltaDayBitmap[parent], effectDay >> 8, uint256(1) << (effectDay & 255));
                }
            }
            if (oldRank == 0) {
                _rankedDirects[parent].push(upline);
            }
        }

        up.rank = computedRank;
        QualSnapshot storage qs = _qualChangeOnDay[upline][effectDay];
        qs.hasRankChange = true;
        qs.rank = computedRank;
        _markBit(_deltaDayBitmap[upline], effectDay >> 8, uint256(1) << (effectDay & 255));
        if (effectDay > up.maxScheduledDay) {
            up.maxScheduledDay = uint32(effectDay);
        }
        emit RankUnlocked(upline, oldRank, computedRank, up.teamCount, up.teamBusiness);
    }

    function _isUserSettled(address account, uint256 targetDay) internal view returns (bool) {
        User storage u = _users[account];
        if (!u.registered || targetDay <= u.lastSettledDay) return true;
        uint256 maxDay = u.maxScheduledDay;
        uint256 nextDay = u.lastSettledDay + 1;
        if (maxDay == 0 || nextDay > maxDay) return true;

        for (uint8 b = 0; b < NUM_BUCKETS; ) {
            if (u.activeRoiBuckets[b] != 0) return false;
            unchecked {
                ++b;
            }
        }

        uint256 limitDay = targetDay < maxDay ? targetDay : maxDay;
        if ((limitDay >> 8) > (nextDay >> 8) + MAX_BITMAP_WORDS_PER_STEP - 1) {
            return false;
        }
        return _nextBitmapDayBounded(_deltaDayBitmap[account], nextDay, limitDay) > limitDay;
    }

    /**
     * @dev Bounded, resumable bit-scanned daily settlement across fixed `NUM_BUCKETS` (13) slots.
     *      Processes at most `maxSteps` scheduled event spans per call (each scanning at most
     *      `MAX_BITMAP_WORDS_PER_STEP` bitmap words) and persists exact cursor state (`lastSettledDay`,
     *      `settledTierMask`, `settledRank`, `activeRoiBuckets`) without marking `account` settled to
     *      `targetDay` until all scheduled events in `[settled + 1, limitDay]` have been processed.
     */
    function _settleUserBounded(
        address account,
        uint256 targetDay,
        uint256 maxSteps
    ) internal returns (bool fullySettled) {
        User storage u = _users[account];
        if (!u.registered) return true;

        uint256 settled = u.lastSettledDay;
        if (targetDay <= settled) return true;

        uint256 maxDay = u.maxScheduledDay;
        uint256 d = settled + 1;
        if (maxDay == 0 || d > maxDay) {
            u.lastSettledDay = targetDay;
            emit SettlementProgressed(account, targetDay, targetDay, true);
            return true;
        }

        uint256 limitDay = targetDay < maxDay ? targetDay : maxDay;
        uint256[NUM_BUCKETS] memory activeBuckets;
        (
            uint256 nextD,
            uint256 accruedRef,
            uint256 accruedRank,
            uint256 packedState
        ) = _runSettlementLoop(account, d, limitDay, maxSteps, activeBuckets);

        for (uint8 b = 0; b < NUM_BUCKETS; ) {
            u.activeRoiBuckets[b] = activeBuckets[b];
            unchecked {
                ++b;
            }
        }
        u.settledTierMask = uint8(packedState);
        u.settledRank = uint8(packedState >> 8);

        fullySettled = (nextD > limitDay);
        uint256 newSettledDay = fullySettled ? targetDay : (nextD - 1);
        u.lastSettledDay = newSettledDay;

        u.pendingRoiReferralReward += accruedRef;
        u.pendingRankReward += accruedRank;

        if ((packedState & 0x10000) != 0) {
            emit BucketUnderflowClamped(account, newSettledDay);
        }
        if (accruedRef > 0 || accruedRank > 0) {
            emit DailyRewardsSettled(account, newSettledDay, accruedRef, accruedRank);
        }
        emit SettlementProgressed(account, newSettledDay, targetDay, fullySettled);
    }

    function _previewDailyRewards(
        address account,
        uint256 targetDay
    ) internal view returns (uint256 totalRef, uint256 totalRank) {
        User storage u = _users[account];
        if (!u.registered) return (0, 0);

        totalRef = u.pendingRoiReferralReward;
        totalRank = u.pendingRankReward;

        uint256 settled = u.lastSettledDay;
        if (targetDay <= settled) return (totalRef, totalRank);

        uint256 maxDay = u.maxScheduledDay;
        uint256 d = settled + 1;
        if (maxDay == 0 || d > maxDay) return (totalRef, totalRank);

        uint256 limitDay = targetDay < maxDay ? targetDay : maxDay;
        uint256[NUM_BUCKETS] memory activeBuckets;
        (, uint256 accruedRef, uint256 accruedRank, ) = _runSettlementLoop(
            account,
            d,
            limitDay,
            _noInline(MAX_PREVIEW_STEPS),
            activeBuckets
        );
        totalRef += accruedRef;
        totalRank += accruedRank;
    }

    function _runSettlementLoop(
        address account,
        uint256 d,
        uint256 limitDay,
        uint256 maxSteps,
        uint256[NUM_BUCKETS] memory activeBuckets
    )
        internal
        view
        returns (
            uint256 nextD,
            uint256 accruedRef,
            uint256 accruedRank,
            uint256 packedState
        )
    {
        User storage u = _users[account];
        for (uint8 b = 0; b < NUM_BUCKETS; ) {
            activeBuckets[b] = u.activeRoiBuckets[b];
            unchecked {
                ++b;
            }
        }

        packedState = uint256(u.settledTierMask) | (uint256(u.settledRank) << 8);
        uint256 steps = 0;

        while (d <= limitDay && steps < maxSteps) {
            uint256 wordIdx = d >> 8;
            uint256 bitMask = uint256(1) << (d & 255);

            if ((_deltaDayBitmap[account][wordIdx] & bitMask) != 0) {
                int256[NUM_BUCKETS] storage delta = _roiDelta[account][d];
                for (uint8 b = 0; b < NUM_BUCKETS; ) {
                    int256 dt = delta[b];
                    if (dt > 0) {
                        activeBuckets[b] += uint256(dt);
                    } else if (dt < 0) {
                        uint256 absDt = uint256(-dt);
                        if (absDt > activeBuckets[b]) {
                            activeBuckets[b] = 0;
                            packedState |= 0x10000;
                        } else {
                            activeBuckets[b] -= absDt;
                        }
                    }
                    unchecked {
                        ++b;
                    }
                }

                QualSnapshot storage qs = _qualChangeOnDay[account][d];
                if (qs.hasMaskChange) {
                    packedState = (packedState & ~uint256(0xFF)) | uint256(qs.tierMask);
                }
                if (qs.hasRankChange) {
                    packedState = (packedState & ~uint256(0xFF00)) | (uint256(qs.rank) << 8);
                }
            }

            (uint256 dailyRef, uint256 dailyRank) = _computeDailyRatesFromTiers(
                activeBuckets,
                uint8(packedState),
                uint8(packedState >> 8)
            );

            uint256 nextBitDay = _nextBitmapDayBounded(_deltaDayBitmap[account], d + 1, limitDay);
            uint256 spanEnd = nextBitDay - 1;
            uint256 spanDays = spanEnd - d + 1;

            accruedRef += dailyRef * spanDays;
            accruedRank += dailyRank * spanDays;

            d = spanEnd + 1;
            unchecked {
                ++steps;
            }
        }
        nextD = d;
    }

    function _computeDailyRatesFromTiers(
        uint256[NUM_BUCKETS] memory activeBuckets,
        uint8 qualifiedTierMask,
        uint8 userRank
    ) internal pure returns (uint256 dailyRef, uint256 dailyRank) {
        uint256 teamTotalRoi = 0;
        for (uint8 t = 0; t < NUM_TIERS; ) {
            uint256 tierRoi = activeBuckets[t];
            if (tierRoi > 0) {
                teamTotalRoi += tierRoi;
                if ((qualifiedTierMask & (uint8(1) << t)) != 0) {
                    dailyRef += (tierRoi * _tierCommissionBps(t)) / BPS_DENOMINATOR;
                }
            }
            unchecked {
                ++t;
            }
        }

        // Rank income requires Rank >= 1 AND all 20 referral levels open (Tier 7: >= $500 self-stake + >= 6 active directs)
        if (userRank > 0 && (qualifiedTierMask & 0x80) != 0 && teamTotalRoi > 0) {
            uint256 userRankBps = _rankRewardBps(userRank);
            uint256 sumRankedLegRoi = 0;
            for (uint8 r = 1; r <= NUM_RANKS; ) {
                sumRankedLegRoi += activeBuckets[7 + r];
                unchecked {
                    ++r;
                }
            }

            if (teamTotalRoi > sumRankedLegRoi) {
                dailyRank = ((teamTotalRoi - sumRankedLegRoi) * userRankBps) / BPS_DENOMINATOR;
            }

            // Rank Differential: earn (userRankBps - legRankBps) only when userRank > legRank; 0 if same or lower
            for (uint8 r = 1; r < userRank; ) {
                uint256 rRoi = activeBuckets[7 + r];
                if (rRoi > 0) {
                    uint256 diffBps = userRankBps - _rankRewardBps(r);
                    dailyRank += (rRoi * diffBps) / BPS_DENOMINATOR;
                }
                unchecked {
                    ++r;
                }
            }
        }
    }

    function _nextBitmapDayBounded(
        mapping(uint256 => uint256) storage bitmap,
        uint256 startSearchDay,
        uint256 maxDayInclusive
    ) internal view returns (uint256) {
        if (startSearchDay > maxDayInclusive) {
            return maxDayInclusive + 1;
        }

        uint256 wordIdx = startSearchDay >> 8;
        uint256 maxWordIdx = maxDayInclusive >> 8;
        uint256 scanCapWord = wordIdx + MAX_BITMAP_WORDS_PER_STEP - 1;
        bool capped = false;
        if (maxWordIdx > scanCapWord) {
            maxWordIdx = scanCapWord;
            capped = true;
        }

        uint256 bitIdx = startSearchDay & 255;
        uint256 word = bitmap[wordIdx] & (~uint256(0) << bitIdx);

        while (wordIdx <= maxWordIdx) {
            if (word != 0) {
                uint256 isolatedLowestBit;
                unchecked {
                    isolatedLowestBit = word & (~word + 1);
                }
                uint256 lsb = Math.log2(isolatedLowestBit);
                uint256 candidateDay = (wordIdx << 8) | lsb;
                if (candidateDay <= maxDayInclusive) {
                    return candidateDay;
                }
                return maxDayInclusive + 1;
            }
            if (wordIdx == maxWordIdx) {
                break;
            }
            unchecked {
                ++wordIdx;
            }
            word = bitmap[wordIdx];
        }

        if (capped) {
            return (maxWordIdx + 1) << 8;
        }
        return maxDayInclusive + 1;
    }

    function _computePositionClaimable(
        Position storage pos
    ) internal view returns (uint256 claimableRoi, uint256 claimablePrincipal) {
        if (pos.principalWithdrawn) {
            return (0, 0);
        }
        (uint16 dailyRateBps, uint16 durationDays, bool isWeeklyRoi) = _getPlan(pos.planId);
        uint256 dailyRoi = (pos.principal * uint256(dailyRateBps)) / BPS_DENOMINATOR;
        uint256 totalPlanRoi = dailyRoi * uint256(durationDays);

        if (block.timestamp >= pos.endTime) {
            // Matured: full remaining ROI + full principal unlocked
            if (totalPlanRoi > pos.roiClaimed) {
                claimableRoi = totalPlanRoi - pos.roiClaimed;
            }
            claimablePrincipal = pos.principal;
        } else if (isWeeklyRoi) {
            // 90-day and 120-day plans: weekly ROI payable every completed 7 days
            uint256 completedWeeks = (block.timestamp - uint256(pos.startTime)) / SECONDS_PER_WEEK;
            if (completedWeeks > 0) {
                uint256 unlockedRoi = dailyRoi * (completedWeeks * 7);
                if (unlockedRoi > totalPlanRoi) {
                    unlockedRoi = totalPlanRoi;
                }
                if (unlockedRoi > pos.roiClaimed) {
                    claimableRoi = unlockedRoi - pos.roiClaimed;
                }
            }
        }
    }

    // =========================================================================
    //                  TIER & LEADERSHIP RANK SPECIFICATION TABLES
    // =========================================================================

    /// @dev Pure zero-SLOAD lookup for Plans 0..3: rates [60,70,80,100] bps, durations [30,60,90,120]d, weekly [F,F,T,T].
    function _getPlan(
        uint8 planId
    ) internal pure returns (uint16 dailyRateBps, uint16 durationDays, bool isWeeklyRoi) {
        dailyRateBps = uint16((uint256(0x6450463C) >> (uint256(planId) * 8)) & 0xFF);
        durationDays = (uint16(planId) + 1) * 30;
        isWeeklyRoi = planId >= 2;
    }

    /**
     * @notice Return immutable parameters (`dailyRateBps`, `durationDays`, `isWeeklyRoi`) for Plan `planId` (`0..3`).
     * @param planId Plan identifier (`0` = 30d, `1` = 60d, `2` = 90d, `3` = 120d).
     */
    function plans(
        uint256 planId
    ) external pure returns (uint16 dailyRateBps, uint16 durationDays, bool isWeeklyRoi) {
        if (planId >= NUM_PLANS) revert InvalidPlanId(uint8(planId));
        return _getPlan(uint8(planId));
    }

    /// @dev Maps level 1..20 -> tier 0..7 (L1=0, L2=1, L3-4=2, L5-6=3, L7-8=4, L9-10=5, L11-15=6, L16-20=7).
    function _levelToTier(uint8 level) internal pure returns (uint8) {
        return uint8((uint256(0x77777666665544332210) >> (uint256(level - 1) * 4)) & 0xF);
    }

    /// @dev Tier 0..7 daily ROI commission in bps: [800, 600, 400, 300, 200, 150, 100, 50].
    function _tierCommissionBps(uint8 tier) internal pure returns (uint256) {
        return (uint256(0x00320064009600C8012C019002580320) >> (uint256(tier) * 16)) & 0xFFFF;
    }

    /// @dev Tier 0..7 qualification: minDirects [1,2,3,3,4,4,5,6], minDeposit [$50,$50,$100,$150,$200,$250,$300,$500].
    function _tierRequirements(
        uint8 tier
    ) internal view returns (uint32 minDirects, uint256 minDeposit) {
        minDirects = uint32((uint256(0x0605040403030201) >> (uint256(tier) * 8)) & 0xFF);
        uint256 usd = (uint256(0x01F4012C00FA00C80096006400320032) >> (uint256(tier) * 16)) & 0xFFFF;
        minDeposit = usd * TOKEN_UNIT;
    }

    function _isTierQualified(User storage u, uint8 tier) internal view returns (bool) {
        return (u.liveTierMask & (uint8(1) << tier)) != 0;
    }

    function _computeQualifiedTierMask(
        uint32 activeDirects,
        uint256 activeDeposit
    ) internal view returns (uint8 mask) {
        for (uint8 t = 0; t < NUM_TIERS; ) {
            (uint32 minDirects, uint256 minDeposit) = _tierRequirements(t);
            if (activeDirects >= minDirects && activeDeposit >= minDeposit) {
                mask |= (uint8(1) << t);
            }
            unchecked {
                ++t;
            }
        }
    }

    /// @dev Rank 1..5 thresholds: teamCount [250,500,1000,2000,4000], business [$100k,$250k,$500k,$1M,$2M].
    function _rankThresholds(
        uint8 rank
    ) internal view returns (uint64 reqTeam, uint256 reqBusiness) {
        uint8 shift = rank - 1;
        reqTeam = uint64(250) << shift;
        uint256 thousands = (uint256(0x07D003E801F400FA0064) >> (uint256(shift) * 16)) & 0xFFFF;
        reqBusiness = thousands * 1_000 * TOKEN_UNIT;
    }

    function _computeRank(uint64 teamCount, uint256 teamBusiness) internal view returns (uint8) {
        for (uint8 r = NUM_RANKS; r >= 1; ) {
            (uint64 reqTeam, uint256 reqBus) = _rankThresholds(r);
            if (teamCount >= reqTeam && teamBusiness >= reqBus) return r;
            unchecked {
                --r;
            }
        }
        return 0;
    }

    function _rankRewardBps(uint8 rank) internal pure returns (uint256) {
        return rank <= NUM_RANKS ? uint256(rank) * 200 : 0;
    }

    function _tryGetDecimals(address token) internal view returns (uint8) {
        (bool success, bytes memory data) = token.staticcall(
            abi.encodeWithSelector(IERC20Metadata.decimals.selector)
        );
        if (success && data.length >= 32) {
            return abi.decode(data, (uint8));
        }
        return 18;
    }

    // =========================================================================
    //                             VIEW FUNCTIONS
    // =========================================================================

    /**
     * @notice Return the elapsed number of full 24-hour protocol days since `launchTime`.
     * @return Elapsed protocol day index (`0` on launch day).
     */
    function currentDay() public view returns (uint256) {
        return (block.timestamp - launchTime) / SECONDS_PER_DAY;
    }

    /**
     * @notice Return complete account metrics, team statistics, and live unsettled rewards for `account`.
     * @param account Wallet address to query.
     * @return summary Aggregated profile, qualification, pending rewards, and historical claim totals.
     */
    function getUserSummary(address account) external view returns (UserSummary memory summary) {
        User storage u = _users[account];
        (uint256 liveRef, uint256 liveRank) = _previewDailyRewards(account, _noInline(currentDay()));

        summary = UserSummary({
            referrer: u.referrer,
            registered: u.registered,
            isActiveDirect: u.isActiveDirect,
            rank: u.rank,
            activeDirectsCount: u.activeDirectsCount,
            totalDirectsCount: u.totalDirectsCount,
            teamCount: u.teamCount,
            activeSelfDeposit: u.activeSelfDeposit,
            totalSelfDeposited: u.totalSelfDeposited,
            teamBusiness: u.teamBusiness,
            pendingDepositBonus: u.pendingDepositBonus,
            pendingRoiReferralReward: liveRef,
            pendingGrowthBooster: u.pendingGrowthBooster,
            pendingRankReward: liveRank,
            totalDepositBonusEarned: u.totalDepositBonusEarned,
            totalRoiReferralClaimed: u.totalRoiReferralClaimed,
            totalGrowthBoosterEarned: u.totalGrowthBoosterEarned,
            totalRankRewardClaimed: u.totalRankRewardClaimed,
            totalPlanRoiClaimed: u.totalPlanRoiClaimed,
            totalPrincipalWithdrawn: u.totalPrincipalWithdrawn,
            positionsCount: _positions[account].length
        });
    }

    /**
     * @notice Return the full list of staking positions created by `account`.
     * @param account Wallet address to query.
     * @return page Array of `Position` records ordered chronologically by creation.
     */
    function getUserPositions(address account) external view returns (Position[] memory page) {
        (page, ) = _getUserPositionsSlice(account, _noInline(0), _positions[account].length);
    }

    /**
     * @notice Return a paginated slice of staking positions for `account`.
     * @param account Wallet address to query.
     * @param offset  Zero-based starting position index.
     * @param limit   Maximum number of positions to return.
     * @return page   Slice of `Position` structs.
     * @return total  Total number of positions owned by `account`.
     */
    function getUserPositionsPaginated(
        address account,
        uint256 offset,
        uint256 limit
    ) external view returns (Position[] memory page, uint256 total) {
        return _getUserPositionsSlice(account, offset, limit);
    }

    function _sliceSize(uint256 total, uint256 offset, uint256 limit) internal pure returns (uint256) {
        if (offset >= total || limit == 0) return 0;
        uint256 rem = total - offset;
        return limit < rem ? limit : rem;
    }

    function _getUserPositionsSlice(
        address account,
        uint256 offset,
        uint256 limit
    ) internal view returns (Position[] memory page, uint256 total) {
        Position[] storage all = _positions[account];
        total = all.length;
        uint256 size = _sliceSize(total, offset, limit);
        page = new Position[](size);
        for (uint256 i = 0; i < size; ) {
            page[i] = all[offset + i];
            unchecked {
                ++i;
            }
        }
    }

    /**
     * @notice Return real-time liquidity and principal metrics for the protocol reserve pool.
     * @return rawPoolBalance         Total `paymentToken` balance held by the contract.
     * @return availablePoolLiquidity Unencumbered pool balance available for user claims.
     * @return reservedEscrow         Balance segregated for unclaimed fallback escrow entries.
     * @return activePrincipal        Aggregate principal across all currently active positions.
     */
    function getProtocolHealth()
        external
        view
        returns (
            uint256 rawPoolBalance,
            uint256 availablePoolLiquidity,
            uint256 reservedEscrow,
            uint256 activePrincipal
        )
    {
        (rawPoolBalance, availablePoolLiquidity, reservedEscrow) = _poolLiquidity();
        activePrincipal = totalActivePrincipal;
    }

    function _poolLiquidity()
        internal
        view
        returns (uint256 rawPoolBalance, uint256 availablePoolLiquidity, uint256 reservedEscrow)
    {
        rawPoolBalance = paymentToken.balanceOf(address(this));
        reservedEscrow = totalEscrowedBalances;
        availablePoolLiquidity = rawPoolBalance > reservedEscrow
            ? rawPoolBalance - reservedEscrow
            : 0;
    }

    /**
     * @notice Preview currently unlocked ROI and matured principal for a specific position.
     * @param account    Owner of the staking position.
     * @param positionId Index of the position in `account`'s position list.
     * @return claimableRoi       Unlocked ROI currently available to claim (gross).
     * @return claimablePrincipal Matured principal currently available to withdraw (gross).
     */
    function previewPositionClaimable(
        address account,
        uint256 positionId
    ) external view returns (uint256 claimableRoi, uint256 claimablePrincipal) {
        if (positionId >= _positions[account].length) revert PositionNotFound(positionId);
        return _computePositionClaimable(_positions[account][positionId]);
    }

    /**
     * @notice Preview total claimable 20-level daily ROI referral and leadership rank rewards for `account`.
     * @param account Wallet address to query.
     * @return claimableRoiReferral Total settled + unsettled daily ROI referral rewards (gross).
     * @return claimableRankReward  Total settled + unsettled leadership rank rewards (gross).
     */
    function previewDailyRewards(
        address account
    ) external view returns (uint256 claimableRoiReferral, uint256 claimableRankReward) {
        return _previewDailyRewards(account, _noInline(currentDay()));
    }

    /**
     * @notice Inspect persistent settlement & position pagination cursors for `account`.
     * @param account Wallet address to inspect.
     * @return fullySettled       True if all scheduled daily reward events through `targetDay` are settled.
     * @return lastSettledDay     Last protocol day fully processed for `account`.
     * @return targetDay          Current protocol day (`currentDay()`).
     * @return maxScheduledDay    Latest day with a scheduled ROI or qualification event for `account`.
     * @return positionScanCursor Next position index to be scanned by `withdrawAllPositions()`.
     * @return totalPositions     Total staking positions ever opened by `account`.
     * @return pendingRankUpgrade True if `account` has crossed a rank threshold awaiting `syncRankUpgrade()`.
     */
    function getSettlementStatus(
        address account
    )
        external
        view
        returns (
            bool fullySettled,
            uint256 lastSettledDay,
            uint256 targetDay,
            uint256 maxScheduledDay,
            uint32 positionScanCursor,
            uint256 totalPositions,
            bool pendingRankUpgrade
        )
    {
        User storage u = _users[account];
        targetDay = currentDay();
        fullySettled = _isUserSettled(account, _noInline(targetDay));
        lastSettledDay = u.lastSettledDay;
        maxScheduledDay = u.maxScheduledDay;
        totalPositions = _positions[account].length;
        positionScanCursor = _effectiveScanCursor(u, totalPositions);
        pendingRankUpgrade = u.registered && (_computeRank(u.teamCount, u.teamBusiness) > u.rank);
    }

    /**
     * @notice Preview a bounded breakdown of claimable income streams, the 1% Growth Booster fee,
     *         and 99% net payout for `account` (scans up to `MAX_POSITIONS_PER_TX` positions and
     *         `MAX_PREVIEW_STEPS` unsettled daily spans).
     * @param account Wallet address to query.
     * @return preview Itemized gross amounts, Growth Booster fee, and net payout.
     */
    function previewTotalClaimable(
        address account
    ) external view returns (ClaimPreview memory preview) {
        User storage u = _users[account];
        Position[] storage userPositions = _positions[account];
        uint256 len = userPositions.length;
        uint256 start = _effectiveScanCursor(u, len);
        uint256 end = start + MAX_POSITIONS_PER_TX;
        if (end > len) end = len;
        for (uint256 i = start; i < end; ) {
            (uint256 r, uint256 p) = _computePositionClaimable(userPositions[i]);
            preview.positionsRoi += r;
            preview.positionsPrincipal += p;
            unchecked {
                ++i;
            }
        }

        preview.depositBonus = u.pendingDepositBonus;
        preview.growthBooster = u.pendingGrowthBooster;
        (preview.dailyRoiReferral, preview.dailyRankReward) = _previewDailyRewards(
            account,
            _noInline(currentDay())
        );

        preview.grossTotal =
            preview.positionsRoi +
            preview.positionsPrincipal +
            preview.depositBonus +
            preview.dailyRoiReferral +
            preview.growthBooster +
            preview.dailyRankReward;

        preview.growthBoosterFee = (preview.grossTotal * WITHDRAWAL_FEE_BPS) / BPS_DENOMINATOR;
        preview.netPayout = preview.grossTotal - preview.growthBoosterFee;
    }

    /**
     * @notice Return the commission rate and qualification requirements for referral `level` (`1..20`).
     * @param level Referral depth (`1` to `20`).
     * @return commissionBps    Daily ROI referral rate in basis points (`800` = `8.0%` down to `50` = `0.5%`).
     * @return minActiveDirects Minimum active directs (`>= $25` stake each) required.
     * @return minActiveDeposit Minimum active self-stake required in `paymentToken` units.
     */
    function getLevelConfig(
        uint8 level
    )
        external
        view
        returns (uint256 commissionBps, uint32 minActiveDirects, uint256 minActiveDeposit)
    {
        if (level == 0 || level > MAX_REFERRAL_LEVELS) revert InvalidLevel(level);
        uint8 tier = _levelToTier(level);
        commissionBps = _tierCommissionBps(tier);
        (minActiveDirects, minActiveDeposit) = _tierRequirements(tier);
    }

    /**
     * @notice Return qualification thresholds and daily team ROI reward rate for Cosmic Leadership `rank` (`1..5`).
     * @param rank Leadership rank index (`1` = Nebula, `2` = Star, `3` = Supergiant, `4` = Supernova, `5` = Black Hole).
     * @return requiredTeamCount    Minimum qualified (`>= $25`) team members across L1-L20.
     * @return requiredTeamBusiness Minimum cumulative team stake volume across L1-L20.
     * @return roiRewardBps         Daily team ROI reward rate in basis points (`200` = `2%` up to `1000` = `10%`).
     */
    function getRankConfig(
        uint8 rank
    )
        external
        view
        returns (uint64 requiredTeamCount, uint256 requiredTeamBusiness, uint256 roiRewardBps)
    {
        if (rank == 0 || rank > NUM_RANKS) revert InvalidRank(rank);
        (requiredTeamCount, requiredTeamBusiness) = _rankThresholds(rank);
        roiRewardBps = _rankRewardBps(rank);
    }

    /**
     * @notice Return all direct (L1) referrals of `account` that have achieved Rank 1 or higher,
     *         along with the active Rank Differential rate earned by `account` on each leg.
     * @dev Convenience wrapper; use `getRankedLegsPaginated()` for accounts with large direct trees.
     * @param account Leader wallet address to query.
     * @return legs Array of `RankedLegInfo` entries.
     */
    function getRankedLegs(address account) external view returns (RankedLegInfo[] memory legs) {
        (legs, ) = _getRankedLegsSlice(account, _noInline(0), _rankedDirects[account].length);
    }

    /**
     * @notice Return a paginated slice of ranked direct (L1) legs for `account`.
     * @param account Leader wallet address to query.
     * @param offset  Zero-based starting index.
     * @param limit   Maximum number of ranked legs to return.
     * @return page   Slice of `RankedLegInfo` entries.
     * @return total  Total number of ranked direct legs under `account`.
     */
    function getRankedLegsPaginated(
        address account,
        uint256 offset,
        uint256 limit
    ) external view returns (RankedLegInfo[] memory page, uint256 total) {
        return _getRankedLegsSlice(account, offset, limit);
    }

    function _getRankedLegsSlice(
        address account,
        uint256 offset,
        uint256 limit
    ) internal view returns (RankedLegInfo[] memory page, uint256 total) {
        address[] storage raw = _rankedDirects[account];
        total = raw.length;
        uint256 size = _sliceSize(total, offset, limit);
        page = new RankedLegInfo[](size);

        User storage u = _users[account];
        uint8 uRank = u.rank;
        uint256 uBps = _isTierQualified(u, NUM_TIERS - 1) ? _rankRewardBps(uRank) : 0;

        for (uint256 i = 0; i < size; ) {
            address legAddr = raw[offset + i];
            User storage lg = _users[legAddr];
            uint8 lRank = lg.rank;
            uint256 lBps = _rankRewardBps(lRank);
            uint256 diff = uBps > lBps ? uBps - lBps : 0;
            page[i] = RankedLegInfo({
                leg: legAddr,
                legRank: lRank,
                legTeamCount: lg.teamCount,
                legTeamBusiness: lg.teamBusiness,
                differentialBps: diff
            });
            unchecked {
                ++i;
            }
        }
    }

    /**
     * @notice Return a paginated list of direct (L1) partners referred by `account`.
     * @param account Referrer wallet address to query.
     * @param offset  Zero-based starting index.
     * @param limit   Maximum number of partner records to return.
     * @return page   Slice of `DirectMemberInfo` records.
     * @return total  Total direct referrals registered under `account`.
     */
    function getDirectReferralsPaginated(
        address account,
        uint256 offset,
        uint256 limit
    ) external view returns (DirectMemberInfo[] memory page, uint256 total) {
        address[] storage all = _directReferrals[account];
        total = all.length;
        uint256 size = _sliceSize(total, offset, limit);
        page = new DirectMemberInfo[](size);

        for (uint256 i = 0; i < size; ) {
            address mAddr = all[offset + i];
            User storage m = _users[mAddr];
            page[i] = DirectMemberInfo({
                member: mAddr,
                username: usernames[mAddr],
                isActiveDirect: m.isActiveDirect,
                rank: m.rank,
                activeDirectsCount: m.activeDirectsCount,
                totalDirectsCount: m.totalDirectsCount,
                teamCount: m.teamCount,
                activeSelfDeposit: m.activeSelfDeposit,
                totalSelfDeposited: m.totalSelfDeposited,
                teamBusiness: m.teamBusiness
            });
            unchecked {
                ++i;
            }
        }
    }

    /**
     * @notice Return permanent per-level (`L1..L20`) member counts and cumulative deposit volume for `account`.
     * @param account Wallet address to query.
     * @return totalMembersByLevel     Registered members on each level (`index 0` = L1 .. `index 19` = L20).
     * @return qualifiedMembersByLevel Members with `>= $25` stake milestone on each level.
     * @return businessByLevel         Cumulative `paymentToken` stake volume on each level.
     */
    function getTeamLevelsBreakdown(
        address account
    )
        external
        view
        returns (
            uint32[MAX_REFERRAL_LEVELS] memory totalMembersByLevel,
            uint32[MAX_REFERRAL_LEVELS] memory qualifiedMembersByLevel,
            uint256[MAX_REFERRAL_LEVELS] memory businessByLevel
        )
    {
        return (
            _levelTotalMembers[account],
            _levelQualMembers[account],
            _levelBusiness[account]
        );
    }

    /**
     * @notice Check whether `account` currently meets the qualification requirements for referral `level` (`1..20`).
     * @param account Wallet address to query.
     * @param level   Referral level (`1` to `20`).
     * @return True if `account` currently unlocks daily ROI referral and Growth Booster rewards on `level`.
     */
    function isQualifiedForLevel(address account, uint8 level) external view returns (bool) {
        if (level == 0 || level > MAX_REFERRAL_LEVELS) return false;
        return _isTierQualified(_users[account], _levelToTier(level));
    }

    /**
     * @notice Return a bitmask of unlocked referral levels (`1..20`) for `account` (`bit L == 1` when Level `L` is unlocked).
     * @param account Wallet address to query.
     * @return levelMask Bitmask representing currently unlocked levels (`bits 1..20`).
     */
    function getQualifiedLevelsMask(address account) external view returns (uint32 levelMask) {
        uint8 tm = _users[account].liveTierMask;
        for (uint8 lvl = 1; lvl <= MAX_REFERRAL_LEVELS; ) {
            if ((tm & (uint8(1) << _levelToTier(lvl))) != 0) {
                levelMask |= (uint32(1) << lvl);
            }
            unchecked {
                ++lvl;
            }
        }
    }

    /**
     * @notice Resolve a vanity referral username (case-insensitive) to its owner's wallet address.
     * @param rawUsername Referral handle to resolve.
     * @return Registered owner wallet address, or `address(0)` if available or invalid.
     */
    function resolveUsername(string calldata rawUsername) external view returns (address) {
        (bool ok, bytes memory norm) = _tryNormalizeUsername(bytes(rawUsername));
        return ok ? _usernameOwner[keccak256(norm)] : address(0);
    }

    function _tryNormalizeUsername(
        bytes calldata raw
    ) internal pure returns (bool ok, bytes memory out) {
        uint256 len = raw.length;
        if (len < 3 || len > 20) return (false, out);
        if (raw[0] == "0" && (raw[1] == "x" || raw[1] == "X")) return (false, out);

        out = new bytes(len);
        for (uint256 i = 0; i < len; ) {
            bytes1 c = raw[i];
            if (c >= 0x41 && c <= 0x5A) {
                c = bytes1(uint8(c) + 32);
            }
            bool isSep = (c == 0x5F || c == 0x2D);
            if (!((c >= 0x61 && c <= 0x7A) || (c >= 0x30 && c <= 0x39) || (isSep && i > 0 && i < len - 1))) {
                return (false, out);
            }
            out[i] = c;
            unchecked {
                ++i;
            }
        }
        return (true, out);
    }
}
