;; Water Token Manager - Prepaid Water Access Token System
;; Manages water tokens, purchases, transfers, and user balances

;; Error constants
(define-constant ERR-UNAUTHORIZED (err u401))
(define-constant ERR-INSUFFICIENT-FUNDS (err u402))
(define-constant ERR-INVALID-AMOUNT (err u403))
(define-constant ERR-TOKEN-NOT-FOUND (err u404))
(define-constant ERR-TRANSFER-FAILED (err u405))
(define-constant ERR-EXPIRED-TOKEN (err u406))
(define-constant ERR-DAILY-LIMIT-EXCEEDED (err u407))
(define-constant ERR-REFUND-FAILED (err u408))
(define-constant ERR-INVALID-RECIPIENT (err u409))
(define-constant ERR-SYSTEM-PAUSED (err u410))

;; System constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant TOKEN-PRICE u1000) ;; 1000 microSTX per token
(define-constant TOKEN-EXPIRY-DURATION u2592000) ;; 30 days in seconds
(define-constant MAX-DAILY-TOKENS u50) ;; Maximum tokens per user per day
(define-constant MAX-TOKENS-PER-PURCHASE u100) ;; Maximum tokens in single purchase
(define-constant MIN-PURCHASE-AMOUNT u1) ;; Minimum 1 token per purchase
(define-constant BULK-DISCOUNT-THRESHOLD u20) ;; Discount applies for 20+ tokens
(define-constant BULK-DISCOUNT-RATE u900) ;; 900 microSTX per token for bulk (10% off)

;; Token types
(define-constant TOKEN-TYPE-STANDARD u1)
(define-constant TOKEN-TYPE-PREMIUM u2)
(define-constant TOKEN-TYPE-EMERGENCY u3)

;; Data variables
(define-data-var total-tokens-issued uint u0)
(define-data-var total-tokens-redeemed uint u0)
(define-data-var contract-revenue uint u0)
(define-data-var system-paused bool false)
(define-data-var emergency-mode bool false)
(define-data-var next-token-id uint u1)

;; User token balances
(define-map user-balances
  { user: principal }
  { 
    standard-tokens: uint,
    premium-tokens: uint,
    emergency-tokens: uint,
    total-purchased: uint,
    last-purchase-date: uint
  }
)

;; Daily purchase tracking
(define-map daily-purchases
  { user: principal, date: uint }
  { tokens-purchased: uint }
)

;; Token details for individual tokens
(define-map token-details
  { token-id: uint }
  { 
    owner: principal,
    token-type: uint,
    purchase-date: uint,
    expiry-date: uint,
    used: bool,
    usage-date: (optional uint)
  }
)

;; Token purchase history
(define-map purchase-history
  { user: principal, purchase-id: uint }
  {
    amount: uint,
    token-type: uint,
    price-paid: uint,
    purchase-date: uint,
    transaction-hash: (buff 32)
  }
)

;; Purchase ID counter per user
(define-map user-purchase-counter
  { user: principal }
  { count: uint }
)

;; Token transfer records
(define-map transfer-records
  { from: principal, to: principal, transfer-id: uint }
  {
    tokens-transferred: uint,
    token-type: uint,
    transfer-date: uint
  }
)

;; Transfer counter per user
(define-map user-transfer-counter
  { user: principal }
  { count: uint }
)

;; System statistics
(define-map system-stats
  { stat-type: (string-ascii 50) }
  { value: uint }
)

;; Public functions

