;; Roommate Utility Splitter Smart Contract
;; A robust contract for managing shared utility expenses among roommates

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-member (err u101))
(define-constant err-already-member (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-already-paid (err u104))
(define-constant err-bill-not-found (err u105))
(define-constant err-insufficient-balance (err u106))
(define-constant err-no-roommates (err u107))
(define-constant err-invalid-split (err u108))

;; Data Variables
(define-data-var house-id uint u0)
(define-data-var bill-counter uint u0)

;; Data Maps
(define-map houses
  uint
  {
    name: (string-ascii 50),
    owner: principal,
    active: bool
  }
)

(define-map roommates
  { house-id: uint, member: principal }
  {
    name: (string-ascii 50),
    joined-at: uint,
    active: bool
  }
)

(define-map bills
  uint
  {
    house-id: uint,
    description: (string-ascii 100),
    total-amount: uint,
    paid-by: principal,
    created-at: uint,
    split-count: uint,
    settled: bool
  }
)

(define-map bill-payments
  { bill-id: uint, member: principal }
  {
    amount-owed: uint,
    paid: bool,
    paid-at: uint
  }
)

(define-map member-balances
  { house-id: uint, member: principal }
  uint
)

;; Read-only functions
(define-read-only (get-house (id uint))
  (map-get? houses id)
)

(define-read-only (get-roommate (house uint) (member principal))
  (map-get? roommates { house-id: house, member: member })
)

(define-read-only (get-bill (id uint))
  (map-get? bills id)
)

(define-read-only (get-payment-status (bill uint) (member principal))
  (map-get? bill-payments { bill-id: bill, member: member })
)

(define-read-only (get-member-balance (house uint) (member principal))
  (default-to u0 (map-get? member-balances { house-id: house, member: member }))
)

(define-read-only (get-bill-counter)
  (var-get bill-counter)
)

(define-read-only (is-roommate (house uint) (member principal))
  (match (map-get? roommates { house-id: house, member: member })
    roommate (get active roommate)
    false
  )
)

;; Private functions
(define-private (is-house-owner (house uint) (caller principal))
  (match (map-get? houses house)
    house-data (is-eq (get owner house-data) caller)
    false
  )
)

;; Public functions
(define-public (create-house (name (string-ascii 50)))
  (let
    (
      (new-house-id (+ (var-get house-id) u1))
    )
    (map-set houses new-house-id
      {
        name: name,
        owner: tx-sender,
        active: true
      }
    )
    (map-set roommates
      { house-id: new-house-id, member: tx-sender }
      {
        name: "Owner",
        joined-at: block-height,
        active: true
      }
    )
    (var-set house-id new-house-id)
    (ok new-house-id)
  )
)

(define-public (add-roommate (house uint) (member principal) (name (string-ascii 50)))
  (begin
    (asserts! (is-house-owner house tx-sender) err-owner-only)
    (asserts! (is-none (map-get? roommates { house-id: house, member: member })) err-already-member)
    (map-set roommates
      { house-id: house, member: member }
      {
        name: name,
        joined-at: block-height,
        active: true
      }
    )
    (ok true)
  )
)

(define-public (remove-roommate (house uint) (member principal))
  (begin
    (asserts! (is-house-owner house tx-sender) err-owner-only)
    (asserts! (is-some (map-get? roommates { house-id: house, member: member })) err-not-member)
    (map-set roommates
      { house-id: house, member: member }
      {
        name: "",
        joined-at: u0,
        active: false
      }
    )
    (ok true)
  )
)

(define-public (create-bill 
  (house uint)
  (description (string-ascii 100))
  (total uint)
  (split uint)
)
  (let
    (
      (new-bill-id (+ (var-get bill-counter) u1))
    )
    (asserts! (is-roommate house tx-sender) err-not-member)
    (asserts! (> total u0) err-invalid-amount)
    (asserts! (> split u0) err-invalid-split)
    (map-set bills new-bill-id
      {
        house-id: house,
        description: description,
        total-amount: total,
        paid-by: tx-sender,
        created-at: block-height,
        split-count: split,
        settled: false
      }
    )
    (var-set bill-counter new-bill-id)
    (ok new-bill-id)
  )
)

(define-public (record-payment (bill uint) (member principal))
  (let
    (
      (bill-data (unwrap! (map-get? bills bill) err-bill-not-found))
      (house (get house-id bill-data))
      (total (get total-amount bill-data))
      (split (get split-count bill-data))
      (amount-owed (/ total split))
      (payer (get paid-by bill-data))
      (current-payer-balance (get-member-balance house payer))
      (current-member-balance (get-member-balance house member))
    )
    (asserts! (is-roommate house tx-sender) err-not-member)
    (asserts! (is-roommate house member) err-not-member)
    (asserts! (is-none (map-get? bill-payments { bill-id: bill, member: member })) err-already-paid)
    (map-set bill-payments
      { bill-id: bill, member: member }
      {
        amount-owed: amount-owed,
        paid: true,
        paid-at: block-height
      }
    )
    (if (not (is-eq member payer))
      (begin
        (map-set member-balances
          { house-id: house, member: payer }
          (+ current-payer-balance amount-owed)
        )
        (map-set member-balances
          { house-id: house, member: member }
          (if (>= current-member-balance amount-owed)
            (- current-member-balance amount-owed)
            u0
          )
        )
        (ok true)
      )
      (ok true)
    )
  )
)

(define-public (settle-bill (bill uint))
  (let
    (
      (bill-data (unwrap! (map-get? bills bill) err-bill-not-found))
    )
    (asserts! (is-eq tx-sender (get paid-by bill-data)) err-owner-only)
    (map-set bills bill
      (merge bill-data { settled: true })
    )
    (ok true)
  )
)

(define-public (update-balance (house uint) (member principal) (amount uint) (add bool))
  (let
    (
      (current-balance (get-member-balance house member))
    )
    (asserts! (is-house-owner house tx-sender) err-owner-only)
    (asserts! (is-roommate house member) err-not-member)
    (map-set member-balances
      { house-id: house, member: member }
      (if add
        (+ current-balance amount)
        (if (>= current-balance amount)
          (- current-balance amount)
          u0
        )
      )
    )
    (ok true)
  )
)