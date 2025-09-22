# MultisigBridge

MultisigBridge is a cross-chain AMM (Automated Market Maker) liquidity pool with multi-signature Bitcoin custody built on the Stacks blockchain using Clarity smart contracts.

## Overview

MultisigBridge combines decentralized exchange functionality with secure cross-chain asset management. The protocol enables users to provide liquidity, swap tokens, and bridge assets across different blockchains while maintaining security through multi-signature validation schemes.

## Features

### AMM Liquidity Pool
- **Liquidity Provision**: Create and manage liquidity pools for token pairs
- **Dynamic Pricing**: Automated price discovery based on constant product formula (x * y = k)
- **LP Token System**: Fungible tokens representing liquidity provider shares
- **Fee Collection**: Configurable trading fees (default 0.3%) distributed to liquidity providers

### Multi-Signature Bridge
- **Cross-Chain Transfers**: Initiate transfers to external blockchain networks
- **Multi-Signature Security**: Requires 3 out of 5 authorized signers for transaction execution
- **Transaction Tracking**: Complete audit trail of bridge operations
- **Pause Mechanism**: Emergency stop functionality for enhanced security

### Security Features
- **Authorized Signers**: Permissioned multi-signature scheme
- **Slippage Protection**: Configurable slippage tolerance for trades
- **Bridge Pause**: Admin ability to halt bridge operations
- **Signature Verification**: Cryptographic validation of cross-chain transactions

## Technical Specifications

- **Blockchain**: Stacks
- **Language**: Clarity v2
- **Epoch**: 2.5
- **Token Standard**: SIP-010 (Stacks Improvement Proposal 010)
- **Signature Threshold**: 3/5 multi-signature requirement
- **Maximum Slippage**: 5% (500 basis points)
- **Default Fee Rate**: 0.3% (30 basis points)
- **Minimum Liquidity**: 1,000 units

## Installation

