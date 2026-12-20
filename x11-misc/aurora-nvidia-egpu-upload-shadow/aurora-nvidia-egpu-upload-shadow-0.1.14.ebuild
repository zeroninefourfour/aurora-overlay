# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

PYTHON_COMPAT=( python3_{11..15} )
inherit python-any-r1 toolchain-funcs

# Same aurora-platform commit as x11-misc/aurora-nvidia-egpu (alarm-aurora
# packages/aurora-nvidia-egpu-upload-shadow 0.1.14).
COMMIT="661f308941e2331d4dc404cbcc8896e8e7a638fe"

DESCRIPTION="Opt-in Vulkan upload-shadow ICD shim for Thunderbolt/USB4 NVIDIA eGPUs"
HOMEPAGE="https://github.com/aurora-silicon/aurora-platform"
SRC_URI="https://codeload.github.com/aurora-silicon/aurora-platform/tar.gz/${COMMIT} -> ${PN}-${COMMIT}.tar.gz"
S="${WORKDIR}/aurora-platform-${COMMIT}"

LICENSE="MIT"
SLOT="0"
KEYWORDS="-* ~arm64"
IUSE="test"
RESTRICT="!test? ( test )"

# The unit suite builds against the Vulkan 1.4 core structure names
# (VK_STRUCTURE_TYPE_MEMORY_MAP_INFO), which older headers only have as KHR.
DEPEND=">=dev-util/vulkan-headers-1.4"
RDEPEND="x11-misc/aurora-nvidia-egpu"
BDEPEND="
	dev-build/make
	test? ( ${PYTHON_DEPS} )
"

pkg_setup() {
	use test && python-any-r1_pkg_setup
}

src_compile() {
	# The Makefile only sets -Werror in its CFLAGS default; Portage's own
	# CFLAGS replace that.
	emake -C egpu/upload-shadow \
		CC="$(tc-getCC)" \
		PREFIX=/usr \
		LIBDIR="/usr/$(get_libdir)"
}

src_test() {
	"${EPYTHON}" -m unittest tests.test_egpu_upload_shadow || die "unit tests failed"
}

src_install() {
	emake install-egpu-upload-shadow \
		DESTDIR="${D}" \
		PREFIX=/usr \
		LIBDIR="/usr/$(get_libdir)"
}

pkg_postinst() {
	elog "The shim is opt-in and changes nothing by itself. Select it per"
	elog "application with the Vulkan loader's driver override:"
	elog "  VK_DRIVER_FILES=${EPREFIX}/usr/share/aurora-egpu-upload-shadow/nvidia_egpu_shadow_icd.json <application>"
	elog "It wraps the real NVIDIA ICD (EGPU_SHADOW_REAL_ICD overrides the"
	elog "auto-detected libGLX_nvidia.so.0). See"
	elog "${EPREFIX}/usr/share/doc/aurora-egpu-upload-shadow/README.md for the"
	elog "tuning variables."
}
