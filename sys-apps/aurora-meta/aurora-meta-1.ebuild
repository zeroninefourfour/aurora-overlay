# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DESCRIPTION="Aurora Silicon driver stack for Gentoo (metapackage)"
HOMEPAGE="https://github.com/aurora-silicon"
S="${WORKDIR}"
LICENSE="metapackage"
SLOT="0"
KEYWORDS="-* ~arm64"
IUSE="video-decoding"

# Speaker protection: speakerguardd v2 is the only speaker stack on every
# Mac (pulled in by media-libs/aurora-audio together with
# media-sound/aurora-speaker-upgrade). speakersafetyd, its Aurora profiles
# and speakerguardd 0.1 are retired upstream (2026-11-28).
RDEPEND="
	sys-kernel/aurora-sources
	sys-boot/aura
	sys-boot/uboot-aurora
	sys-apps/aurora-bless
	sys-apps/aurora-firstboot
	sys-apps/aurora-power-budget
	sys-apps/aurora-secboot
	sys-apps/aurora-boot
	sys-firmware/aurora-firmware
	sys-firmware/aurora-wifi-firmware
	media-libs/alsa-ucm-conf-aurora
	media-libs/aurora-audio
	sys-apps/aurora-kbd-light
	media-video/aurora-camera-denoise
	video-decoding? (
		sys-firmware/avd-fw
		media-libs/libva-v4l2-request-avd
	)
"
