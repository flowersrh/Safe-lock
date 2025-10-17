;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; SafeLock-STX
;; TimeLock Insurance & Reward Vault
;; - Users create time-locks (locks) by depositing STX.
;; - If they hold to maturity: principal returned + reward (from insurance pool).
;; - If they withdraw early: penalty taken to insurance pool; remainder returned.
;; - Admin can tune rates and top-up the insurance pool.
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Errors
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
(define-constant ERR_NOT_ADMIN            (err u100))
(define-constant ERR_ZERO_AMOUNT          (err u101))
(define-constant ERR_NO_LOCK              (err u102))
(define-constant ERR_ALREADY_WITHDRAWN    (err u103))
(define-constant ERR_LOCK_NOT_MATURE      (err u104))
(define-constant ERR_INVALID_RATE         (err u105))
(define-constant ERR_TRANSFER_FAILED      (err u106))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Config & State
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
(define-data-var admin principal tx-sender)

;; rates are percentages, expressed as integer percent (e.g., 5 = 5%)
(define-data-var penalty-rate uint u5)    ;; default 5% early-withdraw penalty
(define-data-var reward-rate uint u8)     ;; default 8% reward for matured locks
(define-data-var min-duration uint u1)    ;; minimum duration in blocks (default 1)

;; track insurance pool balance on-chain (bookkeeping mirrors STX held by contract)
(define-data-var total-insurance uint u0)

;; lock counter
(define-data-var lock-counter uint u0)

;; locks: id -> { owner, amount, start-block, duration, withdrawn: bool }
(define-map locks
  { id: uint }
  {
    owner: principal,
    amount: uint,
    start-block: uint,
    duration: uint,
    withdrawn: bool
  }
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Events
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Event: lock-created (lock-id uint owner principal amount uint duration uint)
;; Event: lock-withdrawn (lock-id uint owner principal returned uint penalty uint reward uint)
;; Event: pool-topped (by principal amount uint)
;; Event: rates-updated (admin principal penalty-rate uint reward-rate uint min-duration uint)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Helpers
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
(define-read-only (is-admin (who principal))
  (ok (is-eq who (var-get admin)))
)

(define-private (calc-penalty (amount uint))
  ;; floor(amount * penalty-rate / 100)
  (ok (/ (* amount (var-get penalty-rate)) u100))
)

(define-private (calc-reward (amount uint))
  ;; floor(amount * reward-rate / 100)
  (ok (/ (* amount (var-get reward-rate)) u100))
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Admin Functions
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-public (set-rates (new-penalty uint) (new-reward uint) (new-min-duration uint))
  (begin
    (asserts! (is-eq tx-sender (var-get admin)) ERR_NOT_ADMIN)
    (asserts! (<= new-penalty u100) ERR_INVALID_RATE)
    (asserts! (<= new-reward u100) ERR_INVALID_RATE)
    (asserts! (>= new-min-duration u0) ERR_INVALID_RATE)
    (var-set penalty-rate new-penalty)
    (var-set reward-rate new-reward)
    (var-set min-duration new-min-duration)
    ;; replaced format with print tuple
    (print {event: "rates-updated", admin: tx-sender, penalty: new-penalty, reward: new-reward, min-duration: new-min-duration})
    (ok {penalty: new-penalty, reward: new-reward, min-duration: new-min-duration})
  )
)

;; Admin top-up insurance pool by sending STX to the contract in the same call.
(define-public (top-up-pool (amount uint))
  (begin
    (asserts! (> amount u0) ERR_ZERO_AMOUNT)
    ;; transfer from admin -> contract
    ;; fixed underscore usage and nested match structure
    (match (stx-transfer? amount tx-sender (as-contract tx-sender))
      success
        (begin
          (var-set total-insurance (+ (var-get total-insurance) amount))
          (print {event: "pool-topped", by: tx-sender, amount: amount})
          (ok amount)
        )
      err-val ERR_TRANSFER_FAILED
    )
  )
)

;; Change admin
(define-public (transfer-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get admin)) ERR_NOT_ADMIN)
    (var-set admin new-admin)
    (ok new-admin)
  )
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; User Functions
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Create a new time-lock by depositing STX into contract.
;; Caller must send `amount` STX to the contract within the same call.
(define-public (create-lock (amount uint) (duration uint))
  (begin
    (asserts! (> amount u0) ERR_ZERO_AMOUNT)
    (asserts! (>= duration (var-get min-duration)) ERR_INVALID_RATE)
    ;; transfer amount from caller -> contract
    ;; fixed underscore usage and nested match structure
    (match (stx-transfer? amount tx-sender (as-contract tx-sender))
      success
        (let ((id (+ (var-get lock-counter) u1)))
          (map-set locks { id: id }
            {
              owner: tx-sender,
              amount: amount,
              start-block: stacks-block-height,
              duration: duration,
              withdrawn: false
            })
          (var-set lock-counter id)
          (print {event: "lock-created", lock-id: id, owner: tx-sender, amount: amount, duration: duration})
          (ok id)
        )
      err-val ERR_TRANSFER_FAILED
    )
  )
)

