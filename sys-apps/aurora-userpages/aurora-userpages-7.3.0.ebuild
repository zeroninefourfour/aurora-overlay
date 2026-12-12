# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit toolchain-funcs

DESCRIPTION="Run programs with 4K userspace pages on the 16K Aurora kernel"
HOMEPAGE="https://github.com/aurora-silicon/linux"
S="${WORKDIR}"

LICENSE="GPL-2"
SLOT="0"
KEYWORDS="-* ~arm64"

src_compile() {
	$(tc-getCC) ${CPPFLAGS} ${CFLAGS} -Wall -Wextra ${LDFLAGS} -Wl,-z,max-page-size=65536 \
		"${FILESDIR}/userpages.c" -o userpages || die
}

src_install() {
	dobin userpages
	insinto /etc/default/grub.d
	doins "${FILESDIR}/50-aurora-user4k.cfg"
	dodoc "${FILESDIR}/README.rst"
}

pkg_postinst() {
	elog "Re-run grub-mkconfig -o /boot/grub/grub.cfg and reboot so user4k=on takes effect."
	elog "Usage: userpages 4k COMMAND [ARG ...]  |  userpages --status"
}
