;; Industrial Byproduct Exchange Platform
;; Manages byproduct trading, material verification, logistics coordination, and waste reduction tracking

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-matched (err u103))
(define-constant err-invalid-quantity (err u104))
(define-constant err-already-verified (err u105))
(define-constant err-not-verified (err u106))
(define-constant err-invalid-status (err u107))

;; Data Variables
(define-data-var listing-nonce uint u0)
(define-data-var match-nonce uint u0)
(define-data-var verification-nonce uint u0)
(define-data-var transaction-nonce uint u0)

;; Status constants
(define-constant status-available "available")
(define-constant status-matched "matched")
(define-constant status-verified "verified")
(define-constant status-in-transit "in-transit")
(define-constant status-completed "completed")
(define-constant status-cancelled "cancelled")

;; Data Maps

;; Byproduct listings
(define-map byproduct-listings
    { listing-id: uint }
    {
        supplier: principal,
        material-name: (string-utf8 256),
        quantity: uint,
        unit: (string-ascii 20),
        specifications: (string-utf8 512),
        potential-use: (string-utf8 256),
        price-per-unit: uint,
        location: (string-utf8 128),
        listed-at: uint,
        status: (string-ascii 20),
        environmental-impact: uint
    }
)

;; Match records
(define-map matches
    { match-id: uint }
    {
        listing-id: uint,
        buyer: principal,
        supplier: principal,
        quantity-requested: uint,
        proposed-price: uint,
        match-score: uint,
        requirements: (string-utf8 256),
        created-at: uint,
        accepted: bool,
        status: (string-ascii 20)
    }
)

;; Verification records
(define-map verifications
    { verification-id: uint }
    {
        match-id: uint,
        verifier: principal,
        quality-score: uint,
        specifications-met: bool,
        verification-notes: (string-utf8 512),
        verified-at: uint,
        sample-tested: bool
    }
)

;; Logistics coordination
(define-map logistics
    { match-id: uint }
    {
        coordinator: principal,
        pickup-date: uint,
        delivery-date: (optional uint),
        carrier: (string-ascii 100),
        tracking-number: (string-ascii 100),
        pickup-location: (string-utf8 128),
        delivery-location: (string-utf8 128),
        status: (string-ascii 20)
    }
)

;; Transaction records
(define-map transactions
    { transaction-id: uint }
    {
        match-id: uint,
        buyer: principal,
        supplier: principal,
        amount: uint,
        quantity: uint,
        completed-at: uint,
        waste-diverted: uint,
        co2-reduced: uint
    }
)

;; Environmental impact tracking
(define-map supplier-impact
    { supplier: principal }
    {
        total-byproducts-sold: uint,
        total-waste-diverted: uint,
        total-revenue: uint,
        total-co2-reduced: uint,
        listings-count: uint
    }
)

;; Authorization maps
(define-map suppliers principal bool)
(define-map buyers principal bool)
(define-map verifiers principal bool)
(define-map logistics-coordinators principal bool)

;; Authorization functions
(define-public (add-supplier (supplier principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set suppliers supplier true))
    )
)

(define-public (add-buyer (buyer principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set buyers buyer true))
    )
)

(define-public (add-verifier (verifier principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set verifiers verifier true))
    )
)

(define-public (add-logistics-coordinator (coordinator principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set logistics-coordinators coordinator true))
    )
)

;; Helper functions
(define-private (is-supplier (supplier principal))
    (default-to false (map-get? suppliers supplier))
)

(define-private (is-buyer (buyer principal))
    (default-to false (map-get? buyers buyer))
)

(define-private (is-verifier (verifier principal))
    (default-to false (map-get? verifiers verifier))
)

(define-private (is-logistics-coordinator (coordinator principal))
    (default-to false (map-get? logistics-coordinators coordinator))
)