;; Withdraw after maturity: returns principal + reward (reward drawn from insurance pool)
(define-public (withdraw (lock-id uint))
  ;; fixed unwrap-panic usage and restructured entire function
  (let ((lock-data (unwrap! (map-get? locks { id: lock-id }) ERR_NO_LOCK)))
    (begin
      (asserts! (is-eq (get owner lock-data) tx-sender) ERR_NOT_ADMIN)
      (asserts! (not (get withdrawn lock-data)) ERR_ALREADY_WITHDRAWN)
      (let ((start (get start-block lock-data))
            (dur (get duration lock-data))
            (amount (get amount lock-data)))
        (begin
          (asserts! (>= stacks-block-height (+ start dur)) ERR_LOCK_NOT_MATURE)
          ;; calculate reward and attempt to pay from pool
          (let ((reward (unwrap! (calc-reward amount) ERR_TRANSFER_FAILED))
                (pool (var-get total-insurance))
                (payable-reward (if (>= (var-get total-insurance) (unwrap! (calc-reward amount) ERR_TRANSFER_FAILED))
                                    (unwrap! (calc-reward amount) ERR_TRANSFER_FAILED)
                                    (var-get total-insurance))))
            ;; transfer principal to user
            (unwrap! (as-contract (stx-transfer? amount tx-sender (get owner lock-data))) ERR_TRANSFER_FAILED)
            ;; transfer reward if any
            (if (> payable-reward u0)
              (begin
                (unwrap! (as-contract (stx-transfer? payable-reward tx-sender (get owner lock-data))) ERR_TRANSFER_FAILED)
                (var-set total-insurance (- (var-get total-insurance) payable-reward))
                true
              )
              true
            )
            ;; mark withdrawn
            (map-set locks { id: lock-id } (merge lock-data { withdrawn: true }))
            (print {event: "lock-withdrawn", lock-id: lock-id, owner: tx-sender, returned: amount, reward: payable-reward})
            (ok {returned: amount, reward: payable-reward})
          )
        )
      )
    )
  )
)

;; Early withdraw: allow user to withdraw before maturity, pay penalty to pool
(define-public (early-withdraw (lock-id uint))
  ;; fixed unwrap-panic usage and restructured entire function
  (let ((lock-data (unwrap! (map-get? locks { id: lock-id }) ERR_NO_LOCK)))
    (begin
      (asserts! (is-eq (get owner lock-data) tx-sender) ERR_NOT_ADMIN)
      (asserts! (not (get withdrawn lock-data)) ERR_ALREADY_WITHDRAWN)
      (let ((amount (get amount lock-data))
            (penalty (unwrap! (calc-penalty amount) ERR_TRANSFER_FAILED))
            (to-user (- amount (unwrap! (calc-penalty amount) ERR_TRANSFER_FAILED))))
        (begin
          ;; transfer remainder to user
          (unwrap! (as-contract (stx-transfer? to-user tx-sender (get owner lock-data))) ERR_TRANSFER_FAILED)
          ;; increase pool bookkeeping by penalty
          (var-set total-insurance (+ (var-get total-insurance) penalty))
          ;; mark withdrawn
          (map-set locks { id: lock-id } (merge lock-data { withdrawn: true }))
          (print {event: "lock-early-withdraw", lock-id: lock-id, owner: tx-sender, returned: to-user, penalty: penalty})
          (ok {returned: to-user, penalty: penalty})
        )
      )
    )
  )
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Read-only helpers
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-read-only (get-lock (lock-id uint))
  (ok (map-get? locks { id: lock-id }))
)

(define-read-only (get-lock-count)
  (ok (var-get lock-counter))
)

(define-read-only (get-total-insurance)
  (ok (var-get total-insurance))
)

(define-read-only (get-rates)
  (ok { penalty: (var-get penalty-rate), reward: (var-get reward-rate), min-duration: (var-get min-duration) })
)
