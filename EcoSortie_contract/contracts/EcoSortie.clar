;; EcoSortie - Transparent Prioritization of Environmental Projects
;; and Collective Impact-Assessment Governance
;;
;; This contract enables:
;;   - Submission and lifecycle management of environmental projects
;;   - Stake-weighted voting to prioritize projects
;;   - Collective impact assessments with endorsement/challenge mechanics
;;   - Governance proposals to tune protocol parameters
;;   - On-chain reputation tracking for assessors and voters

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED       (err u100))
(define-constant ERR-ALREADY-REGISTERED  (err u101))
(define-constant ERR-NOT-FOUND           (err u102))
(define-constant ERR-INVALID-AMOUNT      (err u103))
(define-constant ERR-INVALID-STATUS      (err u104))
(define-constant ERR-DEADLINE-PASSED     (err u105))
(define-constant ERR-DEADLINE-NOT-PASSED (err u106))
(define-constant ERR-ALREADY-VOTED       (err u107))
(define-constant ERR-INSUFFICIENT-STAKE  (err u108))
(define-constant ERR-ALREADY-ASSESSED    (err u109))
(define-constant ERR-SELF-ACTION         (err u110))
(define-constant ERR-QUORUM-NOT-MET      (err u111))
(define-constant ERR-PROPOSAL-ACTIVE     (err u112))
(define-constant ERR-INVALID-PARAM       (err u113))
(define-constant ERR-ALREADY-CLAIMED     (err u114))
(define-constant ERR-TRANSFER-FAILED     (err u115))

;; Project status codes
(define-constant STATUS-DRAFT     u0)
(define-constant STATUS-ACTIVE    u1)
(define-constant STATUS-FUNDED    u2)
(define-constant STATUS-COMPLETED u3)
(define-constant STATUS-REJECTED  u4)
(define-constant STATUS-CANCELLED u5)

;; Impact score bounds
(define-constant MIN-IMPACT-SCORE u1)
(define-constant MAX-IMPACT-SCORE u100)

;; Governance proposal types
(define-constant PROP-TYPE-MIN-STAKE   u1)
(define-constant PROP-TYPE-VOTE-PERIOD u2)
(define-constant PROP-TYPE-QUORUM      u3)
(define-constant PROP-TYPE-REWARD-RATE u4)

;; Assessment verdict codes
(define-constant VERDICT-POSITIVE u1)
(define-constant VERDICT-NEUTRAL  u2)
(define-constant VERDICT-NEGATIVE u3)

;; ============================================================
;; DATA VARIABLES  (governance-tunable parameters)
;; ============================================================

;; Minimum STX stake to submit a project (in microSTX)
(define-data-var min-project-stake       uint u1000000) ;; 1 STX

;; Minimum STX stake required to cast a vote
(define-data-var min-vote-stake          uint u100000)  ;; 0.1 STX

;; Blocks a project voting period lasts
(define-data-var voting-period-blocks    uint u1440)    ;; ~10 days at 10 min/block

;; Blocks an impact-assessment challenge window lasts
(define-data-var challenge-period-blocks uint u288)     ;; ~2 days

;; Fraction of total stake needed for quorum (basis points, 10000 = 100%)
(define-data-var quorum-bps              uint u1000)    ;; 10%

;; Assessor reward per endorsed assessment (in microSTX)
(define-data-var assessor-reward-rate    uint u50000)   ;; 0.05 STX

;; Running counters
(define-data-var next-project-id  uint u1)
(define-data-var next-proposal-id uint u1)
(define-data-var total-staked     uint u0)
(define-data-var treasury-balance uint u0)

;; ============================================================
;; MAPS
;; ============================================================

;; -- Projects --

(define-map projects
  { id: uint }
  {
    submitter:      principal,
    title:          (string-ascii 80),
    description:    (string-ascii 500),
    category:       (string-ascii 40),
    funding-goal:   uint,          ;; microSTX
    funding-raised: uint,
    status:         uint,
    priority-score: uint,          ;; accumulated stake-weighted votes
    total-votes:    uint,
    upvotes:        uint,
    downvotes:      uint,
    stake-locked:   uint,          ;; submitter stake held in escrow
    created-at:     uint,          ;; stacks-block-height at submission
    voting-ends-at: uint,
    completed-at:   uint
  }
)

