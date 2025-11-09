;; title: product-lifecycle-tracker
;; version: 1.0.0
;; summary: Records immutable product journey data from manufacturing to delivery
;; description: Manages sustainability metrics and carbon footprint calculations, handles quality
;;              checkpoints and certifications, and provides consumer-facing transparency dashboards.

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_ALREADY_EXISTS (err u102))
(define-constant ERR_INVALID_PARAMS (err u103))
(define-constant ERR_INVALID_STATUS (err u104))
(define-constant ERR_NOT_CUSTODIAN (err u105))

;; Event type constants
(define-constant EVENT_TYPE_MANUFACTURED u1)
(define-constant EVENT_TYPE_TRANSFERRED u2)
(define-constant EVENT_TYPE_PROCESSED u3)
(define-constant EVENT_TYPE_QUALITY_CHECK u4)
(define-constant EVENT_TYPE_CERTIFIED u5)
(define-constant EVENT_TYPE_DELIVERED u6)

;; Product status constants
(define-constant STATUS_MANUFACTURED u1)
(define-constant STATUS_IN_TRANSIT u2)
(define-constant STATUS_IN_PROCESSING u3)
(define-constant STATUS_QUALITY_CHECK u4)
(define-constant STATUS_DELIVERED u5)

;; Data Variables
(define-data-var total-products uint u0)
(define-data-var total-events uint u0)
(define-data-var total-participants uint u0)
(define-data-var total-certifications uint u0)

;; Data Maps

;; Products
(define-map products
  uint
  {
    product-id: uint,
    manufacturer: principal,
    product-name: (string-ascii 100),
    product-type: (string-ascii 50),
    origin-location: (string-ascii 100),
    manufactured-date: uint,
    current-custodian: principal,
    current-location: (string-ascii 100),
    status: uint,
    total-carbon-footprint: uint,
    active: bool
  }
)

;; Supply chain events
(define-map supply-chain-events
  uint
  {
    event-id: uint,
    product-id: uint,
    event-type: uint,
    from-party: principal,
    to-party: principal,
    location: (string-ascii 100),
    timestamp: uint,
    carbon-emissions: uint,
    description: (string-ascii 200)
  }
)

;; Supply chain participants
(define-map participants
  principal
  {
    participant-id: principal,
    name: (string-ascii 100),
    participant-type: (string-ascii 50),
    registered-at: uint,
    verified: bool,
    active: bool
  }
)

;; Quality certifications
(define-map certifications
  uint
  {
    certification-id: uint,
    product-id: uint,
    certification-type: (string-ascii 100),
    issuer: principal,
    issued-at: uint,
    expires-at: uint,
    valid: bool
  }
)

;; Quality checkpoints
(define-map quality-checks
  { product-id: uint, checkpoint-id: uint }
  {
    inspector: principal,
    timestamp: uint,
    passed: bool,
    notes: (string-ascii 200)
  }
)

;; Product-to-event mapping (track event count per product)
(define-map product-event-count
  uint
  uint
)

;; Sustainability metrics
(define-map sustainability-metrics
  uint
  {
    product-id: uint,
    water-usage: uint,
    waste-generated: uint,
    energy-consumed: uint,
    recyclable: bool
  }
)

;; Public Functions

;; Register a supply chain participant
(define-public (register-participant (name (string-ascii 100)) (participant-type (string-ascii 50)))
  (let
    (
      (participant tx-sender)
    )
    (asserts! (is-none (map-get? participants participant)) ERR_ALREADY_EXISTS)
    (map-set participants participant {
      participant-id: participant,
      name: name,
      participant-type: participant-type,
      registered-at: burn-block-height,
      verified: false,
      active: true
    })
    (var-set total-participants (+ (var-get total-participants) u1))
    (ok true)
  )
)

