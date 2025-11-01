;; Loyalty Points Aggregator & Exchange Smart Contract
;; A decentralized platform for managing, trading, and exchanging loyalty points from multiple programs

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-program-exists (err u102))
(define-constant err-program-not-found (err u103))
(define-constant err-insufficient-balance (err u104))
(define-constant err-invalid-amount (err u105))
(define-constant err-program-paused (err u106))
(define-constant err-invalid-rate (err u107))
(define-constant err-trade-not-found (err u108))
(define-constant err-trade-expired (err u109))
(define-constant err-trade-completed (err u110))
(define-constant err-self-trade (err u111))

;; Data Variables
(define-data-var program-count uint u0)
(define-data-var trade-count uint u0)
(define-data-var platform-fee-rate uint u25) ;; 0.25% fee (25 basis points)

;; Data Maps

;; Loyalty Programs Registry
(define-map loyalty-programs
    { program-id: uint }
    {
        name: (string-ascii 50),
        issuer: principal,
        total-supply: uint,
        is-active: bool,
        exchange-rate: uint, ;; Rate to base points (1:1000 means 1 program point = 1000 base points)
        created-at: uint
    }
)

;; User Balances per Program
(define-map user-balances
    { user: principal, program-id: uint }
    { balance: uint }
)

;; Program Managers (can mint/burn points)
(define-map program-managers
    { program-id: uint, manager: principal }
    { authorized: bool }
)

;; Trade Offers
(define-map trade-offers
    { trade-id: uint }
    {
        creator: principal,
        from-program: uint,
        to-program: uint,
        from-amount: uint,
        to-amount: uint,
        expires-at: uint,
        is-completed: bool,
        completed-by: (optional principal)
    }
)

;; User Statistics
(define-map user-stats
    { user: principal }
    {
        total-trades: uint,
        total-volume: uint,
        reputation-score: uint
    }
)

;; Read-only functions

(define-read-only (get-program (program-id uint))
    (map-get? loyalty-programs { program-id: program-id })
)

(define-read-only (get-user-balance (user principal) (program-id uint))
    (default-to 
        { balance: u0 }
        (map-get? user-balances { user: user, program-id: program-id })
    )
)

(define-read-only (get-trade-offer (trade-id uint))
    (map-get? trade-offers { trade-id: trade-id })
)

(define-read-only (get-user-stats (user principal))
    (default-to
        { total-trades: u0, total-volume: u0, reputation-score: u100 }
        (map-get? user-stats { user: user })
    )
)

(define-read-only (is-program-manager (program-id uint) (manager principal))
    (default-to
        false
        (get authorized (map-get? program-managers { program-id: program-id, manager: manager }))
    )
)

(define-read-only (get-program-count)
    (var-get program-count)
)

(define-read-only (get-trade-count)
    (var-get trade-count)
)

(define-read-only (calculate-exchange-value (from-program uint) (to-program uint) (amount uint))
    (let
        (
            (from-prog (unwrap! (get-program from-program) (err u0)))
            (to-prog (unwrap! (get-program to-program) (err u0)))
            (from-rate (get exchange-rate from-prog))
            (to-rate (get exchange-rate to-prog))
        )
        (ok (/ (* amount from-rate) to-rate))
    )
)

;; Private functions

(define-private (apply-platform-fee (amount uint))
    (- amount (/ (* amount (var-get platform-fee-rate)) u10000))
)

;; Public functions

;; Register a new loyalty program
(define-public (register-program (name (string-ascii 50)) (exchange-rate uint))
    (let
        (
            (new-program-id (+ (var-get program-count) u1))
            (timestamp (unwrap-panic (get-stacks-block-info? time u0)))
        )
        (asserts! (> exchange-rate u0) err-invalid-rate)
        (map-set loyalty-programs
            { program-id: new-program-id }
            {
                name: name,
                issuer: tx-sender,
                total-supply: u0,
                is-active: true,
                exchange-rate: exchange-rate,
                created-at: timestamp
            }
        )
        (map-set program-managers
            { program-id: new-program-id, manager: tx-sender }
            { authorized: true }
        )
        (var-set program-count new-program-id)
        (ok new-program-id)
    )
)

