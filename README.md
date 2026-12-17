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
| Creation | `0x82c2eb5c309bcfcb78b152d762550068a31e6b25c3a7bd8e7056c4d9e417fbb3`, block 139290435 |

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

`open` checks that the token balance rises by the full amount. `release`, `decline`, and `refund` trust `transfer` on the way out, then check the books. A token that keeps a fee would underpay the recipient and the claim would still close. The deployed token has no `fee`, `tax`, `owner`, or `paused` function.

The contract does not reject a payee set to itself or to the token. `release` to either address leaves the balance in the contract with `locked` at zero. The SDK refuses those two addresses. This contract does not.

Limits and the checks that pin them are in `SECURITY.md`.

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
python3 script/match_runtime.py
```

The tests use `test/MockTao.sol`, an 18-decimal stand-in. They do not touch mainnet.

`script/match_runtime.py` compiles this source and reads the runtime code at the address above. The compiler leaves the token address as zeros. The script accepts a difference only where those zeros are the bridged TAO address. It sends no transaction. Solidity 0.8.26, optimizer 200 runs, Cancun, as in `foundry.toml`.
