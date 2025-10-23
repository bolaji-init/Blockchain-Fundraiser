;; dual-token-crowdfunding
;; A decentralized crowdfunding platform supporting both STX and BTC contributions with milestone-based fund releases, enabling project creators to receive funding incrementally as they achieve verified milestones while providing contributor protection through refund mechanisms for failed campaigns.

(define-constant contract-owner-address tx-sender)

(define-constant ERR-UNAUTHORIZED-ACCESS (err u100))
(define-constant ERR-CAMPAIGN-ALREADY-EXISTS (err u101))
(define-constant ERR-CAMPAIGN-NOT-FOUND (err u102))
(define-constant ERR-INVALID-AMOUNT (err u103))
(define-constant ERR-CAMPAIGN-INACTIVE (err u104))
(define-constant ERR-CAMPAIGN-DEADLINE-PASSED (err u105))
(define-constant ERR-FUNDING-GOAL-NOT-MET (err u106))
(define-constant ERR-MILESTONE-NOT-FOUND (err u107))
(define-constant ERR-MILESTONE-ALREADY-COMPLETED (err u108))
(define-constant ERR-MILESTONE-NOT-READY (err u109))
(define-constant ERR-INSUFFICIENT-BALANCE (err u110))
(define-constant ERR-REFUND-ALREADY-PROCESSED (err u111))
(define-constant ERR-BITCOIN-TRANSACTION-INVALID (err u112))
(define-constant ERR-CAMPAIGN-NOT-FINALIZED (err u113))
(define-constant ERR-INVALID-MILESTONE-DATA (err u114))
(define-constant ERR-ZERO-AMOUNT-NOT-ALLOWED (err u115))
(define-constant ERR-INVALID-PERCENTAGE-VALUE (err u116))
(define-constant ERR-INVALID-DURATION-RANGE (err u117))
(define-constant ERR-INVALID-MILESTONE-COUNT (err u118))
(define-constant ERR-MILESTONE-VERIFICATION-FAILED (err u119))
(define-constant ERR-CAMPAIGN-ALREADY-FINALIZED (err u120))
(define-constant ERR-BITCOIN-TX-FORMAT-INVALID (err u121))
(define-constant ERR-DUPLICATE-BITCOIN-TRANSACTION (err u122))
(define-constant ERR-INVALID-STRING-INPUT (err u123))
(define-constant ERR-INVALID-PRINCIPAL (err u124))

(define-constant CAMPAIGN-STATUS-ACTIVE "active")
(define-constant CAMPAIGN-STATUS-FUNDED "funded")
(define-constant CAMPAIGN-STATUS-COMPLETED "completed")
(define-constant CAMPAIGN-STATUS-FAILED "failed")

(define-constant BASIS-POINTS-MULTIPLIER u10000)
(define-constant BITCOIN-PRICE-PRECISION u100)
(define-constant MAX-PLATFORM-FEE-BASIS-POINTS u1000)
(define-constant MAX-MILESTONES-PER-CAMPAIGN u10)

(define-map campaign-registry
  { campaign-id: uint }
  {
    project-creator: principal,
    project-title: (string-ascii 64),
    project-description: (string-ascii 256),
    project-website: (string-ascii 128),
    project-image-url: (string-ascii 128),
    target-amount-stx: uint,
    target-amount-btc: uint,
    raised-amount-stx: uint,
    raised-amount-btc: uint,
    campaign-start-block: uint,
    campaign-end-block: uint,
    campaign-status: (string-ascii 16),
    total-milestone-count: uint,
    completed-milestone-count: uint,
    campaign-created-at: uint,
    is-finalized: bool
  }
)

(define-map milestone-registry
  { campaign-id: uint, milestone-id: uint }
  {
    milestone-title: (string-ascii 64),
    milestone-description: (string-ascii 256),
    payout-percentage: uint,
    milestone-deadline-block: uint,
    is-completed: bool,
    completion-block: (optional uint),
    verified-by-address: (optional principal)
  }
)

(define-map stx-contributions
  { campaign-id: uint, contributor-address: principal }
  {
    contribution-amount: uint,
    contribution-block: uint,
    is-refunded: bool
  }
)

