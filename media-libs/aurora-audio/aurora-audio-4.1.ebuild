# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2
#
# Aurora pin of asahi-audio: microphone graphs, headphone-jack and card
# rules over asahi-overlay's asahi-audio (same layout, blocks it).
#
# Speakers: speakerguardd v2 is the only speaker stack. Like alarm-aurora's
# aurora-audio 4.1.aurora2-19 this installs NO Asahi speaker graph, speaker
# FIR or raw speaker volume lock (0001-install-no-speaker-graphs.patch); the
# Mac's own tuning is applied by speakerguardd v2, switched on per machine by
# media-sound/aurora-speaker-upgrade.
#
# Not ported (distro-specific in alarm-aurora): the mkinitcpio snippet / pacman
# hook, and aurora-speaker-stack (selects speakersafetyd vs v2 via
# pacman/dnf/nix) plus the opt-in aurora-audio-legacy-speakers package.

EAPI=8

COMMIT="7539339d63775dad4ef89108244961bd386d8e6d"

DESCRIPTION="PipeWire/WirePlumber audio configuration for Apple Silicon (Aurora pin)"
HOMEPAGE="https://github.com/aurora-silicon/asahi-audio"
SRC_URI="https://codeload.github.com/aurora-silicon/asahi-audio/tar.gz/${COMMIT} -> aurora-audio-${COMMIT}.tar.gz"
S="${WORKDIR}/asahi-audio-${COMMIT}"

LICENSE="GPL-2+"
SLOT="0"
KEYWORDS="-* ~arm64"

PATCHES=( "${FILESDIR}/0001-install-no-speaker-graphs.patch" )

# The speaker stack is runtime-only: speakerguardd-v2 itself RDEPENDs on
# aurora-audio, so putting it in DEPEND would make a build-time cycle.
COMMON_DEPEND="
	>=media-video/pipewire-1.0.2[extra,lv2,sound-server]
	>=media-video/wireplumber-0.5.2
	media-libs/alsa-ucm-conf-aurora
	>=media-libs/lsp-plugins-1.2.6[lv2]
	>=media-libs/bankstown-lv2-1.1.0
	media-libs/triforce-lv2
	!media-libs/asahi-audio
"
DEPEND="${COMMON_DEPEND}"
RDEPEND="${COMMON_DEPEND}
	media-sound/speakerguardd-v2
	media-sound/aurora-speaker-upgrade
	!sys-apps/speakerguardd
"

src_install() {
	emake DESTDIR="${D}" PREFIX=/usr install

	# MCA speaker PCMs wake on period interrupts: a chrony slew no longer
	# re-prepares the sink.
	insinto /usr/share/wireplumber/wireplumber.conf.d
	doins "${FILESDIR}/99-aurora-speaker-irq.conf"

	# Cap the PipeWire graph quantum at 1024 frames so 2048-frame clients do
	# not starve concurrent playback.
	insinto /usr/share/pipewire/pipewire.conf.d
	doins "${FILESDIR}/90-aurora-max-quantum.conf"
}
