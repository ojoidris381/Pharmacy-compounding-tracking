;; Pharmacy Compounding Manager
;; Track compounded preparations, verify ingredient quality, ensure sterile procedures, maintain batch records, and comply with USP standards

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-expired (err u105))
(define-constant err-not-verified (err u106))

;; Data Variables
(define-data-var batch-id-nonce uint u0)
(define-data-var ingredient-id-nonce uint u0)
(define-data-var qc-test-id-nonce uint u0)

;; Compounding Risk Levels (USP <797>)
(define-constant risk-low u1)
(define-constant risk-medium u2)
(define-constant risk-high u3)

;; Batch Status
(define-constant status-preparing u0)
(define-constant status-compounded u1)
(define-constant status-tested u2)
(define-constant status-released u3)
(define-constant status-quarantined u4)
(define-constant status-rejected u5)

;; Ingredient Status
(define-constant ingredient-pending u0)
(define-constant ingredient-verified u1)
(define-constant ingredient-rejected u2)

;; Data Maps

;; Ingredient Tracking
(define-map ingredients
    { ingredient-id: uint }
    {
        name: (string-ascii 100),
        lot-number: (string-ascii 50),
        vendor: (string-ascii 100),
        received-date: uint,
        expiration-date: uint,
        certificate-of-analysis: (string-ascii 200),
        verification-status: uint,
        verified-by: (optional principal),
        quantity-received: uint,
        quantity-remaining: uint,
        storage-conditions: (string-ascii 100)
    }
)

;; Compounded Batch Records
(define-map batches
    { batch-id: uint }
    {
        batch-number: (string-ascii 50),
        formulation-name: (string-ascii 150),
        compound-type: (string-ascii 50),
        risk-level: uint,
        preparation-date: uint,
        beyond-use-date: uint,
        quantity-prepared: uint,
        prepared-by: principal,
        verified-by: (optional principal),
        status: uint,
        prescription-ref: (string-ascii 50),
        notes: (string-ascii 300)
    }
)

;; Batch Ingredients (composite)
(define-map batch-ingredients
    { batch-id: uint, ingredient-id: uint }
    {
        quantity-used: uint,
        added-at: uint,
        added-by: principal
    }
)

;; Sterile Compounding Records
(define-map sterile-records
    { batch-id: uint }
    {
        cleanroom-grade: (string-ascii 20),
        temperature: int,
        humidity: uint,
        particle-count: uint,
        personnel-gowning-verified: bool,
        equipment-calibration-date: uint,
        environmental-monitoring: (string-ascii 200),
        documented-by: principal,
        documented-at: uint
    }
)

;; Quality Control Testing
(define-map qc-tests
    { test-id: uint }
    {
        batch-id: uint,
        test-type: (string-ascii 100),
        test-date: uint,
        result: (string-ascii 200),
        passed: bool,
        tested-by: principal,
        notes: (string-ascii 200)
    }
)

;; Pharmacist Verification
(define-map pharmacist-verifications
    { batch-id: uint, pharmacist: principal }
    {
        verification-date: uint,
        verified-for-release: bool,
        notes: (string-ascii 300)
    }
)

;; Read-only functions

;; Get ingredient information
(define-read-only (get-ingredient (ingredient-id uint))
    (ok (map-get? ingredients { ingredient-id: ingredient-id }))
)

;; Get batch information
(define-read-only (get-batch (batch-id uint))
    (ok (map-get? batches { batch-id: batch-id }))
)

;; Get batch ingredient usage
(define-read-only (get-batch-ingredient (batch-id uint) (ingredient-id uint))
    (ok (map-get? batch-ingredients { batch-id: batch-id, ingredient-id: ingredient-id }))
)

;; Get sterile compounding record
(define-read-only (get-sterile-record (batch-id uint))
    (ok (map-get? sterile-records { batch-id: batch-id }))
)

;; Get QC test result
(define-read-only (get-qc-test (test-id uint))
    (ok (map-get? qc-tests { test-id: test-id }))
)

