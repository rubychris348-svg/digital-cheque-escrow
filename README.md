## Overview

This system provides a trustless alternative to conventional cheques by locking funds in escrow before issuing digital payment instruments. Recipients can verify fund availability before accepting cheques, and payments are guaranteed through smart contract enforcement.

## Core Features

### Escrow-Backed Digital Cheques
- Funds are locked in escrow when a cheque is written
- Payment instruments cannot be created without sufficient balance
- Automatic fund release upon cheque encashment
- Built-in expiration mechanism to prevent indefinite fund locks

### Security & Trust
- Zero risk of insufficient funds
- Cryptographic verification of cheque authenticity
- Tamper-proof payment records
- Principal-based access control

### Payment Management
- Write cheques with automatic escrow locking
- Deposit/encash cheques to receive funds
- Cancel unclaimed cheques to release escrow
- Query cheque status and validity

## How It Works

1. **Writing a Cheque**: The payer creates a digital cheque for a specific recipient and amount. Funds are immediately locked in escrow.

2. **Verification**: The recipient can verify the cheque exists and has funds available before accepting it as payment.

3. **Encashment**: The recipient deposits the cheque, triggering automatic fund transfer from escrow to their account.

4. **Expiration**: Unclaimed cheques expire after a set period, allowing the payer to reclaim escrowed funds.

## Technical Architecture

### Data Structures

- **Escrow Accounts**: Track locked funds per user
- **Cheque Registry**: Maintains all issued cheques with metadata
- **Sequential IDs**: Unique identifier generation for each cheque
- **Status Tracking**: Monitor cheque lifecycle (active, encashed, cancelled, expired)

### Access Controls

- Only cheque writers can cancel their own unclaimed cheques
- Only designated recipients can encash cheques
- Administrative functions for system management

## Use Cases

- **Business Payments**: Replace corporate cheques with verifiable digital equivalents
- **Rental Deposits**: Security deposits with guaranteed fund availability
- **Invoice Settlement**: B2B payments with proof of fund reservation
- **Delayed Payments**: Post-dated payment instruments with escrow backing

## Getting Started

### Prerequisites
- Clarinet CLI installed
- Basic understanding of Clarity smart contracts

### Development Setup

```bash
# Install dependencies
npm install

# Check contract syntax
clarinet check

# Run tests
npm test
```

## Contract Functions

### Write Operations
- `write-cheque`: Create a new escrow-backed cheque
- `encash-cheque`: Claim and receive cheque funds
- `cancel-cheque`: Cancel an unused cheque and release escrow
- `deposit-funds`: Add funds to escrow account
- `withdraw-escrow`: Remove available funds from escrow

### Read Operations
- `get-cheque-details`: Retrieve cheque information
- `get-escrow-balance`: Check escrow account balance
- `verify-cheque-validity`: Confirm cheque can be encashed
- `get-total-cheques-issued`: System-wide cheque count

## Security Considerations

- Funds cannot be double-spent once locked in escrow
- Recipients verified through principal matching
- Expired cheques prevent indefinite fund locking
- Status checks prevent duplicate encashment

## Future Enhancements

- Partial cheque encashment
- Multi-signature cheques
- Recurring payment schedules
- Integration with external payment rails

## License

MIT License - see LICENSE file for details