;; Add authorized manager to a program
(define-public (add-program-manager (program-id uint) (manager principal))
    (let
        (
            (program (unwrap! (get-program program-id) err-program-not-found))
        )
        (asserts! (is-eq tx-sender (get issuer program)) err-not-authorized)
        (map-set program-managers
            { program-id: program-id, manager: manager }
            { authorized: true }
        )
        (ok true)
    )
)

;; Mint points (only program managers)
(define-public (mint-points (program-id uint) (recipient principal) (amount uint))
    (let
        (
            (program (unwrap! (get-program program-id) err-program-not-found))
            (current-balance (get balance (get-user-balance recipient program-id)))
        )
        (asserts! (> amount u0) err-invalid-amount)
        (asserts! (is-program-manager program-id tx-sender) err-not-authorized)
        (asserts! (get is-active program) err-program-paused)
        
        ;; Update user balance
        (map-set user-balances
            { user: recipient, program-id: program-id }
            { balance: (+ current-balance amount) }
        )
        
        ;; Update total supply
        (map-set loyalty-programs
            { program-id: program-id }
            (merge program { total-supply: (+ (get total-supply program) amount) })
        )
        (ok true)
    )
)

;; Burn points (only program managers)
(define-public (burn-points (program-id uint) (holder principal) (amount uint))
    (let
        (
            (program (unwrap! (get-program program-id) err-program-not-found))
            (current-balance (get balance (get-user-balance holder program-id)))
        )
        (asserts! (> amount u0) err-invalid-amount)
        (asserts! (is-program-manager program-id tx-sender) err-not-authorized)
        (asserts! (>= current-balance amount) err-insufficient-balance)
        
        ;; Update user balance
        (map-set user-balances
            { user: holder, program-id: program-id }
            { balance: (- current-balance amount) }
        )
        
        ;; Update total supply
        (map-set loyalty-programs
            { program-id: program-id }
            (merge program { total-supply: (- (get total-supply program) amount) })
        )
        (ok true)
    )
)

;; Transfer points between users
(define-public (transfer-points (program-id uint) (recipient principal) (amount uint))
    (let
        (
            (program (unwrap! (get-program program-id) err-program-not-found))
            (sender-balance (get balance (get-user-balance tx-sender program-id)))
            (recipient-balance (get balance (get-user-balance recipient program-id)))
        )
        (asserts! (> amount u0) err-invalid-amount)
        (asserts! (get is-active program) err-program-paused)
        (asserts! (>= sender-balance amount) err-insufficient-balance)
        
        ;; Update sender balance
        (map-set user-balances
            { user: tx-sender, program-id: program-id }
            { balance: (- sender-balance amount) }
        )
        
        ;; Update recipient balance
        (map-set user-balances
            { user: recipient, program-id: program-id }
            { balance: (+ recipient-balance amount) }
        )
        (ok true)
    )
)

;; Create a trade offer
(define-public (create-trade-offer 
    (from-program uint) 
    (to-program uint) 
    (from-amount uint) 
    (to-amount uint)
    (duration uint))
    (let
        (
            (new-trade-id (+ (var-get trade-count) u1))
            (sender-balance (get balance (get-user-balance tx-sender from-program)))
            (current-time (unwrap-panic (get-stacks-block-info? time u0)))
        )
        (asserts! (> from-amount u0) err-invalid-amount)
        (asserts! (> to-amount u0) err-invalid-amount)
        (asserts! (>= sender-balance from-amount) err-insufficient-balance)
        (asserts! (is-some (get-program from-program)) err-program-not-found)
        (asserts! (is-some (get-program to-program)) err-program-not-found)
        
        ;; Lock the from-amount
        (map-set user-balances
            { user: tx-sender, program-id: from-program }
            { balance: (- sender-balance from-amount) }
        )
        
        ;; Create trade offer
        (map-set trade-offers
            { trade-id: new-trade-id }
            {
                creator: tx-sender,
                from-program: from-program,
                to-program: to-program,
                from-amount: from-amount,
                to-amount: to-amount,
                expires-at: (+ current-time duration),
                is-completed: false,
                completed-by: none
            }
        )
        
        (var-set trade-count new-trade-id)
        (ok new-trade-id)
    )
)

