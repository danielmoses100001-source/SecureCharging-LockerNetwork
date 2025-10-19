;; title: security-maintenance-monitor
;; version: 1.0.0
;; summary: Monitor lock functionality, theft prevention, and coordinate repairs for damaged units
;; description: Handles security and maintenance aspects of the SecureCharging-LockerNetwork

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u200))
(define-constant ERR-NOT-FOUND (err u201))
(define-constant ERR-ALREADY-EXISTS (err u202))
(define-constant ERR-INVALID-STATUS (err u203))
(define-constant ERR-UNAUTHORIZED (err u204))
(define-constant ERR-INVALID-PRIORITY (err u205))
(define-constant ERR-ALREADY-RESOLVED (err u206))
(define-constant ERR-INVALID-REPORT (err u207))

;; Security event types
(define-constant EVENT-NORMAL u1)
(define-constant EVENT-SUSPICIOUS u2)
(define-constant EVENT-BREACH u3)
(define-constant EVENT-THEFT u4)
(define-constant EVENT-TAMPERING u5)
(define-constant EVENT-MALFUNCTION u6)

;; Maintenance priority levels
(define-constant PRIORITY-LOW u1)
(define-constant PRIORITY-MEDIUM u2)
(define-constant PRIORITY-HIGH u3)
(define-constant PRIORITY-CRITICAL u4)

;; Maintenance status
(define-constant MAINTENANCE-PENDING u1)
(define-constant MAINTENANCE-IN-PROGRESS u2)
(define-constant MAINTENANCE-COMPLETED u3)
(define-constant MAINTENANCE-CANCELLED u4)

;; Damage assessment levels
(define-constant DAMAGE-NONE u0)
(define-constant DAMAGE-MINOR u1)
(define-constant DAMAGE-MODERATE u2)
(define-constant DAMAGE-MAJOR u3)
(define-constant DAMAGE-CRITICAL u4)

;; data vars
(define-data-var security-event-counter uint u0)
(define-data-var maintenance-request-counter uint u0)
(define-data-var total-security-events uint u0)
(define-data-var active-maintenance-requests uint u0)
(define-data-var reward-pool uint u0)

;; data maps
(define-map security-events
  { event-id: uint }
  {
    locker-id: uint,
    event-type: uint,
    severity: uint,
    timestamp: uint,
    reporter: principal,
    location: (string-ascii 100),
    description: (string-ascii 500),
    resolved: bool,
    resolution-notes: (string-ascii 500)
  }
)

(define-map maintenance-requests
  { request-id: uint }
  {
    locker-id: uint,
    priority: uint,
    status: uint,
    request-type: (string-ascii 100),
    description: (string-ascii 500),
    requester: principal,
    technician: (optional principal),
    created-at: uint,
    updated-at: uint,
    completion-notes: (string-ascii 500)
  }
)

(define-map damage-assessments
  { locker-id: uint }
  {
    damage-level: uint,
    assessment-date: uint,
    assessor: principal,
    repair-cost-estimate: uint,
    replacement-needed: bool,
    assessment-notes: (string-ascii 500)
  }
)

(define-map security-personnel
  { personnel: principal }
  { authorized: bool, clearance-level: uint, registration-date: uint }
)

(define-map maintenance-technicians
  { technician: principal }
  { authorized: bool, specialization: (string-ascii 100), registration-date: uint }
)

(define-map user-reports
  { reporter: principal }
  { total-reports: uint, verified-reports: uint, reward-earned: uint }
)

;; public functions

