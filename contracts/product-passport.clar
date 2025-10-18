;; Product Passport Smart Contract
;; Creates immutable digital passports for products tracking their entire lifecycle
;; from creation to disposal. Records materials used, manufacturing process,
;; ownership history, repairs performed, and end-of-life handling options.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-materials (err u103))
(define-constant err-passport-exists (err u104))
(define-constant err-invalid-status (err u105))
(define-constant err-repair-not-found (err u106))

;; Data Variables
(define-data-var next-passport-id uint u0)
(define-data-var next-repair-id uint u0)

;; Data Structures
(define-map product-passports
  { passport-id: uint }
  {
    product-name: (string-ascii 100),
    manufacturer: principal,
    manufacturing-date: uint,
    materials: (list 10 (string-ascii 50)),
    carbon-footprint: uint,
    current-owner: principal,
    status: (string-ascii 20),
    warranty-expiry: uint,
    recyclable: bool,
    disposal-instructions: (string-ascii 200)
  }
)

(define-map ownership-history
  { passport-id: uint, transfer-id: uint }
  {
    previous-owner: principal,
    new-owner: principal,
    transfer-date: uint,
    transfer-reason: (string-ascii 100)
  }
)

(define-map repair-records
  { passport-id: uint, repair-id: uint }
  {
    repair-date: uint,
    repair-description: (string-ascii 200),
    repair-cost: uint,
    repaired-by: principal,
    parts-replaced: (list 5 (string-ascii 50)),
    warranty-extension: uint
  }
)

(define-map passport-transfer-count
  { passport-id: uint }
  { count: uint }
)

(define-map passport-repair-count
  { passport-id: uint }
  { count: uint }
)

(define-map authorized-manufacturers
  { manufacturer: principal }
  { authorized: bool, registration-date: uint }
)

;; NFT Definition for Product Passports
(define-non-fungible-token product-passport uint)

;; Private Functions
(define-private (is-authorized-manufacturer (manufacturer principal))
  (match (map-get? authorized-manufacturers { manufacturer: manufacturer })
    entry (get authorized entry)
    false
  )
)

(define-private (increment-passport-id)
  (let ((current-id (var-get next-passport-id)))
    (var-set next-passport-id (+ current-id u1))
    current-id
  )
)

(define-private (increment-repair-id)
  (let ((current-id (var-get next-repair-id)))
    (var-set next-repair-id (+ current-id u1))
    current-id
  )
)

(define-private (get-transfer-count (passport-id uint))
  (match (map-get? passport-transfer-count { passport-id: passport-id })
    entry (get count entry)
    u0
  )
)

(define-private (get-repair-count (passport-id uint))
  (match (map-get? passport-repair-count { passport-id: passport-id })
    entry (get count entry)
    u0
  )
)

(define-private (validate-materials (materials (list 10 (string-ascii 50))))
  (> (len materials) u0)
)

(define-private (validate-status (status (string-ascii 20)))
  (or
    (is-eq status "active")
    (or
      (is-eq status "damaged")
      (or
        (is-eq status "repaired")
        (or
          (is-eq status "disposed")
          (is-eq status "recycled")
        )
      )
    )
  )
)

;; Public Functions

;; Register a new authorized manufacturer
(define-public (register-manufacturer (manufacturer principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-manufacturers
      { manufacturer: manufacturer }
      { authorized: true, registration-date: burn-block-height }
    )
    (ok true)
  )
)

;; Create a new product passport (only authorized manufacturers)
(define-public (create-passport
    (product-name (string-ascii 100))
    (materials (list 10 (string-ascii 50)))
    (carbon-footprint uint)
    (warranty-period uint)
    (recyclable bool)
    (disposal-instructions (string-ascii 200))
  )
  (let
    (
      (passport-id (increment-passport-id))
      (warranty-expiry (+ burn-block-height warranty-period))
    )
    (asserts! (is-authorized-manufacturer tx-sender) err-unauthorized)
    (asserts! (validate-materials materials) err-invalid-materials)
    
    ;; Create passport data
    (map-set product-passports
      { passport-id: passport-id }
      {
        product-name: product-name,
        manufacturer: tx-sender,
        manufacturing-date: burn-block-height,
        materials: materials,
        carbon-footprint: carbon-footprint,
        current-owner: tx-sender,
        status: "active",
        warranty-expiry: warranty-expiry,
        recyclable: recyclable,
        disposal-instructions: disposal-instructions
      }
    )
    
    ;; Initialize counters
    (map-set passport-transfer-count
      { passport-id: passport-id }
      { count: u0 }
    )
    
    (map-set passport-repair-count
      { passport-id: passport-id }
      { count: u0 }
    )
    
    ;; Mint NFT to manufacturer
    (try! (nft-mint? product-passport passport-id tx-sender))
    
    (ok passport-id)
  )
)

