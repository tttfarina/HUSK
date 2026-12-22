#!/usr/bin/env python3
"""Copies the question and family banks of the backend into the iOS package.

Single source of truth: backend/banks/*.json (format owned by backend/src/contract/bank.ts).
The iOS app embeds a byte-for-byte copy in ios/Core/Sources/PlanCore/Banks/ (a SwiftPM resource).
Never edit the copy by hand: change backend/banks, then run this script and commit both.

    python ios/scripts/sync-banks.py           # copy
    python ios/scripts/sync-banks.py --check   # exit 1 if the copy is out of date (no change made)

A unit test (BankSyncTests) also compares both folders when the whole repository is checked out.
"""
import pathlib
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SOURCE = ROOT / "backend" / "banks"
TARGET = ROOT / "ios" / "Core" / "Sources" / "PlanCore" / "Banks"


def bank_files(folder):
    return sorted(p for p in folder.glob("*.json") if p.name == "questions.json" or p.name.startswith("family."))


def main():
    check = "--check" in sys.argv[1:]
    wanted = {p.name: p.read_bytes() for p in bank_files(SOURCE)}
    if "questions.json" not in wanted:
        print("backend/banks/questions.json not found", file=sys.stderr)
        return 2
    existing = {p.name: p.read_bytes() for p in bank_files(TARGET)} if TARGET.exists() else {}
    if existing == wanted:
        print("banks are up to date")
        return 0
    if check:
        print("banks are out of date: run python ios/scripts/sync-banks.py", file=sys.stderr)
        return 1
    TARGET.mkdir(parents=True, exist_ok=True)
    for stale in bank_files(TARGET):
        stale.unlink()
    for name in wanted:
        shutil.copyfile(SOURCE / name, TARGET / name)
    print(f"copied {len(wanted)} files to {TARGET.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