;; Accept a trade offer
(define-public (accept-trade-offer (trade-id uint))
    (let
        (
            (trade (unwrap! (get-trade-offer trade-id) err-trade-not-found))
            (current-time (unwrap-panic (get-stacks-block-info? time u0)))
            (acceptor-balance (get balance (get-user-balance tx-sender (get to-program trade))))
            (creator-balance (get balance (get-user-balance (get creator trade) (get from-program trade))))
        )
        (asserts! (not (is-eq tx-sender (get creator trade))) err-self-trade)
        (asserts! (not (get is-completed trade)) err-trade-completed)
        (asserts! (<= current-time (get expires-at trade)) err-trade-expired)
        (asserts! (>= acceptor-balance (get to-amount trade)) err-insufficient-balance)
        
        ;; Calculate amounts after fee
        (let
            (
                (from-amount-after-fee (apply-platform-fee (get from-amount trade)))
                (to-amount-after-fee (apply-platform-fee (get to-amount trade)))
            )
            
            ;; Transfer to-amount from acceptor to creator
            (map-set user-balances
                { user: tx-sender, program-id: (get to-program trade) }
                { balance: (- acceptor-balance (get to-amount trade)) }
            )
            
            (map-set user-balances
                { user: (get creator trade), program-id: (get to-program trade) }
                { balance: (+ (get balance (get-user-balance (get creator trade) (get to-program trade))) to-amount-after-fee) }
            )
            
            ;; Transfer from-amount to acceptor (was already locked)
            (map-set user-balances
                { user: tx-sender, program-id: (get from-program trade) }
                { balance: (+ (get balance (get-user-balance tx-sender (get from-program trade))) from-amount-after-fee) }
            )
            
            ;; Mark trade as completed
            (map-set trade-offers
                { trade-id: trade-id }
                (merge trade { is-completed: true, completed-by: (some tx-sender) })
            )
            
            ;; Update stats for both users
            (update-user-stats (get creator trade) (get from-amount trade))
            (update-user-stats tx-sender (get to-amount trade))
            
            (ok true)
        )
    )
)

;; Cancel a trade offer
(define-public (cancel-trade-offer (trade-id uint))
    (let
        (
            (trade (unwrap! (get-trade-offer trade-id) err-trade-not-found))
            (creator-balance (get balance (get-user-balance (get creator trade) (get from-program trade))))
        )
        (asserts! (is-eq tx-sender (get creator trade)) err-not-authorized)
        (asserts! (not (get is-completed trade)) err-trade-completed)
        
        ;; Return locked amount
        (map-set user-balances
            { user: tx-sender, program-id: (get from-program trade) }
            { balance: (+ creator-balance (get from-amount trade)) }
        )
        
        ;; Mark as completed (cancelled)
        (map-set trade-offers
            { trade-id: trade-id }
            (merge trade { is-completed: true })
        )
        (ok true)
    )
)

;; Update user statistics
(define-private (update-user-stats (user principal) (volume uint))
    (let
        (
            (stats (get-user-stats user))
            (new-reputation (+ (get reputation-score stats) u1))
        )
        (map-set user-stats
            { user: user }
            {
                total-trades: (+ (get total-trades stats) u1),
                total-volume: (+ (get total-volume stats) volume),
                reputation-score: (if (<= new-reputation u1000) new-reputation u1000)
            }
        )
        true
    )
)

;; Admin functions

;; Pause/unpause a program
(define-public (toggle-program-status (program-id uint))
    (let
        (
            (program (unwrap! (get-program program-id) err-program-not-found))
        )
        (asserts! (is-eq tx-sender (get issuer program)) err-not-authorized)
        (map-set loyalty-programs
            { program-id: program-id }
            (merge program { is-active: (not (get is-active program)) })
        )
        (ok true)
    )
)

;; Update platform fee (owner only)
(define-public (update-platform-fee (new-fee uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= new-fee u500) err-invalid-amount) ;; Max 5% fee
        (var-set platform-fee-rate new-fee)
        (ok true)
    )
)