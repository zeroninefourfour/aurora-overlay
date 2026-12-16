# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit systemd

DESCRIPTION="Lid policy for kernel-selected deep sleep on Apple Silicon M5 Macs"
HOMEPAGE="https://github.com/aurora-silicon/alarm-aurora"
S="${WORKDIR}"

LICENSE="MIT"
SLOT="0"
KEYWORDS="-* ~arm64"

RDEPEND="
	sys-apps/coreutils
	sys-apps/grep
	sys-apps/systemd
"

src_install() {
	systemd_dounit "${FILESDIR}/aurora-m5-sleep-policy.service"
	insinto "/usr/share/${PN}"
	doins "${FILESDIR}/01-aurora-m5-lid.conf"
	dodoc "${FILESDIR}/README.md"
}

pkg_postinst() {
	elog "Enable on M5 Macs: systemctl enable aurora-m5-sleep-policy.service"
}