;; -- Per-voter record on a project --

(define-map project-votes
  { project-id: uint, voter: principal }
  {
    weight:  uint,   ;; stake committed to this vote
    upvote:  bool,
    cast-at: uint
  }
)

;; -- Impact Assessments --

(define-map impact-assessments
  { project-id: uint, assessor: principal }
  {
    verdict:          uint,          ;; VERDICT-* constant
    impact-score:     uint,          ;; 1-100
    co2-reduction-kg: uint,          ;; estimated kg CO2 reduced per year
    biodiversity-pts: uint,          ;; arbitrary biodiversity units
    community-pts:    uint,          ;; community benefit points
    narrative:        (string-ascii 500),
    submitted-at:     uint,
    endorsements:     uint,
    challenges:       uint,
    finalized:        bool,
    reward-claimed:   bool
  }
)

;; -- Endorsement / challenge tracking (prevents double-action) --

(define-map assessment-reactions
  { project-id: uint, assessor: principal, reactor: principal }
  { endorsed: bool }   ;; true = endorsed, false = challenged
)

;; -- Contributor donations to a project --

(define-map project-contributions
  { project-id: uint, contributor: principal }
  { amount: uint, refunded: bool }
)

;; -- Staker registry --

(define-map stakers
  { staker: principal }
  {
    staked-amount:      uint,
    reputation:         uint,  ;; lifetime endorsements received as assessor
    projects-submitted: uint,
    votes-cast:         uint,
    assessments-done:   uint
  }
)

;; -- Governance proposals --

(define-map proposals
  { id: uint }
  {
    proposer:       principal,
    prop-type:      uint,
    new-value:      uint,
    description:    (string-ascii 200),
    yes-votes:      uint,
    no-votes:       uint,
    status:         uint,   ;; 0=active 1=passed 2=rejected
    created-at:     uint,
    voting-ends-at: uint,
    executed:       bool
  }
)

;; -- Per-voter record on a governance proposal --

(define-map proposal-votes
  { proposal-id: uint, voter: principal }
  { weight: uint, yes: bool }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (get-staker-or-default (who principal))
  (default-to
    { staked-amount: u0, reputation: u0, projects-submitted: u0,
      votes-cast: u0, assessments-done: u0 }
    (map-get? stakers { staker: who }))
)

(define-private (bump-staker-votes (who principal))
  (let ((s (get-staker-or-default who)))
    (map-set stakers { staker: who }
      (merge s { votes-cast: (+ (get votes-cast s) u1) }))
  )
)

(define-private (bump-staker-assessments (who principal))
  (let ((s (get-staker-or-default who)))
    (map-set stakers { staker: who }
      (merge s { assessments-done: (+ (get assessments-done s) u1) }))
  )
)

;; ============================================================
;; PUBLIC: STAKING
;; ============================================================

;; Stake STX into the protocol to gain voting and submission rights.
(define-public (stake (amount uint))
  (begin
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (let ((s (get-staker-or-default tx-sender)))
      (map-set stakers { staker: tx-sender }
        (merge s { staked-amount: (+ (get staked-amount s) amount) }))
    )
    (var-set total-staked (+ (var-get total-staked) amount))
    (ok amount)
  )
)

;; Unstake STX. The caller must retain enough stake for any active
;; commitments; this is enforced at the vote level, not here.
(define-public (unstake (amount uint))
  (let (
    (s       (get-staker-or-default tx-sender))
    (current (get staked-amount s))
  )
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= current amount) ERR-INSUFFICIENT-STAKE)
    (try! (as-contract (stx-transfer? amount tx-sender tx-sender)))
    (map-set stakers { staker: tx-sender }
      (merge s { staked-amount: (- current amount) }))
    (var-set total-staked (- (var-get total-staked) amount))
    (ok amount)
  )
)

;; ============================================================
;; PUBLIC: PROJECT LIFECYCLE
;; ============================================================

