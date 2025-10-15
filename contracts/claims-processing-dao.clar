;; Claims Processing DAO Contract
;; Process insurance claims through community voting, verify loss events,
;; calculate payouts, manage claims disputes, and distribute insurance coverage

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u2000))
(define-constant ERR_CLAIM_NOT_FOUND (err u2001))
(define-constant ERR_CLAIM_ALREADY_EXISTS (err u2002))
(define-constant ERR_INVALID_CLAIM_STATUS (err u2003))
(define-constant ERR_INSUFFICIENT_VOTES (err u2004))
(define-constant ERR_VOTING_PERIOD_ENDED (err u2005))
(define-constant ERR_ALREADY_VOTED (err u2006))
(define-constant ERR_INVALID_AMOUNT (err u2007))
(define-constant ERR_INSUFFICIENT_FUNDS (err u2008))
(define-constant ERR_DISPUTE_NOT_FOUND (err u2009))

(define-constant VOTING_PERIOD_BLOCKS u144) ;; ~24 hours
(define-constant MIN_VOTES_REQUIRED u5)
(define-constant APPROVAL_THRESHOLD u70) ;; 70% approval needed
(define-constant MAX_PAYOUT_PERCENTAGE u80) ;; 80% max payout
(define-constant DISPUTE_PERIOD_BLOCKS u288) ;; ~48 hours
(define-constant VALIDATOR_REWARD_RATE u100) ;; 1% reward for validators

;; Claim Status Types
(define-constant STATUS_PENDING "pending")
(define-constant STATUS_VOTING "voting")
(define-constant STATUS_APPROVED "approved")
(define-constant STATUS_REJECTED "rejected")
(define-constant STATUS_DISPUTED "disputed")
(define-constant STATUS_PAID "paid")

;; Data Variables
(define-data-var next-claim-id uint u1)
(define-data-var total-claims-processed uint u0)
(define-data-var total-payouts-made uint u0)
(define-data-var dao-treasury uint u0)
(define-data-var claims-processing-enabled bool true)

;; Data Maps
(define-map insurance-claims
    { claim-id: uint }
    {
        claimant: principal,
        asset-id: (string-ascii 64),
        loss-amount: uint,
        coverage-amount: uint,
        loss-description: (string-ascii 256),
        evidence-hash: (string-ascii 64),
        claim-status: (string-ascii 16),
        submission-block: uint,
        voting-end-block: uint,
        final-decision-block: uint,
        payout-amount: uint
    }
)

(define-map claim-votes
    { claim-id: uint, voter: principal }
    {
        vote: bool,
        voting-power: uint,
        vote-block: uint,
        reason: (string-ascii 128)
    }
)

(define-map claim-vote-summary
    { claim-id: uint }
    {
        total-votes: uint,
        approval-votes: uint,
        rejection-votes: uint,
        total-voting-power: uint,
        approval-power: uint
    }
)

(define-map loss-verification
    { claim-id: uint }
    {
        verified: bool,
        verifier: principal,
        verification-block: uint,
        loss-confirmed: bool,
        actual-loss-amount: uint,
        verification-notes: (string-ascii 256)
    }
)

(define-map claim-disputes
    { claim-id: uint }
    {
        disputer: principal,
        dispute-reason: (string-ascii 256),
        dispute-block: uint,
        dispute-resolved: bool,
        resolution: (string-ascii 128),
        resolver: principal
    }
)

(define-map validator-registry
    principal 
    {
        is-validator: bool,
        validation-count: uint,
        accuracy-score: uint,
        total-rewards-earned: uint,
        last-active-block: uint
    }
)

(define-map voting-power
    principal
    {
        power: uint,
        last-updated: uint
    }
)

;; Private Functions

(define-private (is-authorized (user principal))
    (or 
        (is-eq user CONTRACT_OWNER)
        (get is-validator (default-to { is-validator: false, validation-count: u0, accuracy-score: u0, total-rewards-earned: u0, last-active-block: u0 } 
                                      (map-get? validator-registry user)))
    )
)

(define-private (calculate-payout (loss-amount uint) (coverage-amount uint))
    (let (
        (max-payout (/ (* coverage-amount MAX_PAYOUT_PERCENTAGE) u100))
        (actual-payout (if (<= loss-amount max-payout) loss-amount max-payout))
    )
    actual-payout)
)

(define-private (get-user-voting-power (user principal))
    (get power (default-to { power: u1, last-updated: u0 } (map-get? voting-power user)))
)

