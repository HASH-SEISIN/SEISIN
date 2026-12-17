# Seisin

`SeisinEscrow` holds bridged TAO for a payee on Robinhood Chain. The payer releases it, the payee declines, or the payer refunds after the deadline.

This repository is the contract and its tests. It does not hold keys and it does not send transactions.

## Deployed

| | |
|---|---|
| Chain | Robinhood Chain, id 4663 |
| Contract | `0x8c825f208348ac3f25176484ba6a416d0c7417a7` |
| Token | bridged TAO `0xf3081494B87e8D5fb7960f066E931D1D0e6E3d67`, 18 decimals |
| Gas | ETH |

The constructor takes the token address. On chain 4663 that token is the address above. The constant `SeisinTao.TAO` records the same address. The contract does not accept ETH.

## Calls

| Call | Who | Effect |
|---|---|---|
| `open(payee, amount, termsHash, deadline)` | payer | pulls approved TAO and opens a claim |
| `release(id)` | payer | pays the payee |
| `decline(id)` | payee | returns the TAO to the payer |
| `refund(id)` | payer, after the deadline | returns the TAO to the payer |
| `termsMatch(id, terms, salt)` | anyone | checks `keccak256(salt ++ terms)` against the stored hash |
| `booksMatch()` | anyone | `locked == outstanding` and the token balance covers both |

`locked` and `outstanding` move together. The payee cannot be the payer, and cannot be the zero address. A closed claim cannot move again.

`decline` and `refund` both emit `Refunded`. There is no separate decline event.

TAO sent straight to the contract, not through `open`, is not a claim. The contract has no function that withdraws it. `booksMatch` stays true while the balance is at least `locked`.

The chain stores the payer, the payee, the amount, the deadline, and the terms hash. The terms text stays off chain. Keep the salt. Without it, `termsMatch` cannot be shown later.

There is no arbiter. If the payer never calls `release`, the payee is unpaid until the payee calls `decline`, or until the payer calls `refund` after the deadline.

## Not in this repository

- A Finney SS58 address cannot be the payee. The payee is an `0x` address on chain 4663.
- This is not the Bittensor SDK, and it does not send Subtensor extrinsics.
- No hosted API. Calldata for the four calls lives in the separate SDK repository.
- No audit is claimed here. Read the contract.

## Tests

```bash
forge install foundry-rs/forge-std@v1.17.0 --no-git
forge test
```

The tests use `test/MockTao.sol`, an 18-decimal stand-in. They do not touch mainnet.
