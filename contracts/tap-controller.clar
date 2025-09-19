;; Tap Controller - Manages water tap access and timed sessions
;; Controls water flow based on token ownership and manages active sessions

;; Error constants
(define-constant ERR-UNAUTHORIZED (err u501))
(define-constant ERR-INSUFFICIENT-TOKENS (err u502))
(define-constant ERR-SESSION-ACTIVE (err u503))
(define-constant ERR-NO-ACTIVE-SESSION (err u504))
(define-constant ERR-SESSION-EXPIRED (err u505))
(define-constant ERR-INVALID-TAP (err u506))
(define-constant ERR-TAP-MAINTENANCE (err u507))
(define-constant ERR-QUEUE-FULL (err u508))
(define-constant ERR-INVALID-DURATION (err u509))
(define-constant ERR-EMERGENCY-SHUTDOWN (err u510))

;; System constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant SESSION-DURATION-STANDARD u60) ;; 60 seconds per token
(define-constant SESSION-DURATION-PREMIUM u120) ;; 120 seconds per token
(define-constant SESSION-DURATION-EMERGENCY u180) ;; 180 seconds per token
(define-constant MAX-SESSION-TIME u600) ;; 10 minutes maximum
(define-constant QUEUE-LIMIT u10) ;; Maximum users in queue
(define-constant MIN-TOKENS-FOR-SESSION u1)
(define-constant MAX-TOKENS-PER-SESSION u10)
(define-constant GRACE-PERIOD u10) ;; 10 second grace period

;; Token types (must match water-token-manager)
(define-constant TOKEN-TYPE-STANDARD u1)
(define-constant TOKEN-TYPE-PREMIUM u2)
(define-constant TOKEN-TYPE-EMERGENCY u3)

;; Tap status constants
(define-constant TAP-STATUS-ACTIVE u1)
(define-constant TAP-STATUS-MAINTENANCE u2)
(define-constant TAP-STATUS-OFFLINE u3)
(define-constant TAP-STATUS-EMERGENCY u4)

;; Data variables
(define-data-var total-taps uint u1) ;; Start with 1 tap
(define-data-var emergency-flag bool false)
(define-data-var system-maintenance bool false)
(define-data-var total-sessions uint u0)
(define-data-var total-water-dispensed uint u0) ;; in seconds
(define-data-var peak-usage-hour uint u0)

;; Active water sessions
(define-map active-sessions
  { user: principal }
  {
    tap-id: uint,
    session-id: uint,
    start-time: uint,
    end-time: uint,
    tokens-used: uint,
    token-type: uint,
    water-dispensed: uint,
    extended-times: uint
  }
)

;; Tap configurations
(define-map tap-config
  { tap-id: uint }
  {
    location: (string-ascii 100),
    flow-rate: uint, ;; liters per second * 1000
    status: uint,
    maintenance-date: uint,
    total-usage: uint,
    active-user: (optional principal),
    queue-count: uint
  }
)

;; Usage queue for each tap
(define-map tap-queue
  { tap-id: uint, position: uint }
  {
    user: principal,
    tokens-to-use: uint,
    token-type: uint,
    queue-time: uint,
    priority: uint
  }
)

;; Session history
(define-map session-history
  { session-id: uint }
  {
    user: principal,
    tap-id: uint,
    start-time: uint,
    end-time: uint,
    tokens-used: uint,
    token-type: uint,
    water-dispensed: uint,
    session-complete: bool
  }
)

;; User session statistics
(define-map user-stats
  { user: principal }
  {
    total-sessions: uint,
    total-water-used: uint,
    average-session-time: uint,
    last-session-date: uint,
    preferred-tap: uint
  }
)

;; Daily usage tracking
(define-map daily-usage
  { date: uint, hour: uint }
  {
    sessions-count: uint,
    total-water: uint,
    peak-concurrent: uint
  }
)

;; Maintenance schedules
(define-map maintenance-schedule
  { tap-id: uint }
  {
    last-maintenance: uint,
    next-maintenance: uint,
    maintenance-type: (string-ascii 50),
    estimated-downtime: uint
  }
)

;; Session counter for unique session IDs
(define-data-var next-session-id uint u1)

;; Public functions