;; Core listing functions
(define-public (list-byproduct
    (material-name (string-utf8 256))
    (quantity uint)
    (unit (string-ascii 20))
    (specifications (string-utf8 512))
    (potential-use (string-utf8 256))
    (price-per-unit uint)
    (location (string-utf8 128))
    (environmental-impact uint))
    (let
        (
            (listing-id (+ (var-get listing-nonce) u1))
        )
        (asserts! (or (is-supplier tx-sender) (is-eq tx-sender contract-owner)) err-unauthorized)
        (asserts! (> quantity u0) err-invalid-quantity)
        
        (map-set byproduct-listings
            { listing-id: listing-id }
            {
                supplier: tx-sender,
                material-name: material-name,
                quantity: quantity,
                unit: unit,
                specifications: specifications,
                potential-use: potential-use,
                price-per-unit: price-per-unit,
                location: location,
                listed-at: stacks-block-height,
                status: status-available,
                environmental-impact: environmental-impact
            }
        )
        
        (update-supplier-impact tx-sender)
        (var-set listing-nonce listing-id)
        (ok listing-id)
    )
)

;; Update supplier environmental impact
(define-private (update-supplier-impact (supplier principal))
    (let
        (
            (impact (default-to
                {
                    total-byproducts-sold: u0,
                    total-waste-diverted: u0,
                    total-revenue: u0,
                    total-co2-reduced: u0,
                    listings-count: u0
                }
                (map-get? supplier-impact { supplier: supplier })
            ))
        )
        (map-set supplier-impact
            { supplier: supplier }
            (merge impact {
                listings-count: (+ (get listings-count impact) u1)
            })
        )
    )
)

;; Create match between buyer and supplier
(define-public (create-match
    (listing-id uint)
    (quantity-requested uint)
    (proposed-price uint)
    (requirements (string-utf8 256)))
    (let
        (
            (listing (unwrap! (map-get? byproduct-listings { listing-id: listing-id }) err-not-found))
            (match-id (+ (var-get match-nonce) u1))
            (compatibility-score (calculate-match-score listing-id quantity-requested))
        )
        (asserts! (or (is-buyer tx-sender) (is-eq tx-sender contract-owner)) err-unauthorized)
        (asserts! (is-eq (get status listing) status-available) err-invalid-status)
        (asserts! (<= quantity-requested (get quantity listing)) err-invalid-quantity)
        
        (map-set matches
            { match-id: match-id }
            {
                listing-id: listing-id,
                buyer: tx-sender,
                supplier: (get supplier listing),
                quantity-requested: quantity-requested,
                proposed-price: proposed-price,
                match-score: compatibility-score,
                requirements: requirements,
                created-at: stacks-block-height,
                accepted: false,
                status: "pending"
            }
        )
        
        (var-set match-nonce match-id)
        (ok match-id)
    )
)

;; Calculate match score (simplified)
(define-private (calculate-match-score (listing-id uint) (quantity-requested uint))
    (let
        (
            (listing (unwrap-panic (map-get? byproduct-listings { listing-id: listing-id })))
            (quantity-ratio (/ (* quantity-requested u100) (get quantity listing)))
        )
        (if (>= quantity-ratio u80)
            u95
            (if (>= quantity-ratio u50)
                u75
                u50
            )
        )
    )
)

