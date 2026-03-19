# EcoSortie

**Transparent Prioritization of Environmental Projects and Collective Impact-Assessment Governance**

EcoSortie is a Stacks smart contract that enables communities to submit, prioritize, fund, and evaluate environmental projects entirely on-chain. Stake-weighted voting determines which projects move forward, a multi-dimensional impact-assessment system measures real-world outcomes, and a token-holder governance layer lets participants tune every protocol parameter without requiring a contract upgrade.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Architecture](#architecture)
  - [Project Lifecycle](#project-lifecycle)
  - [Staking Model](#staking-model)
  - [Impact Assessments](#impact-assessments)
  - [Governance](#governance)
  - [Treasury](#treasury)
- [Contract Reference](#contract-reference)
  - [Constants](#constants)
  - [Data Variables](#data-variables)
  - [Public Functions](#public-functions)
  - [Read-Only Functions](#read-only-functions)
  - [Error Codes](#error-codes)
- [Installation](#installation)
- [Running Tests](#running-tests)
- [Deployment](#deployment)
- [Protocol Parameters](#protocol-parameters)
- [Security Considerations](#security-considerations)
- [License](#license)

---

## Overview

EcoSortie solves a core coordination problem in environmental funding: how does a decentralized community decide which projects deserve resources and whether those projects actually delivered their promised impact? The contract achieves this through three interlocking mechanisms:

1. **Stake-weighted voting** — participants lock STX to submit projects and cast votes, aligning incentives with skin-in-the-game.
2. **Impact assessments** — independent assessors submit multi-dimensional evaluations covering CO2 reduction, biodiversity, and community benefit; the community endorses or challenges each assessment within a fixed window.
3. **On-chain governance** — any sufficiently staked participant can propose changes to protocol parameters, which take effect automatically once quorum and majority thresholds are met.

---

## Features

- Submit environmental projects with on-chain metadata and an escrow stake that is returned on success or forfeited to the treasury on failure.
- Stake STX to gain voting rights proportional to your locked balance.
- Prioritize projects with stake-weighted upvotes and downvotes; a running `priority-score` surfaces the most supported proposals.
- Contribute STX directly to funded projects and reclaim your contribution automatically if a project is rejected or cancelled.
- Submit structured impact assessments with six dimensions: verdict, impact score, CO2 reduction estimate, biodiversity points, community benefit points, and a free-text narrative.
- Endorse or challenge any assessment before the challenge window closes; net-endorsed assessors earn an on-chain STX reward from the treasury.
- Track assessor and voter reputation scores entirely on-chain.
- Create and execute governance proposals to adjust minimum stake thresholds, voting periods, quorum requirements, and assessor reward rates.
- Fund or drain the protocol treasury through open deposit and owner-gated withdrawal functions.

---

## Architecture

### Project Lifecycle

```
DRAFT --> ACTIVE --> FUNDED --> COMPLETED
                 --> REJECTED
          ACTIVE --> CANCELLED
```

| Status | Code | Description |
|---|---|---|
| DRAFT | 0 | Reserved for future use; not currently set by the contract. |
| ACTIVE | 1 | Project is accepting votes within the voting window. |
| FUNDED | 2 | More upvotes than downvotes after the voting deadline; submitter's stake is returned. |
| COMPLETED | 3 | Submitter has marked the project done; raised funds can now be claimed. |
| REJECTED | 4 | More downvotes than upvotes; submitter's stake is sent to the treasury. |
| CANCELLED | 5 | Submitter cancelled before the voting period ended; stake is returned. |

### Staking Model

Staking serves two purposes: it gates participation (users must stake to submit projects and vote) and it weights votes (your vote weight equals your entire current staked balance). Stake is held by the contract itself. When a project is submitted, the required `min-project-stake` is deducted from the submitter's staked balance and held in escrow within the project record until finalization.

Unstaking has no lockup beyond the invariant that your remaining staked balance must cover any ongoing commitments. The contract enforces the minimum-stake requirement at the time of each action rather than at unstake time, so users are responsible for managing their own balance.

### Impact Assessments

Once a project reaches FUNDED or COMPLETED status, any staked participant who is not the project submitter may submit one impact assessment per project. Each assessment includes:

- A **verdict** (positive, neutral, or negative).
- An **impact score** from 1 to 100.
- An estimated annual **CO2 reduction** in kilograms.
- **Biodiversity points** and **community benefit points** as arbitrary relative units.
- A **narrative** of up to 500 characters.

After submission, the community has a configurable `challenge-period-blocks` window to endorse or challenge each assessment. Once the window closes, anyone may call `finalize-assessment`. Assessors whose finalized assessment received more endorsements than challenges may call `claim-assessor-reward` to receive a configurable STX reward from the treasury. Each endorsement also permanently increments the assessor's on-chain reputation score.

### Governance

Governance proposals can modify four protocol parameters:

| Type Code | Parameter |
|---|---|
| 1 | Minimum project stake (`min-project-stake`) |
| 2 | Voting period in blocks (`voting-period-blocks`) |
| 3 | Quorum in basis points (`quorum-bps`) |
| 4 | Assessor reward rate (`assessor-reward-rate`) |

A proposal passes when its voting period ends, `yes-votes > no-votes`, and the combined vote weight meets or exceeds the quorum threshold calculated as `(total-staked * quorum-bps) / 10000`. Quorum proposals are capped at 5000 basis points (50%) to prevent governance deadlock. Execution is permissionless — anyone may call `execute-proposal` after the deadline.

### Treasury

The treasury accumulates forfeited submitter stakes from rejected projects. It is also open to direct donations via `fund-treasury`. Funds are disbursed automatically to assessors who earn rewards. The contract owner may withdraw any surplus balance to an arbitrary recipient via `withdraw-treasury`.

---

## Contract Reference

### Constants

| Name | Value | Description |
|---|---|---|
| `CONTRACT-OWNER` | deployer | Set at deploy time to `tx-sender`. |
| `STATUS-DRAFT` | 0 | Project draft status. |
| `STATUS-ACTIVE` | 1 | Project active/voting status. |
| `STATUS-FUNDED` | 2 | Project passed voting. |
| `STATUS-COMPLETED` | 3 | Project work delivered. |
| `STATUS-REJECTED` | 4 | Project failed voting. |
| `STATUS-CANCELLED` | 5 | Project cancelled by submitter. |
| `MIN-IMPACT-SCORE` | 1 | Lower bound for impact score. |
| `MAX-IMPACT-SCORE` | 100 | Upper bound for impact score. |
| `PROP-TYPE-MIN-STAKE` | 1 | Governance: change min project stake. |
| `PROP-TYPE-VOTE-PERIOD` | 2 | Governance: change voting period. |
| `PROP-TYPE-QUORUM` | 3 | Governance: change quorum BPS. |
| `PROP-TYPE-REWARD-RATE` | 4 | Governance: change assessor reward rate. |
| `VERDICT-POSITIVE` | 1 | Assessment verdict: positive. |
| `VERDICT-NEUTRAL` | 2 | Assessment verdict: neutral. |
| `VERDICT-NEGATIVE` | 3 | Assessment verdict: negative. |

### Data Variables

| Variable | Default | Description |
|---|---|---|
| `min-project-stake` | 1,000,000 uSTX (1 STX) | Minimum staked balance required to submit a project. |
| `min-vote-stake` | 100,000 uSTX (0.1 STX) | Minimum staked balance required to cast any vote. |
| `voting-period-blocks` | 1,440 blocks (~10 days) | Duration of a project or governance voting window. |
| `challenge-period-blocks` | 288 blocks (~2 days) | Duration of the assessment challenge window. |
| `quorum-bps` | 1,000 (10%) | Fraction of total staked supply required for quorum. |
| `assessor-reward-rate` | 50,000 uSTX (0.05 STX) | STX reward paid to an assessor per endorsed assessment. |
| `next-project-id` | 1 | Auto-incrementing project ID counter. |
| `next-proposal-id` | 1 | Auto-incrementing proposal ID counter. |
| `total-staked` | 0 | Running total of all staked STX in the protocol. |
| `treasury-balance` | 0 | Current protocol treasury balance in uSTX. |

---

### Public Functions

#### stake

```
(stake (amount uint)) -> (response uint uint)
```

Deposits `amount` microSTX from `tx-sender` into the contract and credits the caller's staked balance. The protocol-wide `total-staked` counter is incremented. Staking is required before submitting projects, voting, or submitting assessments.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `amount` | uint | Amount in microSTX to stake. Must be greater than zero. |

**Errors:** `ERR-INVALID-AMOUNT`

---

#### unstake

```
(unstake (amount uint)) -> (response uint uint)
```

Withdraws `amount` microSTX from the caller's staked balance back to `tx-sender`. Does not enforce a cooldown period; the caller is responsible for ensuring they retain enough stake for active commitments.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `amount` | uint | Amount in microSTX to unstake. Must be less than or equal to current staked balance. |

**Errors:** `ERR-INVALID-AMOUNT`, `ERR-INSUFFICIENT-STAKE`

---

#### submit-project

```
(submit-project
  (title       (string-ascii 80))
  (description (string-ascii 500))
  (category    (string-ascii 40))
  (funding-goal uint)
) -> (response uint uint)
```

Creates a new environmental project in ACTIVE status and opens a voting window ending at `stacks-block-height + voting-period-blocks`. Transfers `min-project-stake` from the submitter's staked balance into project escrow. Returns the new project ID.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `title` | string-ascii 80 | Human-readable project title. Must be non-empty. |
| `description` | string-ascii 500 | Detailed project description. |
| `category` | string-ascii 40 | Environmental category (e.g., "reforestation", "ocean cleanup"). |
| `funding-goal` | uint | Fundraising target in microSTX. Must be greater than zero. |

**Errors:** `ERR-INSUFFICIENT-STAKE`, `ERR-INVALID-PARAM`, `ERR-INVALID-AMOUNT`

---

#### vote-on-project

```
(vote-on-project (project-id uint) (upvote bool)) -> (response bool uint)
```

Casts a stake-weighted vote on an ACTIVE project. Vote weight equals the caller's entire current staked balance. Upvotes add to `priority-score`; downvotes subtract from it (floor zero). Submitters cannot vote on their own projects.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `project-id` | uint | ID of the target project. |
| `upvote` | bool | `true` to upvote, `false` to downvote. |

**Errors:** `ERR-NOT-FOUND`, `ERR-INVALID-STATUS`, `ERR-DEADLINE-PASSED`, `ERR-INSUFFICIENT-STAKE`, `ERR-ALREADY-VOTED`, `ERR-SELF-ACTION`

---

#### finalize-project-voting

```
(finalize-project-voting (project-id uint)) -> (response bool uint)
```

Settles the outcome of a project's voting period. Callable by anyone after `voting-ends-at`. If `upvotes > downvotes`, the project becomes FUNDED and the submitter's escrowed stake is returned. Otherwise the project is REJECTED and the escrowed stake is forwarded to the treasury.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `project-id` | uint | ID of the project to finalize. |

**Errors:** `ERR-NOT-FOUND`, `ERR-INVALID-STATUS`, `ERR-DEADLINE-NOT-PASSED`

---

#### mark-project-complete

```
(mark-project-complete (project-id uint)) -> (response bool uint)
```

Transitions a FUNDED project to COMPLETED status. May only be called by the project submitter. This step is required before the submitter can claim raised funds.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `project-id` | uint | ID of the project to mark complete. |

**Errors:** `ERR-NOT-FOUND`, `ERR-NOT-AUTHORIZED`, `ERR-INVALID-STATUS`

---

#### cancel-project

```
(cancel-project (project-id uint)) -> (response bool uint)
```

Cancels a DRAFT or ACTIVE project, returning the locked stake to the submitter. Only callable by the project submitter.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `project-id` | uint | ID of the project to cancel. |

**Errors:** `ERR-NOT-FOUND`, `ERR-NOT-AUTHORIZED`, `ERR-INVALID-STATUS`

---

#### contribute

```
(contribute (project-id uint) (amount uint)) -> (response uint uint)
```

Donates `amount` microSTX to a FUNDED project. Contributions are tracked per contributor. Multiple contributions from the same address are accumulated. Refunded contributions cannot be topped up.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `project-id` | uint | ID of the target project. |
| `amount` | uint | Amount in microSTX to contribute. Must be greater than zero. |

**Errors:** `ERR-NOT-FOUND`, `ERR-INVALID-STATUS`, `ERR-INVALID-AMOUNT`, `ERR-ALREADY-CLAIMED`

---

#### claim-funding

```
(claim-funding (project-id uint)) -> (response uint uint)
```

Transfers all raised funds to the project submitter. Callable only by the submitter and only after the project is COMPLETED. Returns the amount claimed.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `project-id` | uint | ID of the completed project. |

**Errors:** `ERR-NOT-FOUND`, `ERR-NOT-AUTHORIZED`, `ERR-INVALID-STATUS`, `ERR-INVALID-AMOUNT`

---

#### refund-contribution

```
(refund-contribution (project-id uint)) -> (response uint uint)
```

Returns a contributor's STX when a project has been REJECTED or CANCELLED. Each contributor may claim their refund exactly once.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `project-id` | uint | ID of the rejected or cancelled project. |

**Errors:** `ERR-NOT-FOUND`, `ERR-INVALID-STATUS`, `ERR-ALREADY-CLAIMED`, `ERR-INVALID-AMOUNT`

---

#### submit-impact-assessment

```
(submit-impact-assessment
  (project-id       uint)
  (verdict          uint)
  (impact-score     uint)
  (co2-reduction-kg uint)
  (biodiversity-pts uint)
  (community-pts    uint)
  (narrative        (string-ascii 500))
) -> (response bool uint)
```

Records a multi-dimensional impact assessment for a FUNDED or COMPLETED project. The caller must be staked at or above `min-vote-stake` and must not be the project submitter. Each address may submit at most one assessment per project.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `project-id` | uint | ID of the target project. |
| `verdict` | uint | `1` (positive), `2` (neutral), or `3` (negative). |
| `impact-score` | uint | Overall impact rating from 1 to 100. |
| `co2-reduction-kg` | uint | Estimated annual CO2 reduction in kilograms. |
| `biodiversity-pts` | uint | Relative biodiversity benefit score. |
| `community-pts` | uint | Relative community benefit score. |
| `narrative` | string-ascii 500 | Free-text explanation of the assessment. |

**Errors:** `ERR-NOT-FOUND`, `ERR-INVALID-STATUS`, `ERR-SELF-ACTION`, `ERR-ALREADY-ASSESSED`, `ERR-INVALID-PARAM`, `ERR-INSUFFICIENT-STAKE`

---

#### endorse-assessment

```
(endorse-assessment (project-id uint) (assessor principal)) -> (response bool uint)
```

Signals agreement with an existing assessment. Increments the assessment's `endorsements` counter and the assessor's on-chain `reputation` by one. The caller must be staked and cannot endorse their own assessment. Each caller may react to a given assessment only once.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `project-id` | uint | ID of the project being assessed. |
| `assessor` | principal | Address of the assessor whose assessment is being endorsed. |

**Errors:** `ERR-NOT-FOUND`, `ERR-SELF-ACTION`, `ERR-INVALID-STATUS`, `ERR-INSUFFICIENT-STAKE`, `ERR-ALREADY-VOTED`

---

#### challenge-assessment

```
(challenge-assessment (project-id uint) (assessor principal)) -> (response bool uint)
```

Signals disagreement with an existing assessment. Increments the assessment's `challenges` counter. The caller must be staked and cannot challenge their own assessment. Each caller may react to a given assessment only once.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `project-id` | uint | ID of the project being assessed. |
| `assessor` | principal | Address of the assessor whose assessment is being challenged. |

**Errors:** `ERR-NOT-FOUND`, `ERR-SELF-ACTION`, `ERR-INVALID-STATUS`, `ERR-INSUFFICIENT-STAKE`, `ERR-ALREADY-VOTED`

---

#### finalize-assessment

```
(finalize-assessment (project-id uint) (assessor principal)) -> (response bool uint)
```

Marks an assessment as finalized after the `challenge-period-blocks` window has elapsed from its submission block. Callable by anyone. Finalization is a prerequisite for reward claiming.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `project-id` | uint | ID of the associated project. |
| `assessor` | principal | Address of the assessor whose assessment is being finalized. |

**Errors:** `ERR-NOT-FOUND`, `ERR-INVALID-STATUS`, `ERR-DEADLINE-NOT-PASSED`

---

#### claim-assessor-reward

```
(claim-assessor-reward (project-id uint)) -> (response uint uint)
```

Transfers `assessor-reward-rate` microSTX from the treasury to `tx-sender`. Requires that the caller's assessment for the given project is finalized, has not already been claimed, has more endorsements than challenges, and that the treasury holds sufficient funds.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `project-id` | uint | ID of the project for which the reward is being claimed. |

**Errors:** `ERR-NOT-FOUND`, `ERR-INVALID-STATUS`, `ERR-ALREADY-CLAIMED`, `ERR-QUORUM-NOT-MET`, `ERR-INVALID-AMOUNT`

---

#### create-proposal

```
(create-proposal
  (prop-type   uint)
  (new-value   uint)
  (description (string-ascii 200))
) -> (response uint uint)
```

Creates a new governance proposal to modify a protocol parameter. The proposer must hold at least `5 * min-project-stake` in staked balance. Returns the new proposal ID.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `prop-type` | uint | Parameter to change: `1` min-stake, `2` vote-period, `3` quorum, `4` reward-rate. |
| `new-value` | uint | Proposed new value. For quorum proposals, capped at 5000 BPS (50%). |
| `description` | string-ascii 200 | Human-readable rationale for the proposal. |

**Errors:** `ERR-INSUFFICIENT-STAKE`, `ERR-INVALID-PARAM`

---

#### vote-on-proposal

```
(vote-on-proposal (proposal-id uint) (yes bool)) -> (response bool uint)
```

Casts a stake-weighted vote on an active governance proposal. Vote weight equals the caller's current staked balance. Each address may vote on a given proposal only once.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `proposal-id` | uint | ID of the target proposal. |
| `yes` | bool | `true` to vote in favor, `false` to vote against. |

**Errors:** `ERR-NOT-FOUND`, `ERR-INVALID-STATUS`, `ERR-DEADLINE-PASSED`, `ERR-INSUFFICIENT-STAKE`, `ERR-ALREADY-VOTED`

---

#### execute-proposal

```
(execute-proposal (proposal-id uint)) -> (response bool uint)
```

Settles a governance proposal after its voting period ends. If `yes-votes > no-votes` and the combined vote weight meets the quorum threshold, the parameter change is applied immediately on-chain and the proposal is marked executed. Otherwise the proposal is marked rejected. Returns `true` if the proposal passed.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `proposal-id` | uint | ID of the proposal to execute. |

**Errors:** `ERR-NOT-FOUND`, `ERR-INVALID-STATUS`, `ERR-DEADLINE-NOT-PASSED`, `ERR-ALREADY-CLAIMED`

---

#### fund-treasury

```
(fund-treasury (amount uint)) -> (response uint uint)
```

Transfers `amount` microSTX from `tx-sender` to the contract treasury. Open to any caller.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `amount` | uint | Amount in microSTX to deposit. Must be greater than zero. |

**Errors:** `ERR-INVALID-AMOUNT`

---

#### withdraw-treasury

```
(withdraw-treasury (amount uint) (recipient principal)) -> (response uint uint)
```

Transfers `amount` microSTX from the treasury to `recipient`. Callable only by the contract owner.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `amount` | uint | Amount in microSTX to withdraw. Must not exceed current treasury balance. |
| `recipient` | principal | Address that will receive the funds. |

**Errors:** `ERR-NOT-AUTHORIZED`, `ERR-INVALID-AMOUNT`

---

### Read-Only Functions

| Function | Parameters | Returns |
|---|---|---|
| `get-project` | `project-id uint` | Full project record or `none`. |
| `get-project-vote` | `project-id uint, voter principal` | Vote record or `none`. |
| `get-impact-assessment` | `project-id uint, assessor principal` | Assessment record or `none`. |
| `get-assessment-reaction` | `project-id uint, assessor principal, reactor principal` | Reaction record or `none`. |
| `get-contribution` | `project-id uint, contributor principal` | Contribution record or `none`. |
| `get-staker-info` | `who principal` | Staker record with defaults if not found. |
| `get-proposal` | `proposal-id uint` | Full proposal record or `none`. |
| `get-proposal-vote` | `proposal-id uint, voter principal` | Proposal vote record or `none`. |
| `get-protocol-params` | none | Tuple of all current governance-tunable parameters. |
| `get-current-block` | none | Current `stacks-block-height`. |

---

### Error Codes

| Constant | Code | Condition |
|---|---|---|
| `ERR-NOT-AUTHORIZED` | u100 | Caller is not the required principal (owner or submitter). |
| `ERR-ALREADY-REGISTERED` | u101 | Reserved for future use. |
| `ERR-NOT-FOUND` | u102 | Requested map entry does not exist. |
| `ERR-INVALID-AMOUNT` | u103 | Amount is zero, exceeds balance, or treasury is insufficient. |
| `ERR-INVALID-STATUS` | u104 | Entity is not in the required status for the operation. |
| `ERR-DEADLINE-PASSED` | u105 | The voting or submission window has already closed. |
| `ERR-DEADLINE-NOT-PASSED` | u106 | The required waiting period has not yet elapsed. |
| `ERR-ALREADY-VOTED` | u107 | Caller has already voted or reacted on this entity. |
| `ERR-INSUFFICIENT-STAKE` | u108 | Caller's staked balance is below the required minimum. |
| `ERR-ALREADY-ASSESSED` | u109 | Caller has already submitted an assessment for this project. |
| `ERR-SELF-ACTION` | u110 | Caller attempted to vote on or assess their own submission. |
| `ERR-QUORUM-NOT-MET` | u111 | Net endorsements do not exceed net challenges. |
| `ERR-PROPOSAL-ACTIVE` | u112 | Reserved for future use. |
| `ERR-INVALID-PARAM` | u113 | A function argument is out of the accepted range or type. |
| `ERR-ALREADY-CLAIMED` | u114 | Reward or refund has already been claimed, or proposal already executed. |
| `ERR-TRANSFER-FAILED` | u115 | Reserved for future use; STX transfers use `try!` inline. |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2 or later
- [Node.js](https://nodejs.org/) v18 or later (for test tooling)
- [Git](https://git-scm.com/)

### Clone and Initialize

```sh
git clone https://github.com/your-org/ecosortie.git
cd ecosortie
clarinet check
```

`clarinet check` parses and type-checks every Clarity contract in the project. A clean exit with no errors confirms the contract is syntactically valid.

### Project Structure

```
ecosortie/
├── contracts/
│   └── ecosortie.clar       # Main contract
├── tests/
│   └── ecosortie_test.ts    # Clarinet/Vitest test suite
├── Clarinet.toml            # Project manifest
└── settings/
    ├── Mainnet.toml
    ├── Testnet.toml
    └── Devnet.toml
```

---

## Running Tests

Clarinet ships with an integrated test runner backed by Deno or Vitest depending on the project version.

```sh
# Run all tests
clarinet test

# Run tests with verbose output
clarinet test --reporter verbose

# Run a specific test file
clarinet test tests/ecosortie_test.ts
```

To launch the local REPL for manual exploration:

```sh
clarinet console
```

Inside the REPL you can call any function directly:

```clarity
(contract-call? .ecosortie stake u5000000)
(contract-call? .ecosortie get-protocol-params)
```

---

## Deployment

### Testnet

1. Configure your deployer wallet in `settings/Testnet.toml` with a funded testnet address. You can obtain testnet STX from the [Stacks Testnet Faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

2. Deploy using the Clarinet CLI:

```sh
clarinet deployments apply --testnet
```

3. Verify deployment on the [Hiro Explorer (Testnet)](https://explorer.hiro.so/?chain=testnet) by searching for your deployer address.

4. Seed the treasury so assessors can earn rewards immediately after deployment:

```sh
# Using stacks.js or a REPL session — replace with your deployed contract address
(contract-call? 'ST1XXXX.ecosortie fund-treasury u10000000)
```

### Mainnet

1. Ensure your deployment wallet holds sufficient STX to cover transaction fees and the initial treasury seed.

2. Review and update `settings/Mainnet.toml` with your production deployer address.

3. Deploy:

```sh
clarinet deployments apply --mainnet
```

4. After deployment, the contract owner is permanently set to the deployer's address (`tx-sender` at deploy time). Store this key securely as it is the only address authorized to call `withdraw-treasury`.

### Post-Deployment Checklist

- [ ] Confirm contract address on the explorer.
- [ ] Call `get-protocol-params` to verify all default values are as expected.
- [ ] Fund the treasury with enough STX to cover initial assessor rewards.
- [ ] Announce the contract address to the community so participants can begin staking.
- [ ] Document the deployer address publicly for transparency.

---

## Protocol Parameters

All parameters can be changed through successful governance proposals. The table below describes the defaults and their practical implications.

| Parameter | Default | Governance Type Code | Notes |
|---|---|---|---|
| `min-project-stake` | 1,000,000 uSTX | 1 | Raising this deters spam submissions but reduces accessibility. |
| `min-vote-stake` | 100,000 uSTX | N/A (not governance-tunable in v1) | Hardcoded minimum; requires contract upgrade to change. |
| `voting-period-blocks` | 1,440 | 2 | At roughly 10 minutes per block, 1,440 blocks is approximately 10 days. |
| `challenge-period-blocks` | 288 | N/A (not governance-tunable in v1) | Approximately 2 days. Requires contract upgrade to change. |
| `quorum-bps` | 1,000 | 3 | 10% of total staked supply. Capped at 5,000 BPS (50%) by the contract. |
| `assessor-reward-rate` | 50,000 uSTX | 4 | Increase to incentivize more assessments; monitor treasury burn rate. |

---

## Security Considerations

**Reentrancy.** Clarity is non-reentrant by design; inter-contract calls cannot call back into the calling contract within the same transaction.

**Self-action prevention.** Project submitters cannot vote on or assess their own projects. Assessors cannot endorse or challenge their own assessments. These constraints are enforced with `ERR-SELF-ACTION`.

**Escrow integrity.** Submitter stakes are held by the contract account using `as-contract` transfers and are released only through the `finalize-project-voting` or `cancel-project` paths.

**Governance capture.** The quorum BPS cap of 5,000 (50%) prevents a scenario where governance sets an unreachable quorum and locks the parameter-change mechanism permanently.

**Treasury dependency.** Assessor rewards are contingent on the treasury holding sufficient funds. If the treasury is drained, reward claims will fail with `ERR-INVALID-AMOUNT`. Monitor the treasury balance and fund it proactively.

**Owner privilege.** The contract owner has unilateral authority to withdraw treasury funds. This power should be held by a multisig or timelock contract in a production deployment.

**Block height timing.** All deadlines are enforced by `stacks-block-height`. Block times on Stacks are approximately 10 minutes but can vary. Plan voting and challenge windows accordingly.

---

## License

This project is released under the MIT License. See `LICENSE` for details.