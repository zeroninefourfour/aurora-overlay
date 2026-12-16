# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit cmake

COMMIT="5c4878c282216b257dfb6abf541c895973fe99b8"
CPPOPTPARSE_COMMIT="9f94388a339fcbb0bc95c17768eb786c85988f6e"
DRM_HEADERS_COMMIT="3e49836995c1dcb3df709440ad2f270b569c6a5f"
JEMALLOC_COMMIT="8436195ad5e1bc347d9b39743af3d29abee59f06"
RANGE_V3_COMMIT="ca1388fb9da8e69314dda222dc7b139ca84e092f"
RPMALLOC_COMMIT="ed227446afce6ff505b312bae1e10a3daaeeea39"
VULKAN_HEADERS_COMMIT="ee2ec5fd83dafce291024683b50dc89219333076"
VIXL_COMMIT="6561d40650885ad24fbd0aa0cdb20ccb4808d444"
UNORDERED_DENSE_COMMIT="3234af2c03549bc85656bfd3a86993bf1cd8aef1"

DESCRIPTION="Fast usermode x86 and x86-64 emulator for ARM64 (Aurora Silicon fork)"
HOMEPAGE="https://github.com/aurora-silicon/fex"
SRC_URI="
	https://codeload.github.com/aurora-silicon/fex/tar.gz/${COMMIT} -> fex-${COMMIT}.tar.gz
	https://codeload.github.com/Sonicadvance1/cpp-optparse/tar.gz/${CPPOPTPARSE_COMMIT} -> cpp-optparse-${CPPOPTPARSE_COMMIT}.tar.gz
	https://codeload.github.com/FEX-Emu/drm-headers/tar.gz/${DRM_HEADERS_COMMIT} -> drm-headers-${DRM_HEADERS_COMMIT}.tar.gz
	https://codeload.github.com/FEX-Emu/jemalloc/tar.gz/${JEMALLOC_COMMIT} -> jemalloc-${JEMALLOC_COMMIT}.tar.gz
	https://codeload.github.com/ericniebler/range-v3/tar.gz/${RANGE_V3_COMMIT} -> range-v3-${RANGE_V3_COMMIT}.tar.gz
	https://codeload.github.com/FEX-Emu/rpmalloc/tar.gz/${RPMALLOC_COMMIT} -> rpmalloc-${RPMALLOC_COMMIT}.tar.gz
	https://codeload.github.com/KhronosGroup/Vulkan-Headers/tar.gz/${VULKAN_HEADERS_COMMIT} -> Vulkan-Headers-${VULKAN_HEADERS_COMMIT}.tar.gz
	https://codeload.github.com/FEX-Emu/vixl/tar.gz/${VIXL_COMMIT} -> vixl-${VIXL_COMMIT}.tar.gz
	https://codeload.github.com/martinus/unordered_dense/tar.gz/${UNORDERED_DENSE_COMMIT} -> unordered_dense-${UNORDERED_DENSE_COMMIT}.tar.gz
"
S="${WORKDIR}/fex-${COMMIT}"

LICENSE="MIT Apache-2.0 Boost-1.0 BSD GPL-2"
SLOT="0"
KEYWORDS="-* ~arm64"
IUSE="qt6"

RDEPEND="
	dev-libs/libfmt:=
	dev-libs/xxhash
	sys-apps/util-linux
	sys-fs/erofs-utils
	sys-fs/squashfs-tools
	qt6? (
		dev-qt/qtdeclarative:6
		media-libs/libepoxy
		media-libs/libsdl2
	)
	!app-emulation/FEX
"
DEPEND="${RDEPEND}"
BDEPEND="
	dev-build/ninja
	llvm-core/clang
	llvm-core/lld
	llvm-core/llvm
	virtual/pkgconfig
"

PATCHES=(
	"${FILESDIR}/0001-FEXInterpreter-name-the-distribution-RootFS-package.patch"
	"${FILESDIR}/0002-FEXServer-run-the-RootFS-image-FUSE-helper-with-native-pages.patch"
	"${FILESDIR}/0003-Config-read-a-runtime-system-config-over-the-global-one.patch"
	"${FILESDIR}/0004-FEXServerClient-isolate-flatpak-sandbox-socket.patch"
)

src_unpack() {
	unpack "fex-${COMMIT}.tar.gz"
	local pair src dest
	for pair in \
		"cpp-optparse-${CPPOPTPARSE_COMMIT}:Source/Common/cpp-optparse" \
		"drm-headers-${DRM_HEADERS_COMMIT}:External/drm-headers" \
		"jemalloc-${JEMALLOC_COMMIT}:External/jemalloc_glibc" \
		"range-v3-${RANGE_V3_COMMIT}:External/range-v3" \
		"rpmalloc-${RPMALLOC_COMMIT}:External/rpmalloc" \
		"Vulkan-Headers-${VULKAN_HEADERS_COMMIT}:External/Vulkan-Headers" \
		"vixl-${VIXL_COMMIT}:External/vixl" \
		"unordered_dense-${UNORDERED_DENSE_COMMIT}:External/unordered_dense"
	do
		src="${pair%%:*}"
		dest="${S}/${pair#*:}"
		mkdir -p "${dest}" || die
		tar -xzf "${DISTDIR}/${src}.tar.gz" --strip-components=1 -C "${dest}" || die
	done
}

src_configure() {
	local mycmakeargs=(
		-DCMAKE_C_COMPILER=clang
		-DCMAKE_CXX_COMPILER=clang++
		-DUSE_LINKER=lld
		-DENABLE_LTO=ON
		-DENABLE_CCACHE=OFF
		-DTUNE_CPU=none
		-DENABLE_OFFLINE_TELEMETRY=OFF
		-DBUILD_TESTING=OFF
		-DBUILD_THUNKS=OFF
		-DBUILD_FEXCONFIG=$(usex qt6 ON OFF)
		-DOVERRIDE_VERSION="FEX-2610-aurora-g${COMMIT:0:7}"
		-DOVERRIDE_HASH="${COMMIT}"
	)
	cmake_src_configure
}

src_install() {
	cmake_src_install
	keepdir /usr/share/fex-emu/RootFS /usr/share/fex-emu/overlays
	insinto /usr/share/fex-emu
	doins "${FILESDIR}/Config.json"
	dodoc "${FILESDIR}/README.aurora"
}

pkg_postinst() {
	elog "On 16K Aurora kernels, run FEX inside a 4K userspace page tree with sys-apps/aurora-userpages:"
	elog "  userpages 4k FEXBash"
	elog "Install a RootFS (e.g. app-emulation/fex-rootfs-gentoo from ::asahi or FEXRootFSFetcher)."
}
