
;; title: MultisigBridge
;; version: 1.0.0
;; summary: Cross-chain AMM liquidity pool with multi-signature Bitcoin custody
;; description: A smart contract that facilitates cross-chain liquidity provisioning
;;              with Bitcoin custody managed through multi-signature schemes

;; traits
(define-trait sip-010-trait
  (
    (transfer (uint principal principal (optional (buff 34))) (response bool uint))
    (get-name () (response (string-ascii 32) uint))
    (get-symbol () (response (string-ascii 32) uint))
    (get-decimals () (response uint uint))
    (get-balance (principal) (response uint uint))
    (get-total-supply () (response uint uint))
    (get-token-uri () (response (optional (string-utf8 256)) uint))
  )
)

;; token definitions
(define-fungible-token lp-token)

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u100))
(define-constant ERR-NOT-AUTHORIZED (err u101))
(define-constant ERR-INVALID-AMOUNT (err u102))
(define-constant ERR-INSUFFICIENT-BALANCE (err u103))
(define-constant ERR-POOL-NOT-EXISTS (err u104))
(define-constant ERR-INVALID-RATIO (err u105))
(define-constant ERR-SLIPPAGE-TOO-HIGH (err u106))
(define-constant ERR-SIGNATURE-THRESHOLD-NOT-MET (err u107))
(define-constant ERR-INVALID-SIGNATURE (err u108))
(define-constant ERR-BRIDGE-PAUSED (err u109))

(define-constant MIN-LIQUIDITY u1000)
(define-constant MAX-SLIPPAGE u500) ;; 5% in basis points
(define-constant SIGNATURE-THRESHOLD u3) ;; Require 3 out of 5 signatures

;; data vars
(define-data-var total-lp-supply uint u0)
(define-data-var bridge-paused bool false)
(define-data-var fee-rate uint u30) ;; 0.3% in basis points
(define-data-var protocol-treasury principal CONTRACT-OWNER)

;; data maps
(define-map liquidity-pools
  { token-a: principal, token-b: principal }
  {
    reserve-a: uint,
    reserve-b: uint,
    lp-token-supply: uint,
    last-price-a: uint,
    last-price-b: uint
  }
)

(define-map user-lp-balances
  { user: principal, token-a: principal, token-b: principal }
  { balance: uint }
)

(define-map authorized-signers
  { signer: principal }
  { active: bool, added-at: uint }
)

(define-map bridge-transactions
  { tx-id: (buff 32) }
  {
    amount: uint,
    token: principal,
    destination-chain: (string-ascii 32),
    recipient: (string-ascii 64),
    signatures-count: uint,
    executed: bool,
    created-at: uint
  }
)

(define-map transaction-signatures
  { tx-id: (buff 32), signer: principal }
  { signature: (buff 65), signed-at: uint }
)

;; private functions

(define-private (sqrt (n uint))
  (if (<= n u1)
    n
    (if (<= n u4)
      u2
      (if (<= n u9)
        u3
        (if (<= n u16)
          u4
          (if (<= n u25)
            u5
            (if (<= n u36)
              u6
              (if (<= n u49)
                u7
                (if (<= n u64)
                  u8
                  (if (<= n u81)
                    u9
                    (if (<= n u100)
                      u10
                      ;; For larger numbers, use approximation: x/2 + 1
                      (+ (/ n u2) u1)
                    )
                  )
                )
              )
            )
          )
        )
      )
    )
  )
)

(define-private (calculate-swap-output (amount-in uint) (reserve-in uint) (reserve-out uint))
  (let
    (
      (amount-in-with-fee (- amount-in (/ (* amount-in (var-get fee-rate)) u10000)))
      (numerator (* amount-in-with-fee reserve-out))
      (denominator (+ reserve-in amount-in-with-fee))
    )
    (/ numerator denominator)
  )
)

