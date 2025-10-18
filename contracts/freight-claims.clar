;; Freight Claims Management Smart Contract
;; Claims platform with damage reporting, investigation coordination,
;; settlement negotiation, and recovery processing

(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_CLAIM_NOT_FOUND (err u101))
(define-constant ERR_INVALID_CLAIM (err u102))
(define-constant ERR_INVALID_STATUS (err u103))
(define-constant ERR_INVESTIGATION_NOT_FOUND (err u104))
(define-constant ERR_SETTLEMENT_NOT_FOUND (err u105))

(define-data-var claim-counter uint u0)
(define-data-var investigation-counter uint u0)
(define-data-var settlement-counter uint u0)
(define-data-var total-claims-value uint u0)

(define-map freight-claims
  { claim-id: uint }
  {
    claimant: principal,
    carrier: principal,
    shipment-id: (string-ascii 50),
    damage-type: (string-ascii 50),
    damage-description: (string-ascii 200),
    claim-amount: uint,
    filing-date: uint,
    status: (string-ascii 20),
    evidence-hash: (string-ascii 64)
  }
)

(define-map damage-reports
  { claim-id: uint }
  {
    reporter: principal,
    damage-severity: uint,
    location: (string-ascii 100),
    weather-conditions: (string-ascii 50),
    cargo-condition: (string-ascii 50),
    witness-count: uint,
    photos-provided: bool
  }
)

(define-map investigations
  { investigation-id: uint }
  {
    claim-id: uint,
    investigator: principal,
    investigation-type: (string-ascii 50),
    start-date: uint,
    completion-date: (optional uint),
    findings: (string-ascii 200),
    liability-assessment: uint,
    recommendation: (string-ascii 100)
  }
)

(define-map settlements
  { settlement-id: uint }
  {
    claim-id: uint,
    negotiator: principal,
    initial-offer: uint,
    counter-offer: uint,
    final-amount: uint,
    settlement-date: (optional uint),
    payment-status: (string-ascii 20)
  }
)

(define-map recovery-processing
  { claim-id: uint }
  {
    recovery-agent: principal,
    subrogation-amount: uint,
    recovery-status: (string-ascii 20),
    third-party: (optional principal),
    recovery-date: (optional uint)
  }
)

(define-public (file-freight-claim (carrier principal) (shipment-id (string-ascii 50)) 
                                  (damage-type (string-ascii 50)) (damage-description (string-ascii 200))
                                  (claim-amount uint) (evidence-hash (string-ascii 64)))
  (let ((claim-id (+ (var-get claim-counter) u1)))
    (asserts! (> claim-amount u0) ERR_INVALID_CLAIM)
    (asserts! (> (len shipment-id) u0) ERR_INVALID_CLAIM)
    (asserts! (> (len damage-type) u0) ERR_INVALID_CLAIM)
    
    (map-set freight-claims
      { claim-id: claim-id }
      {
        claimant: tx-sender,
        carrier: carrier,
        shipment-id: shipment-id,
        damage-type: damage-type,
        damage-description: damage-description,
        claim-amount: claim-amount,
        filing-date: stacks-block-height,
        status: "filed",
        evidence-hash: evidence-hash
      }
    )
    
    (var-set claim-counter claim-id)
    (var-set total-claims-value (+ (var-get total-claims-value) claim-amount))
    (ok claim-id)
  )
)

(define-public (submit-damage-report (claim-id uint) (damage-severity uint) (location (string-ascii 100))
                                    (weather-conditions (string-ascii 50)) (cargo-condition (string-ascii 50))
                                    (witness-count uint) (photos-provided bool))
  (let ((claim (unwrap! (map-get? freight-claims { claim-id: claim-id })
                        ERR_CLAIM_NOT_FOUND)))
    (asserts! (or (is-eq tx-sender (get claimant claim))
                 (is-eq tx-sender (get carrier claim))) ERR_UNAUTHORIZED)
    (asserts! (<= damage-severity u10) ERR_INVALID_CLAIM)
    
    (map-set damage-reports
      { claim-id: claim-id }
      {
        reporter: tx-sender,
        damage-severity: damage-severity,
        location: location,
        weather-conditions: weather-conditions,
        cargo-condition: cargo-condition,
        witness-count: witness-count,
        photos-provided: photos-provided
      }
    )
    
    (map-set freight-claims
      { claim-id: claim-id }
      (merge claim { status: "under-review" })
    )
    
    (ok true)
  )
)

