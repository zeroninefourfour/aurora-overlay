#!/usr/bin/env python3
"""Merge gate for the boot-chain train (kernel, Aura, U-Boot, aurora-bless, Mesa).

alarm-aurora releases these together.  A sync PR is only a problem when it moves
*part* of the train while the rest is still unported: the result is a boot chain
that never existed upstream.  A PR that does not touch the train at all (say,
five unrelated pin bumps) cannot make that worse, so it is not held back just
because someone still owes a manual port; that is tracked in the issue instead.

    blocked  =  the change set touches the train  AND  part of the train is pending

"touches" = a file under one of `train_packages` changed, or the pin of one of
`train_components` in scripts/sources.json changed.  "pending" = a train component
that sync-upstream.py could not port (`train_pending`), or unresolved payload
drift in a train package (`drift_train`).

    train_gate.py --base origin/main --outputs OUT [--report FILE] [--fail-if-blocked]
    train_gate.py --worktree --pending aura,mesa-aurora --drift-train false

--base REF    compare HEAD with the merge-base of REF (CI, on the PR branch)
--worktree    compare the working tree with HEAD (the sync bot, before it commits)
--outputs F   read `train_pending=` / `drift_train=` lines written by the other scripts
--report F    prepend a banner to this Markdown report
"""
from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MAP_PATH = ROOT / "scripts" / "payload-map.json"
SOURCES = "scripts/sources.json"


def load_train(root: Path = ROOT) -> tuple[set[str], set[str]]:
    """(train_components, train_packages) from payload-map.json."""
    try:
        data = json.loads((root / "scripts" / "payload-map.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return set(), set()
    return set(data.get("train_components", [])), set(data.get("train_packages", []))


def _git(root: Path, *args: str) -> str:
    r = subprocess.run(["git", "-C", str(root), *args], capture_output=True, text=True)
    if r.returncode:
        raise RuntimeError(f"git {' '.join(args)}: {r.stderr.strip()}")
    return r.stdout


def _json_at(root: Path, rev: str, path: str) -> dict:
    try:
        return json.loads(_git(root, "show", f"{rev}:{path}"))
    except (RuntimeError, ValueError):
        return {}


def changed_paths(root: Path, base: str | None) -> tuple[list[str], str]:
    """Changed paths and the revision to compare sources.json against."""
    if base is None:  # working tree vs HEAD, including untracked files
        out = _git(root, "diff", "--name-only", "HEAD") + _git(root, "ls-files", "--others", "--exclude-standard")
        return sorted({p for p in out.splitlines() if p}), "HEAD"
    mb = _git(root, "merge-base", base, "HEAD").strip()
    return sorted({p for p in _git(root, "diff", "--name-only", mb, "HEAD").splitlines() if p}), mb


def touched(root: Path, base: str | None, components: set[str], packages: set[str]) -> list[str]:
    """What the change set touches in the train: package atoms and component names."""
    paths, rev = changed_paths(root, base)
    hit = {"/".join(p.split("/")[:2]) for p in paths if p.count("/") >= 2} & packages
    old = _json_at(root, rev, SOURCES)
    try:
        new = json.loads((root / SOURCES).read_text(encoding="utf-8")) if base is None else _json_at(root, "HEAD", SOURCES)
    except (OSError, ValueError):
        new = {}
    comps = {c for c in components if old.get(c) != new.get(c)}
    return sorted(hit) + sorted(f"{c} (pin)" for c in comps)


def read_outputs(path: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    if path.is_file():
        for line in path.read_text(encoding="utf-8").splitlines():
            if "=" in line:
                k, _, v = line.partition("=")
                out[k.strip()] = v.strip()
    return out


def banner(blocked: bool, touched_items: list[str], pending: list[str]) -> str:
    if not pending:
        return ""
    waiting = ", ".join(f"`{p}`" for p in pending)
    if blocked:
        return (
            "> **Merge blocked: this PR would move only part of the boot-chain train.** "
            f"It changes {', '.join(f'`{t}`' for t in touched_items)}, but {waiting} still need a manual port. "
            "Kernel, Aura, U-Boot, aurora-bless and Mesa are released together by alarm-aurora. "
            "Port the pending ones first (see `docs/upstream-sync.md`), then re-run this workflow.\n\n"
        )
    return (
        f"> **Heads-up:** {waiting} changed upstream and need a manual port (see the tracking issue). "
        "This PR does not touch the boot-chain train, so it is not held back by them.\n\n"
    )


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    mode = ap.add_mutually_exclusive_group(required=True)
    mode.add_argument("--base", help="git ref to compare HEAD against (merge-base)")
    mode.add_argument("--worktree", action="store_true", help="compare the working tree with HEAD")
    ap.add_argument("--repo", type=Path, default=ROOT)
    ap.add_argument("--outputs", type=Path, help="file with train_pending= / drift_train= lines")
    ap.add_argument("--pending", default="", help="comma separated train components that are not ported")
    ap.add_argument("--drift-train", default="", help="'true' if a train package still has payload drift")
    ap.add_argument("--report", type=Path, help="prepend the banner to this Markdown file")
    ap.add_argument("--github-output", type=Path, help="append train_touched= / train_blocked= lines")
    ap.add_argument("--fail-if-blocked", action="store_true")
    args = ap.parse_args(argv)

    outs = read_outputs(args.outputs) if args.outputs else {}
    pending = [p for p in (args.pending or outs.get("train_pending", "")).split(",") if p]
    if (args.drift_train or outs.get("drift_train", "")) == "true":
        pending.append("payload files of train packages")

    components, packages = load_train(args.repo)
    items = touched(args.repo, None if args.worktree else args.base, components, packages)
    blocked = bool(items and pending)

    text = banner(blocked, items, pending)
    print(f"train touched: {', '.join(items) or 'no'}")
    print(f"train pending: {', '.join(pending) or 'none'}")
    print(f"=> {'BLOCKED' if blocked else 'ok'}")
    if args.report and text:
        old = args.report.read_text(encoding="utf-8") if args.report.is_file() else ""
        args.report.write_text(text + old, encoding="utf-8")
    if args.github_output:
        with args.github_output.open("a", encoding="utf-8") as fh:
            fh.write(f"train_touched={'true' if items else 'false'}\n")
            fh.write(f"train_blocked={'true' if blocked else 'false'}\n")
    if blocked and args.fail_if_blocked:
        print(
            f"::error::Boot-chain train would be split: this change touches {', '.join(items)} "
            f"while {', '.join(pending)} still need a manual port (docs/upstream-sync.md)",
            file=sys.stderr,
        )
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