(define-map btc-contributions
  { campaign-id: uint, contributor-address: principal }
  {
    contribution-amount: uint,
    bitcoin-transaction-id: (buff 32),
    contribution-block: uint,
    is-verified: bool,
    is-refunded: bool
  }
)

(define-map bitcoin-transaction-ledger
  { transaction-id: (buff 32) }
  { is-used: bool }
)

(define-map milestone-payout-records
  { campaign-id: uint, milestone-id: uint }
  {
    payout-stx-amount: uint,
    payout-btc-amount: uint,
    is-claimed: bool,
    claimed-at-block: (optional uint)
  }
)

(define-map bitcoin-price-history
  { recorded-at-block: uint }
  {
    stx-per-btc-rate: uint,
    updated-by-address: principal,
    update-timestamp: uint
  }
)

(define-data-var next-campaign-id uint u0)
(define-data-var platform-fee-basis-points uint u250)
(define-data-var platform-treasury-address principal contract-owner-address)
(define-data-var current-bitcoin-price uint u0)
(define-data-var minimum-campaign-duration-blocks uint u1008)
(define-data-var maximum-campaign-duration-blocks uint u52560)

(define-private (verify-contract-owner)
  (is-eq tx-sender contract-owner-address)
)

(define-private (verify-campaign-creator (campaign-id uint))
  (match (map-get? campaign-registry { campaign-id: campaign-id })
    campaign-data (is-eq tx-sender (get project-creator campaign-data))
    false
  )
)

;; Input validation helpers
(define-private (validate-string-not-empty (input (string-ascii 256)))
  (> (len input) u0)
)

(define-private (validate-campaign-exists (campaign-id uint))
  (is-some (map-get? campaign-registry { campaign-id: campaign-id }))
)

(define-private (validate-milestone-exists (campaign-id uint) (milestone-id uint))
  (is-some (map-get? milestone-registry { campaign-id: campaign-id, milestone-id: milestone-id }))
)

(define-private (validate-principal (addr principal))
  (not (is-eq addr (as-contract tx-sender)))
)

(define-private (validate-bitcoin-tx-id (tx-id (buff 32)))
  (not (is-eq tx-id 0x0000000000000000000000000000000000000000000000000000000000000000))
)

(define-private (extract-milestone-percentage (milestone-data {milestone-title: (string-ascii 64), milestone-description: (string-ascii 256), payout-percentage: uint, due-blocks-offset: uint}))
  (get payout-percentage milestone-data)
)

(define-private (validate-total-percentages (milestone-list (list 10 {milestone-title: (string-ascii 64), milestone-description: (string-ascii 256), payout-percentage: uint, due-blocks-offset: uint})))
  (let
    (
      (accumulated-percentage (fold + (map extract-milestone-percentage milestone-list) u0))
    )
    (is-eq accumulated-percentage BASIS-POINTS-MULTIPLIER)
  )
)

(define-private (validate-single-percentage (milestone-data {milestone-title: (string-ascii 64), milestone-description: (string-ascii 256), payout-percentage: uint, due-blocks-offset: uint}))
  (and 
    (> (get payout-percentage milestone-data) u0)
    (<= (get payout-percentage milestone-data) BASIS-POINTS-MULTIPLIER)
  )
)

(define-private (validate-all-percentages (milestone-list (list 10 {milestone-title: (string-ascii 64), milestone-description: (string-ascii 256), payout-percentage: uint, due-blocks-offset: uint})))
  (and
    (fold and (map validate-single-percentage milestone-list) true)
    (validate-total-percentages milestone-list)
  )
)

(define-private (register-single-milestone 
    (campaign-id uint) 
    (milestone-id uint) 
    (milestone-data {milestone-title: (string-ascii 64), milestone-description: (string-ascii 256), payout-percentage: uint, due-blocks-offset: uint}) 
    (campaign-start-block uint))
  (map-set milestone-registry
    { campaign-id: campaign-id, milestone-id: milestone-id }
    {
      milestone-title: (get milestone-title milestone-data),
      milestone-description: (get milestone-description milestone-data),
      payout-percentage: (get payout-percentage milestone-data),
      milestone-deadline-block: (+ campaign-start-block (get due-blocks-offset milestone-data)),
      is-completed: false,
      completion-block: none,
      verified-by-address: none
    }
  )
)

