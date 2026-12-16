#!/usr/bin/env python3
"""Selective retrieval over AILOG output (record format ailog/2).

Main log (run.log) holds:  [AIHDR] header, failure/snapshot [AILOG] records, [AIDIGEST].
Sidecar (ailog.jsonl) holds EVERY record (passes, transactions).

  ailog_query.py run.log --brief            header + digest: what an agent reads first
  ailog_query.py ailog.jsonl --check-info B_IO   catalog entry of one check (what it compares,
                                            model, src); the catalog lives in the sidecar only
  ailog_query.py ailog.jsonl --trace a.in#0 one transaction across all units (follows link=)
  ailog_query.py ailog.jsonl --last-ok a.in#0   last passing record on that chain
  ailog_query.py run.log --level L1 --fail-only
  ailog_query.py ailog.jsonl --unit ab_env --event CHECKPOINT --limit 5
  ailog_query.py ailog.jsonl --slow 5       spans with the largest latency (lat= in F3)
  ailog_query.py run.log --cfg              configuration changes (cfg chain)
"""
import argparse
import fnmatch
import json
import os
import re
import sys

FAILURES = {"SCB_MISMATCH", "TIMEOUT", "PROTOCOL_VIOLATION", "INVARIANT_BREAK"}
RE_HDR = re.compile(r"^(UVM_\w+)\s+(\S+?)\((\d+)\)\s+@\s*([\d.]+\s*\w*)\s*:")
RE_REC = re.compile(r"\[AILOG\]\s+#(\d+)\s+(.*)$")
RE_FIELD = re.compile(r"\b(f[1-4])=(\S+)")
RE_F3 = re.compile(r"^(\w+)\{(.*)\}$")


def split_f2(f2):
    parts = f2.split(":")
    if len(parts) == 3:
        return parts
    return ["?", f2, ""]


def from_log(path):
    recs, side = [], []
    with open(path, errors="replace") as fh:
        for n, line in enumerate(fh, 1):
            if "[AIHDR]" in line or "[AIDIGEST]" in line:
                side.append(line[line.find("[AI"):].rstrip())   # "[AIHDR] ..." / "[AIDIGEST] ..."
                continue
            m = RE_REC.search(line)
            if not m:
                continue
            body, _, ext = m.group(2).partition(" |")
            r = {"seq": int(m.group(1)), "line": n, "t": "", "ext": ext.strip()}
            h = RE_HDR.match(line)
            if h:
                r["t"] = h.group(4).strip()
            for k, v in RE_FIELD.findall(body):
                r[k] = v
            f3 = RE_F3.match(r.get("f3", ""))
            r["ev"], payload = (f3.group(1), f3.group(2)) if f3 else (r.get("f3", ""), "")
            lk = re.search(r"(?:^|,)link=([^,]+)", payload)
            r["link"] = lk.group(1) if lk else ""
            r["payload"] = payload
            recs.append(r)
    return recs, side


def from_jsonl(path):
    """Event records + check catalog entries ({"type":"check",...})."""
    recs, catalog = [], []
    with open(path) as fh:
        for ln in fh:
            if not ln.strip():
                continue
            r = json.loads(ln)
            if r.get("type") == "check":
                catalog.append(r)
                continue
            r.setdefault("line", r["seq"])
            recs.append(r)
    return recs, catalog


def catalog_of(path):
    """Catalog from the sidecar; for a run.log, look for ailog.jsonl next to it."""
    side = path if path.endswith(".jsonl") else os.path.join(os.path.dirname(path) or ".", "ailog.jsonl")
    if not os.path.exists(side):
        return None
    return from_jsonl(side)[1]


def norm(r):
    r.setdefault("f1", "-")
    r.setdefault("f2", "?")
    r["level"], r["unit"], r["check"] = split_f2(r["f2"])
    return r


def fmt(r):
    s = f"#{r['seq']:<6} {str(r.get('t','')):>12} {r['ev']:<18} f1={r['f1']} f2={r['f2']}"
    if r.get("link"):
        s += f" link={r['link']}"
    if r.get("f4") and r["f4"] != "none":
        s += f" f4={r['f4']}"
    if r.get("ext"):
        s += f" | {r['ext'].strip()}"
    return s


