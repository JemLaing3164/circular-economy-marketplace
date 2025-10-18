;; Repair Network Smart Contract
;; Connects product owners with local repair services and spare parts suppliers.
;; Manages repair service ratings, tracks successful repairs, incentivizes repair
;; over replacement, and coordinates community repair events.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-rating (err u203))
(define-constant err-service-exists (err u204))
(define-constant err-request-exists (err u205))
(define-constant err-invalid-status (err u206))
(define-constant err-insufficient-balance (err u207))
(define-constant err-event-full (err u208))
(define-constant err-event-not-found (err u209))

;; Data Variables
(define-data-var next-service-id uint u0)
(define-data-var next-request-id uint u0)
(define-data-var next-event-id uint u0)
(define-data-var repair-token-supply uint u1000000)

;; Fungible Token for Repair Incentives
(define-fungible-token repair-token)

;; Data Structures
(define-map service-providers
  { service-id: uint }
  {
    provider: principal,
    service-name: (string-ascii 100),
    location: (string-ascii 100),
    specialties: (list 5 (string-ascii 50)),
    hourly-rate: uint,
    availability: bool,
    total-repairs: uint,
    average-rating: uint,
    registration-date: uint
  }
)

(define-map repair-requests
  { request-id: uint }
  {
    customer: principal,
    product-description: (string-ascii 200),
    issue-description: (string-ascii 300),
    preferred-location: (string-ascii 100),
    max-budget: uint,
    urgency: (string-ascii 20),
    status: (string-ascii 20),
    assigned-service: (optional uint),
    request-date: uint
  }
)

(define-map repair-assignments
  { request-id: uint, service-id: uint }
  {
    assignment-date: uint,
    estimated-cost: uint,
    estimated-duration: uint,
    status: (string-ascii 20)
  }
)

(define-map completed-repairs
  { repair-id: uint }
  {
    request-id: uint,
    service-id: uint,
    completion-date: uint,
    actual-cost: uint,
    parts-used: (list 10 (string-ascii 50)),
    repair-notes: (string-ascii 500),
    customer-rating: uint,
    repair-warranty: uint
  }
)

(define-map service-ratings
  { service-id: uint, rating-id: uint }
  {
    customer: principal,
    repair-id: uint,
    rating: uint,
    review: (string-ascii 300),
    rating-date: uint
  }
)

(define-map community-events
  { event-id: uint }
  {
    organizer: principal,
    event-name: (string-ascii 100),
    location: (string-ascii 100),
    event-date: uint,
    max-participants: uint,
    current-participants: uint,
    event-type: (string-ascii 50),
    description: (string-ascii 300),
    required-skills: (list 5 (string-ascii 50))
  }
)

(define-map event-participants
  { event-id: uint, participant: principal }
  {
    registration-date: uint,
    skill-level: (string-ascii 20),
    tools-bringing: (list 5 (string-ascii 50))
  }
)

(define-map service-rating-counts
  { service-id: uint }
  { count: uint }
)

(define-map user-repair-history
  { user: principal }
  {
    total-requests: uint,
    completed-repairs: uint,
    total-spent: uint,
    tokens-earned: uint
  }
)

;; Private Functions
(define-private (increment-service-id)
  (let ((current-id (var-get next-service-id)))
    (var-set next-service-id (+ current-id u1))
    current-id
  )
)

(define-private (increment-request-id)
  (let ((current-id (var-get next-request-id)))
    (var-set next-request-id (+ current-id u1))
    current-id
  )
)

(define-private (increment-event-id)
  (let ((current-id (var-get next-event-id)))
    (var-set next-event-id (+ current-id u1))
    current-id
  )
)

(define-private (get-rating-count (service-id uint))
  (match (map-get? service-rating-counts { service-id: service-id })
    entry (get count entry)
    u0
  )
)

(define-private (validate-rating (rating uint))
  (and (>= rating u1) (<= rating u5))
)

(define-private (validate-urgency (urgency (string-ascii 20)))
  (or
    (is-eq urgency "low")
    (or
      (is-eq urgency "medium")
      (or
        (is-eq urgency "high")
        (is-eq urgency "urgent")
      )
    )
  )
)

(define-private (validate-request-status (status (string-ascii 20)))
  (or
    (is-eq status "open")
    (or
      (is-eq status "assigned")
      (or
        (is-eq status "in-progress")
        (or
          (is-eq status "completed")
          (is-eq status "cancelled")
        )
      )
    )
  )
)

(define-private (calculate-repair-reward (cost uint))
  (/ cost u10) ;; 10% of repair cost as token reward
)

(define-private (update-service-rating (service-id uint) (new-rating uint))
  (let
    (
      (service (unwrap-panic (map-get? service-providers { service-id: service-id })))
      (current-rating (get average-rating service))
      (total-repairs (get total-repairs service))
      (new-average (/ (+ (* current-rating total-repairs) new-rating) (+ total-repairs u1)))
    )
    (map-set service-providers
      { service-id: service-id }
      (merge service {
        average-rating: new-average,
        total-repairs: (+ total-repairs u1)
      })
    )
  )
)

