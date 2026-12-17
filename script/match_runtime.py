#!/usr/bin/env python3
"""Compare compiled runtime code with the deployment. No key. No transaction."""

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ESCROW = "0x8c825f208348ac3f25176484ba6a416d0c7417a7"
TOKEN = "f3081494b87e8d5fb7960f066e931d1d0e6e3d67"
RPC = "https://rpc.mainnet.chain.robinhood.com"


def bytecode(args: list[str]) -> str:
    out = subprocess.check_output(args, cwd=ROOT, text=True)
    lines = [line.strip().lower() for line in out.splitlines() if line.strip().lower().startswith("0x")]
    if len(lines) != 1:
        raise SystemExit("expected one bytecode line")
    return lines[0][2:]


def main() -> int:
    art = bytecode(["forge", "inspect", "src/SeisinEscrow.sol:SeisinEscrow", "deployedBytecode"])
    on = bytecode(["cast", "code", ESCROW, "--rpc-url", RPC])
    if len(art) != len(on) or len(art) % 2:
        print(f"length differs: chain {len(on) // 2} source {len(art) // 2}")
        return 1
    i = 0
    slots = 0
    while i < len(on):
        if on[i : i + 2] == art[i : i + 2]:
            i += 2
            continue
        if art[i : i + 40] == "00" * 20 and on[i : i + 40] == TOKEN:
            slots += 1
            i += 40
            continue
        print(f"unexplained difference at byte {i // 2}")
        return 1
    if slots != 6:
        print(f"expected 6 token slots, found {slots}")
        return 1
    print(f"runtime matches {ESCROW}: {slots} token slots, {len(on) // 2} bytes")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except subprocess.CalledProcessError as exc:
        sys.stdout.write(exc.output or "command failed\n")
        sys.exit(1)
