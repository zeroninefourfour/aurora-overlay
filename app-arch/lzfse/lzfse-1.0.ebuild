# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit cmake

DESCRIPTION="LZFSE compression library and command line tool"
HOMEPAGE="https://github.com/lzfse/lzfse"
SRC_URI="https://github.com/lzfse/lzfse/archive/refs/tags/${PN}-${PV}.tar.gz -> ${P}.tar.gz"
S="${WORKDIR}/${PN}-${PN}-${PV}"

LICENSE="BSD"
SLOT="0"
KEYWORDS="-* ~arm64"

src_configure() {
	local mycmakeargs=(
		-DLZFSE_BUNDLE_MODE=OFF
		-DCMAKE_POLICY_VERSION_MINIMUM=3.5
	)
	cmake_src_configure
}