;; Submit a new environmental project. Locks min-project-stake in escrow.
(define-public (submit-project
  (title        (string-ascii 80))
  (description  (string-ascii 500))
  (category     (string-ascii 40))
  (funding-goal uint)
)
  (let (
    (pid       (var-get next-project-id))
    (stake-req (var-get min-project-stake))
    (s         (get-staker-or-default tx-sender))
    (ends-at   (+ stacks-block-height (var-get voting-period-blocks)))
  )
    (asserts! (>= (get staked-amount s) stake-req) ERR-INSUFFICIENT-STAKE)
    (asserts! (> (len title) u0) ERR-INVALID-PARAM)
    (asserts! (> funding-goal u0) ERR-INVALID-AMOUNT)
    (try! (stx-transfer? stake-req tx-sender (as-contract tx-sender)))
    (map-set projects { id: pid }
      {
        submitter:      tx-sender,
        title:          title,
        description:    description,
        category:       category,
        funding-goal:   funding-goal,
        funding-raised: u0,
        status:         STATUS-ACTIVE,
        priority-score: u0,
        total-votes:    u0,
        upvotes:        u0,
        downvotes:      u0,
        stake-locked:   stake-req,
        created-at:     stacks-block-height,
        voting-ends-at: ends-at,
        completed-at:   u0
      }
    )
    (map-set stakers { staker: tx-sender }
      (merge s {
        staked-amount:      (- (get staked-amount s) stake-req),
        projects-submitted: (+ (get projects-submitted s) u1)
      })
    )
    (var-set next-project-id (+ pid u1))
    (ok pid)
  )
)

;; Vote on a project (upvote = true / downvote = false).
;; Vote weight equals the voter's entire current staked balance.
(define-public (vote-on-project (project-id uint) (upvote bool))
  (let (
    (p  (unwrap! (map-get? projects { id: project-id }) ERR-NOT-FOUND))
    (s  (get-staker-or-default tx-sender))
    (wt (get staked-amount s))
  )
    (asserts! (is-eq (get status p) STATUS-ACTIVE) ERR-INVALID-STATUS)
    (asserts! (<= stacks-block-height (get voting-ends-at p)) ERR-DEADLINE-PASSED)
    (asserts! (>= wt (var-get min-vote-stake)) ERR-INSUFFICIENT-STAKE)
    (asserts! (is-none (map-get? project-votes { project-id: project-id, voter: tx-sender }))
              ERR-ALREADY-VOTED)
    (asserts! (not (is-eq tx-sender (get submitter p))) ERR-SELF-ACTION)
    (map-set project-votes { project-id: project-id, voter: tx-sender }
      { weight: wt, upvote: upvote, cast-at: stacks-block-height })
    (map-set projects { id: project-id }
      (merge p {
        total-votes: (+ (get total-votes p) u1),
        upvotes:     (if upvote (+ (get upvotes p) u1) (get upvotes p)),
        downvotes:   (if upvote (get downvotes p) (+ (get downvotes p) u1)),
        priority-score:
          (if upvote
            (+ (get priority-score p) wt)
            (if (>= (get priority-score p) wt)
              (- (get priority-score p) wt)
              u0))
      })
    )
    (bump-staker-votes tx-sender)
    (ok true)
  )
)

;; Finalize a project's voting period (callable by anyone after the deadline).
;; Projects with more upvotes than downvotes move to FUNDED; others to REJECTED.
;; Submitter stake is returned on success or forwarded to treasury on failure.
(define-public (finalize-project-voting (project-id uint))
  (let (
    (p  (unwrap! (map-get? projects { id: project-id }) ERR-NOT-FOUND))
    (up (get upvotes p))
    (dn (get downvotes p))
  )
    (asserts! (is-eq (get status p) STATUS-ACTIVE) ERR-INVALID-STATUS)
    (asserts! (> stacks-block-height (get voting-ends-at p)) ERR-DEADLINE-NOT-PASSED)
    (if (> up dn)
      (begin
        (try! (as-contract
          (stx-transfer? (get stake-locked p) tx-sender (get submitter p))))
        (map-set projects { id: project-id }
          (merge p { status: STATUS-FUNDED }))
      )
      (begin
        (var-set treasury-balance
          (+ (var-get treasury-balance) (get stake-locked p)))
        (map-set projects { id: project-id }
          (merge p { status: STATUS-REJECTED }))
      )
    )
    (ok true)
  )
)

