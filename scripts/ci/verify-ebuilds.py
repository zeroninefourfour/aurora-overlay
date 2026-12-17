#!/usr/bin/env python3
"""Verify that changed ebuilds still fetch, unpack and take their bundled patches.

The old CI only ran `bash -n` and looked at Manifest syntax, so a pin bump with a
wrong distfile hash, a changed archive layout or a patch that no longer applies
to the new source stayed green until someone tried to build.  This runs, for
each ebuild, inside a Gentoo environment:

  1. ebuild fetch    downloads the distfiles and checks them against Manifest
  2. ebuild unpack   (FEATURES=noauto: only this phase, no pkg_setup)
  3. patch check     applies the patches the ebuild takes from ${FILESDIR}, in
                     the order they are written, with `patch -p1` like eapply

Patch sets under patches/portage/<cat>/<pn[-ver]> (user patches dropped into
/etc/portage/patches) are checked as `patches:<cat>/<pn>` entries: Gentoo's ebuild is
unpacked, its own PATCHES are applied first, then our *.patch files in sort order.

It deliberately does not run src_prepare/src_compile: those need the build
dependencies and pkg_setup, which a CI container does not have.

    verify-ebuilds.py --list-changed BASE [--repo DIR]   print the ebuilds to check
    verify-ebuilds.py --repo DIR EBUILD...               check them (run where `ebuild` works)
"""
from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

PHASE_TIMEOUT = 1800


def run(cmd: list[str], env: dict | None = None, timeout: int = PHASE_TIMEOUT, cwd: str | None = None):
    full = dict(os.environ)
    if env:
        full.update(env)
    return subprocess.run(cmd, env=full, cwd=cwd, capture_output=True, text=True, timeout=timeout)


# --- which ebuilds to check ---------------------------------------------------

def list_changed(repo: Path, base: str) -> list[str]:
    """Every live ebuild of every package whose ebuild, Manifest or files/ changed."""
    out = subprocess.run(
        ["git", "-C", str(repo), "diff", "--name-only", "--diff-filter=ACMR", f"{base}...HEAD"],
        capture_output=True, text=True, check=True).stdout.split()
    pkgs: set[str] = set()
    for f in out:
        parts = f.split("/")
        if len(parts) >= 3 and parts[0] not in {"patches", "scripts", "docs", "sets", "profiles",
                                                "metadata", ".github", "tests"}:
            if (repo / parts[0] / parts[1]).is_dir():
                pkgs.add(f"{parts[0]}/{parts[1]}")
    ebuilds = []
    for pkg in sorted(pkgs):
        ebuilds += sorted(str(p.relative_to(repo)) for p in (repo / pkg).glob("*.ebuild")
                          if "9999" not in p.name)
    sets = sorted({"patches:" + "/".join(f.split("/")[2:4]) for f in out
                   if f.startswith("patches/portage/") and len(f.split("/")) >= 5})
    return ebuilds + sets


# --- patch extraction ----------------------------------------------------------

_PATCHES_BLOCK = re.compile(r"^[ \t]*PATCHES(\+?)=\((.*?)\)", re.M | re.S)
_FILESDIR_PATCH = re.compile(r'\$\{FILESDIR\}"?/([^"\'\s)]+\.(?:patch|diff))')


def patches_in(ebuild_text: str) -> tuple[list[str], list[str]]:
    """Patches the default src_prepare takes from FILESDIR, in order.

    Only the declarative PATCHES=( ... ) array is checked: Portage applies it in
    S, which is where `patch -p1` runs here.  `PATCHES+=` (usually conditional)
    and eapply calls inside a custom src_prepare may run elsewhere or only under
    some USE flags, so they are listed as not checked instead of risking a false
    failure.  Returns (patches to apply, notes).
    """
    text = "\n".join(l for l in ebuild_text.splitlines() if not l.lstrip().startswith("#"))
    applied, notes = [], []
    for m in _PATCHES_BLOCK.finditer(text):
        for name in _FILESDIR_PATCH.findall(m.group(2)):
            if m.group(1) == "+":
                notes.append(f"{name}: added conditionally, not checked")
            elif "$" in name:
                notes.append(f"{name}: name built from variables, not checked")
            elif name not in applied:
                applied.append(name)
    for name in _FILESDIR_PATCH.findall(text):
        if name not in applied and not any(name in n for n in notes):
            notes.append(f"{name}: applied outside PATCHES=(), not checked")
    return applied, notes