;; Accept match
(define-public (accept-match (match-id uint))
    (let
        (
            (match (unwrap! (map-get? matches { match-id: match-id }) err-not-found))
            (listing (unwrap! (map-get? byproduct-listings { listing-id: (get listing-id match) }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get supplier match)) err-unauthorized)
        (asserts! (not (get accepted match)) err-already-matched)
        
        (map-set matches
            { match-id: match-id }
            (merge match {
                accepted: true,
                status: status-matched
            })
        )
        
        (map-set byproduct-listings
            { listing-id: (get listing-id match) }
            (merge listing {
                status: status-matched
            })
        )
        
        (ok true)
    )
)

;; Verify material specifications
(define-public (verify-material
    (match-id uint)
    (quality-score uint)
    (specifications-met bool)
    (verification-notes (string-utf8 512))
    (sample-tested bool))
    (let
        (
            (match (unwrap! (map-get? matches { match-id: match-id }) err-not-found))
            (verification-id (+ (var-get verification-nonce) u1))
        )
        (asserts! (or (is-verifier tx-sender) (is-eq tx-sender contract-owner)) err-unauthorized)
        (asserts! (get accepted match) err-invalid-status)
        
        (map-set verifications
            { verification-id: verification-id }
            {
                match-id: match-id,
                verifier: tx-sender,
                quality-score: quality-score,
                specifications-met: specifications-met,
                verification-notes: verification-notes,
                verified-at: stacks-block-height,
                sample-tested: sample-tested
            }
        )
        
        (if specifications-met
            (map-set matches
                { match-id: match-id }
                (merge match { status: status-verified })
            )
            true
        )
        
        (var-set verification-nonce verification-id)
        (ok verification-id)
    )
)

;; Coordinate logistics
(define-public (coordinate-logistics
    (match-id uint)
    (pickup-date uint)
    (carrier (string-ascii 100))
    (tracking-number (string-ascii 100))
    (pickup-location (string-utf8 128))
    (delivery-location (string-utf8 128)))
    (let
        (
            (match (unwrap! (map-get? matches { match-id: match-id }) err-not-found))
        )
        (asserts! (or (is-logistics-coordinator tx-sender) (is-eq tx-sender contract-owner)) err-unauthorized)
        (asserts! (is-eq (get status match) status-verified) err-not-verified)
        
        (map-set logistics
            { match-id: match-id }
            {
                coordinator: tx-sender,
                pickup-date: pickup-date,
                delivery-date: none,
                carrier: carrier,
                tracking-number: tracking-number,
                pickup-location: pickup-location,
                delivery-location: delivery-location,
                status: status-in-transit
            }
        )
        
        (map-set matches
            { match-id: match-id }
            (merge match { status: status-in-transit })
        )
        
        (ok true)
    )
)

;; Complete transaction
(define-public (complete-transaction
    (match-id uint)
    (waste-diverted uint)
    (co2-reduced uint))
    (let
        (
            (match (unwrap! (map-get? matches { match-id: match-id }) err-not-found))
            (transaction-id (+ (var-get transaction-nonce) u1))
            (total-amount (* (get quantity-requested match) (get proposed-price match)))
        )
        (asserts! (or (is-logistics-coordinator tx-sender) (is-eq tx-sender contract-owner)) err-unauthorized)
        (asserts! (is-eq (get status match) status-in-transit) err-invalid-status)
        
        (map-set transactions
            { transaction-id: transaction-id }
            {
                match-id: match-id,
                buyer: (get buyer match),
                supplier: (get supplier match),
                amount: total-amount,
                quantity: (get quantity-requested match),
                completed-at: stacks-block-height,
                waste-diverted: waste-diverted,
                co2-reduced: co2-reduced
            }
        )
        
        (update-supplier-transaction (get supplier match) total-amount waste-diverted co2-reduced)
        
        (map-set matches
            { match-id: match-id }
            (merge match { status: status-completed })
        )
        
        (var-set transaction-nonce transaction-id)
        (ok transaction-id)
    )
)

;; Update supplier impact after transaction
(define-private (update-supplier-transaction (supplier principal) (amount uint) (waste uint) (co2 uint))
    (let
        (
            (impact (unwrap-panic (map-get? supplier-impact { supplier: supplier })))
        )
        (map-set supplier-impact
            { supplier: supplier }
            (merge impact {
                total-byproducts-sold: (+ (get total-byproducts-sold impact) u1),
                total-waste-diverted: (+ (get total-waste-diverted impact) waste),
                total-revenue: (+ (get total-revenue impact) amount),
                total-co2-reduced: (+ (get total-co2-reduced impact) co2)
            })
        )
    )
)

;; Read-only functions

(define-read-only (get-listing (listing-id uint))
    (ok (map-get? byproduct-listings { listing-id: listing-id }))
)

(define-read-only (get-match (match-id uint))
    (ok (map-get? matches { match-id: match-id }))
)

(define-read-only (get-verification (verification-id uint))
    (ok (map-get? verifications { verification-id: verification-id }))
)

(define-read-only (get-logistics (match-id uint))
    (ok (map-get? logistics { match-id: match-id }))
)

(define-read-only (get-transaction (transaction-id uint))
    (ok (map-get? transactions { transaction-id: transaction-id }))
)

(define-read-only (get-supplier-impact (supplier principal))
    (ok (map-get? supplier-impact { supplier: supplier }))
)