;; Submitter marks their project complete after delivering the work.
(define-public (mark-project-complete (project-id uint))
  (let ((p (unwrap! (map-get? projects { id: project-id }) ERR-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get submitter p)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status p) STATUS-FUNDED) ERR-INVALID-STATUS)
    (map-set projects { id: project-id }
      (merge p { status: STATUS-COMPLETED, completed-at: stacks-block-height }))
    (ok true)
  )
)

;; Submitter cancels a project while it is still in DRAFT or ACTIVE state.
;; The locked stake is returned to the submitter.
(define-public (cancel-project (project-id uint))
  (let ((p (unwrap! (map-get? projects { id: project-id }) ERR-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get submitter p)) ERR-NOT-AUTHORIZED)
    (asserts! (or (is-eq (get status p) STATUS-DRAFT)
                  (is-eq (get status p) STATUS-ACTIVE)) ERR-INVALID-STATUS)
    (try! (as-contract
      (stx-transfer? (get stake-locked p) tx-sender (get submitter p))))
    (map-set projects { id: project-id }
      (merge p { status: STATUS-CANCELLED }))
    (ok true)
  )
)

;; ============================================================
;; PUBLIC: FUNDING CONTRIBUTIONS
;; ============================================================

;; Contribute STX to a FUNDED project.
(define-public (contribute (project-id uint) (amount uint))
  (let (
    (p    (unwrap! (map-get? projects { id: project-id }) ERR-NOT-FOUND))
    (prev (default-to { amount: u0, refunded: false }
            (map-get? project-contributions
              { project-id: project-id, contributor: tx-sender })))
  )
    (asserts! (is-eq (get status p) STATUS-FUNDED) ERR-INVALID-STATUS)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (not (get refunded prev)) ERR-ALREADY-CLAIMED)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (map-set project-contributions { project-id: project-id, contributor: tx-sender }
      { amount: (+ (get amount prev) amount), refunded: false })
    (map-set projects { id: project-id }
      (merge p { funding-raised: (+ (get funding-raised p) amount) }))
    (ok amount)
  )
)

;; Submitter claims all raised funds once the project is COMPLETED.
(define-public (claim-funding (project-id uint))
  (let ((p (unwrap! (map-get? projects { id: project-id }) ERR-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get submitter p)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status p) STATUS-COMPLETED) ERR-INVALID-STATUS)
    (let ((raised (get funding-raised p)))
      (asserts! (> raised u0) ERR-INVALID-AMOUNT)
      (try! (as-contract (stx-transfer? raised tx-sender (get submitter p))))
      (map-set projects { id: project-id }
        (merge p { funding-raised: u0 }))
      (ok raised)
    )
  )
)

;; Contributor reclaims their STX if a project was REJECTED or CANCELLED.
(define-public (refund-contribution (project-id uint))
  (let (
    (p      (unwrap! (map-get? projects { id: project-id }) ERR-NOT-FOUND))
    (contrib (unwrap!
               (map-get? project-contributions
                 { project-id: project-id, contributor: tx-sender })
               ERR-NOT-FOUND))
  )
    (asserts! (or (is-eq (get status p) STATUS-REJECTED)
                  (is-eq (get status p) STATUS-CANCELLED)) ERR-INVALID-STATUS)
    (asserts! (not (get refunded contrib)) ERR-ALREADY-CLAIMED)
    (let ((amt (get amount contrib)))
      (asserts! (> amt u0) ERR-INVALID-AMOUNT)
      (try! (as-contract (stx-transfer? amt tx-sender tx-sender)))
      (map-set project-contributions { project-id: project-id, contributor: tx-sender }
        (merge contrib { refunded: true }))
      (ok amt)
    )
  )
)

;; ============================================================
;; PUBLIC: IMPACT ASSESSMENTS
;; ============================================================

