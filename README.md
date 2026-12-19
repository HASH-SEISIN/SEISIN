# Seisin

Seisin holds a payment in bridged TAO until the payer releases it. The payee can decline. The payer can refund at or after the deadline.

The market asset is separate. `$SEISIN` does not sit in the escrow, and the escrow does not price it.

| | |
|---|---|
| Site | https://hash-seisin.xyz |
| App | https://hash-seisin.xyz/app |
| SDK | https://github.com/HASH-SEISIN/SDK-SEISIN |
| License | MIT |

This repository is the escrow contract and its tests. It does not hold keys and it does not send transactions. It does not publish a balance. Read `locked()` and `outstanding()` on the contract.

## $SEISIN

Market asset on Robinhood Chain, launched on [PONS](https://ponsfamily.com/launchpad/0x0a833a4d5943e248dd3b1e64643d2911c46f92e5).

| | |
|---|---|
| Symbol | SEISIN |
| Chain | Robinhood Chain, id 4663 |
| Contract | [`0x0A833a4d5943e248dd3b1e64643d2911c46f92E5`](https://robinhoodchain.blockscout.com/address/0x0A833a4d5943e248dd3b1e64643d2911c46f92E5) |
| Decimals | 18 |

Its source is not in this repository. `SeisinEscrow` accounts for bridged TAO, not for SEISIN.

## Escrow

| | |
|---|---|
| Chain | Robinhood Chain, id 4663 |
| Contract | [`0x8c825f208348ac3f25176484ba6a416d0c7417a7`](https://robinhoodchain.blockscout.com/address/0x8c825f208348ac3f25176484ba6a416d0c7417a7) |
| Token | bridged TAO [`0xf3081494B87e8D5fb7960f066E931D1D0e6E3d67`](https://robinhoodchain.blockscout.com/address/0xf3081494B87e8D5fb7960f066E931D1D0e6E3d67), symbol TAO, 18 decimals |
| Gas | ETH |
| Creation | [`0x82c2eb5c309bcfcb78b152d762550068a31e6b25c3a7bd8e7056c4d9e417fbb3`](https://robinhoodchain.blockscout.com/tx/0x82c2eb5c309bcfcb78b152d762550068a31e6b25c3a7bd8e7056c4d9e417fbb3), block 139290435 |

The constructor takes the token address. On chain 4663 that token is bridged TAO. The constant `SeisinTao.TAO` records the same address. The contract does not accept ETH.

The comment on that constant names ForeverMoney. The comment is part of the deployed bytecode, so the source keeps it. The token's `name()` is Bittensor and its `symbol()` is TAO. It is not native Finney TAO.

## Calls

| Call | Who | Effect |
|---|---|---|
| `open(payee, amount, termsHash, deadline)` | payer | pulls approved TAO and opens a claim |
| `release(id)` | payer | pays the payee |
| `decline(id)` | payee | returns the TAO to the payer |
| `refund(id)` | payer, at or after the deadline | returns the TAO to the payer |
| `termsMatch(id, terms, salt)` | anyone | checks `keccak256(salt ++ terms)` against the stored hash |
| `booksMatch()` | anyone | `locked == outstanding` and the token balance covers both |

`locked` and `outstanding` move together. The payee cannot be the payer, and cannot be the zero address. A closed claim cannot move again.

`decline` and `refund` both emit `Refunded`. There is no separate decline event.

TAO sent straight to the contract, not through `open`, is not a claim. The contract has no function that withdraws it. `booksMatch` stays true while the balance is at least `locked`.

`open` rejects a short transfer and a `false` return. `release`, `decline`, and `refund` trust `transfer` on the way out, then check the books. A token that keeps a fee would underpay the recipient, and the claim would still close.

Bridged TAO is the verified contract `BurnMintERC20`. It is not a proxy. Its `transfer` moves the full amount. `maxSupply()` is 0. `getCCIPAdmin()` is `0xADF60fcC63217961c931d57f1dCE2C5d70Af3546`, and that address holds the default admin role. `mint` requires `MINTER_ROLE`. `burnFrom` requires `BURNER_ROLE` and then spends allowance. This escrow never approves a spender. A minter can still mint extra TAO to the escrow. Extra tokens are not a claim.

The contract does not reject a payee set to itself, to bridged TAO, or to `$SEISIN`. `release` to the escrow leaves the TAO there and sets `locked` to zero. `release` to either token credits that token contract. The SDK refuses those addresses. This contract does not.

The limits, and the tests that pin them, are in `SECURITY.md`.

The chain stores the payer, the payee, the amount, the deadline, and the terms hash. The terms text stays off chain. Keep the salt. Without it, `termsMatch` cannot be shown later.

There is no arbiter. If the payer never calls `release`, the payee is unpaid until the payee calls `decline`, or until the payer calls `refund` at or after the deadline.

## Recorded open

One `open` is written in [`proof/opened-141407937.md`](proof/opened-141407937.md). The file keeps the transaction, the terms, and the salt. It is not a balance. Read `locked()` and `outstanding()` on the contract.

## Not in this repository

- A Finney SS58 address cannot be the payee. The payee is an `0x` address on chain 4663.
- This is not the Bittensor SDK, and it does not send Subtensor extrinsics.
- This repository does not host an API or MCP. Keyed escrow routes and MCP live on [hash-seisin.xyz](https://hash-seisin.xyz/docs) and need an API key. Unsigned calldata is in [SDK-SEISIN](https://github.com/HASH-SEISIN/SDK-SEISIN).
- No audit is claimed here. Read the contract.

## Tests

```bash
forge install foundry-rs/forge-std@v1.17.0 --no-git
forge test
python3 script/match_runtime.py
```

The tests use `test/MockTao.sol`, an 18-decimal stand-in. They do not touch mainnet.

`script/match_runtime.py` compiles this source and reads the runtime code at the escrow address. The compiler leaves the token address as zeros. The script accepts a difference only where those zeros are the bridged TAO address. It sends no transaction. Solidity 0.8.26, optimizer 200 runs, Cancun, as in `foundry.toml`.
