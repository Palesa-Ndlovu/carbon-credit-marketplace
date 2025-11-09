;; title: carbon-offset-registry
;; version: 1.0.0
;; summary: Manages verified carbon reduction projects with automatic credit minting
;; description: Handles automatic credit issuance based on measured environmental impact,
;;              maintains trading mechanisms for credit exchange, and provides compliance reporting.

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_ALREADY_EXISTS (err u102))
(define-constant ERR_INSUFFICIENT_BALANCE (err u103))
(define-constant ERR_INVALID_AMOUNT (err u104))
(define-constant ERR_NOT_VERIFIED (err u105))
(define-constant ERR_ALREADY_RETIRED (err u106))

;; Project type constants
(define-constant PROJECT_TYPE_REFORESTATION u1)
(define-constant PROJECT_TYPE_RENEWABLE_ENERGY u2)
(define-constant PROJECT_TYPE_CARBON_CAPTURE u3)
(define-constant PROJECT_TYPE_ENERGY_EFFICIENCY u4)
(define-constant PROJECT_TYPE_OTHER u5)

;; Data Variables
(define-data-var total-projects uint u0)
(define-data-var total-credits-minted uint u0)
(define-data-var total-credits-retired uint u0)
(define-data-var total-verifiers uint u0)

;; Data Maps

;; Carbon offset projects
(define-map projects
  uint
  {
    project-id: uint,
    project-owner: principal,
    project-name: (string-ascii 100),
    project-type: uint,
    location: (string-ascii 100),
    description: (string-ascii 200),
    registered-at: uint,
    verified: bool,
    verifier: (optional principal),
    total-impact: uint,
    active: bool
  }
)

;; Credit balances
(define-map credit-balances
  principal
  uint
)

;; Retired credits
(define-map retired-credits
  principal
  uint
)

;; Credit issuances
(define-map credit-issuances
  uint
  {
    issuance-id: uint,
    project-id: uint,
    amount: uint,
    issued-to: principal,
    issued-at: uint,
    impact-measurement: uint,
    verified-by: principal
  }
)

;; Credit transfers
(define-map credit-transfers
  uint
  {
    transfer-id: uint,
    from: principal,
    to: principal,
    amount: uint,
    timestamp: uint,
    price: uint
  }
)

;; Credit retirements
(define-map credit-retirements
  uint
  {
    retirement-id: uint,
    owner: principal,
    amount: uint,
    retired-at: uint,
    reason: (string-ascii 200)
  }
)

;; Verifiers
(define-map verifiers
  principal
  {
    verifier-id: principal,
    name: (string-ascii 100),
    registered-at: uint,
    verified-count: uint,
    active: bool
  }
)

;; Impact measurements
(define-map impact-measurements
  { project-id: uint, measurement-id: uint }
  {
    measured-impact: uint,
    measured-at: uint,
    measured-by: principal,
    verified: bool
  }
)

;; Counters
(define-data-var issuance-counter uint u0)
(define-data-var transfer-counter uint u0)
(define-data-var retirement-counter uint u0)

;; Public Functions

;; Register a verifier
(define-public (register-verifier (name (string-ascii 100)))
  (let
    (
      (verifier tx-sender)
    )
    (asserts! (is-none (map-get? verifiers verifier)) ERR_ALREADY_EXISTS)
    (map-set verifiers verifier {
      verifier-id: verifier,
      name: name,
      registered-at: burn-block-height,
      verified-count: u0,
      active: true
    })
    (var-set total-verifiers (+ (var-get total-verifiers) u1))
    (ok true)
  )
)

;; Register a carbon offset project
(define-public (register-project
    (project-name (string-ascii 100))
    (project-type uint)
    (location (string-ascii 100))
    (description (string-ascii 200))
  )
  (let
    (
      (project-id (+ (var-get total-projects) u1))
      (owner tx-sender)
    )
    (map-set projects project-id {
      project-id: project-id,
      project-owner: owner,
      project-name: project-name,
      project-type: project-type,
      location: location,
      description: description,
      registered-at: burn-block-height,
      verified: false,
      verifier: none,
      total-impact: u0,
      active: true
    })
    (var-set total-projects project-id)
    (ok project-id)
  )
)

;; Verify a project
(define-public (verify-project (project-id uint))
  (let
    (
      (project (unwrap! (map-get? projects project-id) ERR_NOT_FOUND))
      (verifier tx-sender)
      (verifier-data (unwrap! (map-get? verifiers verifier) ERR_UNAUTHORIZED))
    )
    (asserts! (get active verifier-data) ERR_UNAUTHORIZED)
    (map-set projects project-id
      (merge project {
        verified: true,
        verifier: (some verifier)
      })
    )
    (map-set verifiers verifier
      (merge verifier-data {
        verified-count: (+ (get verified-count verifier-data) u1)
      })
    )
    (ok true)
  )
)

