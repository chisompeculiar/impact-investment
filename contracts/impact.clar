;; Catalyst Impact Investment Platform Smart Contract
;; Decentralized impact investing vehicle with measurable social and environmental outcomes

;; Define SIP-010 Fungible Token Trait
(define-trait investment-token-trait
    (
        (transfer (uint principal principal (optional (buff 34))) (response bool uint))
        (get-name () (response (string-ascii 32) uint))
        (get-symbol () (response (string-ascii 32) uint))
        (get-decimals () (response uint uint))
        (get-balance (principal) (response uint uint))
        (get-total-supply () (response uint uint))
        (get-token-uri () (response (optional (string-utf8 256)) uint))
    )
)

;; Constants
(define-constant platform-steward tx-sender)
(define-constant err-steward-access-only (err u200))
(define-constant err-investment-vehicle-not-found (err u201))
(define-constant err-unauthorized-participant (err u202))
(define-constant err-invalid-investment-state (err u203))
(define-constant err-insufficient-capital-pool (err u204))
(define-constant err-invalid-contribution-amount (err u205))
(define-constant err-invalid-token-contract (err u206))
(define-constant err-invalid-impact-metric (err u207))
(define-constant err-insufficient-validator-consensus (err u208))
(define-constant err-no-validator-participation (err u209))
(define-constant err-investment-period-expired (err u210))
(define-constant err-minimum-capital-not-reached (err u211))

;; Data Maps
(define-map impact-investment-vehicles
    { vehicle-id: uint }
    {
        fund-manager: principal,
        total-capital-target: uint,
        committed-capital: uint,
        available-capital: uint,
        investment-token: principal,
        vehicle-status: (string-ascii 20), ;; fundraising, active, completed, closed
        impact-thesis: (string-ascii 200),
        investment-period: uint,
        minimum-capital-threshold: uint
    }
)

(define-map investment-opportunities
    { opportunity-id: uint }
    {
        entrepreneur: principal,
        vehicle-id: uint,
        capital-request: uint,
        opportunity-status: (string-ascii 20), ;; submitted, under-review, approved, funded, completed
        impact-objectives: (list 3 {
            metric-description: (string-ascii 100),
            target-value: uint,
            measurement-period: uint,
            achievement-status: bool
        }),
        funding-disbursed: uint,
        due-diligence-score: uint
    }
)

(define-map capital-commitments
    { vehicle-id: uint, investor: principal }
    {
        committed-amount: uint,
        disbursed-amount: uint,
        commitment-timestamp: uint,
        investor-classification: (string-ascii 50)
    }
)

(define-map impact-validator-votes
    { opportunity-id: uint, validator: principal }
    { validation-score: uint, impact-assessment: (string-ascii 150) }
)

(define-map impact-measurement-results
    { opportunity-id: uint }
    {
        validator-consensus: uint,
        total-validator-participation: uint,
        impact-verification-status: (string-ascii 20),
        measurement-timestamp: uint
    }
)

;; Data Variables
(define-data-var current-vehicle-id uint u0)
(define-data-var current-opportunity-id uint u0)
(define-data-var minimum-investment-amount uint u10000000) ;; Minimum investment threshold
(define-data-var maximum-investment-amount uint u100000000000) ;; Maximum investment threshold
(define-data-var minimum-validator-participation uint u3) ;; Minimum validators required
(define-data-var impact-validation-threshold uint u70) ;; 70% validation score required
(define-data-var platform-fee-percentage uint u250) ;; 2.5% platform fee

;; Private Functions
(define-private (validate-vehicle-id (vehicle-id uint))
    (<= vehicle-id (var-get current-vehicle-id))
)

(define-private (validate-opportunity-id (opportunity-id uint))
    (<= opportunity-id (var-get current-opportunity-id))
)

(define-private (validate-investment-amount (amount uint))
    (and 
        (>= amount (var-get minimum-investment-amount))
        (<= amount (var-get maximum-investment-amount))
    )
)