;; Register a new product
(define-public (register-product 
    (product-name (string-ascii 100))
    (product-type (string-ascii 50))
    (origin-location (string-ascii 100))
    (initial-carbon-footprint uint)
  )
  (let
    (
      (manufacturer tx-sender)
      (product-id (+ (var-get total-products) u1))
    )
    (asserts! (is-some (map-get? participants manufacturer)) ERR_UNAUTHORIZED)
    (map-set products product-id {
      product-id: product-id,
      manufacturer: manufacturer,
      product-name: product-name,
      product-type: product-type,
      origin-location: origin-location,
      manufactured-date: burn-block-height,
      current-custodian: manufacturer,
      current-location: origin-location,
      status: STATUS_MANUFACTURED,
      total-carbon-footprint: initial-carbon-footprint,
      active: true
    })
    (map-set product-event-count product-id u0)
    (var-set total-products product-id)
    (unwrap-panic (log-event product-id EVENT_TYPE_MANUFACTURED manufacturer manufacturer origin-location initial-carbon-footprint "Product manufactured"))
    (ok product-id)
  )
)

;; Transfer product custody
(define-public (transfer-product 
    (product-id uint)
    (to-party principal)
    (new-location (string-ascii 100))
    (transport-emissions uint)
  )
  (let
    (
      (product (unwrap! (map-get? products product-id) ERR_NOT_FOUND))
      (from-party tx-sender)
    )
    (asserts! (is-eq (get current-custodian product) from-party) ERR_NOT_CUSTODIAN)
    (asserts! (is-some (map-get? participants to-party)) ERR_UNAUTHORIZED)
    (map-set products product-id
      (merge product {
        current-custodian: to-party,
        current-location: new-location,
        status: STATUS_IN_TRANSIT,
        total-carbon-footprint: (+ (get total-carbon-footprint product) transport-emissions)
      })
    )
    (unwrap-panic (log-event product-id EVENT_TYPE_TRANSFERRED from-party to-party new-location transport-emissions "Product transferred"))
    (ok true)
  )
)

;; Record processing event
(define-public (record-processing
    (product-id uint)
    (processing-location (string-ascii 100))
    (processing-emissions uint)
    (description (string-ascii 200))
  )
  (let
    (
      (product (unwrap! (map-get? products product-id) ERR_NOT_FOUND))
      (processor tx-sender)
    )
    (asserts! (is-eq (get current-custodian product) processor) ERR_NOT_CUSTODIAN)
    (map-set products product-id
      (merge product {
        current-location: processing-location,
        status: STATUS_IN_PROCESSING,
        total-carbon-footprint: (+ (get total-carbon-footprint product) processing-emissions)
      })
    )
    (unwrap-panic (log-event product-id EVENT_TYPE_PROCESSED processor processor processing-location processing-emissions description))
    (ok true)
  )
)

;; Record quality check
(define-public (record-quality-check
    (product-id uint)
    (passed bool)
    (notes (string-ascii 200))
  )
  (let
    (
      (product (unwrap! (map-get? products product-id) ERR_NOT_FOUND))
      (inspector tx-sender)
      (checkpoint-id (default-to u0 (map-get? product-event-count product-id)))
    )
    (asserts! (is-some (map-get? participants inspector)) ERR_UNAUTHORIZED)
    (map-set quality-checks { product-id: product-id, checkpoint-id: checkpoint-id } {
      inspector: inspector,
      timestamp: burn-block-height,
      passed: passed,
      notes: notes
    })
    (map-set products product-id
      (merge product { status: STATUS_QUALITY_CHECK })
    )
    (unwrap-panic (log-event product-id EVENT_TYPE_QUALITY_CHECK inspector inspector (get current-location product) u0 notes))
    (ok true)
  )
)

;; Issue certification
(define-public (issue-certification
    (product-id uint)
    (certification-type (string-ascii 100))
    (duration uint)
  )
  (let
    (
      (product (unwrap! (map-get? products product-id) ERR_NOT_FOUND))
      (issuer tx-sender)
      (cert-id (+ (var-get total-certifications) u1))
      (expires-at (+ burn-block-height duration))
    )
    (asserts! (is-some (map-get? participants issuer)) ERR_UNAUTHORIZED)
    (map-set certifications cert-id {
      certification-id: cert-id,
      product-id: product-id,
      certification-type: certification-type,
      issuer: issuer,
      issued-at: burn-block-height,
      expires-at: expires-at,
      valid: true
    })
    (var-set total-certifications cert-id)
    (unwrap-panic (log-event product-id EVENT_TYPE_CERTIFIED issuer issuer (get current-location product) u0 certification-type))
    (ok cert-id)
  )
)