(define-private (swap-exact-tokens-for-tokens (token-in <sip-010-trait>) (token-out <sip-010-trait>) (amount-in uint) (min-amount-out uint) (pool-data (tuple (reserve-a uint) (reserve-b uint) (lp-token-supply uint) (last-price-a uint) (last-price-b uint))) (pool-key (tuple (token-a principal) (token-b principal))) (normal-order bool))
  (let
    (
      (reserve-in (if normal-order (get reserve-a pool-data) (get reserve-b pool-data)))
      (reserve-out (if normal-order (get reserve-b pool-data) (get reserve-a pool-data)))
      (amount-out (calculate-swap-output amount-in reserve-in reserve-out))
    )
    (asserts! (>= amount-out min-amount-out) ERR-SLIPPAGE-TOO-HIGH)

    ;; Transfer token in from user to contract
    (try! (contract-call? token-in transfer amount-in tx-sender (as-contract tx-sender) none))

    ;; Transfer token out from contract to user
    (try! (as-contract (contract-call? token-out transfer amount-out tx-sender tx-sender none)))

    ;; Update pool reserves
    (if normal-order
      (map-set liquidity-pools pool-key
        (merge pool-data {
          reserve-a: (+ reserve-in amount-in),
          reserve-b: (- reserve-out amount-out)
        })
      )
      (map-set liquidity-pools pool-key
        (merge pool-data {
          reserve-a: (- reserve-out amount-out),
          reserve-b: (+ reserve-in amount-in)
        })
      )
    )

    (ok amount-out)
  )
)

;; public functions

;; Initialize a new liquidity pool
(define-public (create-pool (token-a <sip-010-trait>) (token-b <sip-010-trait>) (amount-a uint) (amount-b uint))
  (let
    (
      (token-a-principal (contract-of token-a))
      (token-b-principal (contract-of token-b))
      (pool-key { token-a: token-a-principal, token-b: token-b-principal })
      (initial-lp-tokens (sqrt (* amount-a amount-b)))
    )
    (asserts! (> amount-a u0) ERR-INVALID-AMOUNT)
    (asserts! (> amount-b u0) ERR-INVALID-AMOUNT)
    (asserts! (>= initial-lp-tokens MIN-LIQUIDITY) ERR-INVALID-AMOUNT)
    (asserts! (is-none (map-get? liquidity-pools pool-key)) ERR-POOL-NOT-EXISTS)

    ;; Transfer tokens from user to contract
    (try! (contract-call? token-a transfer amount-a tx-sender (as-contract tx-sender) none))
    (try! (contract-call? token-b transfer amount-b tx-sender (as-contract tx-sender) none))

    ;; Create pool
    (map-set liquidity-pools pool-key
      {
        reserve-a: amount-a,
        reserve-b: amount-b,
        lp-token-supply: initial-lp-tokens,
        last-price-a: (/ (* amount-a u1000000) amount-b),
        last-price-b: (/ (* amount-b u1000000) amount-a)
      }
    )

    ;; Mint LP tokens to user
    (try! (ft-mint? lp-token initial-lp-tokens tx-sender))
    (map-set user-lp-balances
      { user: tx-sender, token-a: token-a-principal, token-b: token-b-principal }
      { balance: initial-lp-tokens }
    )

    (var-set total-lp-supply (+ (var-get total-lp-supply) initial-lp-tokens))
    (ok initial-lp-tokens)
  )
)

;; Add liquidity to existing pool
(define-public (add-liquidity (token-a <sip-010-trait>) (token-b <sip-010-trait>) (amount-a uint) (amount-b uint) (min-lp-tokens uint))
  (let
    (
      (token-a-principal (contract-of token-a))
      (token-b-principal (contract-of token-b))
      (pool-key { token-a: token-a-principal, token-b: token-b-principal })
      (pool-data (unwrap! (map-get? liquidity-pools pool-key) ERR-POOL-NOT-EXISTS))
      (reserve-a (get reserve-a pool-data))
      (reserve-b (get reserve-b pool-data))
      (total-supply (get lp-token-supply pool-data))
      (lp-tokens-a (/ (* amount-a total-supply) reserve-a))
      (lp-tokens-b (/ (* amount-b total-supply) reserve-b))
      (lp-tokens (if (<= lp-tokens-a lp-tokens-b) lp-tokens-a lp-tokens-b))
      (current-balance (default-to { balance: u0 } (map-get? user-lp-balances { user: tx-sender, token-a: token-a-principal, token-b: token-b-principal })))
    )
    (asserts! (> amount-a u0) ERR-INVALID-AMOUNT)
    (asserts! (> amount-b u0) ERR-INVALID-AMOUNT)
    (asserts! (>= lp-tokens min-lp-tokens) ERR-SLIPPAGE-TOO-HIGH)

    ;; Transfer tokens from user to contract
    (try! (contract-call? token-a transfer amount-a tx-sender (as-contract tx-sender) none))
    (try! (contract-call? token-b transfer amount-b tx-sender (as-contract tx-sender) none))

    ;; Update pool reserves
    (map-set liquidity-pools pool-key
      (merge pool-data {
        reserve-a: (+ reserve-a amount-a),
        reserve-b: (+ reserve-b amount-b),
        lp-token-supply: (+ total-supply lp-tokens)
      })
    )

    ;; Mint LP tokens to user
    (try! (ft-mint? lp-token lp-tokens tx-sender))
    (map-set user-lp-balances
      { user: tx-sender, token-a: token-a-principal, token-b: token-b-principal }
      { balance: (+ (get balance current-balance) lp-tokens) }
    )

    (var-set total-lp-supply (+ (var-get total-lp-supply) lp-tokens))
    (ok lp-tokens)
  )
)