(define-private (validate-impact-objectives (objectives (list 3 {
    metric-description: (string-ascii 100),
    target-value: uint,
    measurement-period: uint,
    achievement-status: bool
})))
    (and
        (> (len objectives) u0)
        (<= (len objectives) u3)
    )
)

(define-private (calculate-platform-fee (amount uint))
    (/ (* amount (var-get platform-fee-percentage)) u10000)
)

;; Public Functions

;; Create Impact Investment Vehicle
(define-public (create-investment-vehicle 
    (total-capital-target uint)
    (investment-token <investment-token-trait>)
    (impact-thesis (string-ascii 200))
    (investment-period uint)
    (minimum-capital-threshold uint))
    (let
        (
            (vehicle-id (+ (var-get current-vehicle-id) u1))
            (token-principal (contract-of investment-token))
            (current-block block-height)
        )
        ;; Check permissions
        (asserts! (is-eq tx-sender platform-steward) err-steward-access-only)
        ;; Validate capital target
        (asserts! (validate-investment-amount total-capital-target) err-invalid-contribution-amount)
        ;; Validate investment period
        (asserts! (> investment-period current-block) err-investment-period-expired)
        ;; Validate minimum threshold
        (asserts! (and (> minimum-capital-threshold u0) (<= minimum-capital-threshold total-capital-target)) err-minimum-capital-not-reached)
        ;; Check token contract validity
        (asserts! 
            (is-ok (contract-call? investment-token get-balance tx-sender)) 
            err-invalid-token-contract
        )
        
        (map-set impact-investment-vehicles
            { vehicle-id: vehicle-id }
            {
                fund-manager: tx-sender,
                total-capital-target: total-capital-target,
                committed-capital: u0,
                available-capital: u0,
                investment-token: token-principal,
                vehicle-status: "fundraising",
                impact-thesis: impact-thesis,
                investment-period: investment-period,
                minimum-capital-threshold: minimum-capital-threshold
            }
        )
        (var-set current-vehicle-id vehicle-id)
        (ok vehicle-id)
    )
)

;; Commit Capital to Investment Vehicle
(define-public (commit-capital 
    (vehicle-id uint)
    (commitment-amount uint)
    (investor-classification (string-ascii 50)))
    (let
        (
            (vehicle (unwrap! (map-get? impact-investment-vehicles { vehicle-id: vehicle-id }) err-investment-vehicle-not-found))
            (current-block block-height)
            (existing-commitment (map-get? capital-commitments { vehicle-id: vehicle-id, investor: tx-sender }))
        )
        ;; Validate vehicle ID and state
        (asserts! (validate-vehicle-id vehicle-id) err-investment-vehicle-not-found)
        (asserts! (is-eq (get vehicle-status vehicle) "fundraising") err-invalid-investment-state)
        ;; Check investment period
        (asserts! (< current-block (get investment-period vehicle)) err-investment-period-expired)
        ;; Validate commitment amount
        (asserts! (validate-investment-amount commitment-amount) err-invalid-contribution-amount)
        
        ;; Handle new or additional commitment
        (match existing-commitment
            current-commitment
            ;; Update existing commitment
            (map-set capital-commitments
                { vehicle-id: vehicle-id, investor: tx-sender }
                (merge current-commitment 
                    { committed-amount: (+ (get committed-amount current-commitment) commitment-amount) }
                )
            )
            ;; Create new commitment
            (map-set capital-commitments
                { vehicle-id: vehicle-id, investor: tx-sender }
                {
                    committed-amount: commitment-amount,
                    disbursed-amount: u0,
                    commitment-timestamp: current-block,
                    investor-classification: investor-classification
                }
            )
        )
        
        ;; Update vehicle committed capital
        (map-set impact-investment-vehicles
            { vehicle-id: vehicle-id }
            (merge vehicle 
                { committed-capital: (+ (get committed-capital vehicle) commitment-amount) }
            )
        )
        (ok true)
    )
)