;; Mark product as delivered
(define-public (mark-delivered (product-id uint))
  (let
    (
      (product (unwrap! (map-get? products product-id) ERR_NOT_FOUND))
      (custodian tx-sender)
    )
    (asserts! (is-eq (get current-custodian product) custodian) ERR_NOT_CUSTODIAN)
    (map-set products product-id
      (merge product { status: STATUS_DELIVERED })
    )
    (unwrap-panic (log-event product-id EVENT_TYPE_DELIVERED custodian custodian (get current-location product) u0 "Product delivered to final destination"))
    (ok true)
  )
)

;; Update sustainability metrics
(define-public (update-sustainability-metrics
    (product-id uint)
    (water-usage uint)
    (waste-generated uint)
    (energy-consumed uint)
    (recyclable bool)
  )
  (let
    (
      (product (unwrap! (map-get? products product-id) ERR_NOT_FOUND))
    )
    (asserts! (is-eq (get manufacturer product) tx-sender) ERR_UNAUTHORIZED)
    (map-set sustainability-metrics product-id {
      product-id: product-id,
      water-usage: water-usage,
      waste-generated: waste-generated,
      energy-consumed: energy-consumed,
      recyclable: recyclable
    })
    (ok true)
  )
)

;; Verify participant (admin function)
(define-public (verify-participant (participant principal))
  (let
    (
      (participant-data (unwrap! (map-get? participants participant) ERR_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set participants participant
      (merge participant-data { verified: true })
    )
    (ok true)
  )
)

;; Read-only Functions

;; Get product details
(define-read-only (get-product (product-id uint))
  (ok (map-get? products product-id))
)

;; Get supply chain event
(define-read-only (get-event (event-id uint))
  (ok (map-get? supply-chain-events event-id))
)

;; Get participant info
(define-read-only (get-participant (participant principal))
  (ok (map-get? participants participant))
)

;; Get certification
(define-read-only (get-certification (cert-id uint))
  (ok (map-get? certifications cert-id))
)

;; Get quality check
(define-read-only (get-quality-check (product-id uint) (checkpoint-id uint))
  (ok (map-get? quality-checks { product-id: product-id, checkpoint-id: checkpoint-id }))
)

;; Get sustainability metrics
(define-read-only (get-sustainability-metrics (product-id uint))
  (ok (map-get? sustainability-metrics product-id))
)

;; Get product event count
(define-read-only (get-product-event-count (product-id uint))
  (ok (default-to u0 (map-get? product-event-count product-id)))
)

;; Get total statistics
(define-read-only (get-statistics)
  (ok {
    total-products: (var-get total-products),
    total-events: (var-get total-events),
    total-participants: (var-get total-participants),
    total-certifications: (var-get total-certifications)
  })
)

;; Get product carbon footprint
(define-read-only (get-carbon-footprint (product-id uint))
  (match (map-get? products product-id)
    product (ok (get total-carbon-footprint product))
    ERR_NOT_FOUND
  )
)

;; Check if product is certified
(define-read-only (is-product-certified (product-id uint) (cert-type (string-ascii 100)))
  (ok false) ;; Simplified - would need to iterate through certifications
)

;; Private Functions

;; Log supply chain event
(define-private (log-event 
    (product-id uint)
    (event-type uint)
    (from-party principal)
    (to-party principal)
    (location (string-ascii 100))
    (carbon-emissions uint)
    (description (string-ascii 200))
  )
  (let
    (
      (event-id (+ (var-get total-events) u1))
      (current-count (default-to u0 (map-get? product-event-count product-id)))
    )
    (map-set supply-chain-events event-id {
      event-id: event-id,
      product-id: product-id,
      event-type: event-type,
      from-party: from-party,
      to-party: to-party,
      location: location,
      timestamp: burn-block-height,
      carbon-emissions: carbon-emissions,
      description: description
    })
    (map-set product-event-count product-id (+ current-count u1))
    (var-set total-events event-id)
    (ok event-id)
  )
)

