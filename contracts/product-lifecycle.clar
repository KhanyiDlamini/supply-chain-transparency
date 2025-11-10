;; Product Lifecycle Smart Contract
;; Records every stage of product creation from raw material sourcing to manufacturing

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-not-found (err u301))
(define-constant err-unauthorized (err u302))
(define-constant err-invalid-stage (err u303))
(define-constant err-already-exists (err u304))
(define-constant err-invalid-data (err u305))

;; Product stage types
(define-constant stage-raw-material u1)
(define-constant stage-manufacturing u2)
(define-constant stage-quality-check u3)
(define-constant stage-packaging u4)
(define-constant stage-ready-for-shipment u5)

;; Data Variables
(define-data-var product-nonce uint u0)
(define-data-var certification-nonce uint u0)

;; Data Maps
(define-map products
    { product-id: uint }
    {
        manufacturer: principal,
        name: (string-ascii 100),
        description: (string-ascii 500),
        origin: (string-ascii 100),
        current-stage: uint,
        created-at: uint,
        last-updated: uint,
        is-authentic: bool
    }
)

(define-map product-stages
    { product-id: uint, stage: uint }
    {
        handler: principal,
        location: (string-ascii 100),
        timestamp: uint,
        data-hash: (buff 32),
        notes: (string-ascii 300),
        completed: bool
    }
)

(define-map quality-certifications
    { product-id: uint, certification-id: uint }
    {
        certifier: principal,
        certification-type: (string-ascii 50),
        certification-body: (string-ascii 100),
        issue-date: uint,
        expiry-date: uint,
        certificate-hash: (buff 32),
        is-valid: bool
    }
)

(define-map ethical-compliance
    { product-id: uint }
    {
        fair-labor-certified: bool,
        sustainable-sourcing: bool,
        environmental-compliance: bool,
        auditor: principal,
        audit-date: uint,
        compliance-score: uint
    }
)

(define-map authorized-handlers
    { handler: principal }
    { authorized: bool, role: (string-ascii 50) }
)

(define-map product-ownership
    { owner: principal, product-id: uint }
    { is-owner: bool }
)

;; Read-only functions
(define-read-only (get-product (product-id uint))
    (map-get? products { product-id: product-id })
)

(define-read-only (get-product-stage (product-id uint) (stage uint))
    (map-get? product-stages { product-id: product-id, stage: stage })
)

(define-read-only (get-certification (product-id uint) (certification-id uint))
    (map-get? quality-certifications { product-id: product-id, certification-id: certification-id })
)

(define-read-only (get-ethical-compliance (product-id uint))
    (map-get? ethical-compliance { product-id: product-id })
)

(define-read-only (is-handler-authorized (handler principal))
    (default-to false
        (get authorized (map-get? authorized-handlers { handler: handler }))
    )
)

(define-read-only (get-product-count)
    (var-get product-nonce)
)

(define-read-only (verify-authenticity (product-id uint))
    (default-to false
        (get is-authentic (map-get? products { product-id: product-id }))
    )
)

;; Public functions
(define-public (register-product
    (name (string-ascii 100))
    (description (string-ascii 500))
    (origin (string-ascii 100))
)
    (let
        (
            (product-id (+ (var-get product-nonce) u1))
        )
        (asserts! (> (len name) u0) err-invalid-data)
        (asserts! (> (len origin) u0) err-invalid-data)
        
        (map-set products
            { product-id: product-id }
            {
                manufacturer: tx-sender,
                name: name,
                description: description,
                origin: origin,
                current-stage: stage-raw-material,
                created-at: stacks-block-height,
                last-updated: stacks-block-height,
                is-authentic: true
            }
        )
        
        (map-set product-ownership
            { owner: tx-sender, product-id: product-id }
            { is-owner: true }
        )
        
        (var-set product-nonce product-id)
        (ok product-id)
    )
)

(define-public (authorize-handler (handler principal) (role (string-ascii 50)))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (map-set authorized-handlers
            { handler: handler }
            { authorized: true, role: role }
        )
        (ok true)
    )
)

