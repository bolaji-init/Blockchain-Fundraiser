# Dual-Token Crowdfunding Smart Contract

## Overview

A decentralized crowdfunding platform built on the Stacks blockchain that supports both STX and BTC contributions with milestone-based fund releases. The platform enables project creators to receive funding incrementally as they achieve verified milestones while providing contributor protection through refund mechanisms for failed campaigns.

## Features

### Core Functionality

- **Dual Token Support**: Accept contributions in both STX (Stacks) and BTC (Bitcoin)
- **Milestone-Based Releases**: Funds are released incrementally as project milestones are achieved
- **Campaign Management**: Create, manage, and finalize crowdfunding campaigns
- **Contributor Protection**: Automated refund mechanisms for failed campaigns
- **Platform Fee System**: Configurable platform fees with basis points precision
- **Bitcoin Price Tracking**: Historical and current BTC/STX exchange rate tracking

### Campaign Lifecycle

1. **Creation**: Project creators initialize campaigns with funding goals, descriptions, and milestones
2. **Active**: Contributors can pledge STX or BTC during the active campaign period
3. **Funded**: Campaign reaches its funding goal
4. **Milestone Completion**: Funds are released as milestones are verified
5. **Completion/Failure**: Campaign either completes successfully or fails, triggering appropriate actions

## Technical Specifications

### Constants

- Maximum Platform Fee: 10% (1000 basis points)
- Maximum Milestones Per Campaign: 10
- Basis Points Multiplier: 10000 (for percentage calculations)
- Bitcoin Price Precision: 100

### Campaign Statuses

- **active**: Campaign is accepting contributions
- **funded**: Funding goal has been met
- **completed**: All milestones completed successfully
- **failed**: Campaign did not meet funding goal or failed to complete

### Error Codes

| Code | Description |
|------|-------------|
| u100 | Unauthorized access |
| u101 | Campaign already exists |
| u102 | Campaign not found |
| u103 | Invalid amount |
| u104 | Campaign inactive |
| u105 | Campaign deadline passed |
| u106 | Funding goal not met |
| u107 | Milestone not found |
| u108 | Milestone already completed |
| u109 | Milestone not ready |
| u110 | Insufficient balance |
| u111 | Refund already processed |
| u112 | Bitcoin transaction invalid |
| u113 | Campaign not finalized |
| u114 | Invalid milestone data |
| u115 | Zero amount not allowed |
| u116 | Invalid percentage value |
| u117 | Invalid duration range |
| u118 | Invalid milestone count |
| u119 | Milestone verification failed |
| u120 | Campaign already finalized |
| u121 | Bitcoin transaction format invalid |
| u122 | Duplicate bitcoin transaction |
| u123 | Invalid string input |
| u124 | Invalid principal |

## Data Structures

### Campaign Registry

Stores comprehensive campaign information including:
- Project creator and details (title, description, website, image)
- Target amounts for both STX and BTC
- Raised amounts for both tokens
- Campaign start and end blocks
- Status and milestone tracking
- Finalization state

### Milestone Registry

Tracks individual milestone information:
- Milestone title and description
- Payout percentage (in basis points)
- Deadline block
- Completion status and verification details

### Contribution Records

Separate tracking for STX and BTC contributions:
- Contribution amounts
- Block timestamps
- Refund status
- Bitcoin transaction verification (for BTC contributions)

### Payout Records

Tracks fund releases for completed milestones:
- STX and BTC payout amounts
- Claim status
- Claim timestamp

## Public Functions

### Campaign Creation

**create-campaign**
Creates a new crowdfunding campaign with specified parameters and milestones.

Parameters:
- project-title: Campaign title (max 64 characters)
- project-description: Detailed description (max 256 characters)
- project-website: Project website URL (max 128 characters)
- project-image-url: Image URL (max 128 characters)
- target-amount-stx: STX funding goal
- target-amount-btc: BTC funding goal
- campaign-duration-blocks: Campaign duration in blocks
- milestone-list: List of up to 10 milestones with titles, descriptions, payout percentages, and deadlines

### Contributing

**contribute-stacks**
Contribute STX tokens to a campaign.

Parameters:
- campaign-id: Target campaign identifier
- contribution-amount: Amount of STX to contribute

**register-bitcoin-contribution**
Register a Bitcoin contribution (requires oracle verification).

