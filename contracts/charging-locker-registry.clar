;; title: charging-locker-registry
;; version: 1.0.0
;; summary: Track charging lockers with power status, security features, and usage availability
;; description: Manages the core locker infrastructure for SecureCharging-LockerNetwork

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-EXISTS (err u102))
(define-constant ERR-INVALID-STATUS (err u103))
(define-constant ERR-UNAUTHORIZED (err u104))
(define-constant ERR-INVALID-CAPACITY (err u105))
(define-constant ERR-LOCKER-IN-USE (err u106))

;; Status enums
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-INACTIVE u2)
(define-constant STATUS-MAINTENANCE u3)
(define-constant STATUS-DAMAGED u4)

(define-constant AVAILABILITY-AVAILABLE u1)
(define-constant AVAILABILITY-OCCUPIED u2)
(define-constant AVAILABILITY-RESERVED u3)
(define-constant AVAILABILITY-OUT-OF-ORDER u4)

;; data vars
(define-data-var locker-counter uint u0)
(define-data-var total-lockers uint u0)
(define-data-var active-lockers uint u0)

;; data maps
(define-map lockers
  { locker-id: uint }
  {
    location: (string-ascii 100),
    power-status: uint,
    availability: uint,
    charging-capacity: uint,
    security-level: uint,
    installation-date: uint,
    last-maintenance: uint,
    usage-count: uint,
    operator: principal
  }
)

(define-map locker-operators
  { operator: principal }
  { authorized: bool, registration-date: uint }
)

(define-map location-registry
  { location: (string-ascii 100) }
  { locker-id: uint, registered: bool }
)

;; public functions

;; Register a new operator
(define-public (register-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (map-set locker-operators
      { operator: operator }
      { authorized: true, registration-date: stacks-block-height }
    )
    (ok true)
  )
)

;; Remove operator authorization
(define-public (deauthorize-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (map-set locker-operators
      { operator: operator }
      { authorized: false, registration-date: u0 }
    )
    (ok true)
  )
)

;; Register a new charging locker
(define-public (register-locker
  (location (string-ascii 100))
  (charging-capacity uint)
  (security-level uint)
)
  (let
    (
      (new-id (+ (var-get locker-counter) u1))
      (operator-info (map-get? locker-operators { operator: tx-sender }))
    )
    (asserts! (is-some operator-info) ERR-UNAUTHORIZED)
    (asserts! (get authorized (unwrap! operator-info ERR-UNAUTHORIZED)) ERR-UNAUTHORIZED)
    (asserts! (> charging-capacity u0) ERR-INVALID-CAPACITY)
    (asserts! (is-none (map-get? location-registry { location: location })) ERR-ALREADY-EXISTS)
    
    (map-set lockers
      { locker-id: new-id }
      {
        location: location,
        power-status: STATUS-INACTIVE,
        availability: AVAILABILITY-AVAILABLE,
        charging-capacity: charging-capacity,
        security-level: security-level,
        installation-date: stacks-block-height,
        last-maintenance: stacks-block-height,
        usage-count: u0,
        operator: tx-sender
      }
    )
    
    (map-set location-registry
      { location: location }
      { locker-id: new-id, registered: true }
    )
    
    (var-set locker-counter new-id)
    (var-set total-lockers (+ (var-get total-lockers) u1))
    
    (ok new-id)
  )
)

;; Update power status of a locker
(define-public (update-power-status (locker-id uint) (new-status uint))
  (let
    (
      (locker-info (map-get? lockers { locker-id: locker-id }))
      (operator-info (map-get? locker-operators { operator: tx-sender }))
    )
    (asserts! (is-some locker-info) ERR-NOT-FOUND)
    (asserts! (is-some operator-info) ERR-UNAUTHORIZED)
    (asserts! (get authorized (unwrap! operator-info ERR-UNAUTHORIZED)) ERR-UNAUTHORIZED)
    (asserts! (or (or (is-eq new-status STATUS-ACTIVE) (is-eq new-status STATUS-INACTIVE))
                  (or (is-eq new-status STATUS-MAINTENANCE) (is-eq new-status STATUS-DAMAGED)))
              ERR-INVALID-STATUS)
    
    (let
      (
        (current-locker (unwrap! locker-info ERR-NOT-FOUND))
        (old-status (get power-status current-locker))
      )
      (map-set lockers
        { locker-id: locker-id }
        (merge current-locker { power-status: new-status })
      )
      
      ;; Update active locker count
      (if (and (is-eq old-status STATUS-ACTIVE) (not (is-eq new-status STATUS-ACTIVE)))
        (var-set active-lockers (- (var-get active-lockers) u1))
        (if (and (not (is-eq old-status STATUS-ACTIVE)) (is-eq new-status STATUS-ACTIVE))
          (var-set active-lockers (+ (var-get active-lockers) u1))
          false
        )
      )
      
      (ok true)
    )
  )
)