;; Public Functions

;; Register as a repair service provider
(define-public (register-service-provider
    (service-name (string-ascii 100))
    (location (string-ascii 100))
    (specialties (list 5 (string-ascii 50)))
    (hourly-rate uint)
  )
  (let
    (
      (service-id (increment-service-id))
    )
    (map-set service-providers
      { service-id: service-id }
      {
        provider: tx-sender,
        service-name: service-name,
        location: location,
        specialties: specialties,
        hourly-rate: hourly-rate,
        availability: true,
        total-repairs: u0,
        average-rating: u0,
        registration-date: burn-block-height
      }
    )
    
    ;; Initialize rating count
    (map-set service-rating-counts
      { service-id: service-id }
      { count: u0 }
    )
    
    ;; Store provider to service mapping
    (map-set provider-to-service
      { provider: tx-sender }
      { service-id: service-id }
    )
    
    ;; Mint welcome tokens to new service provider
    (try! (ft-mint? repair-token u100 tx-sender))
    
    (ok service-id)
  )
)

;; Create a repair request
(define-public (create-repair-request
    (product-description (string-ascii 200))
    (issue-description (string-ascii 300))
    (preferred-location (string-ascii 100))
    (max-budget uint)
    (urgency (string-ascii 20))
  )
  (let
    (
      (request-id (increment-request-id))
    )
    (asserts! (validate-urgency urgency) err-invalid-status)
    
    (map-set repair-requests
      { request-id: request-id }
      {
        customer: tx-sender,
        product-description: product-description,
        issue-description: issue-description,
        preferred-location: preferred-location,
        max-budget: max-budget,
        urgency: urgency,
        status: "open",
        assigned-service: none,
        request-date: burn-block-height
      }
    )
    
    ;; Update user history
    (let
      (
        (user-history (default-to
          { total-requests: u0, completed-repairs: u0, total-spent: u0, tokens-earned: u0 }
          (map-get? user-repair-history { user: tx-sender })
        ))
      )
      (map-set user-repair-history
        { user: tx-sender }
        (merge user-history { total-requests: (+ (get total-requests user-history) u1) })
      )
    )
    
    (ok request-id)
  )
)

;; Service provider accepts a repair request
(define-public (accept-repair-request
    (request-id uint)
    (estimated-cost uint)
    (estimated-duration uint)
  )
  (let
    (
      (request (unwrap! (map-get? repair-requests { request-id: request-id }) err-not-found))
      (service-id (unwrap! (get-service-by-provider tx-sender) err-unauthorized))
    )
    (asserts! (is-eq (get status request) "open") err-invalid-status)
    (asserts! (<= estimated-cost (get max-budget request)) err-insufficient-balance)
    
    ;; Create assignment
    (map-set repair-assignments
      { request-id: request-id, service-id: service-id }
      {
        assignment-date: burn-block-height,
        estimated-cost: estimated-cost,
        estimated-duration: estimated-duration,
        status: "accepted"
      }
    )
    
    ;; Update request status
    (map-set repair-requests
      { request-id: request-id }
      (merge request {
        status: "assigned",
        assigned-service: (some service-id)
      })
    )
    
    (ok true)
  )
)

;; Complete a repair and request rating
(define-public (complete-repair
    (request-id uint)
    (actual-cost uint)
    (parts-used (list 10 (string-ascii 50)))
    (repair-notes (string-ascii 500))
    (repair-warranty uint)
  )
  (let
    (
      (request (unwrap! (map-get? repair-requests { request-id: request-id }) err-not-found))
      (service-id (unwrap! (get assigned-service request) err-not-found))
      (service (unwrap! (map-get? service-providers { service-id: service-id }) err-not-found))
      (repair-reward (calculate-repair-reward actual-cost))
    )
    (asserts! (is-eq (get provider service) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status request) "assigned") err-invalid-status)
    
    ;; Record completed repair
    (map-set completed-repairs
      { repair-id: request-id }
      {
        request-id: request-id,
        service-id: service-id,
        completion-date: burn-block-height,
        actual-cost: actual-cost,
        parts-used: parts-used,
        repair-notes: repair-notes,
        customer-rating: u0,
        repair-warranty: repair-warranty
      }
    )
    
    ;; Update request status
    (map-set repair-requests
      { request-id: request-id }
      (merge request { status: "completed" })
    )
    
    ;; Award tokens to service provider
    (try! (ft-mint? repair-token repair-reward tx-sender))
    
    ;; Update customer history
    (let
      (
        (customer (get customer request))
        (user-history (default-to
          { total-requests: u0, completed-repairs: u0, total-spent: u0, tokens-earned: u0 }
          (map-get? user-repair-history { user: customer })
        ))
      )
      (map-set user-repair-history
        { user: customer }
        (merge user-history {
          completed-repairs: (+ (get completed-repairs user-history) u1),
          total-spent: (+ (get total-spent user-history) actual-cost)
        })
      )
      
      ;; Award tokens to customer for choosing repair
      (try! (ft-mint? repair-token (/ repair-reward u2) customer))
    )
    
    (ok true)
  )
)

