# StageMint

StageMint is a Clarity smart contract deployed on the Stacks blockchain that coordinates performance bookings, residency picks, and artistic collaboration matchmaking via on-chain consensus. It brings together artists, venue owners, and a decentralized governance layer (DAO) to manage the full lifecycle of live arts engagements — from booking a show to funding a multi-week residency — with transparent, trustless settlement in STX.

---

## Table of Contents

- [Features](#features)
- [Architecture Overview](#architecture-overview)
- [Constants and Status Codes](#constants-and-status-codes)
- [Contract Functions](#contract-functions)
  - [Artist Management](#artist-management)
  - [Venue Management](#venue-management)
  - [Performance Bookings](#performance-bookings)
  - [Residency Proposals](#residency-proposals)
  - [Collaboration Matchmaking](#collaboration-matchmaking)
  - [DAO Membership](#dao-membership)
  - [Treasury](#treasury)
  - [Read-Only Queries](#read-only-queries)
- [Error Codes](#error-codes)
- [Installation](#installation)
- [Testing](#testing)
- [Deployment](#deployment)
- [Security Considerations](#security-considerations)
- [License](#license)

---

## Features

- **Artist Registry** — Artists self-register with a display name, genre, and an on-chain reputation score that grows over time.
- **Venue Registry** — Venue owners register spaces with name, capacity, and location metadata.
- **Performance Bookings** — Artists request bookings at registered venues, depositing the artist fee plus a 2.5% platform fee up front. Venue owners approve, reject, or complete bookings; artists may cancel pending bookings and receive a refund.
- **Residency Proposals with DAO Voting** — DAO members propose funded residencies for artists. Other members cast weighted votes within a configurable deadline. A 51% supermajority of weighted votes is required to pass. The contract owner executes passed proposals, disbursing the stipend from the treasury.
- **Collaboration Matchmaking** — Registered artists open collaboration requests by discipline. Other artists express interest with a message; the requester selects a collaborator on-chain. Both parties receive a reputation bonus upon matching.
- **DAO Governance** — The contract owner manages membership and voting weights. Members participate in residency governance.
- **Treasury Management** — Platform fees (2.5% of every booking fee) accrue in the contract treasury. The contract owner can withdraw funds; anyone can make a direct contribution.
- **On-Chain Reputation** — Completing a booking awards +10 reputation to the artist. Winning a residency awards +25. Completing a collaboration match awards +5 to both parties.

---

## Architecture Overview

```
┌─────────────────────────────────────────────┐
│                  StageMint                  │
│                                             │
│  Artist Registry   Venue Registry           │
│        │                 │                  │
│        └────────┬────────┘                  │
│                 │                           │
│         Performance Bookings                │
│           (escrow + fees)                   │
│                 │                           │
│         ┌───────┴────────┐                  │
│         │                │                  │
│  Residency Proposals  Collab Requests       │
│  (DAO voting, stipend) (matchmaking)        │
│                                             │
│         Treasury  (platform fees)           │
└─────────────────────────────────────────────┘
```

The contract holds STX in escrow during the booking lifecycle and disburses funds according to the outcome (approval, rejection, cancellation, or residency execution). All state transitions are enforced by status checks; invalid transitions return explicit error codes.

---

## Constants and Status Codes

### Booking Statuses

| Constant          | Value | Meaning                                  |
|-------------------|-------|------------------------------------------|
| STATUS-PENDING    | 0     | Booking requested, awaiting venue action |
| STATUS-APPROVED   | 1     | Venue approved; fee released to owner    |
| STATUS-REJECTED   | 2     | Venue rejected; fee refunded to artist   |
| STATUS-CANCELLED  | 3     | Artist cancelled; fee refunded           |
| STATUS-COMPLETED  | 4     | Event confirmed complete by venue        |

### Residency Proposal Statuses

| Constant       | Value | Meaning                              |
|----------------|-------|--------------------------------------|
| PROP-ACTIVE    | 0     | Voting window open                   |
| PROP-PASSED    | 1     | Quorum met; awaiting execution       |
| PROP-FAILED    | 2     | Did not meet quorum                  |
| PROP-EXECUTED  | 3     | Stipend disbursed to artist          |

### Collaboration Request Statuses

| Constant       | Value | Meaning                              |
|----------------|-------|--------------------------------------|
| COLLAB-OPEN    | 0     | Accepting expressions of interest   |
| COLLAB-MATCHED | 1     | Collaborator selected                |
| COLLAB-CLOSED  | 2     | Closed without selection             |

### Governance Parameters

| Parameter          | Value | Description                          |
|--------------------|-------|--------------------------------------|
| QUORUM-NUMERATOR   | 51    | Minimum yes-vote percentage required |
| QUORUM-DENOMINATOR | 100   | Denominator for quorum calculation   |
| PLATFORM-FEE-BPS   | 250   | Platform fee in basis points (2.5%)  |

---

## Contract Functions

### Artist Management

---

#### `register-artist`

```clarity
(register-artist (display-name (string-ascii 64)) (genre (string-ascii 32)))
```

Registers the calling principal as a new artist. The artist is assigned a starting reputation of 100 and marked active. A non-empty display name is required.

**Parameters**

| Name         | Type               | Description                  |
|--------------|--------------------|------------------------------|
| display-name | string-ascii 64    | Public name for the artist   |
| genre        | string-ascii 32    | Musical or artistic genre    |

**Returns** `(ok true)` on success.

**Errors** `ERR-ALREADY-EXISTS` if already registered. `ERR-INVALID-PARAM` if display name is empty.

---

#### `update-artist-profile`

```clarity
(update-artist-profile (display-name (string-ascii 64)) (genre (string-ascii 32)))
```

Updates the calling artist's display name and genre. The artist must be active.

**Parameters**

| Name         | Type               | Description               |
|--------------|--------------------|---------------------------|
| display-name | string-ascii 64    | New display name          |
| genre        | string-ascii 32    | New genre                 |

**Returns** `(ok true)` on success.

**Errors** `ERR-NOT-FOUND` if not registered. `ERR-WRONG-STATUS` if deactivated.

---

#### `deactivate-artist`

```clarity
(deactivate-artist)
```

Soft-deletes the calling artist's profile. The record is retained but marked inactive. Inactive artists cannot create bookings or collaboration requests.

**Returns** `(ok true)` on success.

**Errors** `ERR-NOT-FOUND` if not registered.

---

### Venue Management

---

#### `register-venue`

```clarity
(register-venue (name (string-ascii 64)) (capacity uint) (location (string-ascii 128)))
```

Registers a new venue owned by the caller. Returns the auto-incremented venue ID.

**Parameters**

| Name     | Type                | Description                    |
|----------|---------------------|--------------------------------|
| name     | string-ascii 64     | Venue display name             |
| capacity | uint                | Maximum audience capacity      |
| location | string-ascii 128    | Physical or descriptive address|

**Returns** `(ok uint)` — the assigned venue ID.

**Errors** `ERR-INVALID-PARAM` if name is empty or capacity is zero.

---

#### `deactivate-venue`

```clarity
(deactivate-venue (venue-id uint))
```

Soft-deletes the specified venue. Only the venue owner may call this. Inactive venues cannot accept new bookings.

**Parameters**

| Name     | Type | Description               |
|----------|------|---------------------------|
| venue-id | uint | ID of the venue to remove |

**Returns** `(ok true)` on success.

**Errors** `ERR-NOT-FOUND` if venue does not exist. `ERR-NOT-AUTHORIZED` if caller is not the venue owner.

---

### Performance Bookings

---

#### `request-booking`

```clarity
(request-booking
  (venue-id    uint)
  (event-name  (string-ascii 64))
  (event-block uint)
  (fee-ustx    uint)
  (notes       (string-ascii 256)))
```

Opens a booking request and pulls `fee-ustx + platform-fee` from the calling artist into the contract. The platform fee (2.5% of `fee-ustx`) is immediately credited to the treasury. Returns the new booking ID.

**Parameters**

| Name        | Type              | Description                                         |
|-------------|-------------------|-----------------------------------------------------|
| venue-id    | uint              | Target venue                                        |
| event-name  | string-ascii 64   | Title of the performance event                      |
| event-block | uint              | Stacks block height at which the event will occur   |
| fee-ustx    | uint              | Artist fee in micro-STX (must be greater than zero) |
| notes       | string-ascii 256  | Optional notes for the venue                        |

**Returns** `(ok uint)` — the assigned booking ID.

**Errors** `ERR-NOT-FOUND` if artist is not registered or venue does not exist. `ERR-WRONG-STATUS` if venue is inactive. `ERR-INVALID-PARAM` if event block is not in the future or fee is zero. `ERR-INSUFFICIENT-FUNDS` if the artist does not hold sufficient STX.

---

#### `approve-booking`

```clarity
(approve-booking (booking-id uint))
```

Venue owner approves a pending booking. The artist fee (excluding the already-credited platform fee) is transferred from the contract to the venue owner.

**Parameters**

| Name       | Type | Description             |
|------------|------|-------------------------|
| booking-id | uint | ID of the booking       |

**Returns** `(ok true)` on success.

**Errors** `ERR-NOT-FOUND` if booking or venue does not exist. `ERR-NOT-AUTHORIZED` if caller is not the venue owner. `ERR-WRONG-STATUS` if booking is not pending.

---

#### `reject-booking`

```clarity
(reject-booking (booking-id uint))
```

Venue owner rejects a pending booking. The artist fee is refunded to the artist. The platform fee remains in the treasury.

**Parameters**

| Name       | Type | Description         |
|------------|------|---------------------|
| booking-id | uint | ID of the booking   |

**Returns** `(ok true)` on success.

**Errors** `ERR-NOT-FOUND`, `ERR-NOT-AUTHORIZED`, `ERR-WRONG-STATUS` as above.

---

#### `cancel-booking`

```clarity
(cancel-booking (booking-id uint))
```

The booking's artist cancels their own pending booking. The artist fee is refunded; the platform fee is retained by the treasury.

**Parameters**

| Name       | Type | Description         |
|------------|------|---------------------|
| booking-id | uint | ID of the booking   |

**Returns** `(ok true)` on success.

**Errors** `ERR-NOT-FOUND` if booking does not exist. `ERR-NOT-AUTHORIZED` if caller is not the booking's artist. `ERR-WRONG-STATUS` if booking is not pending.

---

#### `complete-booking`

```clarity
(complete-booking (booking-id uint))
```

Venue owner confirms the approved booking has been fulfilled. The booking moves to `STATUS-COMPLETED` and the artist receives a +10 reputation increase.

**Parameters**

| Name       | Type | Description         |
|------------|------|---------------------|
| booking-id | uint | ID of the booking   |

**Returns** `(ok true)` on success.

**Errors** `ERR-NOT-FOUND`, `ERR-NOT-AUTHORIZED`, `ERR-WRONG-STATUS` (must be approved, not pending or already completed).

---

### Residency Proposals

---

#### `propose-residency`

```clarity
(propose-residency
  (artist          principal)
  (venue-id        uint)
  (title           (string-ascii 64))
  (description     (string-ascii 256))
  (duration-blocks uint)
  (stipend-ustx    uint)
  (voting-blocks   uint))
```

Any DAO member can propose a funded residency for a registered artist at a registered venue. A voting deadline is computed as `stacks-block-height + voting-blocks`. Returns the new proposal ID.

**Parameters**

| Name            | Type              | Description                                           |
|-----------------|-------------------|-------------------------------------------------------|
| artist          | principal         | Artist to receive the residency                       |
| venue-id        | uint              | Venue where the residency will take place             |
| title           | string-ascii 64   | Short title for the proposal                          |
| description     | string-ascii 256  | Detailed description of the residency                 |
| duration-blocks | uint              | Length of residency in Stacks blocks                  |
| stipend-ustx    | uint              | Stipend amount in micro-STX to disburse if passed     |
| voting-blocks   | uint              | Number of blocks the voting window stays open         |

**Returns** `(ok uint)` — the assigned proposal ID.

**Errors** `ERR-NOT-MEMBER` if caller is not a DAO member. `ERR-NOT-FOUND` if artist or venue is not registered. `ERR-INVALID-PARAM` if duration or voting blocks are zero.

---

#### `vote-on-residency`

```clarity
(vote-on-residency (proposal-id uint) (vote bool))
```

A DAO member casts a vote on an active residency proposal. Votes are weighted by the member's `voting-weight`. Each member may vote at most once per proposal.

**Parameters**

| Name        | Type | Description                      |
|-------------|------|----------------------------------|
| proposal-id | uint | ID of the residency proposal     |
| vote        | bool | `true` for yes, `false` for no   |

**Returns** `(ok true)` on success.

**Errors** `ERR-NOT-FOUND` if proposal does not exist. `ERR-NOT-MEMBER` if caller is not a DAO member. `ERR-WRONG-STATUS` if proposal is not active. `ERR-DEADLINE-PASSED` if voting window has closed. `ERR-ALREADY-VOTED` if the member has already voted.

---

#### `finalize-residency`

```clarity
(finalize-residency (proposal-id uint))
```

Settles an active proposal once its voting deadline has passed. Computes the outcome using the 51% weighted quorum rule and updates the proposal status to either `PROP-PASSED` or `PROP-FAILED`. Anyone may call this function.

**Parameters**

| Name        | Type | Description                    |
|-------------|------|--------------------------------|
| proposal-id | uint | ID of the residency proposal   |

**Returns** `(ok uint)` — the resulting status value (`1` for passed, `2` for failed).

**Errors** `ERR-NOT-FOUND` if proposal does not exist. `ERR-WRONG-STATUS` if not active. `ERR-DEADLINE-NOT-PASSED` if the voting window is still open.

---

#### `execute-residency`

```clarity
(execute-residency (proposal-id uint))
```

Contract owner executes a passed residency proposal, transferring the stipend from the treasury to the artist. The artist also receives a +25 reputation bonus. The proposal moves to `PROP-EXECUTED`.

**Parameters**

| Name        | Type | Description                    |
|-------------|------|--------------------------------|
| proposal-id | uint | ID of the residency proposal   |

**Returns** `(ok true)` on success.

**Errors** `ERR-NOT-AUTHORIZED` if caller is not the contract owner. `ERR-NOT-FOUND` if proposal does not exist. `ERR-WRONG-STATUS` if proposal has not passed. `ERR-INSUFFICIENT-FUNDS` if the treasury balance is below the stipend amount.

---

### Collaboration Matchmaking

---

#### `open-collab-request`

```clarity
(open-collab-request
  (discipline    (string-ascii 32))
  (description   (string-ascii 256))
  (budget-ustx   uint)
  (expire-blocks uint))
```

A registered artist opens a collaboration request for a specific discipline. The request expires at `stacks-block-height + expire-blocks`. Returns the new collaboration ID.

**Parameters**

| Name          | Type              | Description                                          |
|---------------|-------------------|------------------------------------------------------|
| discipline    | string-ascii 32   | Type of collaborator sought (e.g., "visual-art")     |
| description   | string-ascii 256  | Description of the project and collaboration needs   |
| budget-ustx   | uint              | Indicative budget in micro-STX                       |
| expire-blocks | uint              | Number of blocks until the request expires           |

**Returns** `(ok uint)` — the assigned collaboration ID.

**Errors** `ERR-NOT-FOUND` if caller is not a registered artist. `ERR-INVALID-PARAM` if discipline is empty or expire-blocks is zero.

---

#### `express-interest`

```clarity
(express-interest (collab-id uint) (message (string-ascii 128)))
```

A registered artist expresses interest in an open collaboration request. The requester cannot express interest in their own request. Each artist may submit interest only once per request.

**Parameters**

| Name      | Type              | Description                                      |
|-----------|-------------------|--------------------------------------------------|
| collab-id | uint              | ID of the collaboration request                  |
| message   | string-ascii 128  | Short message explaining the artist's interest   |

**Returns** `(ok true)` on success.

**Errors** `ERR-NOT-FOUND` if request or artist is not found. `ERR-SELF-MATCH` if the requester tries to apply to their own request. `ERR-MATCH-CLOSED` if the request is no longer open. `ERR-DEADLINE-PASSED` if the expiry block has been reached. `ERR-ALREADY-EXISTS` if the artist has already expressed interest.

---

#### `select-collaborator`

```clarity
(select-collaborator (collab-id uint) (collaborator principal))
```

The requester selects one of the artists who expressed interest as the collaborator. The request status moves to `COLLAB-MATCHED`. Both the requester and the selected collaborator receive a +5 reputation bonus.

**Parameters**

| Name         | Type      | Description                         |
|--------------|-----------|-------------------------------------|
| collab-id    | uint      | ID of the collaboration request     |
| collaborator | principal | Principal of the selected artist    |

**Returns** `(ok true)` on success.

**Errors** `ERR-NOT-AUTHORIZED` if caller is not the requester. `ERR-MATCH-CLOSED` if already matched or closed. `ERR-NOT-FOUND` if the specified collaborator has not expressed interest.

---

#### `close-collab-request`

```clarity
(close-collab-request (collab-id uint))
```

The requester manually closes an open collaboration request without selecting anyone. The status moves to `COLLAB-CLOSED`.

**Parameters**

| Name      | Type | Description                         |
|-----------|------|-------------------------------------|
| collab-id | uint | ID of the collaboration request     |

**Returns** `(ok true)` on success.

**Errors** `ERR-NOT-AUTHORIZED` if caller is not the requester. `ERR-MATCH-CLOSED` if the request is already matched or closed.

---

### DAO Membership

---

#### `add-dao-member`

```clarity
(add-dao-member (member principal) (voting-weight uint))
```

Contract owner adds a new DAO member with a specified voting weight. Voting weight determines how much influence the member has during residency proposal votes.

**Parameters**

| Name          | Type      | Description                          |
|---------------|-----------|--------------------------------------|
| member        | principal | Principal to add as a DAO member     |
| voting-weight | uint      | Relative voting weight (must be > 0) |

**Returns** `(ok true)` on success.

**Errors** `ERR-NOT-AUTHORIZED`, `ERR-ALREADY-EXISTS` if already a member, `ERR-INVALID-PARAM` if weight is zero.

---

#### `remove-dao-member`

```clarity
(remove-dao-member (member principal))
```

Contract owner removes a DAO member. The member record is deleted and the DAO member count decrements.

**Parameters**

| Name   | Type      | Description                       |
|--------|-----------|-----------------------------------|
| member | principal | Principal of the member to remove |

**Returns** `(ok true)` on success.

**Errors** `ERR-NOT-AUTHORIZED`, `ERR-NOT-MEMBER` if the principal is not a member.

---

#### `update-voting-weight`

```clarity
(update-voting-weight (member principal) (new-weight uint))
```

Contract owner updates a DAO member's voting weight.

**Parameters**

| Name       | Type      | Description                         |
|------------|-----------|-------------------------------------|
| member     | principal | Target member                       |
| new-weight | uint      | New voting weight (must be > 0)     |

**Returns** `(ok true)` on success.

**Errors** `ERR-NOT-AUTHORIZED`, `ERR-NOT-MEMBER`, `ERR-INVALID-PARAM` if weight is zero.

---

### Treasury

---

#### `withdraw-treasury`

```clarity
(withdraw-treasury (amount uint) (recipient principal))
```

Contract owner withdraws accumulated platform fees to a specified recipient.

**Parameters**

| Name      | Type      | Description                               |
|-----------|-----------|-------------------------------------------|
| amount    | uint      | Amount in micro-STX to withdraw           |
| recipient | principal | Destination principal for the withdrawal  |

**Returns** `(ok true)` on success.

**Errors** `ERR-NOT-AUTHORIZED`, `ERR-INSUFFICIENT-FUNDS` if withdrawal exceeds balance.

---

#### `fund-treasury`

```clarity
(fund-treasury (amount uint))
```

Anyone can contribute STX directly to the treasury. This is the primary mechanism for pre-funding residency stipends before proposals pass.

**Parameters**

| Name   | Type | Description                          |
|--------|------|--------------------------------------|
| amount | uint | Amount in micro-STX to contribute    |

**Returns** `(ok true)` on success.

**Errors** `ERR-INVALID-PARAM` if amount is zero.

---

### Read-Only Queries

| Function                                                     | Returns                                              |
|--------------------------------------------------------------|------------------------------------------------------|
| `(get-artist (who principal))`                               | Artist record or `none`                              |
| `(get-venue (venue-id uint))`                                | Venue record or `none`                               |
| `(get-booking (booking-id uint))`                            | Booking record or `none`                             |
| `(get-residency-proposal (proposal-id uint))`                | Proposal record or `none`                            |
| `(get-residency-vote (proposal-id uint) (voter principal))`  | Vote record or `none`                                |
| `(get-collab-request (collab-id uint))`                      | Collaboration request record or `none`               |
| `(get-collab-interest (collab-id uint) (candidate principal))` | Interest record or `none`                          |
| `(get-dao-member (member principal))`                        | DAO member record or `none`                          |
| `(get-treasury-balance)`                                     | Current treasury balance in micro-STX                |
| `(get-dao-member-count)`                                     | Total number of DAO members                          |
| `(get-artist-booking-count (artist principal))`              | Total bookings submitted by an artist                |
| `(get-current-block)`                                        | Current Stacks block height                          |
| `(get-platform-fee-for (amount uint))`                       | Platform fee in micro-STX for a given booking amount |

---

## Error Codes

| Constant               | Code  | Description                                              |
|------------------------|-------|----------------------------------------------------------|
| ERR-NOT-AUTHORIZED     | u100  | Caller lacks permission to perform the action            |
| ERR-NOT-FOUND          | u101  | Referenced resource does not exist                       |
| ERR-ALREADY-EXISTS     | u102  | Resource already exists (duplicate registration or vote) |
| ERR-INVALID-PARAM      | u103  | A parameter failed a validation check                    |
| ERR-INSUFFICIENT-FUNDS | u104  | STX balance is too low for the requested operation       |
| ERR-WRONG-STATUS       | u105  | Resource is not in the required status for this action   |
| ERR-DEADLINE-PASSED    | u106  | The relevant deadline block has already elapsed          |
| ERR-DEADLINE-NOT-PASSED| u107  | Action requires the deadline to have passed first        |
| ERR-ALREADY-VOTED      | u108  | Caller has already cast a vote on this proposal          |
| ERR-NOT-MEMBER         | u109  | Caller is not a registered DAO member                    |
| ERR-QUORUM-NOT-MET     | u110  | Reserved; quorum logic is handled inline during finalize |
| ERR-SELF-MATCH         | u111  | An artist cannot express interest in their own request   |
| ERR-MATCH-CLOSED       | u112  | Collaboration request is no longer open for interest     |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org/) v18 or later (optional, for front-end tooling)
- [Stacks CLI](https://docs.stacks.co/docs/cli) (optional, for mainnet deployment)

### Install Clarinet

**macOS (Homebrew)**

```bash
brew install clarinet
```

**Linux / WSL**

```bash
curl -L https://github.com/hirosystems/clarinet/releases/latest/download/clarinet-linux-x64-glibc.tar.gz | tar -xz
sudo mv clarinet /usr/local/bin
```

**Windows**

Download the latest MSI from the [Clarinet releases page](https://github.com/hirosystems/clarinet/releases).

Verify the installation:

```bash
clarinet --version
```

### Clone the Repository

```bash
git clone https://github.com/your-org/stagemint.git
cd stagemint
```

### Project Structure

```
stagemint/
├── contracts/
│   └── stagemint.clar
├── tests/
│   └── stagemint.test.ts
├── Clarinet.toml
└── README.md
```

### Initialize with Clarinet (if starting from scratch)

```bash
clarinet new stagemint
cd stagemint
clarinet contract new stagemint
```

Copy the contract source into `contracts/stagemint.clar`.

---

## Testing

Clarinet ships with a built-in testing framework. Unit tests are written in TypeScript using the Clarinet SDK.

### Run All Tests

```bash
clarinet test
```

### Run Tests with Coverage

```bash
clarinet test --coverage
```

### Interactive Console

Launch the Clarinet REPL to interact with the contract manually:

```bash
clarinet console
```

Example REPL session:

```clarity
;; Register an artist
(contract-call? .stagemint register-artist "Alice Waverly" "jazz")

;; Register a venue
(contract-call? .stagemint register-venue "The Loft" u300 "123 Main St, Chicago IL")

;; Check the venue
(contract-call? .stagemint get-venue u1)
```

### Check Syntax and Types

```bash
clarinet check
```

---

## Deployment

### Testnet Deployment

1. Configure your Stacks testnet account. Export your mnemonic into the environment or use a `Clarinet.toml` accounts block:

```toml
[accounts.deployer]
mnemonic = "your twenty four word mnemonic phrase here ..."
```

2. Deploy to testnet using the Stacks CLI:

```bash
stx deploy_contract \
  --contract_name stagemint \
  --source_file contracts/stagemint.clar \
  --fee 2000 \
  --network testnet
```

Or deploy through Clarinet's deployment plans:

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

3. Confirm deployment by querying the contract on the [Stacks Explorer (testnet)](https://explorer.stacks.co/?chain=testnet).

### Mainnet Deployment

1. Ensure the deploying account holds sufficient STX to cover the deployment fee (varies with contract size; typically 1–5 STX).

2. Audit the contract thoroughly. Pay specific attention to:
   - Treasury withdrawal authorization (contract owner only).
   - Residency execution path and treasury pre-funding before proposals pass.
   - STX escrow flows in `request-booking`, `approve-booking`, `reject-booking`, and `cancel-booking`.

3. Deploy:

```bash
clarinet deployments generate --mainnet
clarinet deployments apply --mainnet
```

4. After deployment, the deploying principal becomes `CONTRACT-OWNER` and has exclusive rights to manage DAO membership, execute passed residency proposals, and withdraw treasury funds.

### Post-Deployment Setup

After deploying, perform the following initialization steps:

1. **Fund the treasury** so residency stipends can be disbursed when proposals pass:

```clarity
(contract-call? .stagemint fund-treasury u5000000000)
```

2. **Add initial DAO members** to enable residency governance:

```clarity
(contract-call? .stagemint add-dao-member 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ u10)
```

3. **Verify treasury balance**:

```clarity
(contract-call? .stagemint get-treasury-balance)
```

---

## Security Considerations

- **Contract owner privilege**: The deploying wallet controls treasury withdrawals, DAO membership, and residency execution. Use a multisig or hardware wallet for production deployments. There is no owner transfer mechanism in the current implementation.
- **Platform fee retention on rejection and cancellation**: The 2.5% platform fee is non-refundable once a booking is submitted, regardless of outcome. Artists should be clearly informed of this before calling `request-booking`.
- **Treasury pre-funding**: `execute-residency` will fail with `ERR-INSUFFICIENT-FUNDS` if the treasury does not hold enough STX. Ensure the treasury is funded before proposals reach execution.
- **Voting weight centralization**: Voting weights are set by the contract owner. A single member with a high weight can control governance outcomes. Weight distribution should reflect the intended governance model.
- **Block height deadlines**: Stacks block times average approximately 10 minutes. Size `voting-blocks` and `expire-blocks` accordingly (e.g., `u144` for roughly 24 hours).
- **No reentrancy protection**: Clarity's execution model prevents reentrancy by design; cross-contract calls via `as-contract` are safe within the Stacks runtime.
- **Reputation is informational**: The reputation score affects no on-chain access control in the current version. It is a signal for off-chain tooling and future governance extensions.

---

## License

This project is released under the MIT License. See `LICENSE` for details.