;; Purchase water tokens with STX
(define-public (purchase-tokens (amount uint) (token-type uint))
  (let (
    (current-date (get-current-day))
    (user-balance (get-user-balance tx-sender))
    (daily-purchased (get-daily-purchase-count tx-sender current-date))
    (total-cost (calculate-token-cost amount token-type))
  )
    ;; Validation checks
    (asserts! (not (var-get system-paused)) ERR-SYSTEM-PAUSED)
    (asserts! (>= amount MIN-PURCHASE-AMOUNT) ERR-INVALID-AMOUNT)
    (asserts! (<= amount MAX-TOKENS-PER-PURCHASE) ERR-INVALID-AMOUNT)
    (asserts! (<= (+ daily-purchased amount) MAX-DAILY-TOKENS) ERR-DAILY-LIMIT-EXCEEDED)
    (asserts! (and (>= token-type TOKEN-TYPE-STANDARD) (<= token-type TOKEN-TYPE-EMERGENCY)) ERR-INVALID-AMOUNT)
    
    ;; Transfer STX to contract
    (try! (stx-transfer? total-cost tx-sender (as-contract tx-sender)))
    
    ;; Update user balance
    (map-set user-balances
      { user: tx-sender }
      (merge user-balance {
        standard-tokens: (if (is-eq token-type TOKEN-TYPE-STANDARD) 
                            (+ (get standard-tokens user-balance) amount)
                            (get standard-tokens user-balance)),
        premium-tokens: (if (is-eq token-type TOKEN-TYPE-PREMIUM) 
                           (+ (get premium-tokens user-balance) amount)
                           (get premium-tokens user-balance)),
        emergency-tokens: (if (is-eq token-type TOKEN-TYPE-EMERGENCY) 
                             (+ (get emergency-tokens user-balance) amount)
                             (get emergency-tokens user-balance)),
        total-purchased: (+ (get total-purchased user-balance) amount),
        last-purchase-date: stacks-block-height
      })
    )
    
    ;; Update daily purchase tracking
    (map-set daily-purchases
      { user: tx-sender, date: current-date }
      { tokens-purchased: (+ daily-purchased amount) }
    )
    
    ;; Record purchase history
    (let ((purchase-id (get-next-purchase-id tx-sender)))
      (map-set purchase-history
        { user: tx-sender, purchase-id: purchase-id }
        {
          amount: amount,
          token-type: token-type,
          price-paid: total-cost,
          purchase-date: stacks-block-height,
          transaction-hash: (unwrap-panic (get-stacks-block-info? id-header-hash stacks-block-height))
        }
      )
    )
    
    ;; Create individual token records
    (begin
      (var-set next-token-id (+ (var-get next-token-id) amount))
      true
    )
    
    ;; Update system statistics
    (var-set total-tokens-issued (+ (var-get total-tokens-issued) amount))
    (var-set contract-revenue (+ (var-get contract-revenue) total-cost))
    
    (ok amount)
  )
)

;; Transfer tokens to another user
(define-public (transfer-tokens (recipient principal) (amount uint) (token-type uint))
  (let (
    (sender-balance (get-user-balance tx-sender))
    (recipient-balance (get-user-balance recipient))
    (available-tokens (get-tokens-by-type sender-balance token-type))
  )
    ;; Validation checks
    (asserts! (not (var-get system-paused)) ERR-SYSTEM-PAUSED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= available-tokens amount) ERR-INSUFFICIENT-FUNDS)
    (asserts! (not (is-eq tx-sender recipient)) ERR-INVALID-RECIPIENT)
    
    ;; Update sender balance
    (map-set user-balances
      { user: tx-sender }
      (merge sender-balance (decrease-tokens-by-type sender-balance amount token-type))
    )
    
    ;; Update recipient balance
    (map-set user-balances
      { user: recipient }
      (merge recipient-balance (increase-tokens-by-type recipient-balance amount token-type))
    )
    
    ;; Record transfer
    (let ((transfer-id (get-next-transfer-id tx-sender)))
      (map-set transfer-records
        { from: tx-sender, to: recipient, transfer-id: transfer-id }
        {
          tokens-transferred: amount,
          token-type: token-type,
          transfer-date: stacks-block-height
        }
      )
    )
    
    (ok true)
  )
)