;; Transfer product ownership
(define-public (transfer-ownership
    (passport-id uint)
    (new-owner principal)
    (transfer-reason (string-ascii 100))
  )
  (let
    (
      (passport (unwrap! (map-get? product-passports { passport-id: passport-id }) err-not-found))
      (current-transfer-count (get-transfer-count passport-id))
    )
    (asserts! (is-eq (get current-owner passport) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status passport) "active") err-invalid-status)
    
    ;; Update ownership history
    (map-set ownership-history
      { passport-id: passport-id, transfer-id: current-transfer-count }
      {
        previous-owner: tx-sender,
        new-owner: new-owner,
        transfer-date: burn-block-height,
        transfer-reason: transfer-reason
      }
    )
    
    ;; Update passport current owner
    (map-set product-passports
      { passport-id: passport-id }
      (merge passport { current-owner: new-owner })
    )
    
    ;; Update transfer count
    (map-set passport-transfer-count
      { passport-id: passport-id }
      { count: (+ current-transfer-count u1) }
    )
    
    ;; Transfer NFT
    (try! (nft-transfer? product-passport passport-id tx-sender new-owner))
    
    (ok true)
  )
)

;; Record a repair
(define-public (record-repair
    (passport-id uint)
    (repair-description (string-ascii 200))
    (repair-cost uint)
    (parts-replaced (list 5 (string-ascii 50)))
    (warranty-extension uint)
  )
  (let
    (
      (passport (unwrap! (map-get? product-passports { passport-id: passport-id }) err-not-found))
      (current-repair-count (get-repair-count passport-id))
      (new-warranty-expiry (+ (get warranty-expiry passport) warranty-extension))
    )
    (asserts! (is-eq (get current-owner passport) tx-sender) err-unauthorized)
    
    ;; Record repair
    (map-set repair-records
      { passport-id: passport-id, repair-id: current-repair-count }
      {
        repair-date: burn-block-height,
        repair-description: repair-description,
        repair-cost: repair-cost,
        repaired-by: tx-sender,
        parts-replaced: parts-replaced,
        warranty-extension: warranty-extension
      }
    )
    
    ;; Update passport status and warranty
    (map-set product-passports
      { passport-id: passport-id }
      (merge passport {
        status: "repaired",
        warranty-expiry: new-warranty-expiry
      })
    )
    
    ;; Update repair count
    (map-set passport-repair-count
      { passport-id: passport-id }
      { count: (+ current-repair-count u1) }
    )
    
    (ok true)
  )
)

;; Update product status
(define-public (update-status
    (passport-id uint)
    (new-status (string-ascii 20))
  )
  (let
    (
      (passport (unwrap! (map-get? product-passports { passport-id: passport-id }) err-not-found))
    )
    (asserts! (is-eq (get current-owner passport) tx-sender) err-unauthorized)
    (asserts! (validate-status new-status) err-invalid-status)
    
    (map-set product-passports
      { passport-id: passport-id }
      (merge passport { status: new-status })
    )
    
    (ok true)
  )
)

;; Read-only Functions

;; Get passport details
(define-read-only (get-passport (passport-id uint))
  (map-get? product-passports { passport-id: passport-id })
)

;; Get ownership history
(define-read-only (get-ownership-history (passport-id uint) (transfer-id uint))
  (map-get? ownership-history { passport-id: passport-id, transfer-id: transfer-id })
)

;; Get repair record
(define-read-only (get-repair-record (passport-id uint) (repair-id uint))
  (map-get? repair-records { passport-id: passport-id, repair-id: repair-id })
)

;; Get transfer count
(define-read-only (get-total-transfers (passport-id uint))
  (get-transfer-count passport-id)
)

;; Get repair count
(define-read-only (get-total-repairs (passport-id uint))
  (get-repair-count passport-id)
)

;; Check if manufacturer is authorized
(define-read-only (is-manufacturer-authorized (manufacturer principal))
  (is-authorized-manufacturer manufacturer)
)

;; Get passport owner
(define-read-only (get-passport-owner (passport-id uint))
  (match (map-get? product-passports { passport-id: passport-id })
    passport (some (get current-owner passport))
    none
  )
)

;; Get next passport ID
(define-read-only (get-next-passport-id)
  (var-get next-passport-id)
)

;; title: product-passport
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

