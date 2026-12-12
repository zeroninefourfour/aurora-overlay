# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

COMMIT="3d59ce931228b83fa37771e0837bbc3f02254908"

DESCRIPTION="HDMI-CEC TV power, input switch, and volume control for Apple Silicon built-in HDMI"
HOMEPAGE="https://github.com/aurora-silicon/aurora-platform"
SRC_URI="https://codeload.github.com/aurora-silicon/aurora-platform/tar.gz/${COMMIT} -> ${PN}-${COMMIT}.tar.gz"
S="${WORKDIR}/aurora-platform-${COMMIT}"

LICENSE="MIT"
SLOT="0"
KEYWORDS="-* ~arm64"

RDEPEND="
	app-shells/bash
	media-libs/libv4l[utils]
	sys-apps/coreutils
	sys-apps/gawk
	sys-apps/grep
	sys-apps/systemd
"
BDEPEND="dev-build/make"

PATCHES=(
	"${FILESDIR}/0001-cec-mixed-adapters.patch"
)

src_compile() { :; }

src_install() {
	emake install-cec DESTDIR="${D}" PREFIX=/usr
	insinto /usr/lib/systemd/system-preset
	newins - 90-aurora-cec.preset <<< "enable aurora-cec-sleep.service"
}

pkg_postinst() {
	elog "Enable HDMI-CEC sleep hook if desired:"
	elog "  systemctl enable aurora-cec-sleep.service"
}
