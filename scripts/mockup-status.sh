#!/usr/bin/env bash
# Read-only: lists every mockup in mockups/ and whether it is current, stale, superseded, draft or missing a link.
# Usage: ./scripts/mockup-status.sh [--json]    Exit 1 if an approved mockup is stale.
set -euo pipefail
cd "$(git rev-parse --show-toplevel 2>/dev/null || echo "$(dirname "$0")/..")"
MAX_DAYS="${MOCKUP_MAX_DAYS:-90}"; MAX_MINORS="${MOCKUP_MAX_MINORS:-3}"
JSON=0; [[ "${1:-}" == "--json" ]] && JSON=1
command -v python3 >/dev/null || { echo "mockup-status: needs python3" >&2; exit 2; }
python3 -I - "$MAX_DAYS" "$MAX_MINORS" "$JSON" <<'PY'
import json, glob, os, subprocess, sys, datetime
max_days, max_minors, as_json = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3] == "1"
def git(*a):
    try: return subprocess.run(["git", *a], capture_output=True, text=True, check=True).stdout.strip()
    except Exception: return ""
def minor(v):
    try: p = v.lstrip("v").split("."); return int(p[0]) * 1000 + int(p[1])
    except Exception: return None
cur_ver = open("VERSION").read().strip() if os.path.exists("VERSION") else ""
rows, stale_any = [], False
for f in sorted(glob.glob("mockups/*/mockup.json")):
    m = json.load(open(f)); st = m.get("status", "draft"); reasons = []
    srcs, commit = m.get("sources", []), m.get("commit", "")
    state = st
    if st == "superseded":
        reasons.append("replaced by " + m.get("superseded_by", "?"))
    elif not m.get("artifact") or not srcs:
        state = "missing link"
        reasons.append("not published" if not m.get("artifact") else "no source files listed")
    if st == "approved" and srcs and commit:
        log = git("log", "--oneline", f"{commit}..HEAD", "--", *srcs)
        if log: state = "stale"; reasons.append("sources changed: " + "; ".join(log.splitlines()[:10]))
        try:
            age = (datetime.date.today() - datetime.date.fromisoformat(m.get("approved", ""))).days
            if age > max_days: state = "stale"; reasons.append(f"{age} days old")
        except ValueError: pass
        a, b = minor(m.get("version", "")), minor(cur_ver)
        if a is not None and b is not None and b - a >= max_minors: state = "stale"; reasons.append(f"{b-a} minor releases old")
        if state == "approved": state = "current"
    if st == "approved" and state == "stale": stale_any = True
    rows.append({"name": m.get("name", os.path.basename(os.path.dirname(f))), "status": st, "state": state,
                 "artifact": m.get("artifact", ""), "approved": m.get("approved", ""), "version": m.get("version", ""),
                 "commit": commit, "reasons": reasons})
counts = {}
for r in rows: counts[r["state"]] = counts.get(r["state"], 0) + 1
summary = f"Mockups: {len(rows)} total · " + " · ".join(f"{v} {k}" for k, v in sorted(counts.items())) if rows else "Mockups: none"
if as_json: print(json.dumps({"mockups": rows, "summary": summary}, indent=2))
else:
    for r in rows:
        print(f"{r['name']:<20} {r['state']:<13} {r['artifact'] or '-'}")
        print(f"{'':<20} approved {r['approved'] or '-'} at {r['version'] or '-'} ({r['commit'] or '-'})")
        for x in r["reasons"]: print(f"{'':<20} · {x}")
    print(summary)
sys.exit(1 if stale_any else 0)
PY