;; Remove liquidity from pool
(define-public (remove-liquidity (token-a <sip-010-trait>) (token-b <sip-010-trait>) (lp-tokens uint) (min-amount-a uint) (min-amount-b uint))
  (let
    (
      (token-a-principal (contract-of token-a))
      (token-b-principal (contract-of token-b))
      (pool-key { token-a: token-a-principal, token-b: token-b-principal })
      (pool-data (unwrap! (map-get? liquidity-pools pool-key) ERR-POOL-NOT-EXISTS))
      (reserve-a (get reserve-a pool-data))
      (reserve-b (get reserve-b pool-data))
      (total-supply (get lp-token-supply pool-data))
      (amount-a (/ (* lp-tokens reserve-a) total-supply))
      (amount-b (/ (* lp-tokens reserve-b) total-supply))
      (current-balance (unwrap! (map-get? user-lp-balances { user: tx-sender, token-a: token-a-principal, token-b: token-b-principal }) ERR-INSUFFICIENT-BALANCE))
    )
    (asserts! (> lp-tokens u0) ERR-INVALID-AMOUNT)
    (asserts! (>= (get balance current-balance) lp-tokens) ERR-INSUFFICIENT-BALANCE)
    (asserts! (>= amount-a min-amount-a) ERR-SLIPPAGE-TOO-HIGH)
    (asserts! (>= amount-b min-amount-b) ERR-SLIPPAGE-TOO-HIGH)

    ;; Burn LP tokens from user
    (try! (ft-burn? lp-token lp-tokens tx-sender))

    ;; Update user LP balance
    (map-set user-lp-balances
      { user: tx-sender, token-a: token-a-principal, token-b: token-b-principal }
      { balance: (- (get balance current-balance) lp-tokens) }
    )

    ;; Update pool reserves
    (map-set liquidity-pools pool-key
      (merge pool-data {
        reserve-a: (- reserve-a amount-a),
        reserve-b: (- reserve-b amount-b),
        lp-token-supply: (- total-supply lp-tokens)
      })
    )

    ;; Transfer tokens back to user
    (try! (as-contract (contract-call? token-a transfer amount-a tx-sender tx-sender none)))
    (try! (as-contract (contract-call? token-b transfer amount-b tx-sender tx-sender none)))

    (var-set total-lp-supply (- (var-get total-lp-supply) lp-tokens))
    (ok { amount-a: amount-a, amount-b: amount-b })
  )
)

;; Swap tokens
(define-public (swap (token-in <sip-010-trait>) (token-out <sip-010-trait>) (amount-in uint) (min-amount-out uint))
  (let
    (
      (token-in-principal (contract-of token-in))
      (token-out-principal (contract-of token-out))
      (pool-key { token-a: token-in-principal, token-b: token-out-principal })
      (reverse-pool-key { token-a: token-out-principal, token-b: token-in-principal })
      (pool-data-option (map-get? liquidity-pools pool-key))
      (reverse-pool-data-option (map-get? liquidity-pools reverse-pool-key))
    )
    (asserts! (> amount-in u0) ERR-INVALID-AMOUNT)
    (asserts! (not (var-get bridge-paused)) ERR-BRIDGE-PAUSED)

    (match pool-data-option
      pool-data (swap-exact-tokens-for-tokens token-in token-out amount-in min-amount-out pool-data pool-key true)
      (match reverse-pool-data-option
        reverse-pool-data (swap-exact-tokens-for-tokens token-in token-out amount-in min-amount-out reverse-pool-data reverse-pool-key false)
        ERR-POOL-NOT-EXISTS
      )
    )
  )
)