;; Start a new water session
(define-public (start-session (tokens uint) (token-type uint))
  (let (
    (tap-id (select-available-tap))
    (session-duration (calculate-session-duration tokens token-type))
    (session-id (var-get next-session-id))
    (current-time stacks-block-height)
    (end-time (+ current-time session-duration))
  )
    ;; Validation checks
    (asserts! (not (var-get emergency-flag)) ERR-EMERGENCY-SHUTDOWN)
    (asserts! (not (var-get system-maintenance)) ERR-TAP-MAINTENANCE)
    (asserts! (>= tokens MIN-TOKENS-FOR-SESSION) ERR-INSUFFICIENT-TOKENS)
    (asserts! (<= tokens MAX-TOKENS-PER-SESSION) ERR-INVALID-DURATION)
    (asserts! (<= session-duration MAX-SESSION-TIME) ERR-INVALID-DURATION)
    (asserts! (is-none (map-get? active-sessions { user: tx-sender })) ERR-SESSION-ACTIVE)
    (asserts! (> tap-id u0) ERR-INVALID-TAP)
    (asserts! (> tap-id u0) ERR-INVALID-TAP)
    
    ;; Use tokens from token manager (placeholder - would call external contract)
    ;; In real implementation: (try! (contract-call? .water-token-manager use-tokens tx-sender tokens token-type))
    
    ;; Create active session
    (map-set active-sessions
      { user: tx-sender }
      {
        tap-id: tap-id,
        session-id: session-id,
        start-time: current-time,
        end-time: end-time,
        tokens-used: tokens,
        token-type: token-type,
        water-dispensed: u0,
        extended-times: u0
      }
    )
    
    ;; Update tap status
    (update-tap-active-user tap-id (some tx-sender))
    
    ;; Record session in history
    (map-set session-history
      { session-id: session-id }
      {
        user: tx-sender,
        tap-id: tap-id,
        start-time: current-time,
        end-time: end-time,
        tokens-used: tokens,
        token-type: token-type,
        water-dispensed: u0,
        session-complete: false
      }
    )
    
    ;; Update system statistics
    (var-set next-session-id (+ session-id u1))
    (var-set total-sessions (+ (var-get total-sessions) u1))
    
    ;; Update user statistics
    (update-user-stats tx-sender tap-id)
    
    ;; Update daily usage tracking
    (update-daily-usage current-time tokens)
    
    (ok session-id)
  )
)

;; Extend active session with additional tokens
(define-public (extend-session (additional-tokens uint) (token-type uint))
  (let (
    (session (unwrap! (map-get? active-sessions { user: tx-sender }) ERR-NO-ACTIVE-SESSION))
    (current-time stacks-block-height)
    (additional-duration (calculate-session-duration additional-tokens token-type))
    (new-end-time (+ (get end-time session) additional-duration))
  )
    ;; Validation checks
    (asserts! (not (var-get emergency-flag)) ERR-EMERGENCY-SHUTDOWN)
    (asserts! (>= additional-tokens MIN-TOKENS-FOR-SESSION) ERR-INSUFFICIENT-TOKENS)
    (asserts! (<= additional-tokens MAX-TOKENS-PER-SESSION) ERR-INVALID-DURATION)
    (asserts! (<= new-end-time (+ (get start-time session) MAX-SESSION-TIME)) ERR-INVALID-DURATION)
    (asserts! (> (get end-time session) current-time) ERR-SESSION-EXPIRED)
    
    ;; Use additional tokens (placeholder)
    ;; (try! (contract-call? .water-token-manager use-tokens tx-sender additional-tokens token-type))
    
    ;; Update active session
    (map-set active-sessions
      { user: tx-sender }
      (merge session {
        end-time: new-end-time,
        tokens-used: (+ (get tokens-used session) additional-tokens),
        extended-times: (+ (get extended-times session) u1)
      })
    )
    
    ;; Update session history
    (map-set session-history
      { session-id: (get session-id session) }
      (merge (unwrap-panic (map-get? session-history { session-id: (get session-id session) })) {
        end-time: new-end-time,
        tokens-used: (+ (get tokens-used session) additional-tokens)
      })
    )
    
    (ok new-end-time)
  )
)

