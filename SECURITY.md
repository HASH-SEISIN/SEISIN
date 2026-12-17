# Security

This is the author's review of the source. No third party has audited it. Nothing here is a certificate.

## What the contract enforces

The token address is fixed in the constructor. On chain 4663 that token is bridged TAO.

`open` rejects a zero amount, a zero payee, a payee equal to the payer, and a deadline that is not in the future. The token balance must rise by the full amount. A short transfer is rejected.

`release` is only the payer. `decline` is only the payee. `refund` is only the payer, and only at or after the deadline. The claim is closed before the token is sent. A second close reverts.

`open`, `release`, `decline`, and `refund` set a lock before the token call and clear it after. A reentrant call into those four functions reverts. The tests pin that rollback.

The contract rejects ETH. `locked` and `outstanding` move by the same amount. `booksMatch` also requires the token balance to cover `locked`.

## What it does not enforce

`transfer` on the way out is trusted. The contract checks the books after the send. It does not check that the recipient's balance rose by the amount. A token that keeps a fee underpays the recipient, and the claim still closes. `test_shortOutgoingTransferStillCloses` pins that. `test_shortIncomingTransferRollsBack` and `test_falseReturnRollsBack` pin the opposite direction: a short credit or a `false` return does not leave a claim. `test_reenterDuringPullRollsBack` pins the same rollback when the token calls back into `release` during `transferFrom`.

The token on chain 4663 is the verified `BurnMintERC20` at `0xf3081494B87e8D5fb7960f066E931D1D0e6E3d67`. The EIP-1967 implementation and admin slots are zero. Its verified `transfer` is OpenZeppelin's full-amount transfer. `maxSupply()` is 0. `getCCIPAdmin()` is `0xADF60fcC63217961c931d57f1dCE2C5d70Af3546`, which holds the default admin role and does not itself hold `MINTER_ROLE` or `BURNER_ROLE`. A stranger's `mint`, `burnFrom`, and `grantMintAndBurnRoles` revert. `burn(address,uint256)` calls `burnFrom`, and that spends allowance. This escrow never approves a spender, so that burn does not reach its balance. A minter can mint extra tokens to the escrow. Extra tokens are not a claim.

TAO sent to the contract outside `open` is not a claim. Nothing withdraws it. `booksMatch` stays true while the balance is at least `locked`.

The contract does not reject a payee set to itself, to bridged TAO, or to the SEISIN market asset `0x0A833a4d5943e248dd3b1e64643d2911c46f92E5`. `release` to the escrow leaves the TAO there and sets `locked` to zero. `release` to either token credits that token, and the escrow balance falls. The SDK refuses those addresses. This contract does not.

SEISIN is not the token this escrow accounts for. Its source is not in this repository.

There is no arbiter. After the deadline the payer can still `release`, and the payee can still `decline`, until one of them closes the claim.

Deadlines use the block timestamp.

The terms text is not stored. The hash is `keccak256` of the 32-byte salt followed by the terms bytes. The salt is fixed width, so the split is unambiguous.

The constructor does not require the token to equal the `TAO` constant. The deployment on chain 4663 uses that address. `token()` and `TAO()` both return it.

## Reproduce

```bash
forge install foundry-rs/forge-std@v1.17.0 --no-git
forge test
python3 script/match_runtime.py
```

`script/match_runtime.py` fills the token address into the compiler's placeholder and compares that code with chain 4663. It does not send a transaction.
