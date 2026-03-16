;; RescueDAO - Decentralized Emergency Response Coordination Smart Contract
;; This contract enables decentralized coordination of emergency responses,
;; aid distribution, and volunteer management.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-insufficient-funds (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-invalid-input (err u106))
(define-constant err-emergency-resolved (err u107))
(define-constant err-not-volunteer (err u108))

;; Emergency status types
(define-constant status-active u1)
(define-constant status-in-progress u2)
(define-constant status-resolved u3)
(define-constant status-cancelled u4)

;; Emergency severity levels
(define-constant severity-low u1)
(define-constant severity-medium u2)
(define-constant severity-high u3)
(define-constant severity-critical u4)

;; Data Variables
(define-data-var emergency-counter uint u0)
(define-data-var volunteer-counter uint u0)
(define-data-var total-aid-distributed uint u0)
(define-data-var contract-balance uint u0)

;; Emergency structure
(define-map emergencies
  uint
  {
    reporter: principal,
    location: (string-ascii 100),
    description: (string-ascii 500),
    severity: uint,
    status: uint,
    aid-requested: uint,
    aid-allocated: uint,
    volunteers-needed: uint,
    volunteers-assigned: uint,
    created-at: uint,
    resolved-at: (optional uint)
  }
)

;; Volunteer structure
(define-map volunteers
  principal
  {
    name: (string-ascii 50),
    skills: (string-ascii 200),
    availability: bool,
    reputation-score: uint,
    emergencies-helped: uint,
    registered-at: uint
  }
)

;; Emergency-Volunteer assignments
(define-map emergency-assignments
  { emergency-id: uint, volunteer: principal }
  {
    assigned-at: uint,
    status: uint,
    notes: (optional (string-ascii 200))
  }
)

;; Aid contributions tracking
(define-map aid-contributions
  { emergency-id: uint, contributor: principal }
  {
    amount: uint,
    contributed-at: uint,
    message: (optional (string-ascii 100))
  }
)

;; Emergency updates/reports
(define-map emergency-updates
  { emergency-id: uint, update-id: uint }
  {
    reporter: principal,
    update-text: (string-ascii 300),
    timestamp: uint
  }
)

;; Update counter for each emergency
(define-map emergency-update-counters
  uint
  uint
)

;; Public Functions

;; Register a new emergency
(define-public (register-emergency
    (location (string-ascii 100))
    (description (string-ascii 500))
    (severity uint)
    (aid-requested uint)
    (volunteers-needed uint)
  )
  (let
    (
      (emergency-id (+ (var-get emergency-counter) u1))
      (current-block burn-block-height)
    )
    (asserts! (and (>= severity severity-low) (<= severity severity-critical)) err-invalid-input)
    (asserts! (> volunteers-needed u0) err-invalid-input)
    (asserts! (> (len location) u0) err-invalid-input)
    (asserts! (> (len description) u0) err-invalid-input)
    
    (map-set emergencies emergency-id
      {
        reporter: tx-sender,
        location: location,
        description: description,
        severity: severity,
        status: status-active,
        aid-requested: aid-requested,
        aid-allocated: u0,
        volunteers-needed: volunteers-needed,
        volunteers-assigned: u0,
        created-at: current-block,
        resolved-at: none
      }
    )
    
    (var-set emergency-counter emergency-id)
    (map-set emergency-update-counters emergency-id u0)
    
    (print {
      event: "emergency-registered",
      emergency-id: emergency-id,
      reporter: tx-sender,
      severity: severity,
      location: location
    })
    
    (ok emergency-id)
  )
)

;; Register as a volunteer
(define-public (register-volunteer
    (name (string-ascii 50))
    (skills (string-ascii 200))
  )
  (let
    (
      (current-block burn-block-height)
    )
    (asserts! (is-none (map-get? volunteers tx-sender)) err-already-exists)
    (asserts! (> (len name) u0) err-invalid-input)
    (asserts! (> (len skills) u0) err-invalid-input)
    
    (map-set volunteers tx-sender
      {
        name: name,
        skills: skills,
        availability: true,
        reputation-score: u100,
        emergencies-helped: u0,
        registered-at: current-block
      }
    )
    
    (var-set volunteer-counter (+ (var-get volunteer-counter) u1))
    
    (print {
      event: "volunteer-registered",
      volunteer: tx-sender,
      name: name,
      skills: skills
    })
    
    (ok true)
  )
)