Parameters:
- campaign-id: Target campaign identifier
- btc-amount: Amount of BTC contributed
- bitcoin-tx-id: Bitcoin transaction hash
- contributor-address: Contributor's principal address

### Milestone Management

**verify-milestone-completion**
Mark a milestone as completed (contract owner only).

Parameters:
- campaign-id: Target campaign identifier
- milestone-id: Milestone to verify

**claim-milestone-payout**
Claim funds for a completed milestone (campaign creator only).

Parameters:
- campaign-id: Target campaign identifier
- milestone-id: Completed milestone identifier

### Campaign Finalization

**finalize-campaign**
Finalize a campaign's status based on funding goals and deadlines.

Parameters:
- campaign-id: Campaign to finalize

### Refunds

**process-stacks-refund**
Process STX refund for failed campaigns (automatic for contributors).

Parameters:
- campaign-id: Failed campaign identifier

**process-bitcoin-refund**
Process BTC refund for failed campaigns (contract owner only).

Parameters:
- campaign-id: Failed campaign identifier
- contributor-address: Address to refund

### Platform Configuration

**adjust-platform-fee**
Update the platform fee percentage (contract owner only).

Parameters:
- new-fee-basis-points: New fee in basis points (max 1000)

**update-treasury-address**
Change the platform treasury address (contract owner only).

Parameters:
- new-treasury-address: New treasury principal

**configure-campaign-duration-limits**
Set minimum and maximum campaign duration constraints (contract owner only).

Parameters:
- min-duration-blocks: Minimum campaign duration
- max-duration-blocks: Maximum campaign duration

**update-bitcoin-price**
Update the current BTC/STX exchange rate (contract owner only).

Parameters:
- new-price: New exchange rate with precision multiplier

## Read-Only Functions

### Campaign Queries

- **get-campaign-details**: Retrieve full campaign information
- **get-milestone-details**: Get specific milestone data
- **get-stacks-contribution-details**: View STX contribution record
- **get-bitcoin-contribution-details**: View BTC contribution record
- **get-payout-details**: Check milestone payout information
- **get-total-campaigns-count**: Total number of campaigns created

### Status Checks

- **check-campaign-active**: Verify if campaign is accepting contributions
- **check-campaign-funded**: Check if campaign reached funding goal
- **check-campaign-completed**: Verify campaign completion status
- **check-campaign-failed**: Check if campaign failed
- **check-campaign-finalized**: Verify finalization status

### Financial Queries

- **get-stacks-raised-amount**: Total STX raised for a campaign
- **get-bitcoin-raised-amount**: Total BTC raised for a campaign
- **calculate-campaign-progress**: Progress percentage in basis points
- **get-current-bitcoin-price**: Current BTC/STX exchange rate
- **get-historical-bitcoin-price**: Historical price at specific block
- **get-platform-fee-rate**: Current platform fee percentage
- **get-treasury-address**: Platform treasury address

### Configuration

- **get-campaign-duration-constraints**: Min/max campaign duration settings

### Transaction Verification

- **check-bitcoin-transaction-used**: Verify if BTC transaction already recorded

## Security Features

### Access Control

- Contract owner has exclusive access to administrative functions
- Campaign creators can only manage their own campaigns
- Contributors can only process their own refunds

### Input Validation

- All string inputs validated for non-empty values
- Principal addresses validated against contract address
- Bitcoin transaction IDs verified for validity
- Percentage values constrained to valid ranges (0-10000 basis points)
- Campaign durations must fall within configured limits

### Transaction Protection

- Bitcoin transactions tracked to prevent duplicate contributions
- Refunds can only be processed once per contributor
- Milestone percentages must total exactly 100%
- Amount validations prevent zero-value transactions

## Integration Guidelines

### For Project Creators

1. Prepare comprehensive project documentation
2. Define clear, achievable milestones
3. Set realistic funding goals
4. Plan milestone payout percentages strategically
5. Provide regular project updates

### For Contributors

1. Review campaign details thoroughly
2. Verify project creator reputation
3. Understand milestone structure
4. Monitor campaign progress
5. Track refund eligibility for failed campaigns

### For Integrators

1. Implement web3 wallet integration
2. Build UI for campaign browsing and filtering
3. Display real-time campaign progress
4. Show milestone completion status
5. Provide transaction history views
6. Implement notification system for campaign events