;; Submit Investment Opportunity
(define-public (submit-investment-opportunity
    (vehicle-id uint)
    (capital-request uint)
    (impact-objectives (list 3 {
        metric-description: (string-ascii 100),
        target-value: uint,
        measurement-period: uint,
        achievement-status: bool
    })))
    (let
        (
            (opportunity-id (+ (var-get current-opportunity-id) u1))
            (vehicle (unwrap! (map-get? impact-investment-vehicles { vehicle-id: vehicle-id }) err-investment-vehicle-not-found))
        )
        ;; Validate vehicle ID and state
        (asserts! (validate-vehicle-id vehicle-id) err-investment-vehicle-not-found)
        (asserts! (is-eq (get vehicle-status vehicle) "active") err-invalid-investment-state)
        ;; Validate capital request
        (asserts! (validate-investment-amount capital-request) err-invalid-contribution-amount)
        (asserts! (<= capital-request (get available-capital vehicle)) err-insufficient-capital-pool)
        ;; Validate impact objectives
        (asserts! (validate-impact-objectives impact-objectives) err-invalid-impact-metric)
        
        (map-set investment-opportunities
            { opportunity-id: opportunity-id }
            {
                entrepreneur: tx-sender,
                vehicle-id: vehicle-id,
                capital-request: capital-request,
                opportunity-status: "submitted",
                impact-objectives: impact-objectives,
                funding-disbursed: u0,
                due-diligence-score: u0
            }
        )
        (var-set current-opportunity-id opportunity-id)
        (ok opportunity-id)
    )
)

;; Impact Validation by Certified Validators
(define-public (validate-impact-metrics (opportunity-id uint) (validation-score uint) (impact-assessment (string-ascii 150)))
    (let
        (
            (opportunity (unwrap! (map-get? investment-opportunities { opportunity-id: opportunity-id }) err-investment-vehicle-not-found))
            (vehicle (unwrap! (map-get? impact-investment-vehicles { vehicle-id: (get vehicle-id opportunity) }) err-investment-vehicle-not-found))
        )
        ;; Validate opportunity exists and is eligible for validation
        (asserts! (validate-opportunity-id opportunity-id) err-investment-vehicle-not-found)
        (asserts! (is-eq (get opportunity-status opportunity) "funded") err-invalid-investment-state)
        ;; Validate score range (0-100)
        (asserts! (<= validation-score u100) err-invalid-impact-metric)
        ;; Check if validator has already validated this opportunity
        (asserts! (is-none (map-get? impact-validator-votes { opportunity-id: opportunity-id, validator: tx-sender })) err-invalid-investment-state)
        
        ;; Record validator vote
        (map-set impact-validator-votes
            { opportunity-id: opportunity-id, validator: tx-sender }
            { validation-score: validation-score, impact-assessment: impact-assessment }
        )

        ;; Update measurement results
        (let
            (
                (current-results (default-to 
                    { validator-consensus: u0, total-validator-participation: u0, impact-verification-status: "pending", measurement-timestamp: u0 }
                    (map-get? impact-measurement-results { opportunity-id: opportunity-id })))
            )
            (map-set impact-measurement-results
                { opportunity-id: opportunity-id }
                (merge current-results
                    {
                        validator-consensus: (+ (get validator-consensus current-results) validation-score),
                        total-validator-participation: (+ (get total-validator-participation current-results) u1),
                        measurement-timestamp: block-height
                    }
                )
            )
        )
        (ok true)
    )
)

;; Activate Investment Vehicle (after fundraising)
(define-public (activate-investment-vehicle (vehicle-id uint))
    (let
        (
            (vehicle (unwrap! (map-get? impact-investment-vehicles { vehicle-id: vehicle-id }) err-investment-vehicle-not-found))
            (current-block block-height)
        )
        ;; Check permissions
        (asserts! (is-eq tx-sender (get fund-manager vehicle)) err-steward-access-only)
        ;; Check vehicle status
        (asserts! (is-eq (get vehicle-status vehicle) "fundraising") err-invalid-investment-state)
        ;; Check minimum capital threshold reached
        (asserts! (>= (get committed-capital vehicle) (get minimum-capital-threshold vehicle)) err-minimum-capital-not-reached)
        ;; Check investment period hasn't expired
        (asserts! (>= current-block (get investment-period vehicle)) err-investment-period-expired)
        
        ;; Activate vehicle and make capital available
        (map-set impact-investment-vehicles
            { vehicle-id: vehicle-id }
            (merge vehicle 
                { 
                    vehicle-status: "active",
                    available-capital: (get committed-capital vehicle)
                }
            )
        )
        (ok true)
    )
)