def chains(recs):
    """Union-find over link= edges; root = most upstream key (same rule as ai_log_pkg)."""
    parent = {}

    def root(k):
        while parent.get(k, k) != k:
            k = parent[k]
        return k

    for r in sorted(recs, key=lambda x: x["seq"]):
        k, l = r["f1"], r.get("link", "")
        if k == "-":
            continue
        parent.setdefault(k, k)
        if l:
            parent.setdefault(l, l)
            ru, rd = root(k), root(l)
            if ru != rd:
                parent[rd] = ru
    return root


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("file", help="run.log or ailog.jsonl")
    ap.add_argument("--brief", action="store_true")
    ap.add_argument("--check-info")
    ap.add_argument("--trace", metavar="KEY")
    ap.add_argument("--last-ok", metavar="KEY")
    ap.add_argument("--level")
    ap.add_argument("--unit")
    ap.add_argument("--check")
    ap.add_argument("--event")
    ap.add_argument("--fail-only", action="store_true")
    ap.add_argument("--slow", type=int, metavar="N")
    ap.add_argument("--cfg", action="store_true")
    ap.add_argument("--limit", type=int, default=0)
    a = ap.parse_args()

    if a.check_info:
        cat = catalog_of(a.file)
        if cat is None:
            print("no sidecar (ailog.jsonl) found: the check catalog is stored there")
            return 2
        hits = [c for c in cat if c["f2"].endswith(f":{a.check_info}")]
        for c in hits:
            print(f"check {c['f2']} comp={c['comp']} cmp={c['cmp']} model={c['model']} src={c['src']}")
        if not hits:
            print(f"no catalog entry for {a.check_info}")
        return 0

    if a.file.endswith(".jsonl"):
        recs, side = from_jsonl(a.file)[0], []
    else:
        recs, side = from_log(a.file)
    recs = [norm(r) for r in recs]

    if a.brief:
        for s in side:
            print(s)
        if not side:
            print("no [AIHDR]/[AIDIGEST] lines (use run.log, not the sidecar)")
        return 0


    if a.slow:
        spans = []
        for r in recs:
            m = re.search(r"(?:^|,)lat=([\d.]+)", r.get("payload", ""))
            if m:
                spans.append((float(m.group(1)), r))
        spans.sort(key=lambda x: -x[0])
        by_check = {}
        for lat, r in spans:
            by_check.setdefault(r["f2"], []).append(lat)
        for f2, lats in sorted(by_check.items()):
            print(f"{f2}: n={len(lats)} lat_min={min(lats):g} lat_avg={sum(lats)/len(lats):g} lat_max={max(lats):g}")
        for lat, r in spans[: a.slow]:
            print(f"lat={lat:g}", fmt(r))
        return 0

    if a.cfg:
        for r in recs:
            if r["check"].startswith("CFG_"):
                print(fmt(r))
        return 0

    out = recs
    if a.trace or a.last_ok:
        root = chains(recs)
        want = root(a.trace or a.last_ok)
        out = [r for r in recs if r["f1"] != "-" and root(r["f1"]) == want]
        if a.last_ok:
            # last agreement BEFORE the chain's first failure (later passes do not count)
            fails = [r["seq"] for r in out if r["ev"] in FAILURES]
            ok = [r for r in out if r["ev"] == "CHECKPOINT" and (not fails or r["seq"] < min(fails))]
            print(fmt(ok[-1]) if ok else f"no CHECKPOINT on chain {want}")
            return 0
        print(f"chain root: {want}")
    if a.level:
        out = [r for r in out if r["level"] == a.level]
    if a.unit:
        out = [r for r in out if a.unit in r["unit"]]
    if a.check:
        out = [r for r in out if fnmatch.fnmatch(r["check"], a.check)]
    if a.event:
        out = [r for r in out if r["ev"] == a.event]
    if a.fail_only:
        out = [r for r in out if r["ev"] in FAILURES]
    if a.limit:
        out = out[: a.limit]
    for r in sorted(out, key=lambda x: x["seq"]):
        print(fmt(r))
    print(f"-- {len(out)} record(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
