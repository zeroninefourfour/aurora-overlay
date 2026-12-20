# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

# Not yet tested on Apple Silicon hardware.
# Translated from alarm-aurora's aurora-kbd-light PKGBUILD (pkgver 0.1.0,
# pkgrel 9): same upstream tarball, same commit, same sha256.  Differences:
#  * The Makefile's plain `install` also adds an mkinitcpio hook; Gentoo
#    uses dracut, so this installs `install-core install-dracut` (the
#    combination upstream's README gives for dracut distributions).
#  * The kcm/ System Settings page (CMake, Plasma) is not built: alarm-aurora
#    does not package it either.
# The udev rule and the system preset are copied verbatim from that
# PKGBUILD; the user preset enabling aurora-display-light is the one its
# package() writes.

EAPI=8

inherit toolchain-funcs udev

_COMMIT="7e61ca4a472458c62ce28c306b73ae7058df4d2b"
DESCRIPTION="Keyboard backlight and display brightness following the ambient light sensor"
HOMEPAGE="https://github.com/aurora-silicon/kbd-light"
SRC_URI="https://codeload.github.com/aurora-silicon/kbd-light/tar.gz/${_COMMIT} -> ${P}-${_COMMIT:0:7}.tar.gz"
S="${WORKDIR}/kbd-light-${_COMMIT}"

LICENSE="MIT"
SLOT="0"
KEYWORDS="-* ~arm64"
# Tests replay recorded sensor traces through the display-light model.
IUSE="test"
RESTRICT="!test? ( test )"

DEPEND="sys-apps/systemd"
RDEPEND="${DEPEND}"
BDEPEND="virtual/pkgconfig"

src_compile() {
	tc-export CC
	emake CFLAGS="${CFLAGS}" LDFLAGS="${LDFLAGS}"
}

src_test() {
	emake check CFLAGS="${CFLAGS}" LDFLAGS="${LDFLAGS}"
}

src_install() {
	emake install-core install-dracut DESTDIR="${D}" PREFIX=/usr \
		UNITDIR=/usr/lib/systemd/system USERUNITDIR=/usr/lib/systemd/user
	udev_dorules "${FILESDIR}/90-aurora-kbd-light.rules"
	insinto /usr/lib/systemd/system-preset
	newins "${FILESDIR}/80-aurora-kbd-light.preset" 80-aurora-kbd-light.preset
	insinto /usr/lib/systemd/user-preset
	newins "${FILESDIR}/80-aurora-display-light.preset" 80-aurora-display-light.preset
}

pkg_postinst() {
	udev_reload
	elog "Enable the services with the shipped presets:"
	elog "  systemctl preset aurora-kbd-light.service"
	elog "  systemctl --global preset aurora-display-light.service"
	elog
	elog "The dracut module 95aurora-kbd-light lights the keyboard for the disk"
	elog "password prompt (brightness: AURORA_KBD_LIGHT_UNLOCK_PERCENT in"
	elog "/etc/default/aurora-kbd-light, default 50, 0 turns it off)."
	elog "Rebuild the initramfs after installing or changing it:"
	elog "  dracut --regenerate-all --force"
}

pkg_postrm() {
	udev_reload
}
