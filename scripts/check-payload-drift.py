#!/usr/bin/env python3
"""Detect and fix drift between this overlay and alarm-aurora's file payloads.

scripts/sync-upstream.py only follows the pins in sources.json.  Many packages
here also carry files that are copied from alarm-aurora (FILESDIR payloads,
patches, kernel config) or Portage user patches (patches/portage/).  Those do
not follow a pin bump by themselves, and an old copy can stay green in CI while
the build breaks (e.g. a patch that no longer applies to the new source).

scripts/payload-map.json says which overlay package corresponds to which
alarm-aurora package directory and records every *reviewed* deviation:

  ported         {file: upstream sha256 the port was based on}.  The overlay
                 file is deliberately different from upstream's.  It is never
                 touched automatically; it is reported when upstream's file
                 changes again, because the port needs redoing.
  upstream_only  upstream files that are deliberately not packaged here.
  rename         {overlay file name: upstream file name}.
  transform      "kernel-module-source": patches with a path prefix.

Every other upstream file must exist here byte-identical.  A differing copy is
"auto-fixable": --fix copies it and bumps the ebuild revision.  An upstream
file nobody has reviewed yet is reported as new.

    check-payload-drift.py --alarm DIR              report, exit 0
    check-payload-drift.py --alarm DIR --fix        copy + revbump, then report
    check-payload-drift.py --alarm DIR --strict     exit 1 if anything is left
    check-payload-drift.py --alarm DIR --strict-train
                                                    exit 1 only for train members
    check-payload-drift.py --alarm DIR --adopt PKG  record the current state of
                                                    PKG as reviewed (after a
                                                    manual re-port)
    check-payload-drift.py --alarm DIR --adopt-all  rebuild the whole baseline
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MAP_PATH = ROOT / "scripts" / "payload-map.json"
SKIP_UPSTREAM = {"PKGBUILD", "LICENSE"}

# Prefix used by x11-drivers/nvidia-drivers: it unpacks NVIDIA's source tarball
# into this directory, so Portage user patches need it in every path.
KMS_PREFIX = "kernel-module-source/"


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def top_files(directory: Path, pattern: str | None = None) -> dict[str, Path]:
    if not directory.is_dir():
        return {}
    out = {}
    for p in sorted(directory.iterdir()):
        if p.is_file() and not p.is_symlink():
            if pattern and not re.search(pattern, p.name):
                continue
            out[p.name] = p
    return out


def transform_kms(data: bytes) -> bytes:
    """alarm's nvidia-open-aurora-dkms patches -> kernel-module-source/ layout."""
    out = []
    for line in data.decode("utf-8").splitlines(keepends=True):
        if line.startswith("diff --git a/"):
            line = re.sub(r"^diff --git a/(\S+) b/(\S+)",
                          lambda m: f"diff --git a/{KMS_PREFIX}{m.group(1)} b/{KMS_PREFIX}{m.group(2)}", line)
        elif line.startswith("--- a/"):
            line = "--- a/" + KMS_PREFIX + line[len("--- a/"):]
        elif line.startswith("+++ b/"):
            line = "+++ b/" + KMS_PREFIX + line[len("+++ b/"):]
        out.append(line)
    return "".join(out).encode("utf-8")


TRANSFORMS = {None: lambda b: b, "kernel-module-source": transform_kms}


class Entry:
    """One tracked directory pair (overlay dir <-> alarm package dir)."""

    def __init__(self, kind: str, key: str, cfg: dict, alarm_root: Path):
        self.kind = kind  # "package" (files/) or "patches" (patches/portage/)
        self.key = key
        self.cfg = cfg
        self.alarm_dir = alarm_root / "packages" / cfg["alarm"]
        if kind == "package":
            self.overlay_dir = ROOT / key / "files"
            self.pattern = None
        else:
            self.overlay_dir = ROOT / "patches" / "portage" / key
            self.pattern = r"\.patch$"
        self.transform = TRANSFORMS[cfg.get("transform")]
        self.rename = cfg.get("rename", {})  # overlay name -> upstream name
        self.rename_rev = {v: k for k, v in self.rename.items()}

    def label(self) -> str:
        return self.key if self.kind == "package" else f"patches:{self.key}"

    def pkg_dir(self) -> Path | None:
        return ROOT / self.key if self.kind == "package" else None