;; End active session manually
(define-public (end-session)
  (let (
    (session (unwrap! (map-get? active-sessions { user: tx-sender }) ERR-NO-ACTIVE-SESSION))
    (current-time stacks-block-height)
    (water-dispensed (calculate-water-dispensed (get start-time session) current-time (get tap-id session)))
  )
    ;; Update session with final stats
    (map-set active-sessions
      { user: tx-sender }
      (merge session { water-dispensed: water-dispensed })
    )
    
    ;; Update session history as complete
    (map-set session-history
      { session-id: (get session-id session) }
      (merge (unwrap-panic (map-get? session-history { session-id: (get session-id session) })) {
        end-time: current-time,
        water-dispensed: water-dispensed,
        session-complete: true
      })
    )
    
    ;; Free up the tap
    (update-tap-active-user (get tap-id session) none)
    
    ;; Remove active session
    (map-delete active-sessions { user: tx-sender })
    
    ;; Update system statistics
    (var-set total-water-dispensed (+ (var-get total-water-dispensed) water-dispensed))
    
    ;; Process queue if any
    (process-tap-queue (get tap-id session))
    
    (ok water-dispensed)
  )
)

;; Join queue for a specific tap
(define-public (join-queue (tap-id uint) (tokens uint) (token-type uint))
  (let (
    (tap-info (unwrap! (map-get? tap-config { tap-id: tap-id }) ERR-INVALID-TAP))
    (queue-position (+ (get queue-count tap-info) u1))
    (priority (if (is-eq token-type TOKEN-TYPE-EMERGENCY) u1
                 (if (is-eq token-type TOKEN-TYPE-PREMIUM) u2 u3)))
  )
    ;; Validation checks
    (asserts! (not (var-get emergency-flag)) ERR-EMERGENCY-SHUTDOWN)
    (asserts! (< (get queue-count tap-info) QUEUE-LIMIT) ERR-QUEUE-FULL)
    (asserts! (is-none (map-get? active-sessions { user: tx-sender })) ERR-SESSION-ACTIVE)
    
    ;; Add to queue
    (map-set tap-queue
      { tap-id: tap-id, position: queue-position }
      {
        user: tx-sender,
        tokens-to-use: tokens,
        token-type: token-type,
        queue-time: stacks-block-height,
        priority: priority
      }
    )
    
    ;; Update tap queue count
    (map-set tap-config
      { tap-id: tap-id }
      (merge tap-info { queue-count: queue-position })
    )
    
    (ok queue-position)
  )
)

