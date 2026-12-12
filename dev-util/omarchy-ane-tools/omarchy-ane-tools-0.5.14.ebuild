# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

PYTHON_COMPAT=( python3_{11..14} )
inherit python-single-r1 toolchain-funcs udev

COMMIT="7a8963096b49409a6a38c7df3358bccd457ab368"

DESCRIPTION="Apple Neural Engine (ANE) userspace tools for the in-kernel ANE driver"
HOMEPAGE="https://github.com/joshuaswarren/omarchy-ane"
SRC_URI="https://codeload.github.com/joshuaswarren/omarchy-ane/tar.gz/${COMMIT} -> omarchy-ane-tools-${COMMIT}.tar.gz"
S="${WORKDIR}/omarchy-ane-${COMMIT}"

LICENSE="|| ( GPL-2 MIT )"
SLOT="0"
KEYWORDS="-* ~arm64"
REQUIRED_USE="${PYTHON_REQUIRED_USE}"

DEPEND="x11-libs/libdrm"
RDEPEND="${PYTHON_DEPS}"
BDEPEND="
	${PYTHON_DEPS}
	dev-build/make
"

src_prepare() {
	default
	"${PYTHON}" "${FILESDIR}/fix-smoke.py" || die
}

src_compile() {
	emake -C libane libane CC="$(tc-getCC)" AR="$(tc-getAR)"
	emake -C tools ane-run CC="$(tc-getCC)"
}

src_test() {
	"${PYTHON}" tools/test_ane_firmware_fetch.py || die
}

src_install() {
	newbin tools/ane-run omarchy-ane-run
	dobin packaging/omarchy-ane-smoke
	dobin packaging/omarchy-ane-firmware-fetch

	local gen
	for gen in h13 h14; do
		insinto "/usr/share/omarchy-ane/fixtures/${gen}-anec/add"
		doins "fixtures/${gen}-anec/add/program-0.anec"
	done

	# Ship /dev/accel/accel* udev rule and accel group sysusers entry
	# (in alarm-aurora these live in aurora-system-fixes).
	udev_dorules "${FILESDIR}/70-aurora-accel.rules"
	insinto /usr/lib/sysusers.d
	doins "${FILESDIR}/aurora-accel.conf"
}

pkg_postinst() {
	udev_reload
	elog "Local session users get /dev/accel/accel* access via uaccess."
	elog "For headless/SSH access, add your user to the 'accel' group."
}

pkg_postrm() {
	udev_reload
}
