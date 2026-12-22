#!/usr/bin/env python3
"""Copies the banks and the shared test cases of the backend into the iOS package.

Single source of truth: backend/banks/*.json (format owned by backend/src/contract/*.ts) and
backend/test/fixtures/*.json (cases replayed by both the TypeScript and the Swift tests).
The iOS package embeds byte-for-byte copies:

  backend/banks/questions.json, family.*.json   -> ios/Core/Sources/PlanCore/Banks/          (SwiftPM resource)
  backend/banks/completions.json, refinement.json -> ios/Core/Sources/CompletionCore/Banks/  (SwiftPM resource)
  backend/test/fixtures/completion-cases.json,
  backend/test/fixtures/vague-cases.json          -> ios/Core/Tests/CompletionCoreTests/Fixtures/ (test resource)

Never edit a copy by hand: change the backend, then run this script and commit both.

    python ios/scripts/sync-banks.py           # copy
    python ios/scripts/sync-banks.py --check   # exit 1 if a copy is out of date (no change made)

Unit tests (BankTests, CompletionBankTests) also compare both folders when the whole repository is checked out.
"""
import pathlib
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]


def is_plan_bank(name):
    return name == "questions.json" or (name.startswith("family.") and name.endswith(".json"))


def is_completion_bank(name):
    return name in ("completions.json", "refinement.json")


def is_completion_case(name):
    return name in ("completion-cases.json", "vague-cases.json")


# (label, source folder, target folder, file name filter, file that must exist in the source)
GROUPS = [
    ("plan banks", ROOT / "backend" / "banks", ROOT / "ios" / "Core" / "Sources" / "PlanCore" / "Banks",
     is_plan_bank, "questions.json"),
    ("completion banks", ROOT / "backend" / "banks", ROOT / "ios" / "Core" / "Sources" / "CompletionCore" / "Banks",
     is_completion_bank, "completions.json"),
    ("completion test cases", ROOT / "backend" / "test" / "fixtures",
     ROOT / "ios" / "Core" / "Tests" / "CompletionCoreTests" / "Fixtures",
     is_completion_case, "completion-cases.json"),
]


def files(folder, accept):
    if not folder.exists():
        return {}
    return {p.name: p.read_bytes() for p in sorted(folder.glob("*.json")) if accept(p.name)}


def main():
    check = "--check" in sys.argv[1:]
    stale_groups = []
    for label, source, target, accept, required in GROUPS:
        wanted = files(source, accept)
        if required not in wanted:
            print(f"{source.relative_to(ROOT)}/{required} not found", file=sys.stderr)
            return 2
        if files(target, accept) != wanted:
            stale_groups.append((label, source, target, accept, wanted))

    if not stale_groups:
        print("banks and test cases are up to date")
        return 0
    if check:
        names = ", ".join(g[0] for g in stale_groups)
        print(f"out of date ({names}): run python ios/scripts/sync-banks.py", file=sys.stderr)
        return 1

    for label, source, target, accept, wanted in stale_groups:
        target.mkdir(parents=True, exist_ok=True)
        for stale in files(target, accept):
            (target / stale).unlink()
        for name in wanted:
            shutil.copyfile(source / name, target / name)
        print(f"copied {len(wanted)} files ({label}) to {target.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