(define-private (update-vote-summary (claim-id uint) (vote bool) (power uint))
    (let (
        (current-summary (default-to 
            { total-votes: u0, approval-votes: u0, rejection-votes: u0, 
              total-voting-power: u0, approval-power: u0 }
            (map-get? claim-vote-summary { claim-id: claim-id })))
    )
    (map-set claim-vote-summary
        { claim-id: claim-id }
        {
            total-votes: (+ (get total-votes current-summary) u1),
            approval-votes: (+ (get approval-votes current-summary) (if vote u1 u0)),
            rejection-votes: (+ (get rejection-votes current-summary) (if vote u0 u1)),
            total-voting-power: (+ (get total-voting-power current-summary) power),
            approval-power: (+ (get approval-power current-summary) (if vote power u0))
        })
    )
)

(define-private (is-voting-period-active (claim-id uint))
    (match (map-get? insurance-claims { claim-id: claim-id })
        claim-data (< block-height (get voting-end-block claim-data))
        false
    )
)

(define-private (calculate-approval-percentage (claim-id uint))
    (let (
        (summary (unwrap! (map-get? claim-vote-summary { claim-id: claim-id }) u0))
        (total-power (get total-voting-power summary))
        (approval-power (get approval-power summary))
    )
    (if (> total-power u0)
        (/ (* approval-power u100) total-power)
        u0))
)

;; Public Functions

;; Submit a new insurance claim
(define-public (submit-claim
    (asset-id (string-ascii 64))
    (loss-amount uint)
    (coverage-amount uint)
    (loss-description (string-ascii 256))
    (evidence-hash (string-ascii 64))
)
    (begin
        (asserts! (var-get claims-processing-enabled) ERR_UNAUTHORIZED)
        (asserts! (> loss-amount u0) ERR_INVALID_AMOUNT)
        (asserts! (> coverage-amount u0) ERR_INVALID_AMOUNT)
        
        (let (
            (claim-id (var-get next-claim-id))
            (voting-end (+ block-height VOTING_PERIOD_BLOCKS))
        )
        (map-set insurance-claims
            { claim-id: claim-id }
            {
                claimant: tx-sender,
                asset-id: asset-id,
                loss-amount: loss-amount,
                coverage-amount: coverage-amount,
                loss-description: loss-description,
                evidence-hash: evidence-hash,
                claim-status: STATUS_VOTING,
                submission-block: block-height,
                voting-end-block: voting-end,
                final-decision-block: u0,
                payout-amount: u0
            }
        )
        (var-set next-claim-id (+ claim-id u1))
        (ok claim-id))
    )
)

;; Vote on a claim
(define-public (vote-on-claim
    (claim-id uint)
    (vote bool)
    (reason (string-ascii 128))
)
    (begin
        (asserts! (var-get claims-processing-enabled) ERR_UNAUTHORIZED)
        (asserts! (is-some (map-get? insurance-claims { claim-id: claim-id })) ERR_CLAIM_NOT_FOUND)
        (asserts! (is-voting-period-active claim-id) ERR_VOTING_PERIOD_ENDED)
        (asserts! (is-none (map-get? claim-votes { claim-id: claim-id, voter: tx-sender })) ERR_ALREADY_VOTED)
        
        (let (
            (voter-power (get-user-voting-power tx-sender))
        )
        (map-set claim-votes
            { claim-id: claim-id, voter: tx-sender }
            {
                vote: vote,
                voting-power: voter-power,
                vote-block: block-height,
                reason: reason
            }
        )
        (update-vote-summary claim-id vote voter-power)
        (ok true))
    )
)

