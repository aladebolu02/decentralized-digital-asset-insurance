;; Asset Risk Assessor Contract
;; Assess risks for various digital assets, calculate insurance premiums, 
;; evaluate protocol security, track asset volatility, and manage underwriting decisions

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u1000))
(define-constant ERR_INVALID_ASSET (err u1001))
(define-constant ERR_INVALID_RISK_SCORE (err u1002))
(define-constant ERR_ASSET_EXISTS (err u1003))
(define-constant ERR_ASSET_NOT_FOUND (err u1004))
(define-constant MIN_RISK_SCORE u1)
(define-constant MAX_RISK_SCORE u100)
(define-constant BASE_PREMIUM_RATE u500) ;; 5% in basis points
(define-constant VOLATILITY_MULTIPLIER u200) ;; 2x multiplier
(define-constant SECURITY_DISCOUNT u100) ;; 1% discount for high security

;; Data Variables
(define-data-var total-assets-assessed uint u0)
(define-data-var total-premiums-calculated uint u0)
(define-data-var risk-assessment-enabled bool true)

;; Data Maps
(define-map asset-registry
    { asset-id: (string-ascii 64) }
    {
        asset-type: (string-ascii 32),
        risk-score: uint,
        security-rating: uint,
        volatility-index: uint,
        premium-rate: uint,
        last-assessed: uint,
        is-active: bool
    }
)

(define-map protocol-security-scores
    { protocol: (string-ascii 64) }
    {
        security-score: uint,
        audit-count: uint,
        vulnerability-count: uint,
        last-audit-date: uint,
        risk-level: (string-ascii 16)
    }
)

(define-map volatility-tracker
    { asset-id: (string-ascii 64), period: uint }
    {
        volatility-score: uint,
        price-changes: uint,
        max-drawdown: uint,
        assessment-date: uint
    }
)

(define-map underwriting-decisions
    { asset-id: (string-ascii 64), applicant: principal }
    {
        decision: (string-ascii 16),
        premium-quoted: uint,
        coverage-amount: uint,
        decision-date: uint,
        underwriter: principal
    }
)

;; Authorization Map
(define-map authorized-assessors principal bool)

;; Private Functions

(define-private (is-authorized (user principal))
    (or 
        (is-eq user CONTRACT_OWNER)
        (default-to false (map-get? authorized-assessors user))
    )
)

(define-private (calculate-risk-weighted-premium (base-premium uint) (risk-score uint) (volatility uint))
    (let (
        (risk-multiplier (/ (* risk-score u100) MAX_RISK_SCORE))
        (volatility-adjustment (/ (* volatility VOLATILITY_MULTIPLIER) u100))
        (adjusted-premium (+ base-premium risk-multiplier volatility-adjustment))
    )
    adjusted-premium)
)

(define-private (get-security-discount (security-rating uint))
    (if (>= security-rating u80)
        SECURITY_DISCOUNT
        u0
    )
)

(define-private (validate-risk-score (score uint))
    (and (>= score MIN_RISK_SCORE) (<= score MAX_RISK_SCORE))
)

(define-private (update-assessment-stats)
    (begin
        (var-set total-assets-assessed (+ (var-get total-assets-assessed) u1))
        true
    )
)

;; Public Functions