;; Register security personnel
(define-public (register-security-personnel (personnel principal) (clearance-level uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (asserts! (<= clearance-level u5) ERR-INVALID-STATUS)
    (map-set security-personnel
      { personnel: personnel }
      { authorized: true, clearance-level: clearance-level, registration-date: stacks-block-height }
    )
    (ok true)
  )
)

;; Register maintenance technician
(define-public (register-technician (technician principal) (specialization (string-ascii 100)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (map-set maintenance-technicians
      { technician: technician }
      { authorized: true, specialization: specialization, registration-date: stacks-block-height }
    )
    (ok true)
  )
)

;; Report a security event
(define-public (report-security-event
  (locker-id uint)
  (event-type uint)
  (severity uint)
  (location (string-ascii 100))
  (description (string-ascii 500))
)
  (let
    (
      (new-event-id (+ (var-get security-event-counter) u1))
    )
    (asserts! (or (or (is-eq event-type EVENT-NORMAL) (is-eq event-type EVENT-SUSPICIOUS))
                  (or (or (is-eq event-type EVENT-BREACH) (is-eq event-type EVENT-THEFT))
                      (or (is-eq event-type EVENT-TAMPERING) (is-eq event-type EVENT-MALFUNCTION))))
              ERR-INVALID-STATUS)
    (asserts! (<= severity u5) ERR-INVALID-STATUS)
    
    (map-set security-events
      { event-id: new-event-id }
      {
        locker-id: locker-id,
        event-type: event-type,
        severity: severity,
        timestamp: stacks-block-height,
        reporter: tx-sender,
        location: location,
        description: description,
        resolved: false,
        resolution-notes: ""
      }
    )
    
    (var-set security-event-counter new-event-id)
    (var-set total-security-events (+ (var-get total-security-events) u1))
    
    ;; Update user report statistics
    (match (map-get? user-reports { reporter: tx-sender })
      existing-data
        (map-set user-reports
          { reporter: tx-sender }
          (merge existing-data { total-reports: (+ (get total-reports existing-data) u1) })
        )
      (map-set user-reports
        { reporter: tx-sender }
        { total-reports: u1, verified-reports: u0, reward-earned: u0 }
      )
    )
    
    (ok new-event-id)
  )
)

;; Resolve a security event
(define-public (resolve-security-event (event-id uint) (resolution-notes (string-ascii 500)))
  (let
    (
      (event-info (map-get? security-events { event-id: event-id }))
      (personnel-info (map-get? security-personnel { personnel: tx-sender }))
    )
    (asserts! (is-some event-info) ERR-NOT-FOUND)
    (asserts! (is-some personnel-info) ERR-UNAUTHORIZED)
    (asserts! (get authorized (unwrap! personnel-info ERR-UNAUTHORIZED)) ERR-UNAUTHORIZED)
    
    (let
      (
        (current-event (unwrap! event-info ERR-NOT-FOUND))
      )
      (asserts! (not (get resolved current-event)) ERR-ALREADY-RESOLVED)
      
      (map-set security-events
        { event-id: event-id }
        (merge current-event { resolved: true, resolution-notes: resolution-notes })
      )
      
      ;; Reward reporter for verified report if event was significant
      (let
        (
          (reporter (get reporter current-event))
          (event-severity (get severity current-event))
        )
        (if (>= event-severity u3) ;; Reward for medium to high severity events
          (match (map-get? user-reports { reporter: reporter })
            existing-data
              (let
                (
                  (reward-amount (* event-severity u10))
                  (new-verified (+ (get verified-reports existing-data) u1))
                  (new-reward (+ (get reward-earned existing-data) reward-amount))
                )
                (map-set user-reports
                  { reporter: reporter }
                  (merge existing-data {
                    verified-reports: new-verified,
                    reward-earned: new-reward
                  })
                )
              )
            false
          )
          false
        )
      )
      
      (ok true)
    )
  )
)

;; Create maintenance request
(define-public (create-maintenance-request
  (locker-id uint)
  (priority uint)
  (request-type (string-ascii 100))
  (description (string-ascii 500))
)
  (let
    (
      (new-request-id (+ (var-get maintenance-request-counter) u1))
    )
    (asserts! (or (or (is-eq priority PRIORITY-LOW) (is-eq priority PRIORITY-MEDIUM))
                  (or (is-eq priority PRIORITY-HIGH) (is-eq priority PRIORITY-CRITICAL)))
              ERR-INVALID-PRIORITY)
    
    (map-set maintenance-requests
      { request-id: new-request-id }
      {
        locker-id: locker-id,
        priority: priority,
        status: MAINTENANCE-PENDING,
        request-type: request-type,
        description: description,
        requester: tx-sender,
        technician: none,
        created-at: stacks-block-height,
        updated-at: stacks-block-height,
        completion-notes: ""
      }
    )
    
    (var-set maintenance-request-counter new-request-id)
    (var-set active-maintenance-requests (+ (var-get active-maintenance-requests) u1))
    
    (ok new-request-id)
  )
)

;; Assign technician to maintenance request
(define-public (assign-technician (request-id uint) (technician principal))
  (let
    (
      (request-info (map-get? maintenance-requests { request-id: request-id }))
      (personnel-info (map-get? security-personnel { personnel: tx-sender }))
      (tech-info (map-get? maintenance-technicians { technician: technician }))
    )
    (asserts! (is-some request-info) ERR-NOT-FOUND)
    (asserts! (is-some personnel-info) ERR-UNAUTHORIZED)
    (asserts! (get authorized (unwrap! personnel-info ERR-UNAUTHORIZED)) ERR-UNAUTHORIZED)
    (asserts! (is-some tech-info) ERR-NOT-FOUND)
    (asserts! (get authorized (unwrap! tech-info ERR-NOT-FOUND)) ERR-UNAUTHORIZED)
    
    (let
      (
        (current-request (unwrap! request-info ERR-NOT-FOUND))
      )
      (map-set maintenance-requests
        { request-id: request-id }
        (merge current-request {
          technician: (some technician),
          status: MAINTENANCE-IN-PROGRESS,
          updated-at: stacks-block-height
        })
      )
      
      (ok true)
    )
  )
)

;; Complete maintenance request
(define-public (complete-maintenance-request (request-id uint) (completion-notes (string-ascii 500)))
  (let
    (
      (request-info (map-get? maintenance-requests { request-id: request-id }))
      (tech-info (map-get? maintenance-technicians { technician: tx-sender }))
    )
    (asserts! (is-some request-info) ERR-NOT-FOUND)
    (asserts! (is-some tech-info) ERR-UNAUTHORIZED)
    (asserts! (get authorized (unwrap! tech-info ERR-UNAUTHORIZED)) ERR-UNAUTHORIZED)
    
    (let
      (
        (current-request (unwrap! request-info ERR-NOT-FOUND))
      )
      (asserts! (is-eq (get status current-request) MAINTENANCE-IN-PROGRESS) ERR-INVALID-STATUS)
      (asserts! (is-eq (some tx-sender) (get technician current-request)) ERR-UNAUTHORIZED)
      
      (map-set maintenance-requests
        { request-id: request-id }
        (merge current-request {
          status: MAINTENANCE-COMPLETED,
          updated-at: stacks-block-height,
          completion-notes: completion-notes
        })
      )
      
      (var-set active-maintenance-requests (- (var-get active-maintenance-requests) u1))
      
      (ok true)
    )
  )
)

;; Create damage assessment
(define-public (assess-damage
  (locker-id uint)
  (damage-level uint)
  (repair-cost-estimate uint)
  (replacement-needed bool)
  (assessment-notes (string-ascii 500))
)
  (let
    (
      (tech-info (map-get? maintenance-technicians { technician: tx-sender }))
    )
    (asserts! (is-some tech-info) ERR-UNAUTHORIZED)
    (asserts! (get authorized (unwrap! tech-info ERR-UNAUTHORIZED)) ERR-UNAUTHORIZED)
    (asserts! (<= damage-level DAMAGE-CRITICAL) ERR-INVALID-STATUS)
    
    (map-set damage-assessments
      { locker-id: locker-id }
      {
        damage-level: damage-level,
        assessment-date: stacks-block-height,
        assessor: tx-sender,
        repair-cost-estimate: repair-cost-estimate,
        replacement-needed: replacement-needed,
        assessment-notes: assessment-notes
      }
    )
    
    (ok true)
  )
)

;; Add funds to reward pool (owner only)
(define-public (add-to-reward-pool (amount uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (var-set reward-pool (+ (var-get reward-pool) amount))
    (ok true)
  )
)

;; read only functions

;; Get security event information
(define-read-only (get-security-event (event-id uint))
  (map-get? security-events { event-id: event-id })
)

;; Get maintenance request information
(define-read-only (get-maintenance-request (request-id uint))
  (map-get? maintenance-requests { request-id: request-id })
)

;; Get damage assessment
(define-read-only (get-damage-assessment (locker-id uint))
  (map-get? damage-assessments { locker-id: locker-id })
)

;; Get security personnel info
(define-read-only (get-security-personnel-info (personnel principal))
  (map-get? security-personnel { personnel: personnel })
)

;; Get technician info
(define-read-only (get-technician-info (technician principal))
  (map-get? maintenance-technicians { technician: technician })
)

;; Get user report statistics
(define-read-only (get-user-report-stats (reporter principal))
  (map-get? user-reports { reporter: reporter })
)

;; Get total security events
(define-read-only (get-total-security-events)
  (var-get total-security-events)
)

;; Get active maintenance requests count
(define-read-only (get-active-maintenance-requests)
  (var-get active-maintenance-requests)
)

;; Get current reward pool
(define-read-only (get-reward-pool)
  (var-get reward-pool)
)

;; Get security event counter
(define-read-only (get-security-event-counter)
  (var-get security-event-counter)
)

;; Get maintenance request counter
(define-read-only (get-maintenance-request-counter)
  (var-get maintenance-request-counter)
)

;; Check if user is authorized security personnel
(define-read-only (is-authorized-security (personnel principal))
  (match (map-get? security-personnel { personnel: personnel })
    personnel-data (get authorized personnel-data)
    false
  )
)

;; Check if user is authorized technician
(define-read-only (is-authorized-technician (technician principal))
  (match (map-get? maintenance-technicians { technician: technician })
    tech-data (get authorized tech-data)
    false
  )
)

;; Get contract owner
(define-read-only (get-contract-owner)
  CONTRACT-OWNER
)

