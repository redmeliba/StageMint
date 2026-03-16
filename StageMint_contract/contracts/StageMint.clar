;; StageMint
;; Coordinates performance bookings, residency picks, and artistic
;; collaboration matchmaking via on-chain consensus.

;; ============================================================
;; Constants
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-NOT-FOUND             (err u101))
(define-constant ERR-ALREADY-EXISTS        (err u102))
(define-constant ERR-INVALID-PARAM         (err u103))
(define-constant ERR-INSUFFICIENT-FUNDS    (err u104))
(define-constant ERR-WRONG-STATUS          (err u105))
(define-constant ERR-DEADLINE-PASSED       (err u106))
(define-constant ERR-DEADLINE-NOT-PASSED   (err u107))
(define-constant ERR-ALREADY-VOTED         (err u108))
(define-constant ERR-NOT-MEMBER            (err u109))
(define-constant ERR-QUORUM-NOT-MET        (err u110))
(define-constant ERR-SELF-MATCH            (err u111))
(define-constant ERR-MATCH-CLOSED          (err u112))

;; Status values for bookings
(define-constant STATUS-PENDING     u0)
(define-constant STATUS-APPROVED    u1)
(define-constant STATUS-REJECTED    u2)
(define-constant STATUS-CANCELLED   u3)
(define-constant STATUS-COMPLETED   u4)

;; Residency proposal statuses
(define-constant PROP-ACTIVE        u0)
(define-constant PROP-PASSED        u1)
(define-constant PROP-FAILED        u2)
(define-constant PROP-EXECUTED      u3)

;; Collaboration request statuses
(define-constant COLLAB-OPEN        u0)
(define-constant COLLAB-MATCHED     u1)
(define-constant COLLAB-CLOSED      u2)

;; Governance / quorum settings
(define-constant QUORUM-NUMERATOR   u51)   ;; 51% yes-votes required
(define-constant QUORUM-DENOMINATOR u100)
(define-constant PLATFORM-FEE-BPS   u250)  ;; 2.5% in basis points

;; ============================================================
;; Data vars
;; ============================================================

(define-data-var booking-nonce       uint u0)
(define-data-var residency-nonce     uint u0)
(define-data-var collab-nonce        uint u0)
(define-data-var venue-nonce         uint u0)
(define-data-var dao-member-count    uint u0)
(define-data-var treasury-balance    uint u0)

;; ============================================================
;; Data maps
;; ============================================================

;; --- Artist registry ---
(define-map artists
  { artist: principal }
  {
    display-name:  (string-ascii 64),
    genre:         (string-ascii 32),
    reputation:    uint,
    registered-at: uint,
    active:        bool
  }
)

;; --- Venue registry ---
(define-map venues
  { venue-id: uint }
  {
    owner:    principal,
    name:     (string-ascii 64),
    capacity: uint,
    location: (string-ascii 128),
    active:   bool
  }
)

;; --- Performance Bookings ---
(define-map bookings
  { booking-id: uint }
  {
    artist:      principal,
    venue-id:    uint,
    event-name:  (string-ascii 64),
    event-block: uint,
    fee-ustx:    uint,
    status:      uint,
    created-at:  uint,
    approved-at: uint,
    deposited:   bool,
    notes:       (string-ascii 256)
  }
)

;; Track total bookings per artist
(define-map artist-booking-count
  { artist: principal }
  { count: uint }
)

;; --- Residency Proposals ---
(define-map residency-proposals
  { proposal-id: uint }
  {
    proposer:        principal,
    artist:          principal,
    venue-id:        uint,
    title:           (string-ascii 64),
    description:     (string-ascii 256),
    duration-blocks: uint,
    stipend-ustx:    uint,
    vote-deadline:   uint,
    yes-votes:       uint,
    no-votes:        uint,
    status:          uint
  }
)

;; Prevent double-voting on residency proposals
(define-map residency-votes
  { proposal-id: uint, voter: principal }
  { voted: bool, vote: bool }
)