(define-private (setup-milestones-batch
    (campaign-id uint)
    (milestone-list (list 10 {milestone-title: (string-ascii 64), milestone-description: (string-ascii 256), payout-percentage: uint, due-blocks-offset: uint}))
    (campaign-start-block uint))
  (let
    (
      (milestone-count (len milestone-list))
    )
    (and
      (if (> milestone-count u0) (register-single-milestone campaign-id u1 (unwrap-panic (element-at milestone-list u0)) campaign-start-block) true)
      (if (> milestone-count u1) (register-single-milestone campaign-id u2 (unwrap-panic (element-at milestone-list u1)) campaign-start-block) true)
      (if (> milestone-count u2) (register-single-milestone campaign-id u3 (unwrap-panic (element-at milestone-list u2)) campaign-start-block) true)
      (if (> milestone-count u3) (register-single-milestone campaign-id u4 (unwrap-panic (element-at milestone-list u3)) campaign-start-block) true)
      (if (> milestone-count u4) (register-single-milestone campaign-id u5 (unwrap-panic (element-at milestone-list u4)) campaign-start-block) true)
      (if (> milestone-count u5) (register-single-milestone campaign-id u6 (unwrap-panic (element-at milestone-list u5)) campaign-start-block) true)
      (if (> milestone-count u6) (register-single-milestone campaign-id u7 (unwrap-panic (element-at milestone-list u6)) campaign-start-block) true)
      (if (> milestone-count u7) (register-single-milestone campaign-id u8 (unwrap-panic (element-at milestone-list u7)) campaign-start-block) true)
      (if (> milestone-count u8) (register-single-milestone campaign-id u9 (unwrap-panic (element-at milestone-list u8)) campaign-start-block) true)
      (if (> milestone-count u9) (register-single-milestone campaign-id u10 (unwrap-panic (element-at milestone-list u9)) campaign-start-block) true)
    )
  )
)

(define-public (create-campaign
    (project-title (string-ascii 64))
    (project-description (string-ascii 256))
    (project-website (string-ascii 128))
    (project-image-url (string-ascii 128))
    (target-amount-stx uint)
    (target-amount-btc uint)
    (duration-in-blocks uint)
    (milestone-list (list 10 {milestone-title: (string-ascii 64), milestone-description: (string-ascii 256), payout-percentage: uint, due-blocks-offset: uint})))
  (let
    (
      (campaign-id (var-get next-campaign-id))
      (current-block stacks-block-height)
      (campaign-end-block (+ current-block duration-in-blocks))
      (milestone-count (len milestone-list))
    )
    ;; Validate string inputs
    (asserts! (validate-string-not-empty project-title) ERR-INVALID-STRING-INPUT)
    (asserts! (validate-string-not-empty project-description) ERR-INVALID-STRING-INPUT)
    (asserts! (validate-string-not-empty project-website) ERR-INVALID-STRING-INPUT)
    (asserts! (validate-string-not-empty project-image-url) ERR-INVALID-STRING-INPUT)
    
    ;; Existing validations
    (asserts! (not (validate-campaign-exists campaign-id)) ERR-CAMPAIGN-ALREADY-EXISTS)
    (asserts! (or (> target-amount-stx u0) (> target-amount-btc u0)) ERR-INVALID-AMOUNT)
    (asserts! (>= duration-in-blocks (var-get minimum-campaign-duration-blocks)) ERR-INVALID-DURATION-RANGE)
    (asserts! (<= duration-in-blocks (var-get maximum-campaign-duration-blocks)) ERR-INVALID-DURATION-RANGE)
    (asserts! (and (> milestone-count u0) (<= milestone-count MAX-MILESTONES-PER-CAMPAIGN)) ERR-INVALID-MILESTONE-COUNT)
    (asserts! (validate-all-percentages milestone-list) ERR-INVALID-PERCENTAGE-VALUE)
    
    (map-set campaign-registry
      { campaign-id: campaign-id }
      {
        project-creator: tx-sender,
        project-title: project-title,
        project-description: project-description,
        project-website: project-website,
        project-image-url: project-image-url,
        target-amount-stx: target-amount-stx,
        target-amount-btc: target-amount-btc,
        raised-amount-stx: u0,
        raised-amount-btc: u0,
        campaign-start-block: current-block,
        campaign-end-block: campaign-end-block,
        campaign-status: CAMPAIGN-STATUS-ACTIVE,
        total-milestone-count: milestone-count,
        completed-milestone-count: u0,
        campaign-created-at: current-block,
        is-finalized: false
      }
    )
    (setup-milestones-batch campaign-id milestone-list current-block)
    (var-set next-campaign-id (+ campaign-id u1))
    (ok campaign-id)
  )
)