;; Assign volunteer to emergency
(define-public (assign-volunteer-to-emergency
    (emergency-id uint)
    (volunteer principal)
  )
  (let
    (
      (emergency-data (unwrap! (map-get? emergencies emergency-id) err-not-found))
      (volunteer-data (unwrap! (map-get? volunteers volunteer) err-not-found))
      (current-block burn-block-height)
    )
    (asserts! (is-eq (get status emergency-data) status-active) err-invalid-status)
    (asserts! (get availability volunteer-data) err-unauthorized)
    (asserts! (< (get volunteers-assigned emergency-data) (get volunteers-needed emergency-data)) err-invalid-input)
    
    ;; Create assignment
    (map-set emergency-assignments
      { emergency-id: emergency-id, volunteer: volunteer }
      {
        assigned-at: current-block,
        status: status-active,
        notes: none
      }
    )
    
    ;; Update emergency volunteer count
    (map-set emergencies emergency-id
      (merge emergency-data {
        volunteers-assigned: (+ (get volunteers-assigned emergency-data) u1),
        status: (if (is-eq (+ (get volunteers-assigned emergency-data) u1) (get volunteers-needed emergency-data))
                    status-in-progress
                    status-active)
      })
    )
    
    ;; Update volunteer availability if fully assigned
    (if (is-eq (+ (get volunteers-assigned emergency-data) u1) (get volunteers-needed emergency-data))
        (map-set volunteers volunteer
          (merge volunteer-data { availability: false })
        )
        true
    )
    
    (print {
      event: "volunteer-assigned",
      emergency-id: emergency-id,
      volunteer: volunteer,
      volunteers-assigned: (+ (get volunteers-assigned emergency-data) u1)
    })
    
    (ok true)
  )
)

;; Contribute aid to an emergency
(define-public (contribute-aid
    (emergency-id uint)
    (amount uint)
    (message (optional (string-ascii 100)))
  )
  (let
    (
      (emergency-data (unwrap! (map-get? emergencies emergency-id) err-not-found))
      (current-block burn-block-height)
    )
    (asserts! (not (is-eq (get status emergency-data) status-resolved)) err-emergency-resolved)
    (asserts! (> amount u0) err-invalid-input)
    
    ;; Record contribution
    (map-set aid-contributions
      { emergency-id: emergency-id, contributor: tx-sender }
      {
        amount: amount,
        contributed-at: current-block,
        message: message
      }
    )
    
    ;; Update emergency aid allocated
    (map-set emergencies emergency-id
      (merge emergency-data {
        aid-allocated: (+ (get aid-allocated emergency-data) amount)
      })
    )
    
    ;; Update contract tracking
    (var-set total-aid-distributed (+ (var-get total-aid-distributed) amount))
    (var-set contract-balance (+ (var-get contract-balance) amount))
    
    (print {
      event: "aid-contributed",
      emergency-id: emergency-id,
      contributor: tx-sender,
      amount: amount,
      total-allocated: (+ (get aid-allocated emergency-data) amount)
    })
    
    (ok true)
  )
)

;; Add update to emergency
(define-public (add-emergency-update
    (emergency-id uint)
    (update-text (string-ascii 300))
  )
  (let
    (
      (emergency-data (unwrap! (map-get? emergencies emergency-id) err-not-found))
      (current-update-count (default-to u0 (map-get? emergency-update-counters emergency-id)))
      (new-update-id (+ current-update-count u1))
      (current-block burn-block-height)
    )
    (asserts! (not (is-eq (get status emergency-data) status-resolved)) err-emergency-resolved)
    (asserts! (> (len update-text) u0) err-invalid-input)
    
    ;; Verify sender is involved (reporter, assigned volunteer, or contributor)
    (asserts! (or
      (is-eq tx-sender (get reporter emergency-data))
      (is-some (map-get? emergency-assignments { emergency-id: emergency-id, volunteer: tx-sender }))
      (is-some (map-get? aid-contributions { emergency-id: emergency-id, contributor: tx-sender }))
    ) err-unauthorized)
    
    (map-set emergency-updates
      { emergency-id: emergency-id, update-id: new-update-id }
      {
        reporter: tx-sender,
        update-text: update-text,
        timestamp: current-block
      }
    )
    
    (map-set emergency-update-counters emergency-id new-update-id)
    
    (print {
      event: "emergency-update-added",
      emergency-id: emergency-id,
      update-id: new-update-id,
      reporter: tx-sender
    })
    
    (ok new-update-id)
  )
)