;; --- Collaboration Matchmaking ---
(define-map collab-requests
  { collab-id: uint }
  {
    requester:   principal,
    discipline:  (string-ascii 32),
    description: (string-ascii 256),
    budget-ustx: uint,
    status:      uint,
    match:       (optional principal),
    created-at:  uint,
    expires-at:  uint
  }
)

;; Candidate interest in a collab request
(define-map collab-interests
  { collab-id: uint, candidate: principal }
  { expressed-at: uint, message: (string-ascii 128) }
)

;; --- DAO Membership ---
(define-map dao-members
  { member: principal }
  { joined-at: uint, voting-weight: uint }
)

;; ============================================================
;; Private helpers
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-dao-member (who principal))
  (is-some (map-get? dao-members { member: who }))
)

(define-private (is-artist-registered (who principal))
  (match (map-get? artists { artist: who })
    rec (get active rec)
    false
  )
)

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount PLATFORM-FEE-BPS) u10000)
)

(define-private (increment-reputation (artist principal) (delta uint))
  (match (map-get? artists { artist: artist })
    rec (map-set artists { artist: artist }
          (merge rec { reputation: (+ (get reputation rec) delta) }))
    false
  )
)

(define-private (get-or-zero-booking-count (artist principal))
  (match (map-get? artist-booking-count { artist: artist })
    rec (get count rec)
    u0
  )
)

;; ============================================================
;; Artist management
;; ============================================================

;; Register a new artist profile.
(define-public (register-artist
    (display-name (string-ascii 64))
    (genre        (string-ascii 32)))
  (begin
    (asserts! (not (is-artist-registered tx-sender)) ERR-ALREADY-EXISTS)
    (asserts! (> (len display-name) u0) ERR-INVALID-PARAM)
    (map-set artists { artist: tx-sender }
      {
        display-name:  display-name,
        genre:         genre,
        reputation:    u100,
        registered-at: stacks-block-height,
        active:        true
      }
    )
    (ok true)
  )
)

;; Update the calling artist's display name and genre.
(define-public (update-artist-profile
    (display-name (string-ascii 64))
    (genre        (string-ascii 32)))
  (let ((rec (unwrap! (map-get? artists { artist: tx-sender }) ERR-NOT-FOUND)))
    (asserts! (get active rec) ERR-WRONG-STATUS)
    (map-set artists { artist: tx-sender }
      (merge rec { display-name: display-name, genre: genre })
    )
    (ok true)
  )
)

;; Soft-delete the calling artist's profile.
(define-public (deactivate-artist)
  (let ((rec (unwrap! (map-get? artists { artist: tx-sender }) ERR-NOT-FOUND)))
    (map-set artists { artist: tx-sender }
      (merge rec { active: false })
    )
    (ok true)
  )
)

;; ============================================================
;; Venue management
;; ============================================================

;; Register a new venue; returns the assigned venue-id.
(define-public (register-venue
    (name     (string-ascii 64))
    (capacity uint)
    (location (string-ascii 128)))
  (let ((vid (+ (var-get venue-nonce) u1)))
    (asserts! (> (len name) u0) ERR-INVALID-PARAM)
    (asserts! (> capacity u0)   ERR-INVALID-PARAM)
    (var-set venue-nonce vid)
    (map-set venues { venue-id: vid }
      {
        owner:    tx-sender,
        name:     name,
        capacity: capacity,
        location: location,
        active:   true
      }
    )
    (ok vid)
  )
)

;; Venue owner soft-deletes their venue.
(define-public (deactivate-venue (venue-id uint))
  (let ((rec (unwrap! (map-get? venues { venue-id: venue-id }) ERR-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get owner rec)) ERR-NOT-AUTHORIZED)
    (map-set venues { venue-id: venue-id }
      (merge rec { active: false })
    )
    (ok true)
  )
)

;; ============================================================
;; Performance Bookings
;; ============================================================

