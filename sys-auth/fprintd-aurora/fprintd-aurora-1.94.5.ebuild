# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit meson pam systemd

MY_P="fprintd-v${PV}"

DESCRIPTION="D-Bus fingerprint service with Aurora Touch ID enrolment and durable-delete handling"
HOMEPAGE="https://github.com/aurora-silicon/aurora-sep-userspace"
SRC_URI="https://gitlab.freedesktop.org/libfprint/fprintd/-/archive/v${PV}/${MY_P}.tar.bz2"
S="${WORKDIR}/${MY_P}"

LICENSE="GPL-2+ GFDL-1.1+"
SLOT="0"
KEYWORDS="-* ~arm64"
IUSE="doc +pam"

RDEPEND="
	dev-libs/glib:2
	sys-apps/dbus
	>=sys-auth/libfprint-aurora-1.94.100:2
	sys-auth/polkit
	sys-apps/systemd:=
	!sys-auth/fprintd
	pam? ( sys-libs/pam )
"
DEPEND="${RDEPEND}"
BDEPEND="
	dev-lang/perl
	dev-util/glib-utils
	sys-devel/gettext
	virtual/pkgconfig
	doc? (
		dev-libs/libxml2
		dev-libs/libxslt
		dev-util/gtk-doc
	)
"

PATCHES=(
	"${FILESDIR}/0001-preserve-print-on-device-delete-failure.patch"
	"${FILESDIR}/0002-report-lockout-and-fall-back-to-the-password.patch"
	"${FILESDIR}/0003-say-why-the-reader-needs-the-password.patch"
	"${FILESDIR}/0004-dont-ask-for-a-finger-the-reader-will-not-take.patch"
	"${FILESDIR}/0005-opt-in-polkit-fingerprint-cancellation.patch"
	"${FILESDIR}/0006-aurora-report-data-full-without-garbage-collection.patch"
)

src_configure() {
	local emesonargs=(
		$(meson_use pam)
		-Dpam_modules_dir="$(getpam_mod_dir)"
		-Dman=true
		$(meson_use doc gtk_doc)
		-Dsystemd_system_unit_dir="$(systemd_get_systemunitdir)"
	)
	meson_src_configure
}

pkg_postinst() {
	elog "fprintd-aurora replaces stock sys-auth/fprintd with Aurora SEP"
	elog "lockout handling and non-destructive DATA_FULL reporting."
}