def source_dir(work: Path, temp: Path) -> Path:
    """S as the ebuild saw it, from the environment file Portage saves."""
    env_file = temp / "environment"
    if env_file.is_file():
        m = re.search(r'^declare -x S="?([^"\n]+)"?$|^S=([^\n]+)$', env_file.read_text(errors="replace"), re.M)
        if m:
            val = (m.group(1) or m.group(2)).strip("'\"")
            if Path(val).is_dir():
                return Path(val)
    subdirs = [d for d in work.iterdir() if d.is_dir()]
    return subdirs[0] if len(subdirs) == 1 else work


# --- main check ----------------------------------------------------------------

def check_ebuild(repo: Path, rel: str, portage_tmp: Path) -> dict:
    eb = repo / rel
    cat, pn = rel.split("/")[:2]
    pf = eb.stem
    res = {"ebuild": rel, "status": "ok", "notes": [], "failed": None, "log": ""}
    run(["ebuild", str(eb), "clean"])

    def fail(phase: str, proc) -> dict:
        res["status"], res["failed"] = "FAIL", phase
        res["log"] = "\n".join((proc.stdout + proc.stderr).splitlines()[-40:])
        return res

    p = run(["ebuild", str(eb), "fetch"])
    if p.returncode != 0:
        return fail("fetch (distfile download or Manifest digest)", p)
    p = run(["ebuild", str(eb), "unpack"], env={"FEATURES": "noauto"})
    if p.returncode != 0:
        return fail("unpack", p)

    base = portage_tmp / "portage" / cat / pf
    work, temp = base / "work", base / "temp"
    s_dir = source_dir(work, temp)
    names, notes = patches_in(eb.read_text(encoding="utf-8"))
    res["notes"] += notes
    for name in names:
        patch = eb.parent / "files" / name
        if not patch.is_file():
            res["status"], res["failed"] = "FAIL", f"patch {name} is referenced but missing from files/"
            return res
        q = run(["patch", "-p1", "-f", "-g0", "--no-backup-if-mismatch", "-s", "-i", str(patch)], cwd=str(s_dir))
        if q.returncode != 0:
            res["status"], res["failed"] = "FAIL", f"patch {name} does not apply to {s_dir.name}"
            res["log"] = "\n".join((q.stdout + q.stderr).splitlines()[-25:])
            return res
    res["notes"].append(f"{len(names)} patch(es) applied" if names else "no bundled patches")
    run(["ebuild", str(eb), "clean"])
    return res


def _ver_key(ver: str):
    return [(0, int(t)) if t.isdigit() else (1, t) for t in re.findall(r"\d+|[A-Za-z_]+", ver)]


def gentoo_ebuild(gentoo: Path, cat: str, pn: str, ver: str | None) -> Path | None:
    """Newest (or the given version of the) live ebuild of cat/pn in ::gentoo."""
    best, best_key = None, None
    for p in (gentoo / cat / pn).glob(f"{pn}-*.ebuild"):
        m = re.match(rf"^{re.escape(pn)}-(\d[^/]*?)(?:-r(\d+))?\.ebuild$", p.name)
        if not m or "9999" in p.name or (ver and m.group(1) != ver):
            continue
        key = (_ver_key(m.group(1)), int(m.group(2) or 0))
        if best_key is None or key > best_key:
            best, best_key = p, key
    return best


def prepare_kms(work: Path, ver: str | None) -> bool:
    """nvidia-drivers renames its unpacked source tree to kernel-module-source/
    before it applies user patches (src_prepare), and S is WORKDIR."""
    kms = work / f"NVIDIA-kernel-module-source-{ver}" if ver else None
    if kms is not None and kms.is_dir():
        kms.rename(work / "kernel-module-source")
        return True
    return False


def apply_queue(s_dir: Path, queue: list[tuple[Path, str]]) -> tuple[str, str] | None:
    """patch -p1 each file in order (what eapply does); returns (label, log) of the first failure."""
    for patch, label in queue:
        q = run(["patch", "-p1", "-f", "-g0", "--no-backup-if-mismatch", "-s", "-i", str(patch)], cwd=str(s_dir))
        if q.returncode != 0:
            return label, "\n".join((q.stdout + q.stderr).splitlines()[-25:])
    return None