;; Finalize Investment Opportunity
(define-public (finalize-investment-decision (opportunity-id uint))
    (let
        (
            (opportunity (unwrap! (map-get? investment-opportunities { opportunity-id: opportunity-id }) err-investment-vehicle-not-found))
            (vehicle (unwrap! (map-get? impact-investment-vehicles { vehicle-id: (get vehicle-id opportunity) }) err-investment-vehicle-not-found))
            (measurement-results (default-to 
                { validator-consensus: u0, total-validator-participation: u0, impact-verification-status: "pending", measurement-timestamp: u0 }
                (map-get? impact-measurement-results { opportunity-id: opportunity-id })))
        )
        ;; Check permissions
        (asserts! (is-eq tx-sender (get fund-manager vehicle)) err-steward-access-only)
        ;; Check opportunity status
        (asserts! (is-eq (get opportunity-status opportunity) "under-review") err-invalid-investment-state)
        ;; Check minimum validator participation
        (asserts! (>= (get total-validator-participation measurement-results) (var-get minimum-validator-participation)) err-insufficient-validator-consensus)
        ;; Check validator consensus threshold
        (asserts! (> (get total-validator-participation measurement-results) u0) err-no-validator-participation)
        
        ;; Calculate average validation score
        (let
            (
                (average-score (/ (get validator-consensus measurement-results) (get total-validator-participation measurement-results)))
            )
            (if (>= average-score (var-get impact-validation-threshold))
                ;; Approve and fund opportunity
                (begin
                    (map-set investment-opportunities
                        { opportunity-id: opportunity-id }
                        (merge opportunity 
                            { 
                                opportunity-status: "approved",
                                funding-disbursed: (get capital-request opportunity),
                                due-diligence-score: average-score
                            }
                        )
                    )
                    ;; Update vehicle available capital
                    (map-set impact-investment-vehicles
                        { vehicle-id: (get vehicle-id opportunity) }
                        (merge vehicle 
                            { available-capital: (- (get available-capital vehicle) (get capital-request opportunity)) }
                        )
                    )
                    ;; Update measurement results
                    (map-set impact-measurement-results
                        { opportunity-id: opportunity-id }
                        (merge measurement-results { impact-verification-status: "approved" })
                    )
                    (ok true)
                )
                ;; Reject opportunity
                (begin
                    (map-set investment-opportunities
                        { opportunity-id: opportunity-id }
                        (merge opportunity 
                            { 
                                opportunity-status: "rejected",
                                due-diligence-score: average-score
                            }
                        )
                    )
                    (map-set impact-measurement-results
                        { opportunity-id: opportunity-id }
                        (merge measurement-results { impact-verification-status: "rejected" })
                    )
                    (ok true)
                )
            )
        )
    )
)

;; Get Investment Vehicle Information
(define-read-only (get-vehicle-information (vehicle-id uint))
    (ok (map-get? impact-investment-vehicles { vehicle-id: vehicle-id }))
)

;; Get Investment Opportunity Information
(define-read-only (get-opportunity-information (opportunity-id uint))
    (ok (map-get? investment-opportunities { opportunity-id: opportunity-id }))
)

;; Get Capital Commitment Information
(define-read-only (get-commitment-information (vehicle-id uint) (investor principal))
    (ok (map-get? capital-commitments { vehicle-id: vehicle-id, investor: investor }))
)

;; Get Impact Measurement Results
(define-read-only (get-impact-results (opportunity-id uint))
    (ok (default-to 
        { validator-consensus: u0, total-validator-participation: u0, impact-verification-status: "pending", measurement-timestamp: u0 }
        (map-get? impact-measurement-results { opportunity-id: opportunity-id })
    ))
)