;; Submit a multi-dimensional impact assessment for a FUNDED or COMPLETED project.
;; Assessor must be staked and must not be the project submitter.
(define-public (submit-impact-assessment
  (project-id       uint)
  (verdict          uint)
  (impact-score     uint)
  (co2-reduction-kg uint)
  (biodiversity-pts uint)
  (community-pts    uint)
  (narrative        (string-ascii 500))
)
  (let (
    (p (unwrap! (map-get? projects { id: project-id }) ERR-NOT-FOUND))
    (s (get-staker-or-default tx-sender))
  )
    (asserts! (or (is-eq (get status p) STATUS-FUNDED)
                  (is-eq (get status p) STATUS-COMPLETED)) ERR-INVALID-STATUS)
    (asserts! (not (is-eq tx-sender (get submitter p))) ERR-SELF-ACTION)
    (asserts! (is-none (map-get? impact-assessments
                          { project-id: project-id, assessor: tx-sender }))
              ERR-ALREADY-ASSESSED)
    (asserts! (and (>= impact-score MIN-IMPACT-SCORE)
                   (<= impact-score MAX-IMPACT-SCORE)) ERR-INVALID-PARAM)
    (asserts! (or (is-eq verdict VERDICT-POSITIVE)
                  (or (is-eq verdict VERDICT-NEUTRAL)
                      (is-eq verdict VERDICT-NEGATIVE))) ERR-INVALID-PARAM)
    (asserts! (>= (get staked-amount s) (var-get min-vote-stake)) ERR-INSUFFICIENT-STAKE)
    (map-set impact-assessments { project-id: project-id, assessor: tx-sender }
      {
        verdict:          verdict,
        impact-score:     impact-score,
        co2-reduction-kg: co2-reduction-kg,
        biodiversity-pts: biodiversity-pts,
        community-pts:    community-pts,
        narrative:        narrative,
        submitted-at:     stacks-block-height,
        endorsements:     u0,
        challenges:       u0,
        finalized:        false,
        reward-claimed:   false
      }
    )
    (bump-staker-assessments tx-sender)
    (ok true)
  )
)

;; Endorse an impact assessment (signal agreement with the verdict).
;; Increments the assessor's on-chain reputation.
(define-public (endorse-assessment (project-id uint) (assessor principal))
  (let (
    (assessment (unwrap! (map-get? impact-assessments
                            { project-id: project-id, assessor: assessor })
                          ERR-NOT-FOUND))
    (s          (get-staker-or-default tx-sender))
  )
    (asserts! (not (is-eq tx-sender assessor)) ERR-SELF-ACTION)
    (asserts! (not (get finalized assessment)) ERR-INVALID-STATUS)
    (asserts! (>= (get staked-amount s) (var-get min-vote-stake)) ERR-INSUFFICIENT-STAKE)
    (asserts! (is-none (map-get? assessment-reactions
                          { project-id: project-id, assessor: assessor, reactor: tx-sender }))
              ERR-ALREADY-VOTED)
    (map-set assessment-reactions
      { project-id: project-id, assessor: assessor, reactor: tx-sender }
      { endorsed: true })
    (map-set impact-assessments { project-id: project-id, assessor: assessor }
      (merge assessment { endorsements: (+ (get endorsements assessment) u1) }))
    (let ((as-staker (get-staker-or-default assessor)))
      (map-set stakers { staker: assessor }
        (merge as-staker { reputation: (+ (get reputation as-staker) u1) }))
    )
    (ok true)
  )
)

;; Challenge an impact assessment (signal disagreement with the verdict).
(define-public (challenge-assessment (project-id uint) (assessor principal))
  (let (
    (assessment (unwrap! (map-get? impact-assessments
                            { project-id: project-id, assessor: assessor })
                          ERR-NOT-FOUND))
    (s          (get-staker-or-default tx-sender))
  )
    (asserts! (not (is-eq tx-sender assessor)) ERR-SELF-ACTION)
    (asserts! (not (get finalized assessment)) ERR-INVALID-STATUS)
    (asserts! (>= (get staked-amount s) (var-get min-vote-stake)) ERR-INSUFFICIENT-STAKE)
    (asserts! (is-none (map-get? assessment-reactions
                          { project-id: project-id, assessor: assessor, reactor: tx-sender }))
              ERR-ALREADY-VOTED)
    (map-set assessment-reactions
      { project-id: project-id, assessor: assessor, reactor: tx-sender }
      { endorsed: false })
    (map-set impact-assessments { project-id: project-id, assessor: assessor }
      (merge assessment { challenges: (+ (get challenges assessment) u1) }))
    (ok true)
  )
)

