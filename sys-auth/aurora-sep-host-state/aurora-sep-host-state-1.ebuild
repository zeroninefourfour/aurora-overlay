# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

PYTHON_COMPAT=( python3_{11..15} )
inherit python-single-r1 systemd

COMMIT="068b56677595bd5db90769c633f3cb21d91da27d"

DESCRIPTION="Recover an Apple SEP host-state store left truncated by a power cut"
HOMEPAGE="https://github.com/aurora-silicon/aurora-sep-userspace"
SRC_URI="
	https://codeload.github.com/aurora-silicon/aurora-sep-userspace/tar.gz/${COMMIT}
		-> aurora-sep-userspace-${COMMIT}.tar.gz
"
S="${WORKDIR}/aurora-sep-userspace-${COMMIT}/host-state"

LICENSE="MIT"
SLOT="0"
KEYWORDS="-* ~arm64"
REQUIRED_USE="${PYTHON_REQUIRED_USE}"

RDEPEND="
	${PYTHON_DEPS}
	sys-apps/systemd
"
BDEPEND="dev-build/make"

src_compile() {
	emake LIBEXECDIR="${EPREFIX}/usr/libexec"
}

src_test() {
	emake check PYTHON="${PYTHON}"
}

src_install() {
	emake install 		DESTDIR="${D}" 		PREFIX="${EPREFIX}/usr" 		LIBEXECDIR="${EPREFIX}/usr/libexec" 		UNITDIR="$(systemd_get_systemunitdir)" 		PRESETDIR="${EPREFIX}/usr/lib/systemd/system-preset" 		DOCDIR="${EPREFIX}/usr/share/doc/${PF}"
}
