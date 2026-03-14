;; Bandwidth Share Network Smart Contract
;; Decentralized Internet & Wi-Fi Sharing Marketplace

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-insufficient-funds (err u105))
(define-constant err-session-active (err u106))
(define-constant err-session-not-active (err u107))
(define-constant err-access-point-inactive (err u108))
(define-constant err-invalid-rating (err u109))
(define-constant err-already-rated (err u110))
(define-constant err-paused (err u111))
(define-constant err-invalid-price (err u112))
(define-constant err-session-expired (err u113))
(define-constant err-provider-not-registered (err u114))

;; Minimum values
(define-constant min-price u1000)
(define-constant min-session-duration u60)
(define-constant max-rating u5)
(define-constant dispute-window u14400) ;; 10 days in blocks

;; Data Variables
(define-data-var contract-paused bool false)
(define-data-var total-providers uint u0)
(define-data-var total-access-points uint u0)
(define-data-var total-sessions uint u0)
(define-data-var platform-fee-percentage uint u2) ;; 2% platform fee
(define-data-var total-volume uint u0)

;; Data Maps

;; Provider registration and profile
(define-map providers
  principal
  {
    registered-at: uint,
    total-earnings: uint,
    total-sessions: uint,
    reputation-score: uint,
    total-ratings: uint,
    is-active: bool,
    stake-amount: uint
  }
)

;; Access point details
(define-map access-points
  uint
  {
    provider: principal,
    location-hash: (string-ascii 64),
    price-per-hour: uint,
    max-bandwidth: uint,
    is-active: bool,
    created-at: uint,
    total-sessions: uint,
    total-earnings: uint,
    description: (string-utf8 256)
  }
)

;; Session management
(define-map sessions
  uint
  {
    access-point-id: uint,
    consumer: principal,
    provider: principal,
    start-block: uint,
    end-block: uint,
    payment-amount: uint,
    is-active: bool,
    is-completed: bool,
    rating: (optional uint),
    dispute-raised: bool
  }
)

;; User balances for withdrawals
(define-map user-balances
  principal
  uint
)

;; Session disputes
(define-map disputes
  uint
  {
    session-id: uint,
    raised-by: principal,
    raised-at: uint,
    reason: (string-utf8 256),
    resolved: bool,
    resolution: (optional (string-utf8 256))
  }
)

;; Provider reviews aggregated data
(define-map provider-reviews
  principal
  {
    five-star: uint,
    four-star: uint,
    three-star: uint,
    two-star: uint,
    one-star: uint
  }
)

;; Read-only functions

(define-read-only (get-provider (provider principal))
  (map-get? providers provider)
)

(define-read-only (get-access-point (access-point-id uint))
  (map-get? access-points access-point-id)
)

(define-read-only (get-session (session-id uint))
  (map-get? sessions session-id)
)

(define-read-only (get-user-balance (user principal))
  (default-to u0 (map-get? user-balances user))
)

(define-read-only (get-provider-reputation (provider principal))
  (match (map-get? providers provider)
    provider-data (ok (get reputation-score provider-data))
    err-not-found
  )
)

(define-read-only (get-contract-stats)
  (ok {
    total-providers: (var-get total-providers),
    total-access-points: (var-get total-access-points),
    total-sessions: (var-get total-sessions),
    total-volume: (var-get total-volume),
    is-paused: (var-get contract-paused)
  })
)

(define-read-only (is-contract-paused)
  (var-get contract-paused)
)

(define-read-only (get-platform-fee-percentage)
  (var-get platform-fee-percentage)
)

(define-read-only (calculate-session-cost (price-per-hour uint) (duration-blocks uint))
  (let
    (
      (hours (/ duration-blocks u144)) ;; Approximate blocks per hour
      (base-cost (* price-per-hour hours))
      (platform-fee (/ (* base-cost (var-get platform-fee-percentage)) u100))
    )
    (ok {
      base-cost: base-cost,
      platform-fee: platform-fee,
      total-cost: (+ base-cost platform-fee)
    })
  )
)

(define-read-only (get-provider-reviews (provider principal))
  (map-get? provider-reviews provider)
)

(define-read-only (get-dispute (dispute-id uint))
  (map-get? disputes dispute-id)
)

;; Public functions

;; Register as a bandwidth provider
(define-public (register-provider (stake-amount uint))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (not (var-get contract-paused)) err-paused)
    (asserts! (is-none (map-get? providers caller)) err-already-exists)
    (asserts! (>= stake-amount u1000000) err-invalid-amount) ;; Minimum stake 1 STX
    
    (try! (stx-transfer? stake-amount caller (as-contract tx-sender)))
    
    (map-set providers caller {
      registered-at: stacks-block-height,
      total-earnings: u0,
      total-sessions: u0,
      reputation-score: u100,
      total-ratings: u0,
      is-active: true,
      stake-amount: stake-amount
    })
    
    (var-set total-providers (+ (var-get total-providers) u1))
    (ok true)
  )
)

