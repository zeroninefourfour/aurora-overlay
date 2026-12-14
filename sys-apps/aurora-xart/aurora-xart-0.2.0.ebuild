# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

PYTHON_COMPAT=( python3_{11..15} )
inherit python-single-r1

COMMIT="38081795d4e95d262f5117be8a36fadcccb5af99"

DESCRIPTION="Inspect and manage the Linux side of the Apple Secure Enclave and xART state"
HOMEPAGE="https://github.com/aurora-silicon/aurora-xart"
SRC_URI="https://codeload.github.com/aurora-silicon/aurora-xart/tar.gz/${COMMIT} -> aurora-xart-${COMMIT}.tar.gz"
S="${WORKDIR}/aurora-xart-${COMMIT}"

LICENSE="MIT"
SLOT="0"
KEYWORDS="-* ~arm64"
REQUIRED_USE="${PYTHON_REQUIRED_USE}"

RDEPEND="${PYTHON_DEPS}"
BDEPEND="dev-build/make"

src_compile() {
	:
}

src_test() {
	emake check PYTHON="${PYTHON}"
}

src_install() {
	emake install DESTDIR="${D}" PREFIX="${EPREFIX}/usr"
	rm -rf "${ED}/usr/share/doc/aurora-xart" || die
	dodoc README.md docs/FORMATS.md
}
