# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

COMMIT="a7c2fbf1f9c0c75d080a952c6a369b77f78bc8a3"

DESCRIPTION="Opt-in Thunderbolt/USB4 NVIDIA eGPU bring-up and desktop session integration"
HOMEPAGE="https://github.com/aurora-silicon/aurora-platform"
SRC_URI="https://codeload.github.com/aurora-silicon/aurora-platform/tar.gz/${COMMIT} -> ${PN}-${COMMIT}.tar.gz"
S="${WORKDIR}/aurora-platform-${COMMIT}"

LICENSE="MIT"
SLOT="0"
KEYWORDS="-* ~arm64"

RDEPEND="
	app-shells/bash
	sys-apps/coreutils
	sys-apps/gawk
	sys-apps/kmod
	sys-apps/systemd
"
BDEPEND="dev-build/make"

src_compile() { :; }

src_install() {
	emake install-egpu DESTDIR="${D}" PREFIX=/usr
	insinto /usr/lib/systemd/system-preset
	newins - 90-aurora-nvidia-egpu.preset <<< "enable aurora-nvidia-egpu.service"
}

pkg_postinst() {
	elog "Opt-in Thunderbolt/USB4 NVIDIA eGPU helper installed."
	elog "Enable with: systemctl enable aurora-nvidia-egpu.service"
}