def check_patch_set(repo: Path, key: str, portage_tmp: Path, gentoo: Path) -> dict:
    """Do the Portage user patches in patches/portage/<key> apply to Gentoo's source?

    <key> is cat/pn, or cat/pn-VER for a set tied to one version.  Gentoo's own
    PATCHES=() are applied first, then ours in file-name order (what Portage
    does), all with patch -p1 in S.
    """
    res = {"ebuild": f"patches/portage/{key}", "status": "ok", "notes": [], "failed": None, "log": ""}
    cat, name = key.split("/")
    m = re.match(r"^(.+?)-(\d[\w.]*)$", name)
    pn, ver = (m.group(1), m.group(2)) if m and (gentoo / cat / m.group(1)).is_dir() else (name, None)
    eb = gentoo_ebuild(gentoo, cat, pn, ver)
    if eb is None:
        res["status"], res["failed"] = "FAIL", f"no {cat}/{pn}{'-' + ver if ver else ''} ebuild in ::gentoo"
        return res
    res["ebuild"] += f"  (on {eb.stem})"
    run(["ebuild", str(eb), "clean"])
    for phase, env in (("fetch", None), ("unpack", {"FEATURES": "noauto"})):
        p = run(["ebuild", str(eb), phase], env=env)
        if p.returncode != 0:
            res["status"], res["failed"] = "FAIL", f"Gentoo {eb.stem}: {phase}"
            res["log"] = "\n".join((p.stdout + p.stderr).splitlines()[-30:])
            return res
    base = portage_tmp / "portage" / cat / eb.stem
    work, temp = base / "work", base / "temp"
    s_dir = source_dir(work, temp)
    if prepare_kms(work, ver):
        s_dir = work
    queue = [(eb.parent / "files" / n, f"Gentoo: {n}") for n in patches_in(eb.read_text(encoding="utf-8"))[0]]
    queue += [(f, f.name) for f in sorted((repo / "patches" / "portage" / key).glob("*.patch"))]
    bad = apply_queue(s_dir, queue)
    if bad:
        label, log = bad
        res["status"], res["failed"], res["log"] = "FAIL", f"{label} does not apply to {eb.stem}", log
        return res
    res["notes"].append(f"{len(queue)} patch(es) applied in order")
    run(["ebuild", str(eb), "clean"])
    return res


def render(results: list[dict]) -> str:
    lines = ["### Ebuild verification (fetch, Manifest digests, unpack, bundled patches)", ""]
    lines += ["| Ebuild | Result | Detail |", "|---|---|---|"]
    for r in results:
        detail = r["failed"] or "; ".join(r["notes"]) or ""
        lines.append(f"| `{r['ebuild']}` | {'ok' if r['status'] == 'ok' else '**FAIL**'} | {detail} |")
    bad = [r for r in results if r["status"] != "ok"]
    for r in bad:
        lines += ["", f"<details><summary>{r['ebuild']}: {r['failed']}</summary>", "", "```", r["log"], "```", "</details>"]
    return "\n".join(lines) + "\n"


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--repo", type=Path, default=Path("."), help="overlay root as configured in Portage")
    ap.add_argument("--list-changed", metavar="BASE")
    ap.add_argument("--report", type=Path)
    ap.add_argument("--portage-tmpdir", type=Path, default=None,
                    help="PORTAGE_TMPDIR used by `ebuild` (default: Portage's /var/tmp)")
    ap.add_argument("--gentoo", type=Path, default=Path("/var/db/repos/gentoo"))
    ap.add_argument("ebuilds", nargs="*", help="ebuild paths, or patches:cat/pn for a patch set")
    args = ap.parse_args()

    if args.list_changed:
        print("\n".join(list_changed(args.repo, args.list_changed)))
        return 0
    if not shutil.which("ebuild"):
        print("`ebuild` not found: run this inside a Gentoo environment", file=sys.stderr)
        return 2
    if not args.ebuilds:
        print("no ebuilds to verify")
        return 0
    tmp = args.portage_tmpdir or Path(os.environ.get("PORTAGE_TMPDIR", "/var/tmp"))
    results = []
    for rel in args.ebuilds:
        print(f"== {rel}", flush=True)
        try:
            if rel.startswith("patches:"):
                r = check_patch_set(args.repo.resolve(), rel[len("patches:"):], tmp, args.gentoo)
            else:
                r = check_ebuild(args.repo.resolve(), rel, tmp)
        except subprocess.TimeoutExpired:
            r = {"ebuild": rel, "status": "FAIL", "failed": "timed out", "notes": [], "log": ""}
        print(f"   {r['status']}" + (f": {r['failed']}" if r["failed"] else ""), flush=True)
        results.append(r)
    report = render(results)
    print()
    print(report)
    if args.report:
        args.report.write_text(report, encoding="utf-8")
    return 1 if any(r["status"] != "ok" for r in results) else 0


if __name__ == "__main__":
    sys.exit(main())