;; Use tokens (called by tap controller)
(define-public (use-tokens (user principal) (amount uint) (token-type uint))
  (let (
    (user-balance (get-user-balance user))
    (available-tokens (get-tokens-by-type user-balance token-type))
  )
    ;; Only tap controller can call this function
    (asserts! (is-authorized-caller) ERR-UNAUTHORIZED)
    (asserts! (>= available-tokens amount) ERR-INSUFFICIENT-FUNDS)
    
    ;; Update user balance
    (map-set user-balances
      { user: user }
      (merge user-balance (decrease-tokens-by-type user-balance amount token-type))
    )
    
    ;; Update system statistics
    (var-set total-tokens-redeemed (+ (var-get total-tokens-redeemed) amount))
    
    (ok true)
  )
)

;; Refund unused tokens for STX
(define-public (refund-tokens (amount uint) (token-type uint))
  (let (
    (user-balance (get-user-balance tx-sender))
    (available-tokens (get-tokens-by-type user-balance token-type))
    (refund-amount (calculate-refund-amount amount token-type))
  )
    ;; Validation checks
    (asserts! (not (var-get system-paused)) ERR-SYSTEM-PAUSED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= available-tokens amount) ERR-INSUFFICIENT-FUNDS)
    
    ;; Update user balance
    (map-set user-balances
      { user: tx-sender }
      (merge user-balance (decrease-tokens-by-type user-balance amount token-type))
    )
    
    ;; Refund STX to user
    (try! (as-contract (stx-transfer? refund-amount tx-sender tx-sender)))
    
    ;; Update system statistics
    (var-set contract-revenue (- (var-get contract-revenue) refund-amount))
    
    (ok refund-amount)
  )
)

;; Admin function to pause/unpause system
(define-public (set-system-pause (paused bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set system-paused paused)
    (ok true)
  )
)

;; Private helper functions

;; Calculate total cost for token purchase
(define-private (calculate-token-cost (amount uint) (token-type uint))
  (let (
    (base-price (if (>= amount BULK-DISCOUNT-THRESHOLD) BULK-DISCOUNT-RATE TOKEN-PRICE))
    (type-multiplier (if (is-eq token-type TOKEN-TYPE-PREMIUM) u2
                        (if (is-eq token-type TOKEN-TYPE-EMERGENCY) u3 u1)))
  )
    (* amount (* base-price type-multiplier))
  )
)

;; Calculate refund amount (90% of original price)
(define-private (calculate-refund-amount (amount uint) (token-type uint))
  (let (
    (original-cost (calculate-token-cost amount token-type))
  )
    (/ (* original-cost u90) u100) ;; 90% refund
  )
)

;; Get current day for daily limit tracking
(define-private (get-current-day)
  (/ stacks-block-height u144) ;; Approximate blocks per day
)

;; Get user's daily purchase count
(define-private (get-daily-purchase-count (user principal) (date uint))
  (default-to u0
    (get tokens-purchased (map-get? daily-purchases { user: user, date: date }))
  )
)

;; Get next purchase ID for user
(define-private (get-next-purchase-id (user principal))
  (let (
    (current-count (default-to u0 (get count (map-get? user-purchase-counter { user: user }))))
    (next-count (+ current-count u1))
  )
    (map-set user-purchase-counter { user: user } { count: next-count })
    next-count
  )
)

;; Get next transfer ID for user
(define-private (get-next-transfer-id (user principal))
  (let (
    (current-count (default-to u0 (get count (map-get? user-transfer-counter { user: user }))))
    (next-count (+ current-count u1))
  )
    (map-set user-transfer-counter { user: user } { count: next-count })
    next-count
  )
)


;; Get tokens by type from balance
(define-private (get-tokens-by-type (balance (tuple (standard-tokens uint) (premium-tokens uint) (emergency-tokens uint) (total-purchased uint) (last-purchase-date uint))) (token-type uint))
  (if (is-eq token-type TOKEN-TYPE-STANDARD)
    (get standard-tokens balance)
    (if (is-eq token-type TOKEN-TYPE-PREMIUM)
      (get premium-tokens balance)
      (if (is-eq token-type TOKEN-TYPE-EMERGENCY)
        (get emergency-tokens balance)
        u0
      )
    )
  )
)