(define-public (revoke-handler (handler principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (map-set authorized-handlers
            { handler: handler }
            { 
                authorized: false, 
                role: (default-to "" (get role (map-get? authorized-handlers { handler: handler })))
            }
        )
        (ok true)
    )
)

(define-public (update-product-stage
    (product-id uint)
    (new-stage uint)
    (location (string-ascii 100))
    (data-hash (buff 32))
    (notes (string-ascii 300))
)
    (let
        (
            (product (unwrap! (map-get? products { product-id: product-id }) err-not-found))
            (handler-info (unwrap! (map-get? authorized-handlers { handler: tx-sender }) err-unauthorized))
        )
        (asserts! (get authorized handler-info) err-unauthorized)
        (asserts! (<= new-stage stage-ready-for-shipment) err-invalid-stage)
        (asserts! (> new-stage (get current-stage product)) err-invalid-stage)
        
        (map-set product-stages
            { product-id: product-id, stage: new-stage }
            {
                handler: tx-sender,
                location: location,
                timestamp: stacks-block-height,
                data-hash: data-hash,
                notes: notes,
                completed: true
            }
        )
        
        (map-set products
            { product-id: product-id }
            (merge product {
                current-stage: new-stage,
                last-updated: stacks-block-height
            })
        )
        (ok true)
    )
)

(define-public (add-certification
    (product-id uint)
    (certification-type (string-ascii 50))
    (certification-body (string-ascii 100))
    (expiry-date uint)
    (certificate-hash (buff 32))
)
    (let
        (
            (product (unwrap! (map-get? products { product-id: product-id }) err-not-found))
            (certification-id (+ (var-get certification-nonce) u1))
        )
        (asserts! (is-handler-authorized tx-sender) err-unauthorized)
        (asserts! (> (len certification-type) u0) err-invalid-data)
        
        (map-set quality-certifications
            { product-id: product-id, certification-id: certification-id }
            {
                certifier: tx-sender,
                certification-type: certification-type,
                certification-body: certification-body,
                issue-date: stacks-block-height,
                expiry-date: expiry-date,
                certificate-hash: certificate-hash,
                is-valid: true
            }
        )
        
        (var-set certification-nonce certification-id)
        (ok certification-id)
    )
)

(define-public (record-ethical-compliance
    (product-id uint)
    (fair-labor bool)
    (sustainable-sourcing bool)
    (environmental-compliance bool)
    (compliance-score uint)
)
    (let
        (
            (product (unwrap! (map-get? products { product-id: product-id }) err-not-found))
        )
        (asserts! (is-handler-authorized tx-sender) err-unauthorized)
        (asserts! (<= compliance-score u100) err-invalid-data)
        
        (map-set ethical-compliance
            { product-id: product-id }
            {
                fair-labor-certified: fair-labor,
                sustainable-sourcing: sustainable-sourcing,
                environmental-compliance: environmental-compliance,
                auditor: tx-sender,
                audit-date: stacks-block-height,
                compliance-score: compliance-score
            }
        )
        (ok true)
    )
)

(define-public (transfer-ownership (product-id uint) (new-owner principal))
    (let
        (
            (product (unwrap! (map-get? products { product-id: product-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get manufacturer product)) err-unauthorized)
        
        (map-set product-ownership
            { owner: tx-sender, product-id: product-id }
            { is-owner: false }
        )
        
        (map-set product-ownership
            { owner: new-owner, product-id: product-id }
            { is-owner: true }
        )
        
        (map-set products
            { product-id: product-id }
            (merge product { manufacturer: new-owner })
        )
        (ok true)
    )
)

(define-public (mark-product-counterfeit (product-id uint))
    (let
        (
            (product (unwrap! (map-get? products { product-id: product-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set products
            { product-id: product-id }
            (merge product { is-authentic: false })
        )
        (ok true)
    )
)

;; title: product-lifecycle
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