;; Update availability status
(define-public (update-availability (locker-id uint) (new-availability uint))
  (let
    (
      (locker-info (map-get? lockers { locker-id: locker-id }))
      (operator-info (map-get? locker-operators { operator: tx-sender }))
    )
    (asserts! (is-some locker-info) ERR-NOT-FOUND)
    (asserts! (is-some operator-info) ERR-UNAUTHORIZED)
    (asserts! (get authorized (unwrap! operator-info ERR-UNAUTHORIZED)) ERR-UNAUTHORIZED)
    (asserts! (or (or (is-eq new-availability AVAILABILITY-AVAILABLE) (is-eq new-availability AVAILABILITY-OCCUPIED))
                  (or (is-eq new-availability AVAILABILITY-RESERVED) (is-eq new-availability AVAILABILITY-OUT-OF-ORDER)))
              ERR-INVALID-STATUS)
    
    (let
      (
        (current-locker (unwrap! locker-info ERR-NOT-FOUND))
      )
      (map-set lockers
        { locker-id: locker-id }
        (merge current-locker { availability: new-availability })
      )
      
      (ok true)
    )
  )
)

;; Record usage of a locker
(define-public (record-usage (locker-id uint))
  (let
    (
      (locker-info (map-get? lockers { locker-id: locker-id }))
      (operator-info (map-get? locker-operators { operator: tx-sender }))
    )
    (asserts! (is-some locker-info) ERR-NOT-FOUND)
    (asserts! (is-some operator-info) ERR-UNAUTHORIZED)
    (asserts! (get authorized (unwrap! operator-info ERR-UNAUTHORIZED)) ERR-UNAUTHORIZED)
    
    (let
      (
        (current-locker (unwrap! locker-info ERR-NOT-FOUND))
        (current-count (get usage-count current-locker))
      )
      (map-set lockers
        { locker-id: locker-id }
        (merge current-locker { usage-count: (+ current-count u1) })
      )
      
      (ok true)
    )
  )
)

;; Update maintenance record
(define-public (record-maintenance (locker-id uint))
  (let
    (
      (locker-info (map-get? lockers { locker-id: locker-id }))
      (operator-info (map-get? locker-operators { operator: tx-sender }))
    )
    (asserts! (is-some locker-info) ERR-NOT-FOUND)
    (asserts! (is-some operator-info) ERR-UNAUTHORIZED)
    (asserts! (get authorized (unwrap! operator-info ERR-UNAUTHORIZED)) ERR-UNAUTHORIZED)
    
    (let
      (
        (current-locker (unwrap! locker-info ERR-NOT-FOUND))
      )
      (map-set lockers
        { locker-id: locker-id }
        (merge current-locker { last-maintenance: stacks-block-height })
      )
      
      (ok true)
    )
  )
)

;; Remove a locker (owner only)
(define-public (remove-locker (locker-id uint))
  (let
    (
      (locker-info (map-get? lockers { locker-id: locker-id }))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (asserts! (is-some locker-info) ERR-NOT-FOUND)
    
    (let
      (
        (current-locker (unwrap! locker-info ERR-NOT-FOUND))
        (location (get location current-locker))
      )
      (asserts! (not (is-eq (get availability current-locker) AVAILABILITY-OCCUPIED)) ERR-LOCKER-IN-USE)
      
      (map-delete lockers { locker-id: locker-id })
      (map-delete location-registry { location: location })
      
      (var-set total-lockers (- (var-get total-lockers) u1))
      
      (if (is-eq (get power-status current-locker) STATUS-ACTIVE)
        (var-set active-lockers (- (var-get active-lockers) u1))
        false
      )
      
      (ok true)
    )
  )
)

;; read only functions

;; Get locker information
(define-read-only (get-locker-info (locker-id uint))
  (map-get? lockers { locker-id: locker-id })
)

;; Get operator information
(define-read-only (get-operator-info (operator principal))
  (map-get? locker-operators { operator: operator })
)

;; Check if location is registered
(define-read-only (get-location-info (location (string-ascii 100)))
  (map-get? location-registry { location: location })
)

;; Get total number of lockers
(define-read-only (get-total-lockers)
  (var-get total-lockers)
)

;; Get number of active lockers
(define-read-only (get-active-lockers)
  (var-get active-lockers)
)

;; Get current locker counter
(define-read-only (get-locker-counter)
  (var-get locker-counter)
)

;; Check if operator is authorized
(define-read-only (is-authorized-operator (operator principal))
  (match (map-get? locker-operators { operator: operator })
    operator-data (get authorized operator-data)
    false
  )
)

;; Get contract owner
(define-read-only (get-contract-owner)
  CONTRACT-OWNER
)