;; Finalize an assessment once the challenge window has elapsed.
;; Can be called by anyone as an on-chain settlement step.
(define-public (finalize-assessment (project-id uint) (assessor principal))
  (let (
    (assessment (unwrap! (map-get? impact-assessments
                            { project-id: project-id, assessor: assessor })
                          ERR-NOT-FOUND))
    (window     (var-get challenge-period-blocks))
  )
    (asserts! (not (get finalized assessment)) ERR-INVALID-STATUS)
    (asserts! (> stacks-block-height
                 (+ (get submitted-at assessment) window))
              ERR-DEADLINE-NOT-PASSED)
    (map-set impact-assessments { project-id: project-id, assessor: assessor }
      (merge assessment { finalized: true }))
    (ok true)
  )
)

;; Assessor claims their STX reward after a finalized, net-endorsed assessment.
(define-public (claim-assessor-reward (project-id uint))
  (let (
    (assessment (unwrap! (map-get? impact-assessments
                            { project-id: project-id, assessor: tx-sender })
                          ERR-NOT-FOUND))
    (reward   (var-get assessor-reward-rate))
    (treasury (var-get treasury-balance))
  )
    (asserts! (get finalized assessment) ERR-INVALID-STATUS)
    (asserts! (not (get reward-claimed assessment)) ERR-ALREADY-CLAIMED)
    (asserts! (> (get endorsements assessment) (get challenges assessment)) ERR-QUORUM-NOT-MET)
    (asserts! (>= treasury reward) ERR-INVALID-AMOUNT)
    (try! (as-contract (stx-transfer? reward tx-sender tx-sender)))
    (var-set treasury-balance (- treasury reward))
    (map-set impact-assessments { project-id: project-id, assessor: tx-sender }
      (merge assessment { reward-claimed: true }))
    (ok reward)
  )
)

;; ============================================================
;; PUBLIC: GOVERNANCE PROPOSALS
;; ============================================================

;; Create a governance proposal to change a protocol parameter.
;; Proposer must hold at least 5x min-project-stake.
(define-public (create-proposal
  (prop-type   uint)
  (new-value   uint)
  (description (string-ascii 200))
)
  (let (
    (pid     (var-get next-proposal-id))
    (s       (get-staker-or-default tx-sender))
    (ends-at (+ stacks-block-height (var-get voting-period-blocks)))
  )
    (asserts! (>= (get staked-amount s) (* (var-get min-project-stake) u5))
              ERR-INSUFFICIENT-STAKE)
    (asserts! (or (is-eq prop-type PROP-TYPE-MIN-STAKE)
                  (or (is-eq prop-type PROP-TYPE-VOTE-PERIOD)
                      (or (is-eq prop-type PROP-TYPE-QUORUM)
                          (is-eq prop-type PROP-TYPE-REWARD-RATE)))) ERR-INVALID-PARAM)
    (asserts! (> new-value u0) ERR-INVALID-PARAM)
    ;; Quorum bps capped at 50% to prevent governance deadlock
    (asserts! (if (is-eq prop-type PROP-TYPE-QUORUM) (<= new-value u5000) true)
              ERR-INVALID-PARAM)
    (map-set proposals { id: pid }
      {
        proposer:       tx-sender,
        prop-type:      prop-type,
        new-value:      new-value,
        description:    description,
        yes-votes:      u0,
        no-votes:       u0,
        status:         u0,
        created-at:     stacks-block-height,
        voting-ends-at: ends-at,
        executed:       false
      }
    )
    (var-set next-proposal-id (+ pid u1))
    (ok pid)
  )
)

;; Vote on a governance proposal (yes = true / no = false).
;; Weight equals the voter's current staked balance.
(define-public (vote-on-proposal (proposal-id uint) (yes bool))
  (let (
    (prop (unwrap! (map-get? proposals { id: proposal-id }) ERR-NOT-FOUND))
    (s    (get-staker-or-default tx-sender))
    (wt   (get staked-amount s))
  )
    (asserts! (is-eq (get status prop) u0) ERR-INVALID-STATUS)
    (asserts! (<= stacks-block-height (get voting-ends-at prop)) ERR-DEADLINE-PASSED)
    (asserts! (>= wt (var-get min-vote-stake)) ERR-INSUFFICIENT-STAKE)
    (asserts! (is-none (map-get? proposal-votes
                          { proposal-id: proposal-id, voter: tx-sender }))
              ERR-ALREADY-VOTED)
    (map-set proposal-votes { proposal-id: proposal-id, voter: tx-sender }
      { weight: wt, yes: yes })
    (map-set proposals { id: proposal-id }
      (merge prop {
        yes-votes: (if yes (+ (get yes-votes prop) wt) (get yes-votes prop)),
        no-votes:  (if yes (get no-votes prop) (+ (get no-votes prop) wt))
      })
    )
    (ok true)
  )
)