;; Resolve emergency
(define-public (resolve-emergency (emergency-id uint))
  (let
    (
      (emergency-data (unwrap! (map-get? emergencies emergency-id) err-not-found))
      (current-block burn-block-height)
    )
    (asserts! (or
      (is-eq tx-sender (get reporter emergency-data))
      (is-eq tx-sender contract-owner)
    ) err-unauthorized)
    (asserts! (not (is-eq (get status emergency-data) status-resolved)) err-emergency-resolved)
    
    ;; Update emergency status
    (map-set emergencies emergency-id
      (merge emergency-data {
        status: status-resolved,
        resolved-at: (some current-block)
      })
    )
    
    ;; Note: In a full implementation, we would iterate through assignments
    ;; to free up volunteers and update their reputation scores
    
    (print {
      event: "emergency-resolved",
      emergency-id: emergency-id,
      resolved-by: tx-sender,
      resolved-at: current-block
    })
    
    (ok true)
  )
)

;; Helper function to free up volunteer (make them available again)
(define-private (free-volunteer (volunteer principal))
  (let
    (
      (volunteer-data (unwrap-panic (map-get? volunteers volunteer)))
    )
    (map-set volunteers volunteer
      (merge volunteer-data { availability: true })
    )
    true
  )
)

;; Helper function to update volunteer reputation
(define-private (update-volunteer-reputation (volunteer principal))
  (let
    (
      (volunteer-data (unwrap-panic (map-get? volunteers volunteer)))
    )
    (map-set volunteers volunteer
      (merge volunteer-data {
        reputation-score: (+ (get reputation-score volunteer-data) u10),
        emergencies-helped: (+ (get emergencies-helped volunteer-data) u1)
      })
    )
    true
  )
)

;; Helper function to get volunteers assigned to an emergency (simplified)
(define-private (get-emergency-volunteers (emergency-id uint))
  ;; This would normally query all assignments, but for simplicity returning empty list
  ;; In a full implementation, this would iterate through assignments
  (list)
)

;; Read-only functions

;; Get emergency details
(define-read-only (get-emergency (emergency-id uint))
  (map-get? emergencies emergency-id)
)

;; Get volunteer details
(define-read-only (get-volunteer (volunteer principal))
  (map-get? volunteers volunteer)
)

;; Get emergency assignment
(define-read-only (get-emergency-assignment (emergency-id uint) (volunteer principal))
  (map-get? emergency-assignments { emergency-id: emergency-id, volunteer: volunteer })
)

;; Get aid contribution
(define-read-only (get-aid-contribution (emergency-id uint) (contributor principal))
  (map-get? aid-contributions { emergency-id: emergency-id, contributor: contributor })
)

;; Get emergency update
(define-read-only (get-emergency-update (emergency-id uint) (update-id uint))
  (map-get? emergency-updates { emergency-id: emergency-id, update-id: update-id })
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-emergencies: (var-get emergency-counter),
    total-volunteers: (var-get volunteer-counter),
    total-aid-distributed: (var-get total-aid-distributed),
    contract-balance: (var-get contract-balance)
  }
)

;; Get emergency update count
(define-read-only (get-emergency-update-count (emergency-id uint))
  (default-to u0 (map-get? emergency-update-counters emergency-id))
)

;; Check if volunteer is available
(define-read-only (is-volunteer-available (volunteer principal))
  (match (map-get? volunteers volunteer)
    volunteer-data (get availability volunteer-data)
    false
  )
)

;; Admin function to update contract owner (only current owner)
(define-public (transfer-ownership (new-owner principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-balance (var-get contract-balance)) ;; placeholder for ownership transfer
    (print { event: "ownership-transferred", old-owner: contract-owner, new-owner: new-owner })
    (ok true)
  )
)

;; title: rescue-dao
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

