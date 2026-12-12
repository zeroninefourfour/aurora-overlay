# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2
#
# Adapted from asahi-overlay sys-boot/u-boot. Aurora's fork adds the
# J700 (MacBook Neo) MTP handoff; DTBs come from the kernel, not here.

EAPI=8

PYTHON_COMPAT=( python3_{11..15} )
inherit python-any-r1 toolchain-funcs

COMMIT="250385f8c8aaafd47a8f7990f6efe0443c28d0b5"

DESCRIPTION="Aurora Silicon fork of Das U-Boot for Apple Silicon"
HOMEPAGE="https://github.com/aurora-silicon/u-boot"
SRC_URI="https://codeload.github.com/aurora-silicon/u-boot/tar.gz/${COMMIT} -> u-boot-aurora-${COMMIT}.tar.gz"
S="${WORKDIR}/u-boot-${COMMIT}"

LICENSE="GPL-2+"
SLOT="0"
KEYWORDS="-* ~arm64"

BDEPEND="
	${PYTHON_DEPS}
	$(python_gen_any_dep 'dev-python/pyelftools[${PYTHON_USEDEP}]')
	dev-build/make
	dev-lang/swig
	dev-libs/openssl
	net-libs/gnutls[pkcs11]
	sys-apps/dtc
	sys-devel/bc
	sys-devel/bison
	sys-devel/flex
	virtual/pkgconfig
"
RDEPEND="
	sys-apps/asahi-scripts
	!sys-boot/u-boot
"

python_check_deps() {
	python_has_version "dev-python/pyelftools[${PYTHON_USEDEP}]"
}

src_configure() {
	unset CFLAGS CPPFLAGS LDFLAGS
	emake HOSTCC="$(tc-getBUILD_CC)" CC="$(tc-getCC)" apple_m1_defconfig
}

src_compile() {
	unset CFLAGS CPPFLAGS LDFLAGS
	# lld produces a wrong image-size header here (known asahi-overlay bug); force bfd.
	tc-ld-force-bfd
	# HOSTCFLAGS=-DOPENSSL_ENGINE_STUBS keeps host image tools building on OpenSSL 4+.
	emake \
		HOSTCC="$(tc-getBUILD_CC)" \
		HOSTCFLAGS="-DOPENSSL_ENGINE_STUBS" \
		CC="$(tc-getCC)" \
		LD="$(tc-getLD)" \
		PYTHON3="${PYTHON}"
}

src_install() {
	insinto /usr/lib/asahi-boot
	doins u-boot-nodtb.bin
}

pkg_postinst() {
	elog "Run update-m1n1 to install this U-Boot into the ESP Stage 2 bundle."
	elog "Never write it to Stage 1 manually."
}