;; Artist requests a booking and deposits the performance fee + platform fee.
(define-public (request-booking
    (venue-id    uint)
    (event-name  (string-ascii 64))
    (event-block uint)
    (fee-ustx    uint)
    (notes       (string-ascii 256)))
  (let (
    (bid          (+ (var-get booking-nonce) u1))
    (venue-rec    (unwrap! (map-get? venues { venue-id: venue-id }) ERR-NOT-FOUND))
    (platform-fee (calculate-platform-fee fee-ustx))
    (total-due    (+ fee-ustx platform-fee))
  )
    (asserts! (is-artist-registered tx-sender)    ERR-NOT-FOUND)
    (asserts! (get active venue-rec)              ERR-WRONG-STATUS)
    (asserts! (> event-block stacks-block-height) ERR-INVALID-PARAM)
    (asserts! (> fee-ustx u0)                     ERR-INVALID-PARAM)
    ;; Pull total (artist fee + platform fee) into the contract
    (try! (stx-transfer? total-due tx-sender (as-contract tx-sender)))
    ;; Platform fee accrues in treasury
    (var-set treasury-balance (+ (var-get treasury-balance) platform-fee))
    (var-set booking-nonce bid)
    (map-set bookings { booking-id: bid }
      {
        artist:      tx-sender,
        venue-id:    venue-id,
        event-name:  event-name,
        event-block: event-block,
        fee-ustx:    fee-ustx,
        status:      STATUS-PENDING,
        created-at:  stacks-block-height,
        approved-at: u0,
        deposited:   true,
        notes:       notes
      }
    )
    (map-set artist-booking-count { artist: tx-sender }
      { count: (+ (get-or-zero-booking-count tx-sender) u1) }
    )
    (ok bid)
  )
)

;; Venue owner approves the booking and receives the artist fee.
(define-public (approve-booking (booking-id uint))
  (let (
    (rec       (unwrap! (map-get? bookings { booking-id: booking-id }) ERR-NOT-FOUND))
    (venue-rec (unwrap! (map-get? venues { venue-id: (get venue-id rec) }) ERR-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender (get owner venue-rec)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status rec) STATUS-PENDING)  ERR-WRONG-STATUS)
    ;; Release fee to venue owner
    (try! (as-contract (stx-transfer? (get fee-ustx rec) tx-sender (get owner venue-rec))))
    (map-set bookings { booking-id: booking-id }
      (merge rec {
        status:      STATUS-APPROVED,
        approved-at: stacks-block-height
      })
    )
    (ok true)
  )
)

;; Venue owner rejects the booking; fee is refunded to the artist.
(define-public (reject-booking (booking-id uint))
  (let (
    (rec       (unwrap! (map-get? bookings { booking-id: booking-id }) ERR-NOT-FOUND))
    (venue-rec (unwrap! (map-get? venues { venue-id: (get venue-id rec) }) ERR-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender (get owner venue-rec)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status rec) STATUS-PENDING)  ERR-WRONG-STATUS)
    ;; Refund artist fee (platform fee stays in treasury)
    (try! (as-contract (stx-transfer? (get fee-ustx rec) tx-sender (get artist rec))))
    (map-set bookings { booking-id: booking-id }
      (merge rec { status: STATUS-REJECTED })
    )
    (ok true)
  )
)

;; Artist cancels a pending booking; receives a refund of the artist fee only.
(define-public (cancel-booking (booking-id uint))
  (let ((rec (unwrap! (map-get? bookings { booking-id: booking-id }) ERR-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get artist rec))      ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status rec) STATUS-PENDING) ERR-WRONG-STATUS)
    (try! (as-contract (stx-transfer? (get fee-ustx rec) tx-sender (get artist rec))))
    (map-set bookings { booking-id: booking-id }
      (merge rec { status: STATUS-CANCELLED })
    )
    (ok true)
  )
)