(define-public (contribute-stacks (campaign-id uint) (contribution-amount uint))
  (let
    (
      (campaign-data (unwrap! (map-get? campaign-registry { campaign-id: campaign-id }) ERR-CAMPAIGN-NOT-FOUND))
      (existing-contribution (map-get? stx-contributions { campaign-id: campaign-id, contributor-address: tx-sender }))
    )
    ;; Validate campaign exists
    (asserts! (validate-campaign-exists campaign-id) ERR-CAMPAIGN-NOT-FOUND)
    
    ;; Existing validations
    (asserts! (> contribution-amount u0) ERR-ZERO-AMOUNT-NOT-ALLOWED)
    (asserts! (is-eq (get campaign-status campaign-data) CAMPAIGN-STATUS-ACTIVE) ERR-CAMPAIGN-INACTIVE)
    (asserts! (< stacks-block-height (get campaign-end-block campaign-data)) ERR-CAMPAIGN-DEADLINE-PASSED)
    (try! (stx-transfer? contribution-amount tx-sender (as-contract tx-sender)))
    
    (match existing-contribution
      current-contribution
        (map-set stx-contributions
          { campaign-id: campaign-id, contributor-address: tx-sender }
          (merge current-contribution {
            contribution-amount: (+ (get contribution-amount current-contribution) contribution-amount)
          })
        )
      (map-set stx-contributions
        { campaign-id: campaign-id, contributor-address: tx-sender }
        {
          contribution-amount: contribution-amount,
          contribution-block: stacks-block-height,
          is-refunded: false
        }
      )
    )
    
    (map-set campaign-registry
      { campaign-id: campaign-id }
      (merge campaign-data {
        raised-amount-stx: (+ (get raised-amount-stx campaign-data) contribution-amount)
      })
    )
    (ok true)
  )
)

(define-public (register-bitcoin-contribution (campaign-id uint) (contribution-amount uint) (bitcoin-tx-id (buff 32)))
  (let
    (
      (campaign-data (unwrap! (map-get? campaign-registry { campaign-id: campaign-id }) ERR-CAMPAIGN-NOT-FOUND))
      (transaction-used (map-get? bitcoin-transaction-ledger { transaction-id: bitcoin-tx-id }))
      (existing-contribution (map-get? btc-contributions { campaign-id: campaign-id, contributor-address: tx-sender }))
    )
    ;; Validate campaign exists
    (asserts! (validate-campaign-exists campaign-id) ERR-CAMPAIGN-NOT-FOUND)
    
    ;; Validate bitcoin transaction ID
    (asserts! (validate-bitcoin-tx-id bitcoin-tx-id) ERR-BITCOIN-TX-FORMAT-INVALID)
    
    ;; Existing validations
    (asserts! (> contribution-amount u0) ERR-ZERO-AMOUNT-NOT-ALLOWED)
    (asserts! (is-eq (get campaign-status campaign-data) CAMPAIGN-STATUS-ACTIVE) ERR-CAMPAIGN-INACTIVE)
    (asserts! (< stacks-block-height (get campaign-end-block campaign-data)) ERR-CAMPAIGN-DEADLINE-PASSED)
    (asserts! (is-none transaction-used) ERR-DUPLICATE-BITCOIN-TRANSACTION)
    (asserts! (is-none existing-contribution) ERR-CAMPAIGN-ALREADY-EXISTS)
    
    (map-set btc-contributions
      { campaign-id: campaign-id, contributor-address: tx-sender }
      {
        contribution-amount: contribution-amount,
        bitcoin-transaction-id: bitcoin-tx-id,
        contribution-block: stacks-block-height,
        is-verified: false,
        is-refunded: false
      }
    )
    (map-set bitcoin-transaction-ledger
      { transaction-id: bitcoin-tx-id }
      { is-used: true }
    )
    (ok true)
  )
)