;; Admin function to set tap maintenance
(define-public (set-tap-maintenance (tap-id uint) (maintenance bool))
  (let (
    (tap-info (unwrap! (map-get? tap-config { tap-id: tap-id }) ERR-INVALID-TAP))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    
    (map-set tap-config
      { tap-id: tap-id }
      (merge tap-info {
        status: (if maintenance TAP-STATUS-MAINTENANCE TAP-STATUS-ACTIVE),
        maintenance-date: (if maintenance stacks-block-height (get maintenance-date tap-info))
      })
    )
    
    (ok true)
  )
)

;; Emergency shutdown all taps
(define-public (set-emergency-shutdown (shutdown bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set emergency-flag shutdown)
    (ok true)
  )
)

;; Add new tap to system
(define-public (add-tap (location (string-ascii 100)) (flow-rate uint))
  (let (
    (new-tap-id (+ (var-get total-taps) u1))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    
    (map-set tap-config
      { tap-id: new-tap-id }
      {
        location: location,
        flow-rate: flow-rate,
        status: TAP-STATUS-ACTIVE,
        maintenance-date: u0,
        total-usage: u0,
        active-user: none,
        queue-count: u0
      }
    )
    
    (var-set total-taps new-tap-id)
    (ok new-tap-id)
  )
)

;; Private helper functions

;; Select an available tap (simplified - would use load balancing)
(define-private (select-available-tap)
  (if (is-tap-available u1) u1 u0) ;; Simplified for single tap
)

;; Check if tap is available
(define-private (is-tap-available (tap-id uint))
  (match (map-get? tap-config { tap-id: tap-id })
    tap-info (and (is-eq (get status tap-info) TAP-STATUS-ACTIVE)
                  (is-none (get active-user tap-info)))
    false
  )
)

;; Calculate session duration based on tokens and type
(define-private (calculate-session-duration (tokens uint) (token-type uint))
  (let (
    (base-duration (if (is-eq token-type TOKEN-TYPE-STANDARD) SESSION-DURATION-STANDARD
                      (if (is-eq token-type TOKEN-TYPE-PREMIUM) SESSION-DURATION-PREMIUM
                          SESSION-DURATION-EMERGENCY)))
  )
    (* tokens base-duration)
  )
)

;; Calculate water dispensed based on time and flow rate
(define-private (calculate-water-dispensed (start-time uint) (end-time uint) (tap-id uint))
  (let (
    (duration (if (> end-time start-time) (- end-time start-time) u0))
    (flow-rate (default-to u1000 (get flow-rate (map-get? tap-config { tap-id: tap-id }))))
  )
    (/ (* duration flow-rate) u1000) ;; Convert to liters
  )
)

;; Update tap active user
(define-private (update-tap-active-user (tap-id uint) (user (optional principal)))
  (match (map-get? tap-config { tap-id: tap-id })
    tap-info (map-set tap-config
               { tap-id: tap-id }
               (merge tap-info { active-user: user }))
    false
  )
)

;; Update user statistics
(define-private (update-user-stats (user principal) (tap-id uint))
  (let (
    (current-stats (default-to
                     { total-sessions: u0, total-water-used: u0, average-session-time: u0,
                       last-session-date: u0, preferred-tap: u0 }
                     (map-get? user-stats { user: user })))
  )
    (map-set user-stats
      { user: user }
      (merge current-stats {
        total-sessions: (+ (get total-sessions current-stats) u1),
        last-session-date: stacks-block-height,
        preferred-tap: tap-id
      })
    )
  )
)

;; Update daily usage tracking
(define-private (update-daily-usage (current-time uint) (tokens uint))
  (let (
    (current-date (/ current-time u144)) ;; Approximate day
    (current-hour (mod (/ current-time u6) u24)) ;; Approximate hour
    (usage-key { date: current-date, hour: current-hour })
    (current-usage (default-to
                     { sessions-count: u0, total-water: u0, peak-concurrent: u0 }
                     (map-get? daily-usage usage-key)))
  )
    (map-set daily-usage
      usage-key
      (merge current-usage {
        sessions-count: (+ (get sessions-count current-usage) u1),
        total-water: (+ (get total-water current-usage) tokens)
      })
    )
  )
)

;; Process queue when tap becomes available
(define-private (process-tap-queue (tap-id uint))
  ;; Simplified implementation - would process highest priority user
  true
)

;; Read-only functions

;; Get active session info
(define-read-only (get-session-status (user principal))
  (map-get? active-sessions { user: user })
)

;; Get tap information
(define-read-only (get-tap-info (tap-id uint))
  (map-get? tap-config { tap-id: tap-id })
)

;; Get session history
(define-read-only (get-session-history (session-id uint))
  (map-get? session-history { session-id: session-id })
)

;; Get user statistics
(define-read-only (get-user-statistics (user principal))
  (map-get? user-stats { user: user })
)

;; Get system statistics
(define-read-only (get-system-statistics)
  {
    total-taps: (var-get total-taps),
    emergency-shutdown: (var-get emergency-flag),
    system-maintenance: (var-get system-maintenance),
    total-sessions: (var-get total-sessions),
    total-water-dispensed: (var-get total-water-dispensed)
  }
)

;; Get queue position for user at tap
(define-read-only (get-queue-position (tap-id uint) (user principal))
  ;; Simplified - would search through queue positions
  (some u1)
)

;; Check if session is expired
(define-read-only (is-session-expired (user principal))
  (match (map-get? active-sessions { user: user })
    session (> stacks-block-height (get end-time session))
    true
  )
)

;; Get daily usage statistics
(define-read-only (get-daily-usage (date uint) (hour uint))
  (map-get? daily-usage { date: date, hour: hour })
)

;; Get maintenance schedule
(define-read-only (get-maintenance-schedule (tap-id uint))
  (map-get? maintenance-schedule { tap-id: tap-id })
)

;; Initialize default tap on contract deployment
(map-set tap-config
  { tap-id: u1 }
  {
    location: "Main Tap - Location A",
    flow-rate: u2000, ;; 2 liters per second
    status: TAP-STATUS-ACTIVE,
    maintenance-date: u0,
    total-usage: u0,
    active-user: none,
    queue-count: u0
  }
)

