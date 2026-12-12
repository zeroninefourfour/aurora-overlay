# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2
#
# Builds an isolated private GNUstep/libobjc2 ARC runtime inside the workdir
# and embeds it under /usr/lib/mil-hwx-compiler via patchelf ($ORIGIN RPATH)
# so it never collides with the system Objective-C ABI.

EAPI=8

PYTHON_COMPAT=( python3_{11..15} )
inherit multiprocessing python-any-r1

COMMIT="1f38292010fe480004517c2a6f51e0f80e2869a9"
LIBOBJC2_COMMIT="a1faad66cee79f29c4ca268b004111edc33a2ae2"
GNUSTEP_MAKE_COMMIT="d0349cc83a23367acdc53df364f73504c281b26c"
GNUSTEP_BASE_COMMIT="3d7013e144b153abcd6c088dc8d6c64ebd43bc4b"

DESCRIPTION="Open MIL to Apple Neural Engine (ANE) HWX and ANEC compiler"
HOMEPAGE="https://github.com/joshuaswarren/mil-hwx-compiler"
SRC_URI="
	https://codeload.github.com/joshuaswarren/mil-hwx-compiler/tar.gz/${COMMIT}
		-> mil-hwx-compiler-${COMMIT}.tar.gz
	https://codeload.github.com/gnustep/libobjc2/tar.gz/${LIBOBJC2_COMMIT}
		-> libobjc2-${LIBOBJC2_COMMIT}.tar.gz
	https://codeload.github.com/gnustep/tools-make/tar.gz/${GNUSTEP_MAKE_COMMIT} -> gnustep-make-${GNUSTEP_MAKE_COMMIT}.tar.gz
	https://codeload.github.com/gnustep/libs-base/tar.gz/${GNUSTEP_BASE_COMMIT} -> gnustep-base-${GNUSTEP_BASE_COMMIT}.tar.gz
"
S="${WORKDIR}/mil-hwx-compiler-${COMMIT}"

LICENSE="MIT LGPL-2.1+"
SLOT="0"
KEYWORDS="-* ~arm64"

RDEPEND="
	app-arch/zstd:=
	dev-libs/gmp:=
	dev-libs/icu:=
	dev-libs/libffi:=
	dev-libs/libxml2:=
	net-misc/curl
	virtual/zlib:=
"
DEPEND="
	${RDEPEND}
	dev-cpp/robin-map
	dev-libs/openssl:=
"
BDEPEND="
	${PYTHON_DEPS}
	dev-build/cmake
	dev-build/make
	dev-build/ninja
	dev-util/patchelf
	llvm-core/clang
	llvm-core/lld
	sys-apps/which
	virtual/pkgconfig
"

src_prepare() {
	default
	pushd "${WORKDIR}/libs-base-${GNUSTEP_BASE_COMMIT}" >/dev/null || die
	eapply "${FILESDIR}/gnustep-base-block-ivar.patch"
	popd >/dev/null || die
}

src_compile() {
	JOBS="$(makeopts_jobs)" bash "${FILESDIR}/build-runtime.sh" "${WORKDIR}" || die
	emake build/mil-hwxc GNUSTEP_PREFIX="${S}/.gnustep" CXX=clang++
}

src_test() {
	LD_LIBRARY_PATH="${S}/.gnustep/lib" emake test-h13 GNUSTEP_PREFIX="${S}/.gnustep" CXX=clang++
	LD_LIBRARY_PATH="${S}/.gnustep/lib" "${PYTHON}" tests/test_h14_fixture_programs.py build/mil-hwxc || die
}

src_install() {
	bash "${FILESDIR}/install-runtime.sh" "${ED}/usr" "${WORKDIR}" || die
}