(define-public (verify-bitcoin-contribution (campaign-id uint) (contributor-address principal) (bitcoin-tx-id (buff 32)))
  (let
    (
      (campaign-data (unwrap! (map-get? campaign-registry { campaign-id: campaign-id }) ERR-CAMPAIGN-NOT-FOUND))
      (contribution-record (unwrap! (map-get? btc-contributions { campaign-id: campaign-id, contributor-address: contributor-address }) ERR-CAMPAIGN-NOT-FOUND))
    )
    ;; Validate inputs
    (asserts! (validate-campaign-exists campaign-id) ERR-CAMPAIGN-NOT-FOUND)
    (asserts! (validate-principal contributor-address) ERR-INVALID-PRINCIPAL)
    
    ;; Existing validations
    (asserts! (verify-contract-owner) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (is-eq (get bitcoin-transaction-id contribution-record) bitcoin-tx-id) ERR-BITCOIN-TRANSACTION-INVALID)
    (asserts! (not (get is-verified contribution-record)) ERR-CAMPAIGN-ALREADY-EXISTS)
    
    (map-set btc-contributions
      { campaign-id: campaign-id, contributor-address: contributor-address }
      (merge contribution-record {
        is-verified: true
      })
    )
    (map-set campaign-registry
      { campaign-id: campaign-id }
      (merge campaign-data {
        raised-amount-btc: (+ (get raised-amount-btc campaign-data) (get contribution-amount contribution-record))
      })
    )
    (ok true)
  )
)

(define-public (mark-milestone-complete (campaign-id uint) (milestone-id uint))
  (let
    (
      (campaign-data (unwrap! (map-get? campaign-registry { campaign-id: campaign-id }) ERR-CAMPAIGN-NOT-FOUND))
      (milestone-data (unwrap! (map-get? milestone-registry { campaign-id: campaign-id, milestone-id: milestone-id }) ERR-MILESTONE-NOT-FOUND))
    )
    ;; Validate inputs
    (asserts! (validate-campaign-exists campaign-id) ERR-CAMPAIGN-NOT-FOUND)
    (asserts! (validate-milestone-exists campaign-id milestone-id) ERR-MILESTONE-NOT-FOUND)
    
    ;; Existing validations
    (asserts! (verify-contract-owner) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (not (get is-completed milestone-data)) ERR-MILESTONE-ALREADY-COMPLETED)
    (asserts! (or (is-eq (get campaign-status campaign-data) CAMPAIGN-STATUS-FUNDED)
                  (is-eq (get campaign-status campaign-data) CAMPAIGN-STATUS-COMPLETED)) ERR-CAMPAIGN-INACTIVE)
    (asserts! (< stacks-block-height (get milestone-deadline-block milestone-data)) ERR-CAMPAIGN-DEADLINE-PASSED)
    
    (map-set milestone-registry
      { campaign-id: campaign-id, milestone-id: milestone-id }
      (merge milestone-data {
        is-completed: true,
        completion-block: (some stacks-block-height),
        verified-by-address: (some tx-sender)
      })
    )
    (map-set campaign-registry
      { campaign-id: campaign-id }
      (merge campaign-data {
        completed-milestone-count: (+ (get completed-milestone-count campaign-data) u1)
      })
    )
    (ok true)
  )
)