;; Create a new access point
(define-public (create-access-point 
    (location-hash (string-ascii 64))
    (price-per-hour uint)
    (max-bandwidth uint)
    (description (string-utf8 256))
  )
  (let
    (
      (caller tx-sender)
      (access-point-id (+ (var-get total-access-points) u1))
    )
    (asserts! (not (var-get contract-paused)) err-paused)
    (asserts! (is-some (map-get? providers caller)) err-provider-not-registered)
    (asserts! (>= price-per-hour min-price) err-invalid-price)
    (asserts! (> max-bandwidth u0) err-invalid-amount)
    
    (map-set access-points access-point-id {
      provider: caller,
      location-hash: location-hash,
      price-per-hour: price-per-hour,
      max-bandwidth: max-bandwidth,
      is-active: true,
      created-at: stacks-block-height,
      total-sessions: u0,
      total-earnings: u0,
      description: description
    })
    
    (var-set total-access-points access-point-id)
    (ok access-point-id)
  )
)

;; Toggle access point availability
(define-public (toggle-access-point (access-point-id uint))
  (let
    (
      (caller tx-sender)
      (access-point (unwrap! (map-get? access-points access-point-id) err-not-found))
    )
    (asserts! (is-eq caller (get provider access-point)) err-unauthorized)
    
    (map-set access-points access-point-id
      (merge access-point { is-active: (not (get is-active access-point)) })
    )
    (ok true)
  )
)

;; Start a bandwidth session
(define-public (start-session (access-point-id uint) (duration-blocks uint))
  (let
    (
      (caller tx-sender)
      (session-id (+ (var-get total-sessions) u1))
      (access-point (unwrap! (map-get? access-points access-point-id) err-not-found))
      (provider (get provider access-point))
      (price-per-hour (get price-per-hour access-point))
      (hours (/ duration-blocks u144))
      (base-cost (* price-per-hour hours))
      (platform-fee (/ (* base-cost (var-get platform-fee-percentage)) u100))
      (total-cost (+ base-cost platform-fee))
    )
    (asserts! (not (var-get contract-paused)) err-paused)
    (asserts! (get is-active access-point) err-access-point-inactive)
    (asserts! (>= duration-blocks min-session-duration) err-invalid-amount)
    (asserts! (not (is-eq caller provider)) err-unauthorized)
    
    ;; Transfer payment to escrow
    (try! (stx-transfer? total-cost caller (as-contract tx-sender)))
    
    ;; Create session
    (map-set sessions session-id {
      access-point-id: access-point-id,
      consumer: caller,
      provider: provider,
      start-block: stacks-block-height,
      end-block: (+ stacks-block-height duration-blocks),
      payment-amount: total-cost,
      is-active: true,
      is-completed: false,
      rating: none,
      dispute-raised: false
    })
    
    ;; Update access point stats
    (map-set access-points access-point-id
      (merge access-point {
        total-sessions: (+ (get total-sessions access-point) u1)
      })
    )
    
    (var-set total-sessions session-id)
    (var-set total-volume (+ (var-get total-volume) total-cost))
    (ok session-id)
  )
)

;; Complete a session and release payment
(define-public (complete-session (session-id uint))
  (let
    (
      (caller tx-sender)
      (session (unwrap! (map-get? sessions session-id) err-not-found))
      (provider (get provider session))
      (consumer (get consumer session))
      (payment-amount (get payment-amount session))
      (platform-fee (/ (* payment-amount (var-get platform-fee-percentage)) u100))
      (provider-payment (- payment-amount platform-fee))
      (access-point-id (get access-point-id session))
      (access-point (unwrap! (map-get? access-points access-point-id) err-not-found))
    )
    (asserts! (get is-active session) err-session-not-active)
    (asserts! (not (get is-completed session)) err-session-not-active)
    (asserts! (or (is-eq caller consumer) (is-eq caller provider)) err-unauthorized)
    
    ;; Update session status
    (map-set sessions session-id
      (merge session {
        is-active: false,
        is-completed: true
      })
    )
    
    ;; Add payment to provider balance
    (map-set user-balances provider
      (+ (get-user-balance provider) provider-payment)
    )
    
    ;; Update provider stats
    (match (map-get? providers provider)
      provider-data
      (map-set providers provider
        (merge provider-data {
          total-earnings: (+ (get total-earnings provider-data) provider-payment),
          total-sessions: (+ (get total-sessions provider-data) u1)
        })
      )
      false
    )
    
    ;; Update access point earnings
    (map-set access-points access-point-id
      (merge access-point {
        total-earnings: (+ (get total-earnings access-point) provider-payment)
      })
    )
    
    (ok true)
  )
)