;; Initialize bridge transaction
(define-public (initiate-bridge-transfer (tx-id (buff 32)) (amount uint) (token principal) (destination-chain (string-ascii 32)) (recipient (string-ascii 64)))
  (begin
    (asserts! (is-none (map-get? bridge-transactions { tx-id: tx-id })) ERR-INVALID-AMOUNT)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (not (var-get bridge-paused)) ERR-BRIDGE-PAUSED)

    (map-set bridge-transactions { tx-id: tx-id }
      {
        amount: amount,
        token: token,
        destination-chain: destination-chain,
        recipient: recipient,
        signatures-count: u0,
        executed: false,
        created-at: block-height
      }
    )

    (ok true)
  )
)

;; Sign bridge transaction
(define-public (sign-bridge-transaction (tx-id (buff 32)) (signature (buff 65)))
  (let
    (
      (tx-data (unwrap! (map-get? bridge-transactions { tx-id: tx-id }) ERR-POOL-NOT-EXISTS))
      (signer-data (unwrap! (map-get? authorized-signers { signer: tx-sender }) ERR-NOT-AUTHORIZED))
      (existing-signature (map-get? transaction-signatures { tx-id: tx-id, signer: tx-sender }))
    )
    (asserts! (get active signer-data) ERR-NOT-AUTHORIZED)
    (asserts! (not (get executed tx-data)) ERR-INVALID-AMOUNT)
    (asserts! (is-none existing-signature) ERR-INVALID-SIGNATURE)

    (map-set transaction-signatures { tx-id: tx-id, signer: tx-sender }
      { signature: signature, signed-at: block-height }
    )

    (map-set bridge-transactions { tx-id: tx-id }
      (merge tx-data { signatures-count: (+ (get signatures-count tx-data) u1) })
    )

    (ok true)
  )
)

;; Execute bridge transaction when threshold is met
(define-public (execute-bridge-transaction (tx-id (buff 32)))
  (let
    (
      (tx-data (unwrap! (map-get? bridge-transactions { tx-id: tx-id }) ERR-POOL-NOT-EXISTS))
    )
    (asserts! (>= (get signatures-count tx-data) SIGNATURE-THRESHOLD) ERR-SIGNATURE-THRESHOLD-NOT-MET)
    (asserts! (not (get executed tx-data)) ERR-INVALID-AMOUNT)

    (map-set bridge-transactions { tx-id: tx-id }
      (merge tx-data { executed: true })
    )

    ;; Here would be the actual cross-chain execution logic
    ;; For now, we just mark it as executed

    (ok true)
  )
)

;; Admin functions
(define-public (add-authorized-signer (signer principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (map-set authorized-signers { signer: signer }
      { active: true, added-at: block-height }
    )
    (ok true)
  )
)

(define-public (remove-authorized-signer (signer principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (map-set authorized-signers { signer: signer }
      { active: false, added-at: block-height }
    )
    (ok true)
  )
)

(define-public (pause-bridge)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (var-set bridge-paused true)
    (ok true)
  )
)

(define-public (unpause-bridge)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (var-set bridge-paused false)
    (ok true)
  )
)

(define-public (set-fee-rate (new-fee-rate uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (asserts! (<= new-fee-rate u1000) ERR-INVALID-AMOUNT) ;; Max 10%
    (var-set fee-rate new-fee-rate)
    (ok true)
  )
)

;; read only functions

(define-read-only (get-pool-info (token-a principal) (token-b principal))
  (map-get? liquidity-pools { token-a: token-a, token-b: token-b })
)

(define-read-only (get-user-lp-balance (user principal) (token-a principal) (token-b principal))
  (default-to { balance: u0 } (map-get? user-lp-balances { user: user, token-a: token-a, token-b: token-b }))
)

(define-read-only (get-bridge-transaction (tx-id (buff 32)))
  (map-get? bridge-transactions { tx-id: tx-id })
)

(define-read-only (is-authorized-signer (signer principal))
  (default-to { active: false, added-at: u0 } (map-get? authorized-signers { signer: signer }))
)

(define-read-only (get-total-lp-supply)
  (var-get total-lp-supply)
)

(define-read-only (is-bridge-paused)
  (var-get bridge-paused)
)

(define-read-only (get-fee-rate)
  (var-get fee-rate)
)