;; Rate a completed repair
(define-public (rate-repair
    (repair-id uint)
    (rating uint)
    (review (string-ascii 300))
  )
  (let
    (
      (repair (unwrap! (map-get? completed-repairs { repair-id: repair-id }) err-not-found))
      (request (unwrap! (map-get? repair-requests { request-id: (get request-id repair) }) err-not-found))
      (service-id (get service-id repair))
      (rating-count (get-rating-count service-id))
    )
    (asserts! (is-eq (get customer request) tx-sender) err-unauthorized)
    (asserts! (validate-rating rating) err-invalid-rating)
    
    ;; Record rating
    (map-set service-ratings
      { service-id: service-id, rating-id: rating-count }
      {
        customer: tx-sender,
        repair-id: repair-id,
        rating: rating,
        review: review,
        rating-date: burn-block-height
      }
    )
    
    ;; Update rating count
    (map-set service-rating-counts
      { service-id: service-id }
      { count: (+ rating-count u1) }
    )
    
    ;; Update service average rating
    (update-service-rating service-id rating)
    
    ;; Update completed repair with rating
    (map-set completed-repairs
      { repair-id: repair-id }
      (merge repair { customer-rating: rating })
    )
    
    ;; Award bonus tokens for providing feedback
    (try! (ft-mint? repair-token u10 tx-sender))
    
    (ok true)
  )
)

;; Create a community repair event
(define-public (create-community-event
    (event-name (string-ascii 100))
    (location (string-ascii 100))
    (event-date uint)
    (max-participants uint)
    (event-type (string-ascii 50))
    (description (string-ascii 300))
    (required-skills (list 5 (string-ascii 50)))
  )
  (let
    (
      (event-id (increment-event-id))
    )
    (map-set community-events
      { event-id: event-id }
      {
        organizer: tx-sender,
        event-name: event-name,
        location: location,
        event-date: event-date,
        max-participants: max-participants,
        current-participants: u0,
        event-type: event-type,
        description: description,
        required-skills: required-skills
      }
    )
    
    (ok event-id)
  )
)

;; Join a community repair event
(define-public (join-community-event
    (event-id uint)
    (skill-level (string-ascii 20))
    (tools-bringing (list 5 (string-ascii 50)))
  )
  (let
    (
      (event (unwrap! (map-get? community-events { event-id: event-id }) err-event-not-found))
    )
    (asserts! (< (get current-participants event) (get max-participants event)) err-event-full)
    
    ;; Register participant
    (map-set event-participants
      { event-id: event-id, participant: tx-sender }
      {
        registration-date: burn-block-height,
        skill-level: skill-level,
        tools-bringing: tools-bringing
      }
    )
    
    ;; Update event participant count
    (map-set community-events
      { event-id: event-id }
      (merge event { current-participants: (+ (get current-participants event) u1) })
    )
    
    ;; Award participation tokens
    (try! (ft-mint? repair-token u25 tx-sender))
    
    (ok true)
  )
)

;; Read-only Functions

;; Get service provider details
(define-read-only (get-service-provider (service-id uint))
  (map-get? service-providers { service-id: service-id })
)

;; Get repair request details
(define-read-only (get-repair-request (request-id uint))
  (map-get? repair-requests { request-id: request-id })
)

;; Get completed repair details
(define-read-only (get-completed-repair (repair-id uint))
  (map-get? completed-repairs { repair-id: repair-id })
)

;; Get community event details
(define-read-only (get-community-event (event-id uint))
  (map-get? community-events { event-id: event-id })
)

;; Get user repair history
(define-read-only (get-user-history (user principal))
  (map-get? user-repair-history { user: user })
)

;; Map to track provider to service ID mapping
(define-map provider-to-service
  { provider: principal }
  { service-id: uint }
)

;; Get service by provider
(define-read-only (get-service-by-provider (provider principal))
  (match (map-get? provider-to-service { provider: provider })
    entry (some (get service-id entry))
    none
  )
)

;; Get repair token balance
(define-read-only (get-token-balance (user principal))
  (ft-get-balance repair-token user)
)

;; Get next IDs
(define-read-only (get-next-service-id)
  (var-get next-service-id)
)

(define-read-only (get-next-request-id)
  (var-get next-request-id)
)

(define-read-only (get-next-event-id)
  (var-get next-event-id)
)

;; title: repair-network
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