;; Decrease tokens by type
(define-private (decrease-tokens-by-type (balance (tuple (standard-tokens uint) (premium-tokens uint) (emergency-tokens uint) (total-purchased uint) (last-purchase-date uint))) (amount uint) (token-type uint))
  (if (is-eq token-type TOKEN-TYPE-STANDARD)
    { standard-tokens: (- (get standard-tokens balance) amount),
      premium-tokens: (get premium-tokens balance),
      emergency-tokens: (get emergency-tokens balance),
      total-purchased: (get total-purchased balance),
      last-purchase-date: (get last-purchase-date balance) }
    (if (is-eq token-type TOKEN-TYPE-PREMIUM)
      { standard-tokens: (get standard-tokens balance),
        premium-tokens: (- (get premium-tokens balance) amount),
        emergency-tokens: (get emergency-tokens balance),
        total-purchased: (get total-purchased balance),
        last-purchase-date: (get last-purchase-date balance) }
      { standard-tokens: (get standard-tokens balance),
        premium-tokens: (get premium-tokens balance),
        emergency-tokens: (- (get emergency-tokens balance) amount),
        total-purchased: (get total-purchased balance),
        last-purchase-date: (get last-purchase-date balance) }
    )
  )
)

;; Increase tokens by type
(define-private (increase-tokens-by-type (balance (tuple (standard-tokens uint) (premium-tokens uint) (emergency-tokens uint) (total-purchased uint) (last-purchase-date uint))) (amount uint) (token-type uint))
  (if (is-eq token-type TOKEN-TYPE-STANDARD)
    { standard-tokens: (+ (get standard-tokens balance) amount),
      premium-tokens: (get premium-tokens balance),
      emergency-tokens: (get emergency-tokens balance),
      total-purchased: (get total-purchased balance),
      last-purchase-date: (get last-purchase-date balance) }
    (if (is-eq token-type TOKEN-TYPE-PREMIUM)
      { standard-tokens: (get standard-tokens balance),
        premium-tokens: (+ (get premium-tokens balance) amount),
        emergency-tokens: (get emergency-tokens balance),
        total-purchased: (get total-purchased balance),
        last-purchase-date: (get last-purchase-date balance) }
      { standard-tokens: (get standard-tokens balance),
        premium-tokens: (get premium-tokens balance),
        emergency-tokens: (+ (get emergency-tokens balance) amount),
        total-purchased: (get total-purchased balance),
        last-purchase-date: (get last-purchase-date balance) }
    )
  )
)

;; Check if caller is authorized (placeholder - would check tap controller contract)
(define-private (is-authorized-caller)
  (is-eq tx-sender CONTRACT-OWNER) ;; Simplified for this implementation
)

;; Read-only functions

;; Get user balance
(define-read-only (get-balance (user principal))
  (get-user-balance user)
)

;; Get user balance with default values
(define-read-only (get-user-balance (user principal))
  (default-to
    { standard-tokens: u0, premium-tokens: u0, emergency-tokens: u0, total-purchased: u0, last-purchase-date: u0 }
    (map-get? user-balances { user: user })
  )
)

;; Get token cost for amount and type
(define-read-only (get-token-cost (amount uint) (token-type uint))
  (calculate-token-cost amount token-type)
)

;; Get system statistics
(define-read-only (get-system-stats)
  {
    total-issued: (var-get total-tokens-issued),
    total-redeemed: (var-get total-tokens-redeemed),
    contract-revenue: (var-get contract-revenue),
    system-paused: (var-get system-paused),
    emergency-mode: (var-get emergency-mode)
  }
)

;; Get purchase history for user
(define-read-only (get-purchase-history (user principal) (purchase-id uint))
  (map-get? purchase-history { user: user, purchase-id: purchase-id })
)

;; Get transfer record
(define-read-only (get-transfer-record (from principal) (to principal) (transfer-id uint))
  (map-get? transfer-records { from: from, to: to, transfer-id: transfer-id })
)

;; Get daily purchase count
(define-read-only (get-daily-purchases (user principal) (date uint))
  (get-daily-purchase-count user date)
)

;; Check if system is paused
(define-read-only (is-system-paused)
  (var-get system-paused)
)

