#!/usr/bin/env python3
"""Sync upstream aurora-silicon/alarm-aurora pins into aurora-overlay.

Compares local scripts/sources.json against aurora-silicon/alarm-aurora's
sources.json. For simple (non-Rust, non-git-r3) ebuilds with a single COMMIT
pin, it bumps COMMIT (and renames the ebuild if the Gentoo PV increased),
downloads the new tarball to regenerate BLAKE2B/SHA512 Manifest entries, and
updates scripts/sources.json.

Rust packages (which require Cargo CRATES regeneration), git-r3 packages, and
unmapped/new upstream components are reported in the Markdown summary for
manual review rather than blindly mutated.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
import urllib.error
import urllib.request
from datetime import datetime, timedelta, timezone
from pathlib import Path

USER_AGENT = os.environ.get(
    "AURORA_SYNC_USER_AGENT",
    "Mozilla/5.0 (compatible; aurora-overlay-sync; +https://github.com/zeroninefourfour/aurora-overlay)",
)
UPSTREAM_REPO = "aurora-silicon/alarm-aurora"
UPSTREAM_SOURCES_URLS = (
    f"https://raw.githubusercontent.com/{UPSTREAM_REPO}/main/sources.json",
    f"https://raw.githubusercontent.com/{UPSTREAM_REPO}/master/sources.json",
)

# Map alarm-aurora sources.json keys -> list of Gentoo package directories.
# Packages with CRATES= or git-r3 are detected automatically and flagged manual.
COMPONENT_MAP: dict[str, list[str]] = {
    "kernel-aurora": ["sys-kernel/aurora-sources"],
    "aura": ["sys-boot/aura"],
    "uboot-aurora": ["sys-boot/uboot-aurora"],
    "mesa-aurora": ["dev-util/mesa_clc", "media-libs/mesa-aurora", "media-libs/aurora-flatpak-gl"],
    "speakerguardd": ["sys-apps/speakerguardd"],
    "speakerguardd-v2": ["media-sound/speakerguardd-v2"],
    "aurora-speaker-upgrade": ["media-sound/aurora-speaker-upgrade"],
    "aurora-camera-denoise": ["media-video/aurora-camera-denoise"],
    "aurora-kbd-light": ["sys-apps/aurora-kbd-light"],
    "aurora-xart": ["sys-apps/aurora-xart"],
    "alsa-ucm-conf-aurora": ["media-libs/alsa-ucm-conf-aurora"],
    "aurora-audio": ["media-libs/aurora-audio"],
    "aurora-bless": ["sys-apps/aurora-bless"],
    "aurora-neo-platform-config": ["sys-apps/aurora-neo-platform-config"],
    "aurora-firstboot": [
        "sys-apps/aurora-firstboot",
        "sys-apps/aurora-gamemode",
        "sys-apps/aurora-power-budget",
        "sys-apps/aurora-secboot",
    ],
    "aurora-cec": ["sys-apps/aurora-cec"],
    "aurora-nvidia-egpu": ["x11-misc/aurora-nvidia-egpu"],
    "aurora-nvidia-egpu-upload-shadow": ["x11-misc/aurora-nvidia-egpu-upload-shadow"],
    "libva-v4l2-request-avd": ["media-libs/libva-v4l2-request-avd"],
    "avd-fw": ["sys-firmware/avd-fw"],
    "upower-aurora": ["sys-power/upower-aurora"],
    "libfprint-aurora": ["sys-auth/libfprint-aurora"],
    "omarchy-ane-tools": ["dev-util/omarchy-ane-tools"],
    "mil-hwx-compiler": ["dev-util/mil-hwx-compiler"],
    "fex-emu": ["app-emulation/fex-emu-aurora"],
    "aurora-touchid-rearm": ["sys-auth/aurora-touchid-rearm"],
    "aurora-fido": ["sys-auth/aurora-fido"],
    "aurora-sep-sk": ["sys-auth/aurora-sep-sk"],
    "aurora-sep-luks": ["sys-auth/aurora-sep-luks"],
    "aurora-sep-host-state": ["sys-auth/aurora-sep-host-state"],
    "omdrop-awdl": ["net-wireless/omdrop-awdl"],
    "aurora-diag": ["sys-apps/aurora-diag"],
    "aurora-wifi-firmware": ["sys-firmware/aurora-wifi-firmware"],
}

# Packages intentionally skipped from auto-bump even if they have no CRATES=.
FORCE_MANUAL_PKGS = {
    "app-emulation/fex-emu-aurora",  # complex multi-tarball / submodule layout
    "dev-util/mesa_clc",             # must stay version-locked with media-libs/mesa-aurora
    "media-libs/aurora-flatpak-gl",  # must stay version-locked with media-libs/mesa-aurora (COMMIT + MESA_SHA256)
    "sys-auth/libfprint-aurora",     # pinned git-r3 due to Freedesktop Anubis
}

def load_train_components(repo_root: Path) -> set[str]:
    """Components alarm-aurora releases together (boot chain); see payload-map.json."""
    try:
        data = json.loads((repo_root / "scripts" / "payload-map.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return set()
    return set(data.get("train_components", []))


GENTOO_PV_RE = re.compile(
    r"^[0-9]+(\.[0-9]+)*[a-z]?(_(alpha|beta|pre|rc|p)[0-9]*)*(-r[0-9]+)?$"
)


def http_get(url: str, timeout: int = 60, github_api: bool = False) -> bytes:
    headers = {"User-Agent": USER_AGENT}
    if github_api:
        headers["Accept"] = "application/vnd.github+json"
        token = os.environ.get("GITHUB_TOKEN")
        if token:
            headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read()


def fetch_upstream_sources() -> dict:
    last_err: Exception | None = None
    for url in UPSTREAM_SOURCES_URLS:
        try:
            data = http_get(url, timeout=30)
            return json.loads(data.decode("utf-8"))
        except Exception as err:  # noqa: BLE001
            last_err = err
    raise RuntimeError(f"Failed to fetch upstream sources.json: {last_err}")


def fetch_recent_patch_commits(days: int = 7) -> list[tuple[str, str, str]]:
    """Return recent (sha[:8], date, subject) commits touching patches/ in alarm-aurora."""
    since = (datetime.now(timezone.utc) - timedelta(days=days)).strftime("%Y-%m-%dT%H:%M:%SZ")
    url = f"https://api.github.com/repos/{UPSTREAM_REPO}/commits?path=patches&since={since}&per_page=10"
    try:
        raw = http_get(url, timeout=20, github_api=True)
        commits = json.loads(raw.decode("utf-8"))
        out = []
        for c in commits:
            sha = c["sha"][:8]
            date = c["commit"]["author"]["date"][:10]
            msg = c["commit"]["message"].splitlines()[0]
            out.append((sha, date, msg))
        return out
    except Exception:  # noqa: BLE001
        return []


def to_gentoo_pv(ver: str | None) -> str | None:
    if not ver:
        return None
    v = ver.strip()
    # 1.3.r11 -> 1.3_p11
    v = re.sub(r"\.r([0-9]+)$", r"_p\1", v)
    # 1.0.0-alpha.2 -> 1.0.0_alpha2
    v = re.sub(r"-(alpha|beta|rc|pre)\.?([0-9]*)$", r"_\1\2", v)
    # 1.0.0b13.1 -> 1.0.0_beta13
    v = re.sub(r"b([0-9]+)(\.[0-9]+)?$", r"_beta\1", v)
    return v if GENTOO_PV_RE.match(v) else None


def _base_version_tuple(pv: str) -> tuple[int, ...]:
    base = re.split(r"[_-]", pv, maxsplit=1)[0]
    nums = re.findall(r"[0-9]+", base)
    return tuple(int(n) for n in nums)


def pv_is_newer(cand: str, current: str) -> bool:
    """Return True if candidate PV has a strictly higher numeric base version."""
    return _base_version_tuple(cand) > _base_version_tuple(current)


def extract_src_uri_entries(ebuild_text: str, pn: str, pv: str, commit: str) -> list[tuple[str, str]]:
    """Extract (url, distfile_name) pairs from SRC_URI that reference COMMIT."""
    m = re.search(r'SRC_URI="([^"]*)"', ebuild_text, re.S)
    if not m:
        return []
    body = m.group(1)
    pv_nodash = pv.split("-r")[0]
    replacements = {
        "${COMMIT}": commit,
        "${PN}": pn,
        "${PV}": pv_nodash,
        "${P}": f"{pn}-{pv_nodash}",
    }
    # Also expand simple literal VAR="value" assignments defined in the ebuild
    # (e.g. MY_PN="libva-v4l2_request"), resolving references between them.
    for name, val in re.findall(r'^([A-Z][A-Z0-9_]*)="([^"$]*)"$', ebuild_text, re.M):
        if name != "COMMIT":
            replacements.setdefault("${" + name + "}", val)
    for _ in range(3):
        for k, v in replacements.items():
            body = body.replace(k, v)

    tokens = body.split()
    entries: list[tuple[str, str]] = []
    i = 0
    while i < len(tokens):
        tok = tokens[i]
        if tok.startswith(("http://", "https://")):
            if i + 2 < len(tokens) and tokens[i + 1] == "->":
                entries.append((tok, tokens[i + 2]))
                i += 3
                continue
            entries.append((tok, tok.rsplit("/", 1)[-1]))
        i += 1
    return entries


def compute_hashes(data: bytes) -> tuple[int, str, str, str]:
    size = len(data)
    b2b = hashlib.blake2b(data, digest_size=64).hexdigest()
    sha512 = hashlib.sha512(data).hexdigest()
    sha256 = hashlib.sha256(data).hexdigest()
    return size, b2b, sha512, sha256


def update_manifest(manifest_path: Path, old_distfiles: set[str], new_dist: dict[str, tuple[int, str, str]]) -> None:
    lines: dict[str, str] = {}
    if manifest_path.exists():
        for raw in manifest_path.read_text(encoding="utf-8").splitlines():
            parts = raw.split()
            if len(parts) >= 6 and parts[0] == "DIST":
                fname = parts[1]
                if fname not in old_distfiles:
                    lines[fname] = raw
    for fname, (size, b2b, sha512) in new_dist.items():
        lines[fname] = f"DIST {fname} {size} BLAKE2B {b2b} SHA512 {sha512}"
    ordered = [lines[k] for k in sorted(lines)]
    manifest_path.write_text("\n".join(ordered) + "\n", encoding="utf-8")


def sync_package(
    repo_root: Path,
    pkg_atom: str,
    new_commit: str,
    new_ver: str | None,
    expected_sha256: str | None,
    dry_run: bool,
) -> tuple[str, str]:
    """Attempt to auto-bump a single package.

    Returns (status, detail) where status is one of:
      'unchanged', 'updated', 'manual', 'error'
    """
    pkg_dir = repo_root / pkg_atom
    if not pkg_dir.is_dir():
        return "manual", f"`{pkg_atom}` directory not found"

    if pkg_atom in FORCE_MANUAL_PKGS:
        return "manual", f"`{pkg_atom}` requires manual update"

    ebuilds = sorted(pkg_dir.glob("*.ebuild"))
    if len(ebuilds) != 1:
        return "manual", f"`{pkg_atom}` has {len(ebuilds)} ebuilds (expected 1)"

    eb_path = ebuilds[0]
    text = eb_path.read_text(encoding="utf-8")

    if "CRATES=" in text or "inherit cargo" in text or " cargo " in text or "git-r3" in text:
        return "manual", f"`{pkg_atom}` uses Cargo CRATES or git-r3"

    cm = re.search(r'^COMMIT="([0-9a-f]{7,40})"$', text, re.M)
    if not cm:
        return "manual", f"`{pkg_atom}` has no standard COMMIT= pin"

    old_commit = cm.group(1)
    if old_commit == new_commit:
        return "unchanged", f"`{pkg_atom}` already at `{new_commit[:12]}`"

    pn = pkg_dir.name
    old_pv = eb_path.stem[len(pn) + 1 :]
    cand_pv = to_gentoo_pv(new_ver)
    # Only rename ebuild if upstream base version strictly increased
    new_pv = old_pv
    if cand_pv and "_p" not in old_pv and pv_is_newer(cand_pv, old_pv):
        new_pv = cand_pv

    old_entries = extract_src_uri_entries(text, pn, old_pv, old_commit)
    new_text = re.sub(
        r'^COMMIT="[0-9a-f]{7,40}"$',
        f'COMMIT="{new_commit}"',
        text,
        count=1,
        flags=re.M,
    )
    new_entries = extract_src_uri_entries(new_text, pn, new_pv, new_commit)
    if not new_entries:
        return "manual", f"`{pkg_atom}` has no parseable SRC_URI"

    changed_entries = [
        (url, fname)
        for (url, fname) in new_entries
        if new_commit in url or new_commit in fname
    ]
    if not changed_entries:
        return "manual", f"`{pkg_atom}` SRC_URI does not reference COMMIT"

    if dry_run:
        rename_note = f" ({old_pv} -> {new_pv})" if new_pv != old_pv else ""
        return "updated", f"`{pkg_atom}`{rename_note}: `{old_commit[:12]}` -> `{new_commit[:12]}` (dry-run)"

    new_dist: dict[str, tuple[int, str, str]] = {}
    for url, fname in changed_entries:
        try:
            data = http_get(url, timeout=120)
        except urllib.error.URLError as err:
            return "error", f"`{pkg_atom}` failed to download `{url}`: {err}"
        size, b2b, sha512, sha256 = compute_hashes(data)
        if expected_sha256 and len(changed_entries) == 1 and sha256 != expected_sha256:
            return "error", (
                f"`{pkg_atom}` sha256 mismatch: got `{sha256[:12]}`, "
                f"upstream sources.json expected `{expected_sha256[:12]}`"
            )
        new_dist[fname] = (size, b2b, sha512)

    old_distfiles = {
        fname for (url, fname) in old_entries if old_commit in url or old_commit in fname
    }

    target_eb = pkg_dir / f"{pn}-{new_pv}.ebuild"
    target_eb.write_text(new_text, encoding="utf-8")
    if target_eb != eb_path:
        eb_path.unlink()

    update_manifest(pkg_dir / "Manifest", old_distfiles, new_dist)
    rename_note = f" ({old_pv} -> {new_pv})" if new_pv != old_pv else ""
    return "updated", f"`{pkg_atom}`{rename_note}: `{old_commit[:12]}` -> `{new_commit[:12]}`"


def main() -> int:
    ap = argparse.ArgumentParser(description="Sync upstream aurora-silicon pins.")
    ap.add_argument("--dry-run", action="store_true", help="Do not modify files or download tarballs")
    ap.add_argument("--report", type=Path, help="Write Markdown report to this path")
    ap.add_argument("--github-output", type=Path, help="Append key=value outputs for GitHub Actions")
    ap.add_argument(
        "--fail-on-train",
        action="store_true",
        help="Exit 1 when a boot-chain train component still has an unported change (merge gate)",
    )
    args = ap.parse_args()

    repo_root = Path(__file__).resolve().parent.parent
    local_sources_path = repo_root / "scripts" / "sources.json"
    local_sources = json.loads(local_sources_path.read_text(encoding="utf-8"))
    upstream_sources = fetch_upstream_sources()
    train = load_train_components(repo_root)
    pending: set[str] = set()  # components with a change this script cannot apply

    auto_updated: list[str] = []
    manual_items: list[str] = []
    errors: list[str] = []
    sources_changed = False

    for name in sorted(set(local_sources) | set(upstream_sources)):
        old = local_sources.get(name)
        new = upstream_sources.get(name)

        if new is None:
            pending.add(name)
            manual_items.append(
                f"| `{name}` | `{old.get('version', '?')}` | **removed upstream** |"
            )
            continue

        pkgs = COMPONENT_MAP.get(name)

        if old is None and not pkgs:
            pending.add(name)
            manual_items.append(
                f"| `{name}` | — | **new upstream component** `{new.get('version', '?')}` @ `{new.get('commit', '')[:12]}` |"
            )
            continue

        old_ver = old.get("version") if old else "—"
        old_commit = old.get("commit", "") if old else ""
        new_ver, new_commit = new.get("version"), new.get("commit", "")
        if old is not None and old_ver == new_ver and old_commit == new_commit:
            continue

        if not pkgs:
            pending.add(name)
            manual_items.append(
                f"| `{name}` | `{old_ver}` @ `{old_commit[:12]}` | `{new_ver}` @ `{new_commit[:12]}` (not mapped in overlay) |"
            )
            continue

        all_ok = True
        any_updated = False
        for pkg in pkgs:
            status, detail = sync_package(
                repo_root,
                pkg,
                new_commit=new_commit,
                new_ver=new_ver,
                expected_sha256=new.get("sha256"),
                dry_run=args.dry_run,
            )
            if status == "updated":
                auto_updated.append(f"- {detail}")
                any_updated = True
            elif status == "unchanged":
                pass
            elif status == "manual":
                all_ok = False
                pending.add(name)
                manual_items.append(
                    f"| `{name}` (`{pkg}`) | `{old_ver}` @ `{old_commit[:12]}` | `{new_ver}` @ `{new_commit[:12]}` — {detail} |"
                )
            else:
                all_ok = False
                pending.add(name)
                errors.append(f"- {detail}")

        if all_ok and (any_updated or all(
            sync_package(repo_root, pkg, new_commit, new_ver, None, dry_run=True)[0] == "unchanged"
            for pkg in pkgs
        )):
            if not args.dry_run:
                local_sources[name] = new
                sources_changed = True

    if sources_changed and not args.dry_run:
        local_sources_path.write_text(
            json.dumps(local_sources, indent=2) + "\n", encoding="utf-8"
        )

    patch_commits = fetch_recent_patch_commits(days=7)

    train_pending = sorted(pending & train)
    report_lines: list[str] = ["## Upstream Aurora Silicon Sync Summary", ""]
    if train_pending:
        report_lines.extend([
            "> **Merge blocked: the boot-chain train is incomplete.** These components changed upstream but "
            "need a manual port: " + ", ".join(f"`{c}`" for c in train_pending) + ". "
            "Kernel, Aura, U-Boot, aurora-bless and Mesa are released together by alarm-aurora; "
            "merging only part of them gives a mismatched boot chain. Port them first "
            "(see `docs/upstream-sync.md`), then re-run this workflow.",
            "",
        ])
    if auto_updated:
        report_lines.append("### Auto-bumped packages")
        report_lines.extend(auto_updated)
        report_lines.append("")
    if manual_items:
        report_lines.append("### Manual review needed (Rust CRATES / git-r3 / new components)")
        report_lines.append("| Component | Pinned here | Upstream |")
        report_lines.append("|---|---|---|")
        report_lines.extend(manual_items)
        report_lines.append("")
    if errors:
        report_lines.append("### Errors")
        report_lines.extend(errors)
        report_lines.append("")
    if patch_commits:
        report_lines.append("### Recent `alarm-aurora` `patches/` commits (last 7 days)")
        for sha, date, msg in patch_commits:
            report_lines.append(f"- `{sha}` ({date}): {msg}")
        report_lines.append("")

    if not auto_updated and not manual_items and not errors:
        report_lines.append("All tracked pins are up to date with upstream `alarm-aurora`.")

    report = "\n".join(report_lines) + "\n"
    print(report)

    if args.report:
        args.report.write_text(report, encoding="utf-8")

    has_changes = bool(auto_updated or sources_changed)
    has_manual = bool(manual_items or errors)

    if args.github_output:
        with args.github_output.open("a", encoding="utf-8") as fh:
            fh.write(f"has_changes={'true' if has_changes else 'false'}\n")
            fh.write(f"has_manual={'true' if has_manual else 'false'}\n")
            fh.write(f"train_blocked={'true' if train_pending else 'false'}\n")

    if args.fail_on_train and train_pending:
        print(
            "boot-chain train incomplete, unported: " + ", ".join(train_pending),
            file=sys.stderr,
        )
        return 1
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
