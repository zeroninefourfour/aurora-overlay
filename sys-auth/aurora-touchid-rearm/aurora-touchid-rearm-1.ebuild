# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit pam systemd toolchain-funcs

COMMIT="068b56677595bd5db90769c633f3cb21d91da27d"

DESCRIPTION="Re-arm Apple Touch ID with the user password after a lockout"
HOMEPAGE="https://github.com/aurora-silicon/aurora-sep-userspace"
SRC_URI="
	https://codeload.github.com/aurora-silicon/aurora-sep-userspace/tar.gz/${COMMIT}
		-> aurora-sep-userspace-${COMMIT}.tar.gz
"
S="${WORKDIR}/aurora-sep-userspace-${COMMIT}/touchid-rearm"

LICENSE="GPL-2"
SLOT="0"
KEYWORDS="-* ~arm64"

DEPEND="sys-libs/pam"
RDEPEND="
	${DEPEND}
	sys-apps/systemd
"
BDEPEND="dev-build/make"

src_compile() {
	emake CC="$(tc-getCC)" WARN="-Wall -Wextra"
}

src_test() {
	emake check CC="$(tc-getCC)" WARN="-Wall -Wextra"
}

src_install() {
	emake install 		DESTDIR="${D}" 		LIBEXECDIR="${EPREFIX}/usr/libexec" 		PAMDIR="$(getpam_mod_dir)" 		PAMCONFDIR="${EPREFIX}/usr/lib/pam.d" 		UNITDIR="$(systemd_get_systemunitdir)" 		SYSCONFDIR="${EPREFIX}/etc" 		DOCDIR="${EPREFIX}/usr/share/doc/${PF}"

	insinto /usr/lib/systemd/system-preset
	newins - 80-aurora-touchid-rearm.preset <<-EOF
		enable aurora-touchid-rearm.socket
		enable aurora-touchid-boot.service
	EOF
}

pkg_postinst() {
	elog "Enable the socket and boot unit if not applied by preset:"
	elog "  systemctl enable --now aurora-touchid-rearm.socket"
	elog "  systemctl enable aurora-touchid-boot.service"
}
