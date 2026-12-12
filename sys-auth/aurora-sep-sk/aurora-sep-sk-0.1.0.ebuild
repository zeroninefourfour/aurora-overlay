# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit toolchain-funcs udev

COMMIT="068b56677595bd5db90769c633f3cb21d91da27d"

DESCRIPTION="OpenSSH security-key provider for ecdsa-sk keys backed by the Apple Secure Enclave"
HOMEPAGE="https://github.com/aurora-silicon/aurora-sep-userspace"
SRC_URI="https://codeload.github.com/aurora-silicon/aurora-sep-userspace/tar.gz/${COMMIT} -> aurora-sep-userspace-${COMMIT}.tar.gz"
S="${WORKDIR}/aurora-sep-userspace-${COMMIT}"

LICENSE="MIT"
SLOT="0"
KEYWORDS="-* ~arm64"

DEPEND="dev-libs/openssl:="
RDEPEND="
	${DEPEND}
	dev-libs/libfido2
	net-misc/openssh
	sys-apps/systemd
	sys-auth/aurora-sep
"
BDEPEND="
	dev-build/make
	virtual/pkgconfig
"

src_compile() {
	emake -C sk CC="$(tc-getCC)"
}

src_install() {
	emake -C sk install 		DESTDIR="${D}" 		PREFIX="${EPREFIX}/usr" 		LIBDIR="${EPREFIX}/usr/$(get_libdir)" 		UDEVRULESDIR="$(get_udevdir)/rules.d" 		SYSUSERSDIR="${EPREFIX}/usr/lib/sysusers.d"

	dodoc docs/ssh-sk.md
}

pkg_postinst() {
	udev_reload
	elog "Add your user to the 'sep-key' group (created via systemd-sysusers)"
	elog "to access /dev/sep-key for OpenSSH ecdsa-sk keys."
}

pkg_postrm() {
	udev_reload
}