;; Venue owner confirms the event took place; artist reputation increases.
(define-public (complete-booking (booking-id uint))
  (let (
    (rec       (unwrap! (map-get? bookings { booking-id: booking-id }) ERR-NOT-FOUND))
    (venue-rec (unwrap! (map-get? venues { venue-id: (get venue-id rec) }) ERR-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender (get owner venue-rec))  ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status rec) STATUS-APPROVED) ERR-WRONG-STATUS)
    (map-set bookings { booking-id: booking-id }
      (merge rec { status: STATUS-COMPLETED })
    )
    (increment-reputation (get artist rec) u10)
    (ok true)
  )
)

;; ============================================================
;; Residency Proposals (DAO governance)
;; ============================================================

;; Any DAO member can propose a funded residency for a registered artist.
(define-public (propose-residency
    (artist          principal)
    (venue-id        uint)
    (title           (string-ascii 64))
    (description     (string-ascii 256))
    (duration-blocks uint)
    (stipend-ustx    uint)
    (voting-blocks   uint))
  (let (
    (pid      (+ (var-get residency-nonce) u1))
    (deadline (+ stacks-block-height voting-blocks))
  )
    (asserts! (is-dao-member tx-sender)                                       ERR-NOT-MEMBER)
    (asserts! (is-artist-registered artist)                                   ERR-NOT-FOUND)
    (asserts! (is-some (map-get? venues { venue-id: venue-id }))              ERR-NOT-FOUND)
    (asserts! (> duration-blocks u0)                                          ERR-INVALID-PARAM)
    (asserts! (> voting-blocks u0)                                            ERR-INVALID-PARAM)
    (var-set residency-nonce pid)
    (map-set residency-proposals { proposal-id: pid }
      {
        proposer:        tx-sender,
        artist:          artist,
        venue-id:        venue-id,
        title:           title,
        description:     description,
        duration-blocks: duration-blocks,
        stipend-ustx:    stipend-ustx,
        vote-deadline:   deadline,
        yes-votes:       u0,
        no-votes:        u0,
        status:          PROP-ACTIVE
      }
    )
    (ok pid)
  )
)

;; DAO member casts a weighted vote on a residency proposal.
(define-public (vote-on-residency (proposal-id uint) (vote bool))
  (let (
    (prop       (unwrap! (map-get? residency-proposals { proposal-id: proposal-id }) ERR-NOT-FOUND))
    (member-rec (unwrap! (map-get? dao-members { member: tx-sender }) ERR-NOT-MEMBER))
  )
    (asserts! (is-eq (get status prop) PROP-ACTIVE)                                    ERR-WRONG-STATUS)
    (asserts! (<= stacks-block-height (get vote-deadline prop))                        ERR-DEADLINE-PASSED)
    (asserts! (is-none (map-get? residency-votes { proposal-id: proposal-id, voter: tx-sender }))
              ERR-ALREADY-VOTED)
    (let ((weight (get voting-weight member-rec)))
      (map-set residency-votes
        { proposal-id: proposal-id, voter: tx-sender }
        { voted: true, vote: vote }
      )
      (if vote
        (map-set residency-proposals { proposal-id: proposal-id }
          (merge prop { yes-votes: (+ (get yes-votes prop) weight) })
        )
        (map-set residency-proposals { proposal-id: proposal-id }
          (merge prop { no-votes: (+ (get no-votes prop) weight) })
        )
      )
      (ok true)
    )
  )
)

;; Finalize a residency proposal once its voting deadline has passed.
(define-public (finalize-residency (proposal-id uint))
  (let ((prop (unwrap! (map-get? residency-proposals { proposal-id: proposal-id }) ERR-NOT-FOUND)))
    (asserts! (is-eq (get status prop) PROP-ACTIVE)           ERR-WRONG-STATUS)
    (asserts! (> stacks-block-height (get vote-deadline prop)) ERR-DEADLINE-NOT-PASSED)
    (let (
      (total      (+ (get yes-votes prop) (get no-votes prop)))
      (yes        (get yes-votes prop))
      (new-status
        (if (and
              (> total u0)
              (>= (* yes QUORUM-DENOMINATOR) (* total QUORUM-NUMERATOR))
            )
          PROP-PASSED
          PROP-FAILED
        )
      )
    )
      (map-set residency-proposals { proposal-id: proposal-id }
        (merge prop { status: new-status })
      )
      (ok new-status)
    )
  )
)