;; Rate a completed session
(define-public (rate-session (session-id uint) (rating uint))
  (let
    (
      (caller tx-sender)
      (session (unwrap! (map-get? sessions session-id) err-not-found))
      (provider (get provider session))
      (provider-data (unwrap! (map-get? providers provider) err-not-found))
      (current-reviews (default-to 
        { five-star: u0, four-star: u0, three-star: u0, two-star: u0, one-star: u0 }
        (map-get? provider-reviews provider)
      ))
    )
    (asserts! (is-eq caller (get consumer session)) err-unauthorized)
    (asserts! (get is-completed session) err-session-not-active)
    (asserts! (is-none (get rating session)) err-already-rated)
    (asserts! (and (>= rating u1) (<= rating max-rating)) err-invalid-rating)
    
    ;; Update session with rating
    (map-set sessions session-id
      (merge session { rating: (some rating) })
    )
    
    ;; Update review distribution
    (map-set provider-reviews provider
      (if (is-eq rating u5)
        (merge current-reviews { five-star: (+ (get five-star current-reviews) u1) })
        (if (is-eq rating u4)
          (merge current-reviews { four-star: (+ (get four-star current-reviews) u1) })
          (if (is-eq rating u3)
            (merge current-reviews { three-star: (+ (get three-star current-reviews) u1) })
            (if (is-eq rating u2)
              (merge current-reviews { two-star: (+ (get two-star current-reviews) u1) })
              (merge current-reviews { one-star: (+ (get one-star current-reviews) u1) })
            )
          )
        )
      )
    )
    
    ;; Calculate new reputation score
    (let
      (
        (total-ratings (+ (get total-ratings provider-data) u1))
        (current-score (get reputation-score provider-data))
        (new-score (/ (+ (* current-score (get total-ratings provider-data)) (* rating u20)) total-ratings))
      )
      (map-set providers provider
        (merge provider-data {
          reputation-score: new-score,
          total-ratings: total-ratings
        })
      )
    )
    
    (ok true)
  )
)

;; Withdraw earnings
(define-public (withdraw-earnings (amount uint))
  (let
    (
      (caller tx-sender)
      (balance (get-user-balance caller))
    )
    (asserts! (>= balance amount) err-insufficient-funds)
    (asserts! (> amount u0) err-invalid-amount)
    
    ;; Update balance
    (map-set user-balances caller (- balance amount))
    
    ;; Transfer funds
    (try! (as-contract (stx-transfer? amount tx-sender caller)))
    
    (ok true)
  )
)

;; Raise a dispute for a session
(define-public (raise-dispute (session-id uint) (reason (string-utf8 256)))
  (let
    (
      (caller tx-sender)
      (session (unwrap! (map-get? sessions session-id) err-not-found))
      (dispute-id session-id)
    )
    (asserts! (or 
      (is-eq caller (get consumer session))
      (is-eq caller (get provider session))
    ) err-unauthorized)
    (asserts! (< (- stacks-block-height (get end-block session)) dispute-window) err-session-expired)
    (asserts! (not (get dispute-raised session)) err-already-exists)
    
    (map-set disputes dispute-id {
      session-id: session-id,
      raised-by: caller,
      raised-at: stacks-block-height,
      reason: reason,
      resolved: false,
      resolution: none
    })
    
    (map-set sessions session-id
      (merge session { dispute-raised: true })
    )
    
    (ok true)
  )
)

;; Update access point pricing
(define-public (update-access-point-price (access-point-id uint) (new-price uint))
  (let
    (
      (caller tx-sender)
      (access-point (unwrap! (map-get? access-points access-point-id) err-not-found))
    )
    (asserts! (is-eq caller (get provider access-point)) err-unauthorized)
    (asserts! (>= new-price min-price) err-invalid-price)
    
    (map-set access-points access-point-id
      (merge access-point { price-per-hour: new-price })
    )
    (ok true)
  )
)

;; Provider can toggle their active status
(define-public (toggle-provider-status)
  (let
    (
      (caller tx-sender)
      (provider-data (unwrap! (map-get? providers caller) err-not-found))
    )
    (map-set providers caller
      (merge provider-data { is-active: (not (get is-active provider-data)) })
    )
    (ok true)
  )
)

;; Admin functions

(define-public (set-platform-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-fee u10) err-invalid-amount) ;; Max 10% fee
    (var-set platform-fee-percentage new-fee)
    (ok true)
  )
)

(define-public (pause-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-paused true)
    (ok true)
  )
)

(define-public (resume-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-paused false)
    (ok true)
  )
)

(define-public (resolve-dispute (dispute-id uint) (resolution (string-utf8 256)) (refund-consumer bool))
  (let
    (
      (dispute (unwrap! (map-get? disputes dispute-id) err-not-found))
      (session-id (get session-id dispute))
      (session (unwrap! (map-get? sessions session-id) err-not-found))
      (payment-amount (get payment-amount session))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (not (get resolved dispute)) err-already-exists)
    
    (begin
      (if refund-consumer
        (map-set user-balances (get consumer session)
          (+ (get-user-balance (get consumer session)) payment-amount)
        )
        true
      )
      
      (map-set disputes dispute-id
        (merge dispute {
          resolved: true,
          resolution: (some resolution)
        })
      )
      
      (ok true)
    )
  )
)