;; Execute a governance proposal once the voting period has ended.
;; Proposal passes if yes-votes > no-votes AND quorum is reached.
;; Applies the parameter change immediately on-chain.
(define-public (execute-proposal (proposal-id uint))
  (let (
    (prop             (unwrap! (map-get? proposals { id: proposal-id }) ERR-NOT-FOUND))
    (total-stake      (var-get total-staked))
    (quorum-threshold (/ (* total-stake (var-get quorum-bps)) u10000))
    (yes              (get yes-votes prop))
    (no               (get no-votes prop))
    (passed           (and (> yes no) (>= (+ yes no) quorum-threshold)))
  )
    (asserts! (is-eq (get status prop) u0) ERR-INVALID-STATUS)
    (asserts! (> stacks-block-height (get voting-ends-at prop)) ERR-DEADLINE-NOT-PASSED)
    (asserts! (not (get executed prop)) ERR-ALREADY-CLAIMED)
    (if passed
      (begin
        (let ((val (get new-value prop)) (pt (get prop-type prop)))
          (if (is-eq pt PROP-TYPE-MIN-STAKE)
            (var-set min-project-stake val)
            (if (is-eq pt PROP-TYPE-VOTE-PERIOD)
              (var-set voting-period-blocks val)
              (if (is-eq pt PROP-TYPE-QUORUM)
                (var-set quorum-bps val)
                (if (is-eq pt PROP-TYPE-REWARD-RATE)
                  (var-set assessor-reward-rate val)
                  false)
              )
            )
          )
        )
        (map-set proposals { id: proposal-id }
          (merge prop { status: u1, executed: true }))
      )
      (map-set proposals { id: proposal-id }
        (merge prop { status: u2 }))
    )
    (ok passed)
  )
)

;; ============================================================
;; PUBLIC: TREASURY MANAGEMENT
;; ============================================================

;; Anyone can fund the treasury (used to pay assessor rewards).
(define-public (fund-treasury (amount uint))
  (begin
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) amount))
    (ok amount)
  )
)

;; Contract owner can withdraw excess treasury funds to any recipient.
(define-public (withdraw-treasury (amount uint) (recipient principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (<= amount (var-get treasury-balance)) ERR-INVALID-AMOUNT)
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    (var-set treasury-balance (- (var-get treasury-balance) amount))
    (ok amount)
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

(define-read-only (get-project (project-id uint))
  (map-get? projects { id: project-id })
)

(define-read-only (get-project-vote (project-id uint) (voter principal))
  (map-get? project-votes { project-id: project-id, voter: voter })
)

(define-read-only (get-impact-assessment (project-id uint) (assessor principal))
  (map-get? impact-assessments { project-id: project-id, assessor: assessor })
)

(define-read-only (get-assessment-reaction
  (project-id uint) (assessor principal) (reactor principal))
  (map-get? assessment-reactions
    { project-id: project-id, assessor: assessor, reactor: reactor })
)

(define-read-only (get-contribution (project-id uint) (contributor principal))
  (map-get? project-contributions { project-id: project-id, contributor: contributor })
)

(define-read-only (get-staker-info (who principal))
  (get-staker-or-default who)
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { id: proposal-id })
)

(define-read-only (get-proposal-vote (proposal-id uint) (voter principal))
  (map-get? proposal-votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-protocol-params)
  {
    min-project-stake:       (var-get min-project-stake),
    min-vote-stake:          (var-get min-vote-stake),
    voting-period-blocks:    (var-get voting-period-blocks),
    challenge-period-blocks: (var-get challenge-period-blocks),
    quorum-bps:              (var-get quorum-bps),
    assessor-reward-rate:    (var-get assessor-reward-rate),
    total-staked:            (var-get total-staked),
    treasury-balance:        (var-get treasury-balance),
    next-project-id:         (var-get next-project-id),
    next-proposal-id:        (var-get next-proposal-id)
  }
)

(define-read-only (get-current-block)
  stacks-block-height
)