(define-public (initiate-investigation (claim-id uint) (investigation-type (string-ascii 50)))
  (let ((claim (unwrap! (map-get? freight-claims { claim-id: claim-id })
                        ERR_CLAIM_NOT_FOUND))
        (investigation-id (+ (var-get investigation-counter) u1)))
    (asserts! (is-eq (get status claim) "under-review") ERR_INVALID_STATUS)
    
    (map-set investigations
      { investigation-id: investigation-id }
      {
        claim-id: claim-id,
        investigator: tx-sender,
        investigation-type: investigation-type,
        start-date: stacks-block-height,
        completion-date: none,
        findings: "",
        liability-assessment: u0,
        recommendation: ""
      }
    )
    
    (map-set freight-claims
      { claim-id: claim-id }
      (merge claim { status: "investigating" })
    )
    
    (var-set investigation-counter investigation-id)
    (ok investigation-id)
  )
)

(define-public (complete-investigation (investigation-id uint) (findings (string-ascii 200))
                                     (liability-assessment uint) (recommendation (string-ascii 100)))
  (let ((investigation (unwrap! (map-get? investigations { investigation-id: investigation-id })
                               ERR_INVESTIGATION_NOT_FOUND)))
    (asserts! (is-eq (get investigator investigation) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (<= liability-assessment u100) ERR_INVALID_CLAIM)
    
    (map-set investigations
      { investigation-id: investigation-id }
      (merge investigation {
        completion-date: (some stacks-block-height),
        findings: findings,
        liability-assessment: liability-assessment,
        recommendation: recommendation
      })
    )
    
    (let ((claim (unwrap! (map-get? freight-claims { claim-id: (get claim-id investigation) })
                         ERR_CLAIM_NOT_FOUND)))
      (map-set freight-claims
        { claim-id: (get claim-id investigation) }
        (merge claim { status: "ready-for-settlement" })
      )
    )
    
    (ok liability-assessment)
  )
)

(define-public (initiate-settlement (claim-id uint) (initial-offer uint))
  (let ((claim (unwrap! (map-get? freight-claims { claim-id: claim-id })
                        ERR_CLAIM_NOT_FOUND))
        (settlement-id (+ (var-get settlement-counter) u1)))
    (asserts! (is-eq (get status claim) "ready-for-settlement") ERR_INVALID_STATUS)
    (asserts! (> initial-offer u0) ERR_INVALID_CLAIM)
    
    (map-set settlements
      { settlement-id: settlement-id }
      {
        claim-id: claim-id,
        negotiator: tx-sender,
        initial-offer: initial-offer,
        counter-offer: u0,
        final-amount: u0,
        settlement-date: none,
        payment-status: "negotiating"
      }
    )
    
    (map-set freight-claims
      { claim-id: claim-id }
      (merge claim { status: "negotiating" })
    )
    
    (var-set settlement-counter settlement-id)
    (ok settlement-id)
  )
)

(define-public (finalize-settlement (settlement-id uint) (final-amount uint))
  (let ((settlement (unwrap! (map-get? settlements { settlement-id: settlement-id })
                            ERR_SETTLEMENT_NOT_FOUND))
        (claim (unwrap! (map-get? freight-claims { claim-id: (get claim-id settlement) })
                       ERR_CLAIM_NOT_FOUND)))
    (asserts! (is-eq (get negotiator settlement) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (> final-amount u0) ERR_INVALID_CLAIM)
    
    (map-set settlements
      { settlement-id: settlement-id }
      (merge settlement {
        final-amount: final-amount,
        settlement-date: (some stacks-block-height),
        payment-status: "settled"
      })
    )
    
    (map-set freight-claims
      { claim-id: (get claim-id settlement) }
      (merge claim { status: "settled" })
    )
    
    (ok final-amount)
  )
)

(define-public (initiate-recovery (claim-id uint) (subrogation-amount uint))
  (let ((claim (unwrap! (map-get? freight-claims { claim-id: claim-id })
                        ERR_CLAIM_NOT_FOUND)))
    (asserts! (is-eq (get status claim) "settled") ERR_INVALID_STATUS)
    
    (map-set recovery-processing
      { claim-id: claim-id }
      {
        recovery-agent: tx-sender,
        subrogation-amount: subrogation-amount,
        recovery-status: "in-progress",
        third-party: none,
        recovery-date: none
      }
    )
    
    (ok true)
  )
)

(define-read-only (get-claim-details (claim-id uint))
  (map-get? freight-claims { claim-id: claim-id })
)

(define-read-only (get-damage-report (claim-id uint))
  (map-get? damage-reports { claim-id: claim-id })
)

(define-read-only (get-investigation-details (investigation-id uint))
  (map-get? investigations { investigation-id: investigation-id })
)

(define-read-only (get-settlement-details (settlement-id uint))
  (map-get? settlements { settlement-id: settlement-id })
)

(define-read-only (get-total-claims)
  (var-get claim-counter)
)

(define-read-only (get-total-claims-value)
  (var-get total-claims-value)
)