;; Register a new digital asset for risk assessment
(define-public (register-asset 
    (asset-id (string-ascii 64))
    (asset-type (string-ascii 32))
    (initial-risk-score uint)
    (security-rating uint)
    (volatility-index uint)
)
    (begin
        (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
        (asserts! (validate-risk-score initial-risk-score) ERR_INVALID_RISK_SCORE)
        (asserts! (is-none (map-get? asset-registry { asset-id: asset-id })) ERR_ASSET_EXISTS)
        (asserts! (var-get risk-assessment-enabled) ERR_UNAUTHORIZED)
        
        (let (
            (premium-rate (calculate-risk-weighted-premium 
                BASE_PREMIUM_RATE 
                initial-risk-score 
                volatility-index
            ))
        )
        (map-set asset-registry
            { asset-id: asset-id }
            {
                asset-type: asset-type,
                risk-score: initial-risk-score,
                security-rating: security-rating,
                volatility-index: volatility-index,
                premium-rate: premium-rate,
                last-assessed: block-height,
                is-active: true
            }
        )
        (update-assessment-stats)
        (ok asset-id))
    )
)

;; Update risk assessment for existing asset
(define-public (update-risk-assessment
    (asset-id (string-ascii 64))
    (new-risk-score uint)
    (new-security-rating uint)
    (new-volatility-index uint)
)
    (begin
        (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
        (asserts! (validate-risk-score new-risk-score) ERR_INVALID_RISK_SCORE)
        (asserts! (var-get risk-assessment-enabled) ERR_UNAUTHORIZED)
        
        (let (
            (asset-data (unwrap! (map-get? asset-registry { asset-id: asset-id }) ERR_ASSET_NOT_FOUND))
            (new-premium-rate (calculate-risk-weighted-premium 
                BASE_PREMIUM_RATE 
                new-risk-score 
                new-volatility-index
            ))
        )
        (map-set asset-registry
            { asset-id: asset-id }
            (merge asset-data {
                risk-score: new-risk-score,
                security-rating: new-security-rating,
                volatility-index: new-volatility-index,
                premium-rate: new-premium-rate,
                last-assessed: block-height
            })
        )
        (ok new-premium-rate))
    )
)

;; Record protocol security assessment
(define-public (assess-protocol-security
    (protocol (string-ascii 64))
    (security-score uint)
    (audit-count uint)
    (vulnerability-count uint)
    (risk-level (string-ascii 16))
)
    (begin
        (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
        (asserts! (validate-risk-score security-score) ERR_INVALID_RISK_SCORE)
        
        (map-set protocol-security-scores
            { protocol: protocol }
            {
                security-score: security-score,
                audit-count: audit-count,
                vulnerability-count: vulnerability-count,
                last-audit-date: block-height,
                risk-level: risk-level
            }
        )
        (ok security-score)
    )
)

;; Track asset volatility over time
(define-public (record-volatility-data
    (asset-id (string-ascii 64))
    (period uint)
    (volatility-score uint)
    (price-changes uint)
    (max-drawdown uint)
)
    (begin
        (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
        (asserts! (validate-risk-score volatility-score) ERR_INVALID_RISK_SCORE)
        
        (map-set volatility-tracker
            { asset-id: asset-id, period: period }
            {
                volatility-score: volatility-score,
                price-changes: price-changes,
                max-drawdown: max-drawdown,
                assessment-date: block-height
            }
        )
        (ok volatility-score)
    )
)

;; Make underwriting decision
(define-public (make-underwriting-decision
    (asset-id (string-ascii 64))
    (applicant principal)
    (decision (string-ascii 16))
    (coverage-amount uint)
)
    (begin
        (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
        (asserts! (var-get risk-assessment-enabled) ERR_UNAUTHORIZED)
        
        (let (
            (asset-data (unwrap! (map-get? asset-registry { asset-id: asset-id }) ERR_ASSET_NOT_FOUND))
            (premium-quoted (/ (* coverage-amount (get premium-rate asset-data)) u10000))
        )
        (map-set underwriting-decisions
            { asset-id: asset-id, applicant: applicant }
            {
                decision: decision,
                premium-quoted: premium-quoted,
                coverage-amount: coverage-amount,
                decision-date: block-height,
                underwriter: tx-sender
            }
        )
        (var-set total-premiums-calculated (+ (var-get total-premiums-calculated) premium-quoted))
        (ok premium-quoted))
    )
)

;; Administrative Functions

(define-public (add-authorized-assessor (assessor principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (map-set authorized-assessors assessor true)
        (ok true)
    )
)

(define-public (remove-authorized-assessor (assessor principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (map-delete authorized-assessors assessor)
        (ok true)
    )
)

(define-public (toggle-risk-assessment (enabled bool))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (var-set risk-assessment-enabled enabled)
        (ok enabled)
    )
)

;; Read-only Functions

(define-read-only (get-asset-data (asset-id (string-ascii 64)))
    (map-get? asset-registry { asset-id: asset-id })
)

(define-read-only (get-protocol-security (protocol (string-ascii 64)))
    (map-get? protocol-security-scores { protocol: protocol })
)

(define-read-only (get-volatility-data (asset-id (string-ascii 64)) (period uint))
    (map-get? volatility-tracker { asset-id: asset-id, period: period })
)

(define-read-only (get-underwriting-decision (asset-id (string-ascii 64)) (applicant principal))
    (map-get? underwriting-decisions { asset-id: asset-id, applicant: applicant })
)

(define-read-only (get-assessment-stats)
    {
        total-assets: (var-get total-assets-assessed),
        total-premiums: (var-get total-premiums-calculated),
        assessment-enabled: (var-get risk-assessment-enabled)
    }
)

(define-read-only (is-assessor-authorized (assessor principal))
    (default-to false (map-get? authorized-assessors assessor))
)