;; Contract owner executes a passed residency proposal (disburses stipend).
(define-public (execute-residency (proposal-id uint))
  (let ((prop (unwrap! (map-get? residency-proposals { proposal-id: proposal-id }) ERR-NOT-FOUND)))
    (asserts! (is-contract-owner)                                      ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status prop) PROP-PASSED)                    ERR-WRONG-STATUS)
    (asserts! (>= (var-get treasury-balance) (get stipend-ustx prop))  ERR-INSUFFICIENT-FUNDS)
    (try! (as-contract (stx-transfer? (get stipend-ustx prop) tx-sender (get artist prop))))
    (var-set treasury-balance (- (var-get treasury-balance) (get stipend-ustx prop)))
    (map-set residency-proposals { proposal-id: proposal-id }
      (merge prop { status: PROP-EXECUTED })
    )
    ;; Bonus reputation for winning a residency
    (increment-reputation (get artist prop) u25)
    (ok true)
  )
)

;; ============================================================
;; Collaboration Matchmaking
;; ============================================================

;; Registered artist opens a collaboration request.
(define-public (open-collab-request
    (discipline    (string-ascii 32))
    (description   (string-ascii 256))
    (budget-ustx   uint)
    (expire-blocks uint))
  (let ((cid (+ (var-get collab-nonce) u1)))
    (asserts! (is-artist-registered tx-sender) ERR-NOT-FOUND)
    (asserts! (> (len discipline) u0)          ERR-INVALID-PARAM)
    (asserts! (> expire-blocks u0)             ERR-INVALID-PARAM)
    (var-set collab-nonce cid)
    (map-set collab-requests { collab-id: cid }
      {
        requester:   tx-sender,
        discipline:  discipline,
        description: description,
        budget-ustx: budget-ustx,
        status:      COLLAB-OPEN,
        match:       none,
        created-at:  stacks-block-height,
        expires-at:  (+ stacks-block-height expire-blocks)
      }
    )
    (ok cid)
  )
)

;; Another registered artist expresses interest in a collaboration request.
(define-public (express-interest
    (collab-id uint)
    (message   (string-ascii 128)))
  (let ((req (unwrap! (map-get? collab-requests { collab-id: collab-id }) ERR-NOT-FOUND)))
    (asserts! (is-artist-registered tx-sender)              ERR-NOT-FOUND)
    (asserts! (not (is-eq tx-sender (get requester req)))   ERR-SELF-MATCH)
    (asserts! (is-eq (get status req) COLLAB-OPEN)          ERR-MATCH-CLOSED)
    (asserts! (<= stacks-block-height (get expires-at req)) ERR-DEADLINE-PASSED)
    (asserts!
      (is-none (map-get? collab-interests { collab-id: collab-id, candidate: tx-sender }))
      ERR-ALREADY-EXISTS
    )
    (map-set collab-interests
      { collab-id: collab-id, candidate: tx-sender }
      { expressed-at: stacks-block-height, message: message }
    )
    (ok true)
  )
)

;; Requester selects one of the interested candidates as collaborator.
(define-public (select-collaborator (collab-id uint) (collaborator principal))
  (let ((req (unwrap! (map-get? collab-requests { collab-id: collab-id }) ERR-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get requester req)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status req) COLLAB-OPEN)  ERR-MATCH-CLOSED)
    (asserts!
      (is-some (map-get? collab-interests { collab-id: collab-id, candidate: collaborator }))
      ERR-NOT-FOUND
    )
    (map-set collab-requests { collab-id: collab-id }
      (merge req {
        status: COLLAB-MATCHED,
        match:  (some collaborator)
      })
    )
    ;; Small reputation bump for both parties
    (increment-reputation tx-sender u5)
    (increment-reputation collaborator u5)
    (ok true)
  )
)

