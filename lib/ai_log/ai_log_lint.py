#!/usr/bin/env python3
"""AILOG contract lint (paper Section III.C).

Refactored components must report only through ai_log::emit (`AI_EMIT / `AI_CHK).
Flags direct `uvm_info / `uvm_warning / `uvm_error, uvm_report_{info,warning,error}(),
and $display. `uvm_fatal is allowed: build/config failures are infrastructure
errors outside the contract.

Usage:
  ai_log_lint.py [DIR ...] [--exclude DIR ...]
Default scope: lib/ai_env/ example/
Exit code 1 on any violation.
"""
import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_DIRS = ["lib/ai_env", "example"]
DEFAULT_EXCLUDE = []

PATTERNS = [
    (re.compile(r"`uvm_(info|warning|error)\b"), "direct `uvm_{} macro"),
    (re.compile(r"\buvm_report_(info|warning|error)\s*\("), "direct uvm_report_{}()"),
    (re.compile(r"\$display\b"), "$display"),
]


def strip_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", lambda m: "\n" * m.group(0).count("\n"), text, flags=re.S)
    return re.sub(r"//[^\n]*", "", text)


def lint_file(path: Path):
    hits = []
    code = strip_comments(path.read_text(errors="replace"))
    for lineno, line in enumerate(code.splitlines(), 1):
        for rx, what in PATTERNS:
            m = rx.search(line)
            if m:
                name = m.group(1) if m.groups() else ""
                hits.append((lineno, what.format(name), line.strip()))
    return hits


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("dirs", nargs="*", default=DEFAULT_DIRS)
    ap.add_argument("--exclude", nargs="*", default=DEFAULT_EXCLUDE)
    args = ap.parse_args()

    excludes = [(ROOT / e).resolve() for e in args.exclude]
    files = []
    for d in args.dirs:
        base = (ROOT / d).resolve() if not Path(d).is_absolute() else Path(d)
        for f in sorted(base.rglob("*")):
            if f.suffix not in (".sv", ".svh"):
                continue
            if any(ex == f.resolve() or ex in f.resolve().parents for ex in excludes):
                continue
            files.append(f)

    n_viol = 0
    for f in files:
        for lineno, what, src in lint_file(f):
            n_viol += 1
            rel = f.relative_to(ROOT) if ROOT in f.parents else f
            print(f"{rel}:{lineno}: AILOG-LINT: {what}: {src}")

    print(f"ai_log_lint: {len(files)} files checked, {n_viol} violation(s)")
    return 1 if n_viol else 0


if __name__ == "__main__":
    sys.exit(main())
