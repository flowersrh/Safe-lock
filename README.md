Safe-Lock Smart Contract

A Trustless Time-Lock Vault for STX on the Stacks Blockchain  

The **Safe-Lock** smart contract enables users to securely **lock their STX tokens for a specified duration** and automatically reclaim them once the lock period has expired. It’s ideal for use cases such as savings vaults, escrow agreements, and delayed payments — ensuring funds remain safe and inaccessible until the designated unlock time.

---

Overview

The **Safe-Lock** contract is a **Clarity-based time-lock mechanism** that empowers users to deposit STX tokens into a vault that cannot be accessed until the defined block height has been reached.  
This approach ensures **financial discipline and trustless asset protection** without the need for intermediaries.

---

Features

- **Time-Lock Deposits:** Lock STX for a specific duration measured in blocks.  
- **Secure Withdrawals:** Withdraw funds only after the lock expires.  
- **Owner Protection:** Only the depositor can withdraw their locked STX.  
- **Transparent Transactions:** All deposits and withdrawals are verifiable on-chain.  
- **Built on Clarity:** Deterministic logic ensures full transparency and security.  

---

Contract Details

| Property | Description |
|-----------|-------------|
| **Contract Name** | `safe-lock.clar` |
| **Language** | Clarity |
| **Blockchain** | Stacks (Bitcoin Layer 2) |
| **Framework** | Clarinet |
| **Status** | Passed `clarinet check` |
| **Type** | Smart Contract (Time-Lock Vault) |

---

Functions

| Function | Access | Description |
|-----------|--------|-------------|
| `lock-stx (amount uint) (duration uint)` | Public | Allows a user to deposit STX and set a lock duration (in blocks). |
| `unlock-stx ()` | Public | Withdraws locked STX after the lock duration expires. |
| `get-lock-info (user principal)` | Read-Only | Returns lock details such as amount, start block, and unlock block. |

---

Example Usage

Lock STX
```clarity
(contract-call? .safe-lock lock-stx u1000000 u500)