;; Get pharmacist verification
(define-read-only (get-pharmacist-verification (batch-id uint) (pharmacist principal))
    (ok (map-get? pharmacist-verifications { batch-id: batch-id, pharmacist: pharmacist }))
)

;; Check if batch is expired
(define-read-only (is-batch-expired (batch-id uint))
    (match (map-get? batches { batch-id: batch-id })
        batch-data (ok (> block-height (get beyond-use-date batch-data)))
        (err err-not-found)
    )
)

;; Check if ingredient is verified
(define-read-only (is-ingredient-verified (ingredient-id uint))
    (match (map-get? ingredients { ingredient-id: ingredient-id })
        ingredient-data (ok (is-eq (get verification-status ingredient-data) ingredient-verified))
        (err err-not-found)
    )
)

;; Public functions

;; Register new ingredient
(define-public (register-ingredient
    (name (string-ascii 100))
    (lot-number (string-ascii 50))
    (vendor (string-ascii 100))
    (expiration-date uint)
    (certificate-of-analysis (string-ascii 200))
    (quantity-received uint)
    (storage-conditions (string-ascii 100)))
    (let
        (
            (new-ingredient-id (+ (var-get ingredient-id-nonce) u1))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (map-set ingredients
            { ingredient-id: new-ingredient-id }
            {
                name: name,
                lot-number: lot-number,
                vendor: vendor,
                received-date: block-height,
                expiration-date: expiration-date,
                certificate-of-analysis: certificate-of-analysis,
                verification-status: ingredient-pending,
                verified-by: none,
                quantity-received: quantity-received,
                quantity-remaining: quantity-received,
                storage-conditions: storage-conditions
            }
        )
        (var-set ingredient-id-nonce new-ingredient-id)
        (ok new-ingredient-id)
    )
)

;; Verify ingredient quality
(define-public (verify-ingredient (ingredient-id uint) (approved bool))
    (let
        (
            (ingredient-data (unwrap! (map-get? ingredients { ingredient-id: ingredient-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-eq (get verification-status ingredient-data) ingredient-pending) err-invalid-status)
        (ok (map-set ingredients
            { ingredient-id: ingredient-id }
            (merge ingredient-data {
                verification-status: (if approved ingredient-verified ingredient-rejected),
                verified-by: (some tx-sender)
            })
        ))
    )
)

;; Create compounded batch
(define-public (create-batch
    (batch-number (string-ascii 50))
    (formulation-name (string-ascii 150))
    (compound-type (string-ascii 50))
    (risk-level uint)
    (beyond-use-date uint)
    (quantity-prepared uint)
    (prescription-ref (string-ascii 50))
    (notes (string-ascii 300)))
    (let
        (
            (new-batch-id (+ (var-get batch-id-nonce) u1))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (map-set batches
            { batch-id: new-batch-id }
            {
                batch-number: batch-number,
                formulation-name: formulation-name,
                compound-type: compound-type,
                risk-level: risk-level,
                preparation-date: block-height,
                beyond-use-date: beyond-use-date,
                quantity-prepared: quantity-prepared,
                prepared-by: tx-sender,
                verified-by: none,
                status: status-preparing,
                prescription-ref: prescription-ref,
                notes: notes
            }
        )
        (var-set batch-id-nonce new-batch-id)
        (ok new-batch-id)
    )
)

;; Add ingredient to batch
(define-public (add-ingredient-to-batch
    (batch-id uint)
    (ingredient-id uint)
    (quantity-used uint))
    (let
        (
            (batch-data (unwrap! (map-get? batches { batch-id: batch-id }) err-not-found))
            (ingredient-data (unwrap! (map-get? ingredients { ingredient-id: ingredient-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get prepared-by batch-data)) err-unauthorized)
        (asserts! (is-eq (get verification-status ingredient-data) ingredient-verified) err-not-verified)
        (asserts! (>= (get quantity-remaining ingredient-data) quantity-used) err-invalid-status)
        
        ;; Record ingredient usage
        (map-set batch-ingredients
            { batch-id: batch-id, ingredient-id: ingredient-id }
            {
                quantity-used: quantity-used,
                added-at: block-height,
                added-by: tx-sender
            }
        )
        
        ;; Update ingredient quantity
        (map-set ingredients
            { ingredient-id: ingredient-id }
            (merge ingredient-data {
                quantity-remaining: (- (get quantity-remaining ingredient-data) quantity-used)
            })
        )
        
        (ok true)
    )
)

;; Document sterile compounding conditions
(define-public (document-sterile-conditions
    (batch-id uint)
    (cleanroom-grade (string-ascii 20))
    (temperature int)
    (humidity uint)
    (particle-count uint)
    (personnel-gowning-verified bool)
    (equipment-calibration-date uint)
    (environmental-monitoring (string-ascii 200)))
    (let
        (
            (batch-data (unwrap! (map-get? batches { batch-id: batch-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (>= (get risk-level batch-data) risk-medium) err-invalid-status)
        
        (map-set sterile-records
            { batch-id: batch-id }
            {
                cleanroom-grade: cleanroom-grade,
                temperature: temperature,
                humidity: humidity,
                particle-count: particle-count,
                personnel-gowning-verified: personnel-gowning-verified,
                equipment-calibration-date: equipment-calibration-date,
                environmental-monitoring: environmental-monitoring,
                documented-by: tx-sender,
                documented-at: block-height
            }
        )
        
        (ok true)
    )
)

;; Perform quality control test
(define-public (perform-qc-test
    (batch-id uint)
    (test-type (string-ascii 100))
    (result (string-ascii 200))
    (passed bool)
    (notes (string-ascii 200)))
    (let
        (
            (batch-data (unwrap! (map-get? batches { batch-id: batch-id }) err-not-found))
            (new-test-id (+ (var-get qc-test-id-nonce) u1))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set qc-tests
            { test-id: new-test-id }
            {
                batch-id: batch-id,
                test-type: test-type,
                test-date: block-height,
                result: result,
                passed: passed,
                tested-by: tx-sender,
                notes: notes
            }
        )
        
        ;; Update batch status
        (if passed
            (map-set batches
                { batch-id: batch-id }
                (merge batch-data { status: status-tested })
            )
            (map-set batches
                { batch-id: batch-id }
                (merge batch-data { status: status-quarantined })
            )
        )
        
        (var-set qc-test-id-nonce new-test-id)
        (ok new-test-id)
    )
)

;; Pharmacist verification and release
(define-public (verify-and-release-batch
    (batch-id uint)
    (verified-for-release bool)
    (notes (string-ascii 300)))
    (let
        (
            (batch-data (unwrap! (map-get? batches { batch-id: batch-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-eq (get status batch-data) status-tested) err-invalid-status)
        
        ;; Record pharmacist verification
        (map-set pharmacist-verifications
            { batch-id: batch-id, pharmacist: tx-sender }
            {
                verification-date: block-height,
                verified-for-release: verified-for-release,
                notes: notes
            }
        )
        
        ;; Update batch status
        (map-set batches
            { batch-id: batch-id }
            (merge batch-data {
                status: (if verified-for-release status-released status-rejected),
                verified-by: (some tx-sender)
            })
        )
        
        (ok true)
    )
)

;; Update batch status
(define-public (update-batch-status (batch-id uint) (new-status uint))
    (let
        (
            (batch-data (unwrap! (map-get? batches { batch-id: batch-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set batches
            { batch-id: batch-id }
            (merge batch-data { status: new-status })
        ))
    )
)

;; Quarantine batch
(define-public (quarantine-batch (batch-id uint))
    (let
        (
            (batch-data (unwrap! (map-get? batches { batch-id: batch-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set batches
            { batch-id: batch-id }
            (merge batch-data { status: status-quarantined })
        ))
    )
)