(define-public (withdraw-milestone-payout (campaign-id uint) (milestone-id uint))
  (let
    (
      (campaign-data (unwrap! (map-get? campaign-registry { campaign-id: campaign-id }) ERR-CAMPAIGN-NOT-FOUND))
      (milestone-data (unwrap! (map-get? milestone-registry { campaign-id: campaign-id, milestone-id: milestone-id }) ERR-MILESTONE-NOT-FOUND))
      (payout-record (default-to 
        { payout-stx-amount: u0, payout-btc-amount: u0, is-claimed: false, claimed-at-block: none }
        (map-get? milestone-payout-records { campaign-id: campaign-id, milestone-id: milestone-id })))
      (stx-payout-amount (/ (* (get raised-amount-stx campaign-data) (get payout-percentage milestone-data)) BASIS-POINTS-MULTIPLIER))
      (btc-payout-amount (/ (* (get raised-amount-btc campaign-data) (get payout-percentage milestone-data)) BASIS-POINTS-MULTIPLIER))
      (platform-fee-stx (/ (* stx-payout-amount (var-get platform-fee-basis-points)) BASIS-POINTS-MULTIPLIER))
      (creator-payout-stx (- stx-payout-amount platform-fee-stx))
    )
    ;; Validate inputs
    (asserts! (validate-campaign-exists campaign-id) ERR-CAMPAIGN-NOT-FOUND)
    (asserts! (validate-milestone-exists campaign-id milestone-id) ERR-MILESTONE-NOT-FOUND)
    
    ;; Existing validations
    (asserts! (verify-campaign-creator campaign-id) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (get is-completed milestone-data) ERR-MILESTONE-NOT-READY)
    (asserts! (not (get is-claimed payout-record)) ERR-REFUND-ALREADY-PROCESSED)
    (asserts! (or (is-eq (get campaign-status campaign-data) CAMPAIGN-STATUS-FUNDED)
                  (is-eq (get campaign-status campaign-data) CAMPAIGN-STATUS-COMPLETED)) ERR-CAMPAIGN-INACTIVE)
    
    (if (> creator-payout-stx u0)
      (begin
        (try! (as-contract (stx-transfer? creator-payout-stx tx-sender (get project-creator campaign-data))))
        (try! (as-contract (stx-transfer? platform-fee-stx tx-sender (var-get platform-treasury-address))))
      )
      true
    )
    
    (map-set milestone-payout-records
      { campaign-id: campaign-id, milestone-id: milestone-id }
      {
        payout-stx-amount: stx-payout-amount,
        payout-btc-amount: btc-payout-amount,
        is-claimed: true,
        claimed-at-block: (some stacks-block-height)
      }
    )
    (ok { stx-amount: creator-payout-stx, btc-amount: btc-payout-amount })
  )
)

(define-public (finalize-campaign-status (campaign-id uint))
  (let
    (
      (campaign-data (unwrap! (map-get? campaign-registry { campaign-id: campaign-id }) ERR-CAMPAIGN-NOT-FOUND))
      (stx-goal-met (>= (get raised-amount-stx campaign-data) (get target-amount-stx campaign-data)))
      (btc-goal-met (>= (get raised-amount-btc campaign-data) (get target-amount-btc campaign-data)))
      (campaign-successful (or (and (> (get target-amount-stx campaign-data) u0) stx-goal-met)
                               (and (> (get target-amount-btc campaign-data) u0) btc-goal-met)))
    )
    ;; Validate campaign exists
    (asserts! (validate-campaign-exists campaign-id) ERR-CAMPAIGN-NOT-FOUND)
    
    ;; Existing validations
    (asserts! (verify-contract-owner) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (is-eq (get campaign-status campaign-data) CAMPAIGN-STATUS-ACTIVE) ERR-CAMPAIGN-INACTIVE)
    (asserts! (>= stacks-block-height (get campaign-end-block campaign-data)) ERR-MILESTONE-NOT-READY)
    (asserts! (not (get is-finalized campaign-data)) ERR-CAMPAIGN-ALREADY-FINALIZED)
    
    (map-set campaign-registry
      { campaign-id: campaign-id }
      (merge campaign-data {
        campaign-status: (if campaign-successful CAMPAIGN-STATUS-FUNDED CAMPAIGN-STATUS-FAILED),
        is-finalized: true
      })
    )
    (ok campaign-successful)
  )
)

(define-public (process-stacks-refund (campaign-id uint))
  (let
    (
      (campaign-data (unwrap! (map-get? campaign-registry { campaign-id: campaign-id }) ERR-CAMPAIGN-NOT-FOUND))
      (contribution-record (unwrap! (map-get? stx-contributions { campaign-id: campaign-id, contributor-address: tx-sender }) ERR-UNAUTHORIZED-ACCESS))
    )
    ;; Validate campaign exists
    (asserts! (validate-campaign-exists campaign-id) ERR-CAMPAIGN-NOT-FOUND)
    
    ;; Existing validations
    (asserts! (is-eq (get campaign-status campaign-data) CAMPAIGN-STATUS-FAILED) ERR-CAMPAIGN-INACTIVE)
    (asserts! (get is-finalized campaign-data) ERR-CAMPAIGN-NOT-FINALIZED)
    (asserts! (not (get is-refunded contribution-record)) ERR-REFUND-ALREADY-PROCESSED)
    (asserts! (> (get contribution-amount contribution-record) u0) ERR-ZERO-AMOUNT-NOT-ALLOWED)
    (try! (as-contract (stx-transfer? (get contribution-amount contribution-record) tx-sender tx-sender)))
    (map-set stx-contributions
      { campaign-id: campaign-id, contributor-address: tx-sender }
      (merge contribution-record {
        is-refunded: true
      })
    )
    (ok (get contribution-amount contribution-record))
  )
)