### Prerequisites
- [Clarinet](https://github.com/hirosystems/clarinet) v2.0+
- Node.js v18+
- npm or yarn

### Setup

1. Clone the repository:
```bash
git clone <repository-url>
cd MultisigBridge
```

2. Navigate to the contract directory:
```bash
cd MultisigBridge_contract
```

3. Install dependencies:
```bash
npm install
```

4. Run tests:
```bash
npm test
```

5. Deploy to testnet:
```bash
clarinet integrate
```

## Usage Examples

### Creating a Liquidity Pool

```clarity
;; Create a new STX/USDC liquidity pool
(contract-call? .MultisigBridge create-pool
  .stx-token
  .usdc-token
  u1000000  ;; 1 STX (in microSTX)
  u1000000  ;; 1000 USDC (in micro-units)
)
```

### Adding Liquidity

```clarity
;; Add liquidity to an existing pool
(contract-call? .MultisigBridge add-liquidity
  .stx-token
  .usdc-token
  u500000   ;; 0.5 STX
  u500000   ;; 500 USDC
  u0        ;; Minimum LP tokens (0 for no slippage protection)
)
```

### Token Swapping

```clarity
;; Swap 100 USDC for STX
(contract-call? .MultisigBridge swap
  .usdc-token    ;; Token in
  .stx-token     ;; Token out
  u100000000     ;; Amount in (100 USDC)
  u90000000      ;; Minimum amount out (with slippage protection)
)
```

### Bridge Transfer

```clarity
;; Initiate a cross-chain transfer
(contract-call? .MultisigBridge initiate-bridge-transfer
  0x1234567890abcdef...  ;; Transaction ID
  u1000000              ;; Amount to bridge
  .bitcoin-token        ;; Token contract
  "bitcoin"             ;; Destination chain
  "bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh"  ;; Recipient address
)
```

## Contract Functions Documentation

### Public Functions

#### Pool Management
- `create-pool(token-a, token-b, amount-a, amount-b)` - Initialize a new liquidity pool
- `add-liquidity(token-a, token-b, amount-a, amount-b, min-lp-tokens)` - Add liquidity to existing pool
- `remove-liquidity(token-a, token-b, lp-tokens, min-amount-a, min-amount-b)` - Remove liquidity from pool
- `swap(token-in, token-out, amount-in, min-amount-out)` - Execute token swap

#### Bridge Operations
- `initiate-bridge-transfer(tx-id, amount, token, destination-chain, recipient)` - Start cross-chain transfer
- `sign-bridge-transaction(tx-id, signature)` - Sign bridge transaction (authorized signers only)
- `execute-bridge-transaction(tx-id)` - Execute bridge transfer when threshold met

#### Administrative Functions
- `add-authorized-signer(signer)` - Add new authorized signer (owner only)
- `remove-authorized-signer(signer)` - Remove authorized signer (owner only)
- `pause-bridge()` - Pause bridge operations (owner only)
- `unpause-bridge()` - Resume bridge operations (owner only)
- `set-fee-rate(new-fee-rate)` - Update trading fee rate (owner only)

### Read-Only Functions

- `get-pool-info(token-a, token-b)` - Retrieve pool information
- `get-user-lp-balance(user, token-a, token-b)` - Get user's LP token balance
- `get-bridge-transaction(tx-id)` - Get bridge transaction details
- `is-authorized-signer(signer)` - Check if address is authorized signer
- `get-total-lp-supply()` - Get total LP tokens in circulation
- `is-bridge-paused()` - Check if bridge is paused
- `get-fee-rate()` - Get current trading fee rate

## Deployment Guide

### Testnet Deployment

1. Configure testnet settings in `settings/Testnet.toml`
2. Deploy using Clarinet:
```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

### Mainnet Deployment

1. Configure mainnet settings in `settings/Mainnet.toml`
2. Deploy with proper security measures:
```bash
clarinet deployments generate --mainnet
clarinet deployments apply --mainnet
```

### Post-Deployment Setup

1. **Initialize Authorized Signers**:
```clarity
;; Add initial signers (minimum 5 for 3/5 threshold)
(contract-call? .MultisigBridge add-authorized-signer 'SP1234...)
(contract-call? .MultisigBridge add-authorized-signer 'SP5678...)
;; ... add remaining signers
```

2. **Set Fee Rate** (if different from default):
```clarity
(contract-call? .MultisigBridge set-fee-rate u25) ;; 0.25%
```

## Security Notes

### Multi-Signature Security
- Minimum 3 out of 5 signatures required for bridge transactions
- Authorized signers should be geographically and organizationally distributed
- Regular rotation of signing keys recommended

### Smart Contract Security
- **Reentrancy Protection**: Contract follows checks-effects-interactions pattern
- **Integer Overflow Protection**: Clarity provides built-in overflow protection
- **Access Control**: Owner-only functions protected by sender verification
- **Pause Mechanism**: Emergency stop capability for critical situations

### Audit Recommendations
- Conduct thorough security audit before mainnet deployment
- Implement time-locks for administrative functions
- Set up monitoring for unusual bridge activity
- Establish incident response procedures

### Risk Considerations
- **Impermanent Loss**: Liquidity providers subject to impermanent loss risk
- **Bridge Risk**: Cross-chain operations carry inherent smart contract and infrastructure risks
- **Key Management**: Secure storage and management of authorized signer keys critical
- **Slippage Risk**: Large trades may experience significant price impact

## Testing

Run the comprehensive test suite:

```bash
# Run all tests
npm test

# Run tests with coverage report
npm run test:report

# Watch mode for development
npm run test:watch
```

Tests cover:
- Pool creation and liquidity operations
- Token swapping mechanics
- Bridge transaction lifecycle
- Multi-signature validation
- Administrative functions
- Error conditions and edge cases

## Contributing

1. Fork the repository
2. Create a feature branch
3. Implement changes with tests
4. Submit a pull request

## License

This project is licensed under the ISC License.

## Support

For technical support and questions:
- Review the test files in `tests/MultisigBridge.test.ts`
- Check Clarity documentation: [clarity-lang.org](https://clarity-lang.org)
- Stacks documentation: [docs.stacks.co](https://docs.stacks.co)