def load_map() -> dict:
    return json.loads(MAP_PATH.read_text(encoding="utf-8"))


def save_map(m: dict) -> None:
    def order(d):
        return {k: d[k] for k in sorted(d)}
    m["packages"] = order(m["packages"])
    m["patch_sets"] = order(m["patch_sets"])
    for sect in ("packages", "patch_sets"):
        for cfg in m[sect].values():
            if "ported" in cfg:
                cfg["ported"] = order(cfg["ported"])
            if "upstream_only" in cfg:
                cfg["upstream_only"] = sorted(cfg["upstream_only"])
    MAP_PATH.write_text(json.dumps(m, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def entries(m: dict, alarm_root: Path) -> list[Entry]:
    out = [Entry("package", k, v, alarm_root) for k, v in m["packages"].items()]
    out += [Entry("patches", k, v, alarm_root) for k, v in m["patch_sets"].items()]
    return out


def analyse(e: Entry) -> dict:
    """Return findings for one entry."""
    res = {"fix": [], "report": [], "new": [], "missing_upstream": False}
    up_files = {n: p for n, p in top_files(e.alarm_dir, e.pattern).items() if n not in SKIP_UPSTREAM}
    if not e.alarm_dir.is_dir():
        res["missing_upstream"] = True
        return res
    ov_files = top_files(e.overlay_dir, e.pattern)
    ported = e.cfg.get("ported", {})
    reviewed_only = set(e.cfg.get("upstream_only", []))
    for up_name, up_path in up_files.items():
        ov_name = e.rename_rev.get(up_name, up_name)
        up_data = e.transform(up_path.read_bytes())
        up_sha = sha256(up_path.read_bytes())
        ov_path = ov_files.get(ov_name)
        if ov_path is None:
            if up_name in reviewed_only:
                continue
            res["new"].append(up_name)
            continue
        if sha256(ov_path.read_bytes()) == sha256(up_data):
            continue
        if ov_name in ported:
            if ported[ov_name] != up_sha:
                res["report"].append(
                    (ov_name, f"upstream `{up_name}` changed since it was ported "
                              f"({ported[ov_name][:8]} -> {up_sha[:8]})"))
            continue
        res["fix"].append((ov_name, up_name, up_data))
    return res


# --- ebuild revision bump -------------------------------------------------

_EBUILD_RE = re.compile(r"^(?P<pn>.+?)-(?P<ver>\d[^/]*?)(?:-r(?P<rev>\d+))?\.ebuild$")


def _ver_key(ver: str):
    return [(0, int(t)) if t.isdigit() else (1, t) for t in re.findall(r"\d+|[A-Za-z_]+", ver)]


def newest_ebuild(pkg_dir: Path) -> Path | None:
    best, best_key = None, None
    for p in pkg_dir.glob("*.ebuild"):
        m = _EBUILD_RE.match(p.name)
        if not m:
            continue
        key = (_ver_key(m.group("ver")), int(m.group("rev") or 0))
        if best_key is None or key > best_key:
            best, best_key = p, key
    return best


def pkg_has_pending_change(pkg_dir: Path) -> bool:
    """True if an ebuild in this package is already added/renamed/modified in the
    worktree, i.e. a pin bump in the same run already produces a new install."""
    try:
        out = subprocess.run(["git", "-C", str(ROOT), "status", "--porcelain", "--", str(pkg_dir)],
                             capture_output=True, text=True, check=True).stdout
    except (OSError, subprocess.CalledProcessError):
        return False
    return any(".ebuild" in line for line in out.splitlines())


def bump_revision(pkg_dir: Path) -> str | None:
    eb = newest_ebuild(pkg_dir)
    if eb is None:
        return None
    m = _EBUILD_RE.match(eb.name)
    rev = int(m.group("rev") or 0) + 1
    new = eb.with_name(f"{m.group('pn')}-{m.group('ver')}-r{rev}.ebuild")
    if subprocess.run(["git", "-C", str(ROOT), "mv", str(eb), str(new)],
                      capture_output=True).returncode != 0:
        os.rename(eb, new)
    return f"{eb.name} -> {new.name}"


# --- adopt / baseline -----------------------------------------------------

def adopt(e: Entry) -> None:
    ported, upstream_only = {}, []
    if not e.alarm_dir.is_dir():
        return
    ov_files = top_files(e.overlay_dir, e.pattern)
    for up_name, up_path in top_files(e.alarm_dir, e.pattern).items():
        if up_name in SKIP_UPSTREAM:
            continue
        ov_name = e.rename_rev.get(up_name, up_name)
        ov_path = ov_files.get(ov_name)
        if ov_path is None:
            upstream_only.append(up_name)
        elif sha256(ov_path.read_bytes()) != sha256(e.transform(up_path.read_bytes())):
            ported[ov_name] = sha256(up_path.read_bytes())
    if ported:
        e.cfg["ported"] = ported
    else:
        e.cfg.pop("ported", None)
    if upstream_only:
        e.cfg["upstream_only"] = upstream_only
    else:
        e.cfg.pop("upstream_only", None)


# Overlay packages whose alarm directory does not follow the naming rules.
EXPLICIT = {
    "app-emulation/fex-emu-aurora": {"alarm": "fex-emu"},
    "sys-kernel/aurora-sources": {"alarm": "linux-aurora", "rename": {"aurora-universal.config": "config"}},
}
PATCH_ALARM = {
    "app-emulation/qemu": {"alarm": "qemu-user-static"},
    "gnome-base/gnome-settings-daemon": {"alarm": "gnome-settings-daemon-aurora"},
    "gnome-extra/iio-sensor-proxy": {"alarm": "iio-sensor-proxy-aurora"},
    "kde-plasma/kwin": {"alarm": "kwin-aurora"},
    "x11-wm/mutter": {"alarm": "mutter-aurora"},
    "x11-drivers/nvidia-drivers-620.85.02": {"alarm": "nvidia-open-aurora-dkms", "transform": "kernel-module-source"},
}


def discover(alarm_root: Path, m: dict) -> None:
    pk = m.setdefault("packages", {})
    for fd in sorted(ROOT.glob("*/*/files")):
        key = "/".join(fd.parts[-3:-1])
        if key in pk:
            continue
        pn = fd.parts[-2]
        cands = [EXPLICIT.get(key, {}).get("alarm")] if key in EXPLICIT else \
            [pn, pn.replace("-aurora", ""), "aurora-" + pn]
        alarm = next((c for c in cands if c and (alarm_root / "packages" / c).is_dir()), None)
        if alarm:
            cfg = {"alarm": alarm}
            cfg.update({k: v for k, v in EXPLICIT.get(key, {}).items() if k != "alarm"})
            pk[key] = cfg
    ps = m.setdefault("patch_sets", {})
    base = ROOT / "patches" / "portage"
    for d in sorted(p for p in base.glob("*/*") if p.is_dir()):
        key = "/".join(d.parts[-2:])
        if key in ps:
            continue
        cfg = dict(PATCH_ALARM.get(key, {"alarm": d.name}))
        if (alarm_root / "packages" / cfg["alarm"]).is_dir():
            ps[key] = cfg


# --- report ----------------------------------------------------------------

def render(results: list[tuple[Entry, dict]], fixed: list[str], train: set[str]) -> tuple[str, int, int]:
    lines = ["### Payload drift (files copied from alarm-aurora)", ""]
    n_left = n_train = 0

    def sect(title, rows):
        if rows:
            lines.extend([f"**{title}**", "", "| Package | File | Detail |", "|---|---|---|"])
            lines.extend(rows)
            lines.append("")

    if fixed:
        lines.extend(["**Auto-synced in this run** (byte-identical copies refreshed from upstream)", ""])
        lines.extend(f"- {x}" for x in fixed)
        lines.append("")
    rep_rows, new_rows, fix_rows, miss_rows = [], [], [], []
    for e, r in results:
        mark = " (train)" if e.key in train else ""
        if r["missing_upstream"]:
            miss_rows.append(f"| `{e.label()}`{mark} | — | alarm package `{e.cfg['alarm']}` no longer exists upstream |")
            n_left += 1
            n_train += e.key in train
        for f, d in r["report"]:
            rep_rows.append(f"| `{e.label()}`{mark} | `{f}` | {d} |")
            n_left += 1
            n_train += e.key in train
        for f in r["new"]:
            new_rows.append(f"| `{e.label()}`{mark} | `{f}` | new upstream file: package it, or add it to `upstream_only` |")
            n_left += 1
            n_train += e.key in train
        for f, up, _ in r["fix"]:
            fix_rows.append(f"| `{e.label()}`{mark} | `{f}` | differs from upstream `{up}`; run with `--fix` |")
            n_left += 1
            n_train += e.key in train
    sect("Needs re-porting (a deliberately different file changed upstream)", rep_rows)
    sect("New upstream files", new_rows)
    sect("Auto-fixable (byte-identical copy is stale)", fix_rows)
    sect("Upstream package gone", miss_rows)
    if not (fixed or rep_rows or new_rows or fix_rows or miss_rows):
        lines.append("No payload drift: every tracked file matches alarm-aurora or is a reviewed deviation.")
        lines.append("")
    return "\n".join(lines) + "\n", n_left, n_train


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--alarm", type=Path, required=True, help="alarm-aurora checkout")
    ap.add_argument("--fix", action="store_true")
    ap.add_argument("--strict", action="store_true")
    ap.add_argument("--strict-train", action="store_true")
    ap.add_argument("--report", type=Path)
    ap.add_argument("--adopt", metavar="KEY", help="package (cat/pn) or patch set (patches:cat/pn)")
    ap.add_argument("--adopt-all", action="store_true")
    ap.add_argument("--github-output", type=Path)
    args = ap.parse_args()

    m = load_map()
    if args.adopt_all:
        discover(args.alarm, m)
        for e in entries(m, args.alarm):
            adopt(e)
        save_map(m)
        print(f"baseline rebuilt: {len(m['packages'])} packages, {len(m['patch_sets'])} patch sets")
        return 0
    if args.adopt:
        key = args.adopt
        sect, k = ("patch_sets", key[len("patches:"):]) if key.startswith("patches:") else ("packages", key)
        if k not in m[sect]:
            print(f"unknown entry {key}", file=sys.stderr)
            return 2
        e = Entry("patches" if sect == "patch_sets" else "package", k, m[sect][k], args.alarm)
        adopt(e)
        save_map(m)
        print(f"adopted {key}")
        for f in sorted(e.cfg.get("ported", {})):
            print(f"  deliberately different from upstream: {f}")
        for f in e.cfg.get("upstream_only", []):
            print(f"  upstream file not packaged: {f}")
        return 0

    results, fixed = [], []
    for e in entries(m, args.alarm):
        r = analyse(e)
        if args.fix and r["fix"]:
            e.overlay_dir.mkdir(parents=True, exist_ok=True)
            names = []
            for ov_name, up_name, data in r["fix"]:
                (e.overlay_dir / ov_name).write_bytes(data)
                names.append(ov_name)
            note = f"`{e.label()}`: refreshed {', '.join(f'`{n}`' for n in names)}"
            if e.pkg_dir() is not None:
                if pkg_has_pending_change(e.pkg_dir()):
                    note += " (ebuild already changed in this run, no revbump)"
                else:
                    bumped = bump_revision(e.pkg_dir())
                    note += f"; revbump {bumped}" if bumped else "; no ebuild found to revbump"
            fixed.append(note)
            r["fix"] = []
        results.append((e, r))

    report, n_left, n_train = render(results, fixed, set(m.get("train_packages", [])))
    print(report)
    if args.report:
        args.report.write_text(report, encoding="utf-8")
    if args.github_output:
        with args.github_output.open("a", encoding="utf-8") as fh:
            fh.write(f"drift_fixed={'true' if fixed else 'false'}\n")
            fh.write(f"drift_left={'true' if n_left else 'false'}\n")
            fh.write(f"drift_train={'true' if n_train else 'false'}\n")
    if args.strict and n_left:
        return 1
    if args.strict_train and n_train:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