(define-public (process-bitcoin-refund (campaign-id uint) (contributor-address principal))
  (let
    (
      (campaign-data (unwrap! (map-get? campaign-registry { campaign-id: campaign-id }) ERR-CAMPAIGN-NOT-FOUND))
      (contribution-record (unwrap! (map-get? btc-contributions { campaign-id: campaign-id, contributor-address: contributor-address }) ERR-UNAUTHORIZED-ACCESS))
    )
    ;; Validate inputs
    (asserts! (validate-campaign-exists campaign-id) ERR-CAMPAIGN-NOT-FOUND)
    (asserts! (validate-principal contributor-address) ERR-INVALID-PRINCIPAL)
    
    ;; Existing validations
    (asserts! (verify-contract-owner) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (is-eq (get campaign-status campaign-data) CAMPAIGN-STATUS-FAILED) ERR-CAMPAIGN-INACTIVE)
    (asserts! (get is-finalized campaign-data) ERR-CAMPAIGN-NOT-FINALIZED)
    (asserts! (get is-verified contribution-record) ERR-BITCOIN-TRANSACTION-INVALID)
    (asserts! (not (get is-refunded contribution-record)) ERR-REFUND-ALREADY-PROCESSED)
    (map-set btc-contributions
      { campaign-id: campaign-id, contributor-address: contributor-address }
      (merge contribution-record {
        is-refunded: true
      })
    )
    (ok (get contribution-amount contribution-record))
  )
)

(define-public (adjust-platform-fee (new-fee-basis-points uint))
  (begin
    (asserts! (verify-contract-owner) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (<= new-fee-basis-points MAX-PLATFORM-FEE-BASIS-POINTS) ERR-INVALID-PERCENTAGE-VALUE)
    (var-set platform-fee-basis-points new-fee-basis-points)
    (ok true)
  )
)

(define-public (update-treasury-address (new-treasury-address principal))
  (begin
    ;; Validate principal input
    (asserts! (validate-principal new-treasury-address) ERR-INVALID-PRINCIPAL)
    
    (asserts! (verify-contract-owner) ERR-UNAUTHORIZED-ACCESS)
    (var-set platform-treasury-address new-treasury-address)
    (ok true)
  )
)

(define-public (configure-campaign-duration-limits (min-duration-blocks uint) (max-duration-blocks uint))
  (begin
    (asserts! (verify-contract-owner) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (> min-duration-blocks u0) ERR-INVALID-DURATION-RANGE)
    (asserts! (> max-duration-blocks min-duration-blocks) ERR-INVALID-DURATION-RANGE)
    (var-set minimum-campaign-duration-blocks min-duration-blocks)
    (var-set maximum-campaign-duration-blocks max-duration-blocks)
    (ok { min-duration: min-duration-blocks, max-duration: max-duration-blocks })
  )
)

(define-read-only (get-campaign-details (campaign-id uint))
  (map-get? campaign-registry { campaign-id: campaign-id })
)

(define-read-only (get-milestone-details (campaign-id uint) (milestone-id uint))
  (map-get? milestone-registry { campaign-id: campaign-id, milestone-id: milestone-id })
)

(define-read-only (get-stacks-contribution-details (campaign-id uint) (contributor-address principal))
  (map-get? stx-contributions { campaign-id: campaign-id, contributor-address: contributor-address })
)

(define-read-only (get-bitcoin-contribution-details (campaign-id uint) (contributor-address principal))
  (map-get? btc-contributions { campaign-id: campaign-id, contributor-address: contributor-address })
)

(define-read-only (get-payout-details (campaign-id uint) (milestone-id uint))
  (map-get? milestone-payout-records { campaign-id: campaign-id, milestone-id: milestone-id })
)

