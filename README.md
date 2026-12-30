<div align="center">

# Gain Protocol

**Fixed-term USDT positions on BNB Smart Chain**

[![Network](https://img.shields.io/badge/BNB_Smart_Chain-56-F3BA2F?style=flat-square)](https://bscscan.com/address/0xA884EA17aa5E74888253cC1E9F402Ac814F8bf29)
[![Solidity](https://img.shields.io/badge/Solidity-0.8.24-5263D8?style=flat-square&logo=solidity)](./GainProtocol.sol)
[![OpenZeppelin](https://img.shields.io/badge/OpenZeppelin-5.x-4E5EE4?style=flat-square)](https://docs.openzeppelin.com/contracts/5.x/)
[![License](https://img.shields.io/badge/License-MIT-139C80?style=flat-square)](https://opensource.org/license/mit)

[![Launch app](https://img.shields.io/badge/Launch_app-F3BA2F?style=for-the-badge)](https://gainprotocol.app/#earn)
[![Website](https://img.shields.io/badge/Website-293455?style=for-the-badge)](https://gainprotocol.app/)
[![Source code](https://img.shields.io/badge/Source_code-293455?style=for-the-badge&logo=github)](./GainProtocol.sol)
[![Whitepaper](https://img.shields.io/badge/Whitepaper-293455?style=for-the-badge)](https://gainprotocol.app/#docs)

</div>

Gain Protocol records each USDT deposit as a separate position with its own start time, reward schedule, and maturity date. A single immutable smart contract tracks live deposits, registered users, and referral and leadership rank rewards directly on BNB Smart Chain.

[How it works](#how-it-works) · [Plans](#position-plans) · [Referral network](#referral-network) · [Leadership ranks](#leadership-ranks) · [Claims](#claims-and-settlement) · [On-chain metrics](#on-chain-protocol-metrics)

## How it works

1. **Connect a wallet** on BNB Smart Chain. The contract uses BEP-20 USDT for deposits and withdrawals. BNB powers network transactions.
2. **Choose a referrer** on your first deposit. The app accepts a registered wallet address or a username that resolves to one. The contract permanently links your wallet to that referrer.
3. **Open a position.** Choose a term, approve the contract to transfer USDT, then confirm the deposit. Each deposit can be **1–100,000 USDT**. A wallet can have up to **200 active positions**.
4. **Track unlocks.** Each position keeps its own principal, start time, maturity, and claimed rewards. A new deposit opens another position without restarting any existing one.
5. **Claim rewards and principal.** Unlocked position rewards, referral credits, and leadership rank rewards accrue to your on-chain balance and can be claimed directly to your wallet.

## Audit & contract verification

<div align="center">

[![HazeCrypto audit](https://img.shields.io/badge/HazeCrypto_audit-087F70?style=for-the-badge)](https://hazecrypto.net/audit/GainProtocol)
[![SolidityScan automated scan](https://img.shields.io/badge/SolidityScan_QuickScan-087F70?style=for-the-badge)](https://solidityscan.com/quickscan/0xA884EA17aa5E74888253cC1E9F402Ac814F8bf29/bscscan/mainnet)
[![Security overview](https://img.shields.io/badge/Security_overview-087F70?style=for-the-badge)](https://gainprotocol.app/#audit)

[![BscScan source](https://img.shields.io/badge/BscScan_source-293455?style=for-the-badge)](https://bscscan.com/address/0xA884EA17aa5E74888253cC1E9F402Ac814F8bf29#code)
[![Read contract](https://img.shields.io/badge/Read_contract-293455?style=for-the-badge)](https://bscscan.com/address/0xA884EA17aa5E74888253cC1E9F402Ac814F8bf29#readContract)
[![Deployment](https://img.shields.io/badge/Deployment-293455?style=for-the-badge)](https://bscscan.com/tx/0x2e839d30f5bc88fa0ccf8d4f0ae8516a4fd1c43992525c19bed0275e645a3d2f)
[![BscScan guide](https://img.shields.io/badge/BscScan_guide-293455?style=for-the-badge)](https://gainprotocol.app/bscscan-guide.html)

</div>

## Community & support

<div align="center">

[![Telegram community](https://img.shields.io/badge/Telegram_community-087AB5?style=for-the-badge&logo=telegram&logoColor=white)](https://t.me/gainprotocolai)
[![Telegram bot](https://img.shields.io/badge/Telegram_bot-087AB5?style=for-the-badge&logo=telegram&logoColor=white)](https://t.me/gainprotocolbot)
[![Support](https://img.shields.io/badge/Support-087AB5?style=for-the-badge&logo=telegram&logoColor=white)](https://t.me/williamsmithgain)

[![X](https://img.shields.io/badge/GainProtocolBSC-171923?style=for-the-badge&logo=x&logoColor=white)](https://x.com/GainProtocolBSC)
[![YouTube](https://img.shields.io/badge/YouTube-C51F36?style=for-the-badge&logo=youtube&logoColor=white)](https://www.youtube.com/@GainProtocol-l5e)
[![Instagram](https://img.shields.io/badge/Instagram-A93082?style=for-the-badge&logo=instagram&logoColor=white)](https://www.instagram.com/gainprotocolusdt)

</div>

## Mainnet

| Resource | BNB Smart Chain · `56` |
| :--- | :--- |
| Gain Protocol | [`0xA884EA17aa5E74888253cC1E9F402Ac814F8bf29`](https://bscscan.com/address/0xA884EA17aa5E74888253cC1E9F402Ac814F8bf29#code) |
| USDT · 18 decimals | [`0x55d398326f99059fF775485246999027B3197955`](https://bscscan.com/token/0x55d398326f99059fF775485246999027B3197955) |
| First block | [139,443,882](https://bscscan.com/block/139443882) · 15 December 2026 |

The contract runs directly on BNB Smart Chain mainnet. Its constructor sets the payment token and transfers ownership to the zero address. The plan schedules, referral thresholds, and rank rules are defined in the Solidity source.

## Position plans

Choose a plan when opening a position. The plan determines when rewards unlock. Principal unlocks at maturity for all four plans.

| Plan ID | Term | Daily rate | Scheduled reward over term | Reward unlocks |
| :---: | ---: | ---: | ---: | :--- |
| `0` | 30 days | 0.6% | 18% | At maturity |
| `1` | 60 days | 0.7% | 42% | At maturity |
| `2` | 90 days | 0.8% | 72% | Every 7 days, then 6 days at maturity |
| `3` | 120 days | 1.0% | 120% | Every 7 days, then 1 day at maturity |

The contract multiplies the original principal by the daily rate. Rewards do not compound. The term percentages describe scheduled gross rewards, separate from principal.

**Example · 1,000 USDT for 90 days.** The daily amount is 8 USDT. Each completed week unlocks 56 USDT. By day 84, twelve weeks account for 672 USDT. On day 90, the final 48 USDT unlocks alongside the 1,000 USDT principal. Previously claimed rewards are subtracted when calculating the remaining balance.

Use `getUserPositionsPaginated` to list a wallet’s positions, then call `previewPositionClaimable` with the wallet and position ID to read unlocked rewards and principal separately. `withdrawPosition` claims one position; `withdrawPositionsRange` processes a batch.

## Referral network

The network follows the referrer recorded for each wallet. If Alice refers Ben and Ben refers Chen, Ben is **level 1** for Alice and Chen is **level 2**. For Ben, Chen is level 1. Each deposit updates up to 20 referrers above the depositor.

Registered wallets can set a unique username with `registerUsername`. Use 3–20 letters or digits, with hyphens or underscores allowed inside the name. Names are case-insensitive and cannot start with `0x`. Changing a username leaves the referral relationship intact.

### Unlocking levels

Two numbers determine which levels are open: your **active principal** and your **active directs**. Active principal is the sum of position principal you have not withdrawn. A direct referral counts as active while their own active principal totals at least **25 USDT** across positions.

| Referral levels | Active directs required | Your active principal | Share of daily position rewards |
| :--- | ---: | ---: | ---: |
| 1 | 1 | 50 USDT | 8% |
| 2 | 2 | 50 USDT | 6% |
| 3–4 | 3 | 100 USDT | 4% |
| 5–6 | 3 | 150 USDT | 3% |
| 7–8 | 4 | 200 USDT | 2% |
| 9–10 | 4 | 250 USDT | 1.5% |
| 11–15 | 5 | 300 USDT | 1% |
| 16–20 | 6 | 500 USDT | 0.5% |

Both thresholds must be met. For example, 150 USDT of active principal and three active directs open levels 1–6. If one direct drops below 25 USDT, only levels 1–2 remain open. The live qualification changes immediately; daily accounting uses the new status from the next protocol day.

### Three types of referral credit

| Credit | When it is recorded | How it is calculated |
| :--- | :--- | :--- |
| Deposit bonus | On first and repeat deposits | Each qualified referrer at levels 1–5 receives a credit of 1% of the deposit, capped at 50 USDT per level per deposit. |
| Daily referral reward | Starting the protocol day after a deposit, for the plan term | The percentage in the table applies to the daily position rewards at the corresponding levels, not to deposited principal. |
| Growth Booster | When a network member makes a qualifying withdrawal | Each qualified referrer at levels 1–20 receives an equal share of the allocation for that withdrawal. |

**Example · level 2.** If Chen opens the 1,000 USDT position above and Alice qualifies at level 2, the deposit credits Alice with 10 USDT. For each eligible day, Chen’s scheduled 8 USDT contributes `8 × 6% = 0.48 USDT` to Alice’s daily referral reward.

## Leadership ranks

The contract tracks two cumulative milestones across levels 1–20. **Qualified team members** counts each wallet once, the first time its active principal reaches 25 USDT. **Team volume** adds every deposit, including repeat deposits. Both milestones must reach the thresholds in the same row.

| Rank | Name | Qualified team members | Team volume (USDT) | Base rank rate |
| :---: | :--- | ---: | ---: | ---: |
| 1 | Nebula | 250 | 100,000 | 2% |
| 2 | Star | 500 | 250,000 | 4% |
| 3 | Supergiant | 1,000 | 500,000 | 6% |
| 4 | Supernova | 2,000 | 1,000,000 | 8% |
| 5 | Black Hole | 4,000 | 2,000,000 | 10% |

**Rank and daily eligibility are separate.** Once counted, a team member stays in the cumulative count even if they stop being an active direct. The achieved rank stays in place, but daily rank credits require all 20 levels to be open: at least 500 USDT in active principal and six active directs.

### How the rank differential works

Each direct referral and the network below them form a **branch**. For each branch, the contract subtracts the direct referral’s rank rate from yours, with a minimum of zero. It applies the difference to that branch’s scheduled daily position rewards within your 20 levels.

For a **Supernova** account with all levels open, here is how three branches contribute on the same day:

| Direct referral’s rank | Branch daily rewards | Applicable rate | Daily rank credit |
| :--- | ---: | ---: | ---: |
| Unranked | 100 USDT | 8% | 8 USDT |
| Supergiant | 100 USDT | 8% − 6% = 2% | 2 USDT |
| Supernova or Black Hole | 100 USDT | 0% | 0 USDT |
| **Total** | **300 USDT** | | **10 USDT** |

## Claims and settlement

Position unlocks follow elapsed time from each deposit. Network accounting follows **protocol days**, measured in 24-hour periods from the contract’s launch. This is why a weekly position can contribute to daily referral calculations before its first weekly unlock.

| Action | Contract method |
| :--- | :--- |
| Preview a wallet’s balances and claimable amounts | `getUserSummary`, `previewTotalClaimable` |
| Check referral qualification and team volume | `getLevelConfig`, `getQualifiedLevelsMask`, `getTeamLevelsBreakdown` |
| Inspect rank thresholds and branch rates | `getRankConfig`, `getRankedLegsPaginated` |
| Check or advance daily accounting | `getSettlementStatus`, `settleDailyRewards` |
| Complete a deferred rank upgrade | `syncRankUpgrade` |
| Claim network credits separately | `withdrawDailyRewards` |
| Claim position unlocks and network credits together | `withdrawAll` |

The contract processes daily accounting in batches, saving progress between calls. Deposit bonuses and Growth Booster credits are available immediately. Daily referral and rank credits become claimable once settlement catches up. A combined claim scans up to **50 positions** per transaction and resumes from the saved position on the next call.

## App & learning resources

<div align="center">

[![Positions](https://img.shields.io/badge/Positions-293455?style=for-the-badge)](https://gainprotocol.app/#positions)
[![Withdraw](https://img.shields.io/badge/Withdraw-293455?style=for-the-badge)](https://gainprotocol.app/#withdraw)
[![Calculator](https://img.shields.io/badge/Calculator-293455?style=for-the-badge)](https://gainprotocol.app/#calculator)
[![Referrals](https://img.shields.io/badge/Referrals-293455?style=for-the-badge)](https://gainprotocol.app/#referrals)
[![Ranks](https://img.shields.io/badge/Ranks-293455?style=for-the-badge)](https://gainprotocol.app/#ranks)

[![Blog and guides](https://img.shields.io/badge/Blog_and_guides-5145AD?style=for-the-badge)](https://blog.gainprotocol.app/)
[![FAQ](https://img.shields.io/badge/FAQ-5145AD?style=for-the-badge)](https://gainprotocol.app/#faq)
[![Business plan](https://img.shields.io/badge/Business_plan-5145AD?style=for-the-badge)](https://gainprotocol.app/plan.html)
[![Pitch deck](https://img.shields.io/badge/Pitch_deck-5145AD?style=for-the-badge)](https://gainprotocol.app/deck.html)

[![Plan PDF](https://img.shields.io/badge/Plan_PDF-5145AD?style=for-the-badge)](https://gainprotocol.app/Gain-Protocol-Plan.pdf)
[![Slides PDF](https://img.shields.io/badge/Slides_PDF-5145AD?style=for-the-badge)](https://gainprotocol.app/Gain-Protocol-Deck-16x9.pdf)

</div>

## On-chain protocol metrics

Gain Protocol exposes real-time protocol growth metrics directly through public view functions on BNB Smart Chain:

| Metric | View function | Description |
| :--- | :--- | :--- |
| **Total Deposited** | `totalValueDeposited()` | Cumulative USDT deposited across all positions since launch |
| **Total Live Deposits** | `totalActivePrincipal()` | Active USDT currently staked across open positions |
| **Total Users** | `totalUsers()` | Total registered member wallets in the network |

```js
// ethers v6 · pool is a read-only GainProtocol contract instance
const [totalDeposited, liveDeposits, totalUsers] = await Promise.all([
  pool.totalValueDeposited(),
  pool.totalActivePrincipal(),
  pool.totalUsers(),
])

console.log(`Total Deposited: ${ethers.formatUnits(totalDeposited, 18)} USDT`)
console.log(`Total Live Deposits: ${ethers.formatUnits(liveDeposits, 18)} USDT`)
console.log(`Total Users: ${totalUsers.toString()}`)
```

## Build settings

Compile [`GainProtocol.sol`](./GainProtocol.sol) with Solidity **0.8.24** and OpenZeppelin Contracts **5.6.1**. Enable the optimizer with **200 runs**, set `viaIR` to `true`, and target the **Paris** EVM.