;; Requester manually closes an open request without selecting anyone.
(define-public (close-collab-request (collab-id uint))
  (let ((req (unwrap! (map-get? collab-requests { collab-id: collab-id }) ERR-NOT-FOUND)))
    (asserts! (is-eq tx-sender (get requester req)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status req) COLLAB-OPEN)  ERR-MATCH-CLOSED)
    (map-set collab-requests { collab-id: collab-id }
      (merge req { status: COLLAB-CLOSED })
    )
    (ok true)
  )
)

;; ============================================================
;; DAO Membership
;; ============================================================

;; Contract owner admits a new DAO member with a specified voting weight.
(define-public (add-dao-member (member principal) (voting-weight uint))
  (begin
    (asserts! (is-contract-owner)          ERR-NOT-AUTHORIZED)
    (asserts! (not (is-dao-member member)) ERR-ALREADY-EXISTS)
    (asserts! (> voting-weight u0)         ERR-INVALID-PARAM)
    (map-set dao-members { member: member }
      { joined-at: stacks-block-height, voting-weight: voting-weight }
    )
    (var-set dao-member-count (+ (var-get dao-member-count) u1))
    (ok true)
  )
)

;; Contract owner removes a DAO member.
(define-public (remove-dao-member (member principal))
  (begin
    (asserts! (is-contract-owner)    ERR-NOT-AUTHORIZED)
    (asserts! (is-dao-member member) ERR-NOT-MEMBER)
    (map-delete dao-members { member: member })
    (var-set dao-member-count (- (var-get dao-member-count) u1))
    (ok true)
  )
)

;; Contract owner updates a member's voting weight.
(define-public (update-voting-weight (member principal) (new-weight uint))
  (let ((rec (unwrap! (map-get? dao-members { member: member }) ERR-NOT-MEMBER)))
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> new-weight u0)   ERR-INVALID-PARAM)
    (map-set dao-members { member: member }
      (merge rec { voting-weight: new-weight })
    )
    (ok true)
  )
)

;; ============================================================
;; Treasury
;; ============================================================

;; Contract owner withdraws accumulated platform fees to a recipient.
(define-public (withdraw-treasury (amount uint) (recipient principal))
  (begin
    (asserts! (is-contract-owner)                    ERR-NOT-AUTHORIZED)
    (asserts! (<= amount (var-get treasury-balance)) ERR-INSUFFICIENT-FUNDS)
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    (var-set treasury-balance (- (var-get treasury-balance) amount))
    (ok true)
  )
)

;; Anyone can top up the treasury with a direct STX contribution.
(define-public (fund-treasury (amount uint))
  (begin
    (asserts! (> amount u0) ERR-INVALID-PARAM)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) amount))
    (ok true)
  )
)

;; ============================================================
;; Read-only queries
;; ============================================================

(define-read-only (get-artist (who principal))
  (map-get? artists { artist: who })
)

(define-read-only (get-venue (venue-id uint))
  (map-get? venues { venue-id: venue-id })
)

(define-read-only (get-booking (booking-id uint))
  (map-get? bookings { booking-id: booking-id })
)

(define-read-only (get-residency-proposal (proposal-id uint))
  (map-get? residency-proposals { proposal-id: proposal-id })
)

(define-read-only (get-residency-vote (proposal-id uint) (voter principal))
  (map-get? residency-votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-collab-request (collab-id uint))
  (map-get? collab-requests { collab-id: collab-id })
)

(define-read-only (get-collab-interest (collab-id uint) (candidate principal))
  (map-get? collab-interests { collab-id: collab-id, candidate: candidate })
)

(define-read-only (get-dao-member (member principal))
  (map-get? dao-members { member: member })
)

(define-read-only (get-treasury-balance)
  (var-get treasury-balance)
)

(define-read-only (get-dao-member-count)
  (var-get dao-member-count)
)

(define-read-only (get-artist-booking-count (artist principal))
  (get-or-zero-booking-count artist)
)

(define-read-only (get-current-block)
  stacks-block-height
)

(define-read-only (get-platform-fee-for (amount uint))
  (calculate-platform-fee amount)
)