(define-read-only (get-current-bitcoin-price)
  (var-get current-bitcoin-price)
)

(define-read-only (get-historical-bitcoin-price (block-number uint))
  (map-get? bitcoin-price-history { recorded-at-block: block-number })
)

(define-read-only (get-platform-fee-rate)
  (var-get platform-fee-basis-points)
)

(define-read-only (get-treasury-address)
  (var-get platform-treasury-address)
)

(define-read-only (get-campaign-duration-constraints)
  { min-duration: (var-get minimum-campaign-duration-blocks), max-duration: (var-get maximum-campaign-duration-blocks) }
)

(define-read-only (check-campaign-active (campaign-id uint))
  (match (map-get? campaign-registry { campaign-id: campaign-id })
    campaign-data (is-eq (get campaign-status campaign-data) CAMPAIGN-STATUS-ACTIVE)
    false
  )
)

(define-read-only (check-campaign-funded (campaign-id uint))
  (match (map-get? campaign-registry { campaign-id: campaign-id })
    campaign-data (or (is-eq (get campaign-status campaign-data) CAMPAIGN-STATUS-FUNDED) (is-eq (get campaign-status campaign-data) CAMPAIGN-STATUS-COMPLETED))
    false
  )
)

(define-read-only (check-campaign-completed (campaign-id uint))
  (match (map-get? campaign-registry { campaign-id: campaign-id })
    campaign-data (is-eq (get campaign-status campaign-data) CAMPAIGN-STATUS-COMPLETED)
    false
  )
)

(define-read-only (check-campaign-failed (campaign-id uint))
  (match (map-get? campaign-registry { campaign-id: campaign-id })
    campaign-data (is-eq (get campaign-status campaign-data) CAMPAIGN-STATUS-FAILED)
    false
  )
)

(define-read-only (check-campaign-finalized (campaign-id uint))
  (match (map-get? campaign-registry { campaign-id: campaign-id })
    campaign-data (get is-finalized campaign-data)
    false
  )
)

(define-read-only (get-total-campaigns-count)
  (var-get next-campaign-id)
)

(define-read-only (check-bitcoin-transaction-used (bitcoin-tx-id (buff 32)))
  (match (map-get? bitcoin-transaction-ledger { transaction-id: bitcoin-tx-id })
    transaction-info (get is-used transaction-info)
    false
  )
)

(define-read-only (get-stacks-raised-amount (campaign-id uint))
  (match (map-get? campaign-registry { campaign-id: campaign-id })
    campaign-data (get raised-amount-stx campaign-data)
    u0
  )
)

(define-read-only (get-bitcoin-raised-amount (campaign-id uint))
  (match (map-get? campaign-registry { campaign-id: campaign-id })
    campaign-data (get raised-amount-btc campaign-data)
    u0
  )
)

(define-read-only (calculate-campaign-progress (campaign-id uint))
  (match (map-get? campaign-registry { campaign-id: campaign-id })
    campaign-data (let
                     (
                       (stx-target (get target-amount-stx campaign-data))
                       (btc-target (get target-amount-btc campaign-data))
                       (stx-raised (get raised-amount-stx campaign-data))
                       (btc-raised (get raised-amount-btc campaign-data))
                       (btc-exchange-rate (var-get current-bitcoin-price))
                     )
                     (if (and (is-eq stx-target u0) (is-eq btc-target u0))
                       u0
                       (if (> stx-target u0)
                         (if (> btc-target u0)
                           (let
                             (
                               (btc-equivalent-stx (/ (* btc-raised btc-exchange-rate) BITCOIN-PRICE-PRECISION))
                               (btc-target-in-stx (/ (* btc-target btc-exchange-rate) BITCOIN-PRICE-PRECISION))
                               (total-raised (+ stx-raised btc-equivalent-stx))
                               (total-target (+ stx-target btc-target-in-stx))
                             )
                             (/ (* total-raised BASIS-POINTS-MULTIPLIER) total-target)
                           )
                           (/ (* stx-raised BASIS-POINTS-MULTIPLIER) stx-target)
                         )
                         (/ (* btc-raised BASIS-POINTS-MULTIPLIER) btc-target)
                       )
                     )
                   )
    u0
  )
)