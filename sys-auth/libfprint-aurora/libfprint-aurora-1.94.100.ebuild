# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2
#
# libfprint with the Aurora Apple SEP Touch ID driver and lockout/lid-switch
# patches from alarm-aurora. Uses git-r3 pinned to the upstream commit to
# bypass freedesktop GitLab HTTP archive bot-challenges.

EAPI=8

inherit flag-o-matic git-r3 meson systemd udev

EGIT_REPO_URI="https://gitlab.freedesktop.org/libfprint/libfprint.git"
EGIT_COMMIT="80a4b5ec612892c5c056c48dddaa561452cf37ec"

DESCRIPTION="Fingerprint reader library with the Aurora Apple SEP Touch ID driver"
HOMEPAGE="https://github.com/aurora-silicon/aurora-sep-userspace"

LICENSE="LGPL-2.1+ NIST-PD"
SLOT="2"
KEYWORDS="-* ~arm64"
IUSE="examples gtk-doc +introspection"

RDEPEND="
	dev-libs/glib:2
	dev-libs/libgudev
	dev-libs/libgusb
	dev-libs/nss
	>=dev-libs/openssl-3:=
	sys-apps/systemd:=
	x11-libs/pixman
	!sys-auth/libfprint
	!sys-auth/fprintd
	examples? (
		x11-libs/gdk-pixbuf:2
		x11-libs/gtk+:3
	)
"
DEPEND="${RDEPEND}"
BDEPEND="
	dev-util/glib-utils
	sys-devel/gettext
	virtual/pkgconfig
	gtk-doc? ( dev-util/gtk-doc )
	introspection? (
		>=dev-libs/gobject-introspection-1.82.0-r2
		dev-libs/libgusb[introspection]
	)
"

PATCHES=(
	"${FILESDIR}/libfprint-1.94.100-apple-sep.patch"
	"${FILESDIR}/0002-aurora-report-unusable-captures-as-retries.patch"
	"${FILESDIR}/0003-hide-lid-covered-readers-while-the-lid-is-closed.patch"
	"${FILESDIR}/0004-aurora-refuse-unbound-enrollment.patch"
	"${FILESDIR}/0005-aurora-support-v4-and-v5.patch"
	"${FILESDIR}/0006-aurora-report-finger-lift-and-lockout.patch"
	"${FILESDIR}/0007-aurora-name-retry-causes-and-keep-waiting.patch"
	"${FILESDIR}/0008-aurora-report-the-touch-id-lockout-as-locked-out.patch"
	"${FILESDIR}/0009-aurora-say-why-touch-id-needs-the-password.patch"
	"${FILESDIR}/0010-let-a-front-end-ask-whether-the-reader-needs-the-password.patch"
	"${FILESDIR}/0011-run-a-close-requested-during-suspend-after-resume.patch"
	"${FILESDIR}/0012-aurora-report-fingerprint-storage-full.patch"
)

src_prepare() {
	default
	mkdir -p "${S}/aurora-uapi/linux" || die
	cp "${FILESDIR}/apple-sep.h" "${S}/aurora-uapi/linux/apple-sep.h" || die
}

src_configure() {
	append-cflags "-I${S}/aurora-uapi"
	local emesonargs=(
		-Ddrivers=all
		-Dinstalled-tests=false
		-Dudev_rules=enabled
		-Dudev_rules_dir="$(get_udevdir)/rules.d"
		-Dudev_hwdb=enabled
		-Dudev_hwdb_dir="$(get_udevdir)/hwdb.d"
		$(meson_use examples gtk-examples)
		$(meson_use gtk-doc doc)
		$(meson_use introspection)
	)
	meson_src_configure
}

src_install() {
	meson_src_install
	insinto "$(systemd_get_systemunitdir)/fprintd.service.d"
	newins "${FILESDIR}/fprintd-lid-switch.conf" 50-libfprint-lid-switch.conf
}

pkg_postinst() {
	udev_reload
}

pkg_postrm() {
	udev_reload
}
