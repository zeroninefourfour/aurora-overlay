#!/bin/bash
# Entry point for the "ebuild-verify" CI job; runs inside a gentoo/stage3 container.
#
#   /overlay          this repository (read-only mount)
#   /var/db/repos/gentoo   Gentoo tree (volume from the gentoo/portage image)
#   /out              writable, receives report.md
#   $1                file listing the ebuilds to check, one repo-relative path per line
#
# Sets up Portage so that `ebuild` can see ::gentoo, ::asahi (the overlay's other
# master) and a writable copy of this overlay, then runs verify-ebuilds.py.
set -euo pipefail

LIST=${1:?usage: run-in-container.sh LISTFILE}
REPO=/var/db/repos/gentoo-aurora
ASAHI=/var/db/repos/asahi
ASAHI_URL=${ASAHI_URL:-https://github.com/chadmed/asahi-overlay/archive/refs/heads/main.tar.gz}
# Portage's own override for the config location; empty in the real container.
CFG=${PORTAGE_CONFIGROOT:-}/etc/portage

if [[ ! -s ${LIST} ]]; then
	echo "nothing to verify"
	exit 0
fi

# Writable copy: ebuild(1) wants to write into the repository (caches).
mkdir -p "${REPO}"
cp -a /overlay/. "${REPO}/"

# ::asahi is a master of this overlay (eclasses, profiles).
if [[ ! -f ${ASAHI}/profiles/repo_name ]]; then
	mkdir -p "${ASAHI}"
	python3 - "${ASAHI_URL}" "${ASAHI}" <<'PY'
import sys, tarfile, urllib.request
url, dest = sys.argv[1:3]
with urllib.request.urlopen(url, timeout=120) as resp, tarfile.open(fileobj=resp, mode="r|gz") as tar:
    for member in tar:
        parts = member.name.split("/", 1)
        if len(parts) < 2 or not parts[1]:
            continue
        member.name = parts[1]
        try:
            tar.extract(member, dest, filter="data")
        except TypeError:  # Python without extraction filters
            tar.extract(member, dest)
PY
fi

conf='
[asahi]
location = '"${ASAHI}"'
masters = gentoo

[gentoo-aurora]
location = '"${REPO}"'
masters = gentoo asahi
'
if [[ -f ${CFG}/repos.conf ]]; then
	printf '%s\n' "${conf}" >> "${CFG}/repos.conf"
else
	mkdir -p "${CFG}/repos.conf"
	printf '%s\n' "${conf}" > "${CFG}/repos.conf/aurora-ci.conf"
fi
cat >> "${CFG}/make.conf" <<'CONF'
ACCEPT_LICENSE="*"
FEATURES="-sandbox -usersandbox -network-sandbox -ipc-sandbox -pid-sandbox"
CONF

mkdir -p /out
mapfile -t ebuilds < "${LIST}"
cd "${REPO}"
python3 scripts/ci/verify-ebuilds.py --repo "${REPO}" --report /out/report.md "${ebuilds[@]}"