;; Record impact measurement
(define-public (record-impact
    (project-id uint)
    (measured-impact uint)
    (measurement-id uint)
  )
  (let
    (
      (project (unwrap! (map-get? projects project-id) ERR_NOT_FOUND))
      (measurer tx-sender)
    )
    (asserts! (or
      (is-eq (get project-owner project) measurer)
      (is-some (map-get? verifiers measurer))
    ) ERR_UNAUTHORIZED)
    (map-set impact-measurements { project-id: project-id, measurement-id: measurement-id } {
      measured-impact: measured-impact,
      measured-at: burn-block-height,
      measured-by: measurer,
      verified: false
    })
    (ok true)
  )
)

;; Mint carbon credits
(define-public (mint-credits
    (project-id uint)
    (amount uint)
    (impact-measurement uint)
  )
  (let
    (
      (project (unwrap! (map-get? projects project-id) ERR_NOT_FOUND))
      (issuance-id (+ (var-get issuance-counter) u1))
      (verifier tx-sender)
    )
    (asserts! (get verified project) ERR_NOT_VERIFIED)
    (asserts! (is-some (map-get? verifiers verifier)) ERR_UNAUTHORIZED)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    
    ;; Mint credits to project owner
    (let
      (
        (owner (get project-owner project))
        (current-balance (default-to u0 (map-get? credit-balances owner)))
      )
      (map-set credit-balances owner (+ current-balance amount))
      (map-set credit-issuances issuance-id {
        issuance-id: issuance-id,
        project-id: project-id,
        amount: amount,
        issued-to: owner,
        issued-at: burn-block-height,
        impact-measurement: impact-measurement,
        verified-by: verifier
      })
      (map-set projects project-id
        (merge project {
          total-impact: (+ (get total-impact project) impact-measurement)
        })
      )
      (var-set issuance-counter issuance-id)
      (var-set total-credits-minted (+ (var-get total-credits-minted) amount))
      (ok issuance-id)
    )
  )
)

;; Transfer credits
(define-public (transfer-credits (to principal) (amount uint) (price uint))
  (let
    (
      (from tx-sender)
      (from-balance (default-to u0 (map-get? credit-balances from)))
      (to-balance (default-to u0 (map-get? credit-balances to)))
      (transfer-id (+ (var-get transfer-counter) u1))
    )
    (asserts! (>= from-balance amount) ERR_INSUFFICIENT_BALANCE)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    
    (map-set credit-balances from (- from-balance amount))
    (map-set credit-balances to (+ to-balance amount))
    (map-set credit-transfers transfer-id {
      transfer-id: transfer-id,
      from: from,
      to: to,
      amount: amount,
      timestamp: burn-block-height,
      price: price
    })
    (var-set transfer-counter transfer-id)
    (ok transfer-id)
  )
)

;; Retire credits
(define-public (retire-credits (amount uint) (reason (string-ascii 200)))
  (let
    (
      (owner tx-sender)
      (balance (default-to u0 (map-get? credit-balances owner)))
      (retired (default-to u0 (map-get? retired-credits owner)))
      (retirement-id (+ (var-get retirement-counter) u1))
    )
    (asserts! (>= balance amount) ERR_INSUFFICIENT_BALANCE)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    
    (map-set credit-balances owner (- balance amount))
    (map-set retired-credits owner (+ retired amount))
    (map-set credit-retirements retirement-id {
      retirement-id: retirement-id,
      owner: owner,
      amount: amount,
      retired-at: burn-block-height,
      reason: reason
    })
    (var-set retirement-counter retirement-id)
    (var-set total-credits-retired (+ (var-get total-credits-retired) amount))
    (ok retirement-id)
  )
)

;; Read-only Functions

;; Get project details
(define-read-only (get-project (project-id uint))
  (ok (map-get? projects project-id))
)

;; Get credit balance
(define-read-only (get-balance (account principal))
  (ok (default-to u0 (map-get? credit-balances account)))
)

;; Get retired credits
(define-read-only (get-retired-balance (account principal))
  (ok (default-to u0 (map-get? retired-credits account)))
)

;; Get verifier info
(define-read-only (get-verifier (verifier principal))
  (ok (map-get? verifiers verifier))
)

;; Get issuance details
(define-read-only (get-issuance (issuance-id uint))
  (ok (map-get? credit-issuances issuance-id))
)

;; Get transfer details
(define-read-only (get-transfer (transfer-id uint))
  (ok (map-get? credit-transfers transfer-id))
)

;; Get retirement details
(define-read-only (get-retirement (retirement-id uint))
  (ok (map-get? credit-retirements retirement-id))
)

;; Get impact measurement
(define-read-only (get-impact-measurement (project-id uint) (measurement-id uint))
  (ok (map-get? impact-measurements { project-id: project-id, measurement-id: measurement-id }))
)

;; Get marketplace statistics
(define-read-only (get-statistics)
  (ok {
    total-projects: (var-get total-projects),
    total-credits-minted: (var-get total-credits-minted),
    total-credits-retired: (var-get total-credits-retired),
    total-verifiers: (var-get total-verifiers),
    active-credits: (- (var-get total-credits-minted) (var-get total-credits-retired))
  })
)

