;; Digital Cheque Escrow System
;; A secure, blockchain-based replacement for traditional paper cheques
;; Eliminates bounced payments through escrow-backed guarantees

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-unauthorized (err u100))
(define-constant err-insufficient-escrow (err u101))
(define-constant err-cheque-not-found (err u102))
(define-constant err-cheque-already-encashed (err u103))
(define-constant err-invalid-recipient (err u104))
(define-constant err-cheque-expired (err u105))
(define-constant err-cheque-cancelled (err u106))
(define-constant err-cannot-cancel (err u107))
(define-constant err-invalid-amount (err u108))
(define-constant err-insufficient-balance (err u109))
(define-constant err-escrow-locked (err u110))
(define-constant err-self-payment (err u111))

;; Cheque expiration period (measured in blocks, approximately 30 days)
(define-constant cheque-expiration-blocks u4320)

;; Minimum cheque amount (in micro-STX)
(define-constant min-cheque-amount u1000000)

;; Data Variables
(define-data-var cheque-id-nonce uint u0)
(define-data-var total-escrow-locked uint u0)
(define-data-var contract-paused bool false)

;; Data Maps

;; Tracks escrow balances for each user
(define-map escrow-accounts
  principal
  {
    total-balance: uint,
    locked-balance: uint,
    available-balance: uint
  }
)

;; Stores all cheque details
(define-map cheques
  uint
  {
    issuer: principal,
    recipient: principal,
    amount: uint,
    issued-at-block: uint,
    expiration-block: uint,
    status: (string-ascii 20),
    memo: (string-utf8 256)
  }
)

;; Tracks total cheques issued by each user
(define-map user-cheque-count
  principal
  uint
)

;; Tracks total cheques received by each user
(define-map user-cheque-received-count
  principal
  uint
)

;; Maps cheques to their issuers for quick lookups
(define-map cheque-issuer-lookup
  uint
  principal
)

;; Private Functions

;; Generate next unique cheque ID
(define-private (get-next-cheque-id)
  (let
    (
      (current-id (var-get cheque-id-nonce))
    )
    (var-set cheque-id-nonce (+ current-id u1))
    current-id
  )
)

;; Get or initialize escrow account
(define-private (get-escrow-account (user principal))
  (default-to
    { total-balance: u0, locked-balance: u0, available-balance: u0 }
    (map-get? escrow-accounts user)
  )
)

;; Update escrow account
(define-private (set-escrow-account (user principal) (account-data (response { total-balance: uint, locked-balance: uint, available-balance: uint } uint)))
  (match account-data
    success (begin
      (map-set escrow-accounts user success)
      (ok true)
    )
    error (err error)
  )
)

;; Lock funds in escrow for a cheque
(define-private (lock-escrow-funds (user principal) (amount uint))
  (let
    (
      (account (get-escrow-account user))
      (available (get available-balance account))
    )
    (if (>= available amount)
      (let
        (
          (new-locked (+ (get locked-balance account) amount))
          (new-available (- available amount))
        )
        (map-set escrow-accounts user
          {
            total-balance: (get total-balance account),
            locked-balance: new-locked,
            available-balance: new-available
          }
        )
        (var-set total-escrow-locked (+ (var-get total-escrow-locked) amount))
        (ok true)
      )
      err-insufficient-escrow
    )
  )
)

;; Unlock funds from escrow
(define-private (unlock-escrow-funds (user principal) (amount uint))
  (let
    (
      (account (get-escrow-account user))
      (locked (get locked-balance account))
    )
    (if (>= locked amount)
      (let
        (
          (new-locked (- locked amount))
          (new-available (+ (get available-balance account) amount))
        )
        (map-set escrow-accounts user
          {
            total-balance: (get total-balance account),
            locked-balance: new-locked,
            available-balance: new-available
          }
        )
        (var-set total-escrow-locked (- (var-get total-escrow-locked) amount))
        (ok true)
      )
      err-insufficient-escrow
    )
  )
)

;; Transfer funds from locked escrow to recipient
(define-private (transfer-from-escrow (issuer principal) (recipient principal) (amount uint))
  (let
    (
      (issuer-account (get-escrow-account issuer))
      (recipient-account (get-escrow-account recipient))
      (issuer-locked (get locked-balance issuer-account))
    )
    (if (>= issuer-locked amount)
      (begin
        ;; Reduce issuer's locked and total balance
        (map-set escrow-accounts issuer
          {
            total-balance: (- (get total-balance issuer-account) amount),
            locked-balance: (- issuer-locked amount),
            available-balance: (get available-balance issuer-account)
          }
        )
        ;; Increase recipient's available and total balance
        (map-set escrow-accounts recipient
          {
            total-balance: (+ (get total-balance recipient-account) amount),
            locked-balance: (get locked-balance recipient-account),
            available-balance: (+ (get available-balance recipient-account) amount)
          }
        )
        (var-set total-escrow-locked (- (var-get total-escrow-locked) amount))
        (ok true)
      )
      err-insufficient-escrow
    )
  )
)



