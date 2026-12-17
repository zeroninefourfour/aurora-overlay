# Keeping up with alarm-aurora

alarm-aurora (`aurora-silicon/alarm-aurora`) is the source of truth for the
Aurora pins and for many files this overlay carries. Most of the follow-up is
automatic; what is left is listed for a person (or an AI) with exact file names.

## What runs

| What | Where | When |
|---|---|---|
| Pin bumps: new `COMMIT`, version, Manifest hashes | `scripts/sync-upstream.py` | daily, `upstream-watch.yml` |
| Copy files that must be byte-identical to upstream, bump the ebuild revision | `scripts/check-payload-drift.py --fix` | same run |
| One PR `chore/upstream-sync`, CI dispatched on it, closed when empty | `upstream-watch.yml` | same run |
| One tracking issue for what only a person can do | `upstream-watch.yml` | same run |
| Fetch, Manifest digest, unpack and bundled-patch check of every touched ebuild | `ebuild-verify` job in `ci.yml` (Gentoo container) | every push / PR |
| Do the `patches/portage/` sets still apply to Gentoo's current source? | same job, for changed sets | every push / PR |
| Merge gate for the boot chain | `upstream-gate` job in `ci.yml` | sync PR only |

A green sync PR therefore means: the distfiles match the Manifest, the archives
unpack, every `PATCHES=( … )` entry applies, the Portage user patches apply to
Gentoo's source, and no boot-chain component is waiting for a manual port.
It still does **not** mean it builds or boots: nothing here compiles C, Rust
or a kernel, and nothing runs on hardware.

## The boot-chain train

Kernel (`kernel-aurora`), `aura`, `uboot-aurora`, `aurora-bless` and
`mesa-aurora` are released together by alarm-aurora. The danger is a PR that
moves *part* of them while the rest is still unported: that is a boot chain
that never existed upstream. So the gate (`scripts/train_gate.py`) blocks only
when both are true:

- the PR **touches** the train: a file under one of `train_packages` changed
  (also by the payload refresh), or the pin of a `train_components` entry in
  `scripts/sources.json` moved;
- part of the train is **pending**: a train component the bot could not port
  (Rust crates, new build logic), or unresolved payload drift in a train package.

Then the PR is converted to a draft, gets a "Merge blocked" banner and the
`upstream-gate` check fails. A PR that does not touch the train (for example
only `aurora-firstboot` and friends) is *not* held back; it gets a one-line
heads-up and the pending ports stay in the tracking issue. The lists live in
`scripts/payload-map.json` (`train_components`, `train_packages`).

The draft state is set when the PR is created and re-synced on every run
(`gh pr ready [--undo]`), because create-pull-request cannot change it later.
If you un-draft a blocked PR by hand, the next run converts it back.

## What to do with each kind of report

**Manual review needed** (Rust `CRATES`, git-r3, new or unmapped component).
Port it by hand: read the alarm-aurora PKGBUILD diff, update the ebuild,
regenerate the Manifest (and `CRATES` for Rust packages), update the entry in
`scripts/sources.json`. Merge that to `main`; the next run (or a manual
`workflow_dispatch`) re-evaluates the sync PR and the gate clears.

**Needs re-porting** (payload drift). A file that is *deliberately different*
from upstream's changed upstream again. Compare, re-apply the Gentoo-specific
parts, then record the new upstream state:

```sh
python3 scripts/check-payload-drift.py --alarm /path/to/alarm-aurora --adopt sys-apps/foo
# patch sets: --adopt patches:media-video/pipewire
```

**New upstream files.** alarm-aurora added a file to a package we track. Either
package it (ebuild + `files/`) or mark it reviewed:

```sh
python3 scripts/check-payload-drift.py --alarm /path/to/alarm-aurora --adopt sys-apps/foo
```

`--adopt` records everything that differs or is missing *as it is now*, so run
it only after you have looked at the report. Note that it also accepts the
current deviations of that package.

**Auto-fixable** never needs a person: the bot copies the file and bumps the
ebuild revision (`foo-1.ebuild` → `foo-1-r1.ebuild`). Run locally with `--fix`.

## Adding a package to the checks

Add its directory pair to `scripts/payload-map.json` (or run
`check-payload-drift.py --adopt-all` after creating `files/`; it discovers
packages whose alarm-aurora directory has the same name, `aurora-` prefix or
`-aurora` suffix). Fields per package: `alarm` (directory under `packages/`),
`rename` (`{"overlay name": "upstream name"}`), `ported` (file → upstream
sha256 the port was based on), `upstream_only` (reviewed, not packaged),
`transform` (`kernel-module-source` for the NVIDIA patches, whose paths get the
`kernel-module-source/` prefix `nvidia-drivers` unpacks into).

## Running the checks locally

```sh
python3 -m unittest discover -s tests -b          # unit tests for the drift tool
python3 scripts/sync-upstream.py --dry-run --github-output /tmp/outputs   # train_pending=...
python3 scripts/train_gate.py --base origin/main --outputs /tmp/outputs   # on a sync branch
git clone --depth 1 --filter=blob:none --sparse https://github.com/aurora-silicon/alarm-aurora .alarm
git -C .alarm sparse-checkout set packages
python3 scripts/check-payload-drift.py --alarm .alarm                 # report
python3 scripts/check-payload-drift.py --alarm .alarm --fix           # refresh
```

`scripts/ci/verify-ebuilds.py` needs Portage (`ebuild`) and the overlay set up
as a repository; `scripts/ci/run-in-container.sh` does that setup in a
`gentoo/stage3` container.

## Known limits

- `ebuild-verify` stops after `unpack` and the patch check; it never runs
  `src_prepare`, `src_compile` or tests (they need the build dependencies).
  `PATCHES+=` (conditional) and `eapply` calls inside a custom `src_prepare` are
  listed as "not checked".
- Gentoo's own `src_prepare` patches are applied before ours only when they sit
  in a `PATCHES=( … )` array of the Gentoo ebuild.
- The `ported` baseline was recorded on the day this was added: files that were
  already different from upstream then are treated as reviewed, as are the
  upstream files nobody packages (Arch `.install` files, hooks, tests).
- Rust crates, git-r3 packages and anything with its own build logic still need
  a person.
