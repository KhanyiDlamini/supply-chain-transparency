;; Logistics Tracker Smart Contract
;; Monitors real-time location and condition of goods during transportation

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u400))
(define-constant err-not-found (err u401))
(define-constant err-unauthorized (err u402))
(define-constant err-invalid-status (err u403))
(define-constant err-invalid-data (err u404))
(define-constant err-shipment-completed (err u405))

;; Shipment status types
(define-constant status-pending u1)
(define-constant status-in-transit u2)
(define-constant status-delayed u3)
(define-constant status-delivered u4)
(define-constant status-damaged u5)
(define-constant status-disputed u6)

;; Data Variables
(define-data-var shipment-nonce uint u0)
(define-data-var checkpoint-nonce uint u0)

;; Data Maps
(define-map shipments
    { shipment-id: uint }
    {
        product-id: uint,
        sender: principal,
        receiver: principal,
        carrier: principal,
        origin: (string-ascii 100),
        destination: (string-ascii 100),
        current-location: (string-ascii 100),
        status: uint,
        estimated-delivery: uint,
        actual-delivery: uint,
        created-at: uint,
        last-updated: uint
    }
)

(define-map shipment-checkpoints
    { shipment-id: uint, checkpoint-id: uint }
    {
        location: (string-ascii 100),
        timestamp: uint,
        handler: principal,
        notes: (string-ascii 300),
        coordinates: (string-ascii 50)
    }
)

(define-map sensor-readings
    { shipment-id: uint, reading-id: uint }
    {
        temperature: int,
        humidity: uint,
        shock-level: uint,
        timestamp: uint,
        sensor-id: (string-ascii 50),
        within-limits: bool
    }
)

(define-map authorized-carriers
    { carrier: principal }
    { authorized: bool, rating: uint }
)

(define-map delivery-disputes
    { shipment-id: uint }
    {
        disputed-by: principal,
        reason: (string-ascii 500),
        evidence-hash: (buff 32),
        filed-at: uint,
        resolved: bool,
        resolution: (string-ascii 300)
    }
)

(define-map shipment-reading-count
    { shipment-id: uint }
    { count: uint }
)

;; Read-only functions
(define-read-only (get-shipment (shipment-id uint))
    (map-get? shipments { shipment-id: shipment-id })
)

(define-read-only (get-checkpoint (shipment-id uint) (checkpoint-id uint))
    (map-get? shipment-checkpoints { shipment-id: shipment-id, checkpoint-id: checkpoint-id })
)

(define-read-only (get-sensor-reading (shipment-id uint) (reading-id uint))
    (map-get? sensor-readings { shipment-id: shipment-id, reading-id: reading-id })
)

(define-read-only (get-dispute (shipment-id uint))
    (map-get? delivery-disputes { shipment-id: shipment-id })
)

(define-read-only (is-carrier-authorized (carrier principal))
    (default-to false
        (get authorized (map-get? authorized-carriers { carrier: carrier }))
    )
)

(define-read-only (get-shipment-count)
    (var-get shipment-nonce)
)

(define-read-only (get-carrier-rating (carrier principal))
    (default-to u0
        (get rating (map-get? authorized-carriers { carrier: carrier }))
    )
)

;; Public functions
(define-public (create-shipment
    (product-id uint)
    (receiver principal)
    (carrier principal)
    (origin (string-ascii 100))
    (destination (string-ascii 100))
    (estimated-delivery uint)
)
    (let
        (
            (shipment-id (+ (var-get shipment-nonce) u1))
        )
        (asserts! (is-carrier-authorized carrier) err-unauthorized)
        (asserts! (> (len origin) u0) err-invalid-data)
        (asserts! (> (len destination) u0) err-invalid-data)
        
        (map-set shipments
            { shipment-id: shipment-id }
            {
                product-id: product-id,
                sender: tx-sender,
                receiver: receiver,
                carrier: carrier,
                origin: origin,
                destination: destination,
                current-location: origin,
                status: status-pending,
                estimated-delivery: estimated-delivery,
                actual-delivery: u0,
                created-at: stacks-block-height,
                last-updated: stacks-block-height
            }
        )
        
        (map-set shipment-reading-count
            { shipment-id: shipment-id }
            { count: u0 }
        )
        
        (var-set shipment-nonce shipment-id)
        (ok shipment-id)
    )
)

(define-public (authorize-carrier (carrier principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (map-set authorized-carriers
            { carrier: carrier }
            { authorized: true, rating: u50 }
        )
        (ok true)
    )
)

(define-public (update-carrier-rating (carrier principal) (new-rating uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= new-rating u100) err-invalid-data)
        
        (map-set authorized-carriers
            { carrier: carrier }
            { 
                authorized: (default-to true (get authorized (map-get? authorized-carriers { carrier: carrier }))),
                rating: new-rating
            }
        )
        (ok true)
    )
)

