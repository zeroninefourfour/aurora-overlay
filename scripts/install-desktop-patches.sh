#!/usr/bin/env bash
# Install Aurora desktop, multimedia, and system user patches into /etc/portage/patches/.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_ROOT="${REPO_ROOT}/patches/portage"
DEST_ROOT="${PORTAGE_PATCHES_DIR:-/etc/portage/patches}"
MODE="copy"
TARGETS=()

usage() {
	cat <<'EOF'
Usage: install-desktop-patches.sh [--copy|--symlink] [category/package ...]

Installs Aurora patches from patches/portage/ into /etc/portage/patches/
(or $PORTAGE_PATCHES_DIR). If no category/package arguments are given, all
available patch sets are installed.

Available targets:
  media-video/pipewire
  x11-wm/mutter
  kde-plasma/kwin
  gnome-base/gnome-settings-daemon
  gnome-extra/iio-sensor-proxy
  sys-power/power-profiles-daemon
  media-video/ffmpeg
  media-plugins/gst-plugins-good
  app-emulation/qemu
  x11-drivers/nvidia-drivers-620.85.02
EOF
}

for arg in "$@"; do
	case "$arg" in
		--copy) MODE="copy" ;;
		--symlink) MODE="symlink" ;;
		-h|--help) usage; exit 0 ;;
		*) TARGETS+=("$arg") ;;
	esac
done

if [[ ${#TARGETS[@]} -eq 0 ]]; then
	TARGETS=(
		media-video/pipewire
		x11-wm/mutter
		kde-plasma/kwin
		gnome-base/gnome-settings-daemon
		gnome-extra/iio-sensor-proxy
		sys-power/power-profiles-daemon
		media-video/ffmpeg
		media-plugins/gst-plugins-good
		app-emulation/qemu
		x11-drivers/nvidia-drivers-620.85.02
	)
fi

for atom in "${TARGETS[@]}"; do
	src="${SRC_ROOT}/${atom}"
	dst="${DEST_ROOT}/${atom}"
	if [[ ! -d "${src}" ]]; then
		echo "Unknown patch target: ${atom}" >&2
		exit 1
	fi
	mkdir -p "${dst}"
	count=0
	for p in "${src}"/*.patch; do
		[[ -e "${p}" ]] || continue
		base="$(basename "${p}")"
		if [[ "${MODE}" == "symlink" ]]; then
			ln -sfn "${p}" "${dst}/${base}"
		else
			install -Dm644 "${p}" "${dst}/${base}"
		fi
		count=$((count + 1))
	done
	echo "Installed ${count} patches for ${atom} -> ${dst} (${MODE})"
done
