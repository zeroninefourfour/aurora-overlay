# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit meson systemd udev

COMMIT="1a9d40335133bc992ae001a5ad1dd97771418d64"

DESCRIPTION="UPower power management daemon with Aurora macsmc battery time reporting"
HOMEPAGE="https://github.com/aurora-silicon/upower"
SRC_URI="https://codeload.github.com/aurora-silicon/upower/tar.gz/${COMMIT} -> upower-${COMMIT}.tar.gz"
S="${WORKDIR}/upower-${COMMIT}"

LICENSE="GPL-2+"
SLOT="0/3"
KEYWORDS="-* ~arm64"
IUSE="doc +introspection +ios +policykit"

RDEPEND="
	>=dev-libs/glib-2.66:2
	dev-libs/libgudev:=
	sys-apps/dbus
	sys-apps/systemd:=
	!sys-power/upower
	introspection? ( dev-libs/gobject-introspection:= )
	ios? (
		>=app-pda/libimobiledevice-1:=
		>=app-pda/libplist-2:=
	)
	policykit? ( sys-auth/polkit )
"
DEPEND="${RDEPEND}"
BDEPEND="
	dev-util/glib-utils
	sys-devel/gettext
	virtual/pkgconfig
	doc? (
		app-text/docbook-xsl-stylesheets
		dev-libs/libxslt
		dev-util/gtk-doc
	)
"

src_configure() {
	local emesonargs=(
		-Dman=false
		$(meson_use doc gtk-doc)
		-Dinstalled_tests=false
		$(meson_feature introspection)
		$(meson_feature ios idevice)
		$(meson_feature policykit polkit)
		-Dsystemdsystemunitdir="$(systemd_get_systemunitdir)"
		-Dudevrulesdir="$(get_udevdir)/rules.d"
		-Dudevhwdbdir="$(get_udevdir)/hwdb.d"
	)
	meson_src_configure
}

src_install() {
	meson_src_install

	exeinto /usr/libexec/aurora
	doexe "${FILESDIR}/upower-charge-limit-migrate"

	systemd_dounit "${FILESDIR}/upower-charge-limit-migrate.service"
	dosym ../upower-charge-limit-migrate.service 		"$(systemd_get_systemunitdir)/upower.service.wants/upower-charge-limit-migrate.service"
}

pkg_postinst() {
	udev_reload
}

pkg_postrm() {
	udev_reload
}