;; Verify loss event
(define-public (verify-loss-event
    (claim-id uint)
    (loss-confirmed bool)
    (actual-loss-amount uint)
    (verification-notes (string-ascii 256))
)
    (begin
        (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
        (asserts! (is-some (map-get? insurance-claims { claim-id: claim-id })) ERR_CLAIM_NOT_FOUND)
        
        (map-set loss-verification
            { claim-id: claim-id }
            {
                verified: true,
                verifier: tx-sender,
                verification-block: block-height,
                loss-confirmed: loss-confirmed,
                actual-loss-amount: actual-loss-amount,
                verification-notes: verification-notes
            }
        )
        (ok true)
    )
)

;; Finalize claim decision
(define-public (finalize-claim (claim-id uint))
    (begin
        (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
        
        (let (
            (claim-data (unwrap! (map-get? insurance-claims { claim-id: claim-id }) ERR_CLAIM_NOT_FOUND))
            (vote-summary (unwrap! (map-get? claim-vote-summary { claim-id: claim-id }) ERR_INSUFFICIENT_VOTES))
            (approval-rate (calculate-approval-percentage claim-id))
        )
        (asserts! (>= block-height (get voting-end-block claim-data)) ERR_VOTING_PERIOD_ENDED)
        (asserts! (>= (get total-votes vote-summary) MIN_VOTES_REQUIRED) ERR_INSUFFICIENT_VOTES)
        
        (let (
            (approved (>= approval-rate APPROVAL_THRESHOLD))
            (new-status (if approved STATUS_APPROVED STATUS_REJECTED))
            (payout (if approved 
                        (calculate-payout (get loss-amount claim-data) (get coverage-amount claim-data))
                        u0))
        )
        (map-set insurance-claims
            { claim-id: claim-id }
            (merge claim-data {
                claim-status: new-status,
                final-decision-block: block-height,
                payout-amount: payout
            })
        )
        (var-set total-claims-processed (+ (var-get total-claims-processed) u1))
        (if approved
            (var-set total-payouts-made (+ (var-get total-payouts-made) payout))
            true
        )
        (ok { approved: approved, payout: payout })))
    )
)

;; Dispute a claim decision
(define-public (dispute-claim
    (claim-id uint)
    (dispute-reason (string-ascii 256))
)
    (begin
        (asserts! (var-get claims-processing-enabled) ERR_UNAUTHORIZED)
        
        (let (
            (claim-data (unwrap! (map-get? insurance-claims { claim-id: claim-id }) ERR_CLAIM_NOT_FOUND))
        )
        (asserts! (< block-height (+ (get final-decision-block claim-data) DISPUTE_PERIOD_BLOCKS)) ERR_VOTING_PERIOD_ENDED)
        
        (map-set claim-disputes
            { claim-id: claim-id }
            {
                disputer: tx-sender,
                dispute-reason: dispute-reason,
                dispute-block: block-height,
                dispute-resolved: false,
                resolution: "",
                resolver: tx-sender
            }
        )
        
        (map-set insurance-claims
            { claim-id: claim-id }
            (merge claim-data { claim-status: STATUS_DISPUTED })
        )
        (ok true))
    )
)

;; Process approved payout
(define-public (process-payout (claim-id uint))
    (begin
        (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
        
        (let (
            (claim-data (unwrap! (map-get? insurance-claims { claim-id: claim-id }) ERR_CLAIM_NOT_FOUND))
        )
        (asserts! (is-eq (get claim-status claim-data) STATUS_APPROVED) ERR_INVALID_CLAIM_STATUS)
        (asserts! (>= (var-get dao-treasury) (get payout-amount claim-data)) ERR_INSUFFICIENT_FUNDS)
        
        (var-set dao-treasury (- (var-get dao-treasury) (get payout-amount claim-data)))
        (map-set insurance-claims
            { claim-id: claim-id }
            (merge claim-data { claim-status: STATUS_PAID })
        )
        (ok (get payout-amount claim-data)))
    )
)

;; Administrative Functions

(define-public (add-validator (validator principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (map-set validator-registry
            validator
            {
                is-validator: true,
                validation-count: u0,
                accuracy-score: u100,
                total-rewards-earned: u0,
                last-active-block: block-height
            }
        )
        (ok true)
    )
)

(define-public (set-voting-power (user principal) (power uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (map-set voting-power
            user
            {
                power: power,
                last-updated: block-height
            }
        )
        (ok true)
    )
)

(define-public (fund-treasury (amount uint))
    (begin
        (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
        (var-set dao-treasury (+ (var-get dao-treasury) amount))
        (ok (var-get dao-treasury))
    )
)

(define-public (toggle-claims-processing (enabled bool))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (var-set claims-processing-enabled enabled)
        (ok enabled)
    )
)

;; Read-only Functions

(define-read-only (get-claim-data (claim-id uint))
    (map-get? insurance-claims { claim-id: claim-id })
)

(define-read-only (get-claim-votes (claim-id uint) (voter principal))
    (map-get? claim-votes { claim-id: claim-id, voter: voter })
)

(define-read-only (get-vote-summary (claim-id uint))
    (map-get? claim-vote-summary { claim-id: claim-id })
)

(define-read-only (get-loss-verification (claim-id uint))
    (map-get? loss-verification { claim-id: claim-id })
)

(define-read-only (get-dispute-info (claim-id uint))
    (map-get? claim-disputes { claim-id: claim-id })
)

(define-read-only (get-processing-stats)
    {
        total-claims: (var-get total-claims-processed),
        total-payouts: (var-get total-payouts-made),
        treasury-balance: (var-get dao-treasury),
        next-claim-id: (var-get next-claim-id),
        processing-enabled: (var-get claims-processing-enabled)
    }
)

(define-read-only (get-validator-info (validator principal))
    (map-get? validator-registry validator)
)

(define-read-only (get-user-voting-power-info (user principal))
    (map-get? voting-power user)
)
