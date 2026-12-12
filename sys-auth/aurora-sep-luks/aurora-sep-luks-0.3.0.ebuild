# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit pam toolchain-funcs

COMMIT="068b56677595bd5db90769c633f3cb21d91da27d"

DESCRIPTION="Unlock LUKS2 volumes with the Apple Secure Enclave (cryptsetup token and PAM)"
HOMEPAGE="https://github.com/aurora-silicon/aurora-sep-userspace"
SRC_URI="
	https://codeload.github.com/aurora-silicon/aurora-sep-userspace/tar.gz/${COMMIT}
		-> aurora-sep-userspace-${COMMIT}.tar.gz
"
S="${WORKDIR}/aurora-sep-userspace-${COMMIT}"

LICENSE="MIT"
SLOT="0"
KEYWORDS="-* ~arm64"

DEPEND="
	dev-libs/json-c:=
	sys-fs/cryptsetup:=
	sys-libs/pam
"
RDEPEND="
	${DEPEND}
	sys-auth/aurora-sep
"
BDEPEND="
	dev-build/make
	virtual/pkgconfig
"

src_compile() {
	emake -C luks CC="$(tc-getCC)" CFLAGS="${CFLAGS}" LDFLAGS="${LDFLAGS}"
}

src_install() {
	emake -C luks install 		DESTDIR="${D}" 		PREFIX="${EPREFIX}/usr" 		TOKENDIR="${EPREFIX}/usr/$(get_libdir)/cryptsetup" 		LIBEXECDIR="${EPREFIX}/usr/libexec" 		PAMDIR="$(getpam_mod_dir)" 		SYSCONFDIR="${EPREFIX}/etc"

	exeinto /usr/libexec/aurora
	doexe "${FILESDIR}/sep-fde-pam"

	dodoc docs/luks-sep.md docs/luks-sep-initrd.md docs/luks-sep-owners.md
}

pkg_postinst() {
	elog "No volumes are enrolled automatically. Use aurora-sep-cryptenroll or"
	elog "aurora-sep-fde per volume; see /usr/share/doc/${PF}/luks-sep.md."
	elog "To sync system password changes to disk passwords, inspect and run"
	elog "/usr/libexec/aurora/sep-fde-pam."
}