;; Public Functions

;; Deposit funds into escrow account
(define-public (deposit-funds (amount uint))
  (let
    (
      (account (get-escrow-account tx-sender))
    )
    (if (> amount u0)
      (begin
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        (map-set escrow-accounts tx-sender
          {
            total-balance: (+ (get total-balance account) amount),
            locked-balance: (get locked-balance account),
            available-balance: (+ (get available-balance account) amount)
          }
        )
        (ok amount)
      )
      err-invalid-amount
    )
  )
)

;; Write a new digital cheque
(define-public (write-cheque (recipient principal) (amount uint) (memo (string-utf8 256)))
  (let
    (
      (cheque-id (get-next-cheque-id))
      (current-block stacks-block-height)
      (expiration-block (+ current-block cheque-expiration-blocks))
      (issuer-count (default-to u0 (map-get? user-cheque-count tx-sender)))
    )
    ;; Validations
    (asserts! (not (var-get contract-paused)) err-unauthorized)
    (asserts! (not (is-eq tx-sender recipient)) err-self-payment)
    (asserts! (>= amount min-cheque-amount) err-invalid-amount)
    
    ;; Lock funds in escrow
    (try! (lock-escrow-funds tx-sender amount))
    
    ;; Create cheque record
    (map-set cheques cheque-id
      {
        issuer: tx-sender,
        recipient: recipient,
        amount: amount,
        issued-at-block: current-block,
        expiration-block: expiration-block,
        status: "active",
        memo: memo
      }
    )
    
    ;; Update tracking maps
    (map-set cheque-issuer-lookup cheque-id tx-sender)
    (map-set user-cheque-count tx-sender (+ issuer-count u1))
    
    ;; Update recipient count
    (let
      (
        (recipient-count (default-to u0 (map-get? user-cheque-received-count recipient)))
      )
      (map-set user-cheque-received-count recipient (+ recipient-count u1))
    )
    
    (ok cheque-id)
  )
)

;; Encash/deposit a cheque
(define-public (encash-cheque (cheque-id uint))
  (let
    (
      (cheque-data (unwrap! (map-get? cheques cheque-id) err-cheque-not-found))
      (cheque-amount (get amount cheque-data))
      (cheque-issuer (get issuer cheque-data))
      (cheque-recipient (get recipient cheque-data))
      (cheque-status (get status cheque-data))
    )
    ;; Validations
    (asserts! (not (var-get contract-paused)) err-unauthorized)
    (asserts! (is-eq tx-sender cheque-recipient) err-invalid-recipient)
    (asserts! (is-eq cheque-status "active") 
      (if (is-eq cheque-status "encashed")
        err-cheque-already-encashed
        err-cheque-cancelled
      )
    )
    (asserts! (<= stacks-block-height (get expiration-block cheque-data)) err-cheque-expired)
    
    ;; Transfer funds from issuer's escrow to recipient
    (try! (transfer-from-escrow cheque-issuer cheque-recipient cheque-amount))
    
    ;; Update cheque status
    (map-set cheques cheque-id
      (merge cheque-data { status: "encashed" })
    )
    
    (ok cheque-amount)
  )
)

;; Cancel an unclaimed cheque
(define-public (cancel-cheque (cheque-id uint))
  (let
    (
      (cheque-data (unwrap! (map-get? cheques cheque-id) err-cheque-not-found))
      (cheque-issuer (get issuer cheque-data))
      (cheque-amount (get amount cheque-data))
      (cheque-status (get status cheque-data))
    )
    ;; Validations
    (asserts! (is-eq tx-sender cheque-issuer) err-unauthorized)
    (asserts! (is-eq cheque-status "active") err-cannot-cancel)
    
    ;; Unlock funds back to issuer's available balance
    (try! (unlock-escrow-funds cheque-issuer cheque-amount))
    
    ;; Update cheque status
    (map-set cheques cheque-id
      (merge cheque-data { status: "cancelled" })
    )
    
    (ok cheque-amount)
  )
)