(define-public (add-checkpoint
    (shipment-id uint)
    (location (string-ascii 100))
    (notes (string-ascii 300))
    (coordinates (string-ascii 50))
)
    (let
        (
            (shipment (unwrap! (map-get? shipments { shipment-id: shipment-id }) err-not-found))
            (checkpoint-id (+ (var-get checkpoint-nonce) u1))
        )
        (asserts! (is-eq tx-sender (get carrier shipment)) err-unauthorized)
        (asserts! (< (get status shipment) status-delivered) err-shipment-completed)
        
        (map-set shipment-checkpoints
            { shipment-id: shipment-id, checkpoint-id: checkpoint-id }
            {
                location: location,
                timestamp: stacks-block-height,
                handler: tx-sender,
                notes: notes,
                coordinates: coordinates
            }
        )
        
        (map-set shipments
            { shipment-id: shipment-id }
            (merge shipment {
                current-location: location,
                status: status-in-transit,
                last-updated: stacks-block-height
            })
        )
        
        (var-set checkpoint-nonce checkpoint-id)
        (ok checkpoint-id)
    )
)

(define-public (record-sensor-data
    (shipment-id uint)
    (temperature int)
    (humidity uint)
    (shock-level uint)
    (sensor-id (string-ascii 50))
    (within-limits bool)
)
    (let
        (
            (shipment (unwrap! (map-get? shipments { shipment-id: shipment-id }) err-not-found))
            (reading-count (default-to u0 (get count (map-get? shipment-reading-count { shipment-id: shipment-id }))))
            (reading-id (+ reading-count u1))
        )
        (asserts! (is-eq tx-sender (get carrier shipment)) err-unauthorized)
        (asserts! (<= humidity u100) err-invalid-data)
        (asserts! (<= shock-level u100) err-invalid-data)
        
        (map-set sensor-readings
            { shipment-id: shipment-id, reading-id: reading-id }
            {
                temperature: temperature,
                humidity: humidity,
                shock-level: shock-level,
                timestamp: stacks-block-height,
                sensor-id: sensor-id,
                within-limits: within-limits
            }
        )
        
        (map-set shipment-reading-count
            { shipment-id: shipment-id }
            { count: reading-id }
        )
        
        (if (not within-limits)
            (map-set shipments
                { shipment-id: shipment-id }
                (merge shipment {
                    status: status-damaged,
                    last-updated: stacks-block-height
                })
            )
            true
        )
        (ok reading-id)
    )
)

(define-public (update-shipment-status (shipment-id uint) (new-status uint))
    (let
        (
            (shipment (unwrap! (map-get? shipments { shipment-id: shipment-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get carrier shipment)) err-unauthorized)
        (asserts! (<= new-status status-disputed) err-invalid-status)
        
        (map-set shipments
            { shipment-id: shipment-id }
            (merge shipment {
                status: new-status,
                last-updated: stacks-block-height,
                actual-delivery: (if (is-eq new-status status-delivered) stacks-block-height (get actual-delivery shipment))
            })
        )
        (ok true)
    )
)

(define-public (update-estimated-delivery (shipment-id uint) (new-estimate uint))
    (let
        (
            (shipment (unwrap! (map-get? shipments { shipment-id: shipment-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get carrier shipment)) err-unauthorized)
        
        (map-set shipments
            { shipment-id: shipment-id }
            (merge shipment {
                estimated-delivery: new-estimate,
                last-updated: stacks-block-height
            })
        )
        (ok true)
    )
)

(define-public (file-dispute
    (shipment-id uint)
    (reason (string-ascii 500))
    (evidence-hash (buff 32))
)
    (let
        (
            (shipment (unwrap! (map-get? shipments { shipment-id: shipment-id }) err-not-found))
        )
        (asserts! (or (is-eq tx-sender (get sender shipment)) (is-eq tx-sender (get receiver shipment))) err-unauthorized)
        (asserts! (> (len reason) u0) err-invalid-data)
        
        (map-set delivery-disputes
            { shipment-id: shipment-id }
            {
                disputed-by: tx-sender,
                reason: reason,
                evidence-hash: evidence-hash,
                filed-at: stacks-block-height,
                resolved: false,
                resolution: ""
            }
        )
        
        (map-set shipments
            { shipment-id: shipment-id }
            (merge shipment {
                status: status-disputed,
                last-updated: stacks-block-height
            })
        )
        (ok true)
    )
)

(define-public (resolve-dispute (shipment-id uint) (resolution (string-ascii 300)))
    (let
        (
            (dispute (unwrap! (map-get? delivery-disputes { shipment-id: shipment-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (not (get resolved dispute)) err-invalid-status)
        
        (map-set delivery-disputes
            { shipment-id: shipment-id }
            (merge dispute {
                resolved: true,
                resolution: resolution
            })
        )
        (ok true)
    )
)

;; title: logistics-tracker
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

