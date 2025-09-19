# WaterTap - Prepaid Water Access System

## Overview

WaterTap is a blockchain-based prepaid water access system that enables token-controlled water dispensing. Users purchase water tokens that unlock timed access to water taps, ensuring fair distribution and preventing waste through smart contract automation.

## System Architecture

The WaterTap system consists of two main smart contracts:

### 1. Water Token Manager (`water-token-manager.clar`)
- Issues and manages water access tokens
- Handles token purchases and transfers
- Tracks user balances and usage history
- Manages pricing and token validity periods

### 2. Tap Controller (`tap-controller.clar`) 
- Controls water tap access based on token ownership
- Manages timed water sessions
- Tracks usage statistics and maintenance schedules
- Handles emergency shutoffs and system monitoring

## Key Features

### 🔐 Token-Based Access Control
- Users purchase water tokens with STX
- Each token grants access to a specified amount of water or time
- Tokens are transferable between users
- Automatic expiration prevents hoarding

### ⏱️ Timed Water Sessions
- Configurable session durations (default: 60 seconds per token)
- Real-time session monitoring
- Automatic shutoff when time expires
- Session extension with additional tokens

### 📊 Usage Analytics
- Individual user consumption tracking
- System-wide usage statistics  
- Peak usage time analysis
- Maintenance scheduling based on usage patterns

### 💧 Smart Distribution
- Fair access queuing system
- Priority levels for different user types
- Emergency access overrides
- Water conservation incentives

### 🛡️ Security & Compliance
- Role-based access control
- Audit trail for all transactions
- Emergency shutdown capabilities
- Tamper-resistant design

## Token Economics

### Pricing Structure
- Base price: 1000 microSTX per water token
- Volume discounts for bulk purchases
- Dynamic pricing based on demand
- Refunds for unused tokens

### Token Types
- **Standard Tokens**: 60-second water access
- **Premium Tokens**: 120-second access with priority queuing
- **Emergency Tokens**: Immediate access regardless of queue

## Getting Started

### Prerequisites
- [Clarinet](https://github.com/hirosystems/clarinet) installed
- Node.js and npm for testing
- Stacks wallet for token transactions

### Installation

```bash
# Clone the repository
git clone https://github.com/hastimakeli-web/watertap.git

# Navigate to project directory
cd watertap

# Install dependencies
npm install

# Run contract syntax check
clarinet check

# Run tests
npm test
```

### Contract Deployment

```bash
# Deploy to local development network
clarinet integrate

# Deploy to testnet
clarinet publish --testnet

# Deploy to mainnet
clarinet publish --mainnet
```

## Usage Examples

### Purchase Water Tokens
```clarity
;; Purchase 5 water tokens
(contract-call? .water-token-manager purchase-tokens u5)
```

### Start Water Session
```clarity
;; Use 1 token to start a 60-second water session
(contract-call? .tap-controller start-session u1)
```

### Check Token Balance
```clarity
;; Get user's current token balance
(contract-call? .water-token-manager get-balance tx-sender)
```

### Extend Active Session
```clarity
;; Extend current session by 60 seconds with 1 additional token
(contract-call? .tap-controller extend-session u1)
```

## API Reference

### Water Token Manager Functions

| Function | Description | Parameters |
|----------|-------------|------------|
| `purchase-tokens` | Buy water tokens with STX | `amount: uint` |
| `transfer-tokens` | Send tokens to another user | `to: principal, amount: uint` |
| `get-balance` | Check token balance | `user: principal` |
| `refund-tokens` | Return unused tokens for STX | `amount: uint` |

### Tap Controller Functions

| Function | Description | Parameters |
|----------|-------------|------------|
| `start-session` | Begin water dispensing | `tokens: uint` |
| `extend-session` | Add time to active session | `tokens: uint` |
| `end-session` | Manually stop water flow | None |
| `get-session-status` | Check active session info | `user: principal` |

## Configuration

### System Parameters
- **Token Price**: 1000 microSTX per token (adjustable)
- **Session Duration**: 60 seconds per token (configurable)
- **Max Session Time**: 600 seconds (10 minutes)
- **Token Expiry**: 30 days from purchase
- **Max Daily Tokens**: 50 per user (prevents abuse)

### Tap Settings
- **Flow Rate**: Configurable per tap location
- **Maintenance Mode**: Admin override for repairs
- **Emergency Shutoff**: Immediate system disable
- **Queue Limit**: Maximum 10 users in queue per tap

## Security Considerations

- All token transfers are atomic and reversible on failure
- Session state is immutable once started
- Emergency controls accessible only to system administrators
- Regular security audits and penetration testing recommended

## Monitoring & Maintenance

### Health Checks
- Contract function availability monitoring
- Token balance reconciliation
- Session timeout verification
- Queue management validation

### Maintenance Schedule
- Weekly usage report generation
- Monthly token expiry cleanup
- Quarterly security audit
- Annual system upgrade planning

## Contributing

We welcome contributions to improve the WaterTap system:

1. Fork the repository
2. Create a feature branch
3. Make changes with proper testing
4. Submit a pull request with detailed description

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

## Support

For technical support or questions:
- Create an issue on GitHub
- Contact: support@watertap.io
- Documentation: [docs.watertap.io](https://docs.watertap.io)

---

*WaterTap - Making clean water access transparent, fair, and blockchain-secured.*
