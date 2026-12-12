# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

PYTHON_COMPAT=( python3_{11..14} )
inherit python-single-r1 toolchain-funcs

COMMIT="068b56677595bd5db90769c633f3cb21d91da27d"

DESCRIPTION="Use Apple Touch ID as a FIDO2/U2F security key for WebAuthn, SSH, and pam_u2f"
HOMEPAGE="https://github.com/aurora-silicon/aurora-sep-userspace"
SRC_URI="https://codeload.github.com/aurora-silicon/aurora-sep-userspace/tar.gz/${COMMIT} -> aurora-sep-userspace-${COMMIT}.tar.gz"
S="${WORKDIR}/aurora-sep-userspace-${COMMIT}/fido"

LICENSE="MIT"
SLOT="0"
KEYWORDS="-* ~arm64"
REQUIRED_USE="${PYTHON_REQUIRED_USE}"

DEPEND="dev-libs/json-c:="
RDEPEND="
	${DEPEND}
	${PYTHON_DEPS}
	$(python_gen_cond_dep 'dev-python/cryptography[${PYTHON_USEDEP}]')
	sys-apps/systemd
	sys-auth/aurora-sep
"
BDEPEND="
	dev-build/make
	virtual/pkgconfig
"

src_compile() {
	emake CC="$(tc-getCC)" CFLAGS="${CFLAGS}" LDFLAGS="${LDFLAGS}" 		LIBEXECDIR="${EPREFIX}/usr/libexec/aurora-fido"
}

src_test() {
	emake check PYTHON="${PYTHON}"
}

src_install() {
	emake install 		DESTDIR="${D}" 		PREFIX="${EPREFIX}/usr" 		LIBEXECDIR="${EPREFIX}/usr/libexec/aurora-fido"
}

pkg_postinst() {
	elog "aurora-fido ships disabled by default. Opt in with:"
	elog "  sudo aurora-fido enable"
}