;; Reclaim expired cheque funds
(define-public (reclaim-expired-cheque (cheque-id uint))
  (let
    (
      (cheque-data (unwrap! (map-get? cheques cheque-id) err-cheque-not-found))
      (cheque-issuer (get issuer cheque-data))
      (cheque-amount (get amount cheque-data))
      (cheque-status (get status cheque-data))
    )
    ;; Validations
    (asserts! (is-eq tx-sender cheque-issuer) err-unauthorized)
    (asserts! (is-eq cheque-status "active") err-cannot-cancel)
    (asserts! (> stacks-block-height (get expiration-block cheque-data)) err-cannot-cancel)
    
    ;; Unlock funds
    (try! (unlock-escrow-funds cheque-issuer cheque-amount))
    
    ;; Update cheque status
    (map-set cheques cheque-id
      (merge cheque-data { status: "expired" })
    )
    
    (ok cheque-amount)
  )
)

;; Withdraw available escrow funds
(define-public (withdraw-escrow (amount uint))
  (let
    (
      (account (get-escrow-account tx-sender))
      (available (get available-balance account))
    )
    ;; Validations
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (>= available amount) err-insufficient-balance)
    
    ;; Update account
    (map-set escrow-accounts tx-sender
      {
        total-balance: (- (get total-balance account) amount),
        locked-balance: (get locked-balance account),
        available-balance: (- available amount)
      }
    )
    
    ;; Transfer STX back to user
    (try! (as-contract (stx-transfer? amount tx-sender tx-sender)))
    
    (ok amount)
  )
)

;; Admin function to pause contract
(define-public (pause-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
    (var-set contract-paused true)
    (ok true)
  )
)

;; Admin function to resume contract
(define-public (resume-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
    (var-set contract-paused false)
    (ok true)
  )
)

;; Read-only Functions

;; Get cheque details
(define-read-only (get-cheque-details (cheque-id uint))
  (map-get? cheques cheque-id)
)

;; Get escrow balance for a user
(define-read-only (get-escrow-balance (user principal))
  (ok (get-escrow-account user))
)

;; Get available escrow balance
(define-read-only (get-available-balance (user principal))
  (ok (get available-balance (get-escrow-account user)))
)

;; Get locked escrow balance
(define-read-only (get-locked-balance (user principal))
  (ok (get locked-balance (get-escrow-account user)))
)

;; Get total escrow balance
(define-read-only (get-total-balance (user principal))
  (ok (get total-balance (get-escrow-account user)))
)

;; Verify if a cheque is valid and can be encashed
(define-read-only (verify-cheque-validity (cheque-id uint))
  (match (map-get? cheques cheque-id)
    cheque-data
      (ok {
        valid: (and 
          (is-eq (get status cheque-data) "active")
          (<= stacks-block-height (get expiration-block cheque-data))
        ),
        status: (get status cheque-data),
        expired: (> stacks-block-height (get expiration-block cheque-data)),
        amount: (get amount cheque-data)
      })
    (ok { valid: false, status: "not-found", expired: false, amount: u0 })
  )
)

;; Get total cheques issued
(define-read-only (get-total-cheques-issued)
  (ok (var-get cheque-id-nonce))
)

;; Get total escrow locked in system
(define-read-only (get-total-escrow-locked)
  (ok (var-get total-escrow-locked))
)

;; Get user's issued cheque count
(define-read-only (get-user-cheque-count (user principal))
  (ok (default-to u0 (map-get? user-cheque-count user)))
)

;; Get user's received cheque count
(define-read-only (get-user-received-count (user principal))
  (ok (default-to u0 (map-get? user-cheque-received-count user)))
)

;; Check if contract is paused
(define-read-only (is-contract-paused)
  (ok (var-get contract-paused))
)

;; Get cheque issuer
(define-read-only (get-cheque-issuer (cheque-id uint))
  (map-get? cheque-issuer-lookup cheque-id)
)

;; Get minimum cheque amount
(define-read-only (get-min-cheque-amount)
  (ok min-cheque-amount)
)

;; Get cheque expiration period
(define-read-only (get-expiration-period)
  (ok cheque-expiration-blocks)
)

;; Calculate blocks until cheque expires
(define-read-only (get-blocks-until-expiration (cheque-id uint))
  (match (map-get? cheques cheque-id)
    cheque-data
      (let
        (
          (expiration (get expiration-block cheque-data))
        )
        (if (> stacks-block-height expiration)
          (ok u0)
          (ok (- expiration stacks-block-height))
        )
      )
    err-cheque-not-found
  )
)


