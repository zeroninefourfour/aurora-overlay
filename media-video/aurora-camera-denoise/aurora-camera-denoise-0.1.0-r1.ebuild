# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

# Not yet tested on Apple Silicon hardware.
# Translated from alarm-aurora's aurora-camera-denoise PKGBUILD (pkgver
# 0.1.0, pkgrel 17): same upstream tarball, same commit, same sha256,
# same meson options (-Ddaemon=enabled -Dgpu=disabled).  The Arch split
# package aurora-camera-denoise-framing is USE=framing here.
#
# Backend directory: the binary has $prefix/$libdir/aurora-camera-denoise
# compiled in (CDN_BACKEND_DIR).  Arch passes --libdir=lib; Gentoo keeps
# the eclass libdir (lib64 on arm64), so the plugins that meson installs
# and the directory the daemon searches stay in the same place.

EAPI=8

inherit meson

_COMMIT="d531eb1cf9d00002bfe57154368dd8f61e719bdd"
DESCRIPTION="PipeWire filter denoising the built-in camera on Apple silicon"
HOMEPAGE="https://github.com/aurora-silicon/camera-denoise"
SRC_URI="https://codeload.github.com/aurora-silicon/camera-denoise/tar.gz/${_COMMIT} -> ${P}-${_COMMIT:0:7}.tar.gz"

S="${WORKDIR}/camera-denoise-${_COMMIT}"

LICENSE="MIT"
SLOT="0"
KEYWORDS="-* ~arm64"
IUSE="+framing test"
RESTRICT="!test? ( test )"

# pw_stream_return_buffer(), used by the daemon, first appeared in the
# PipeWire 1.4 series (1.3.81); meson.build itself only asks for >= 1.0.
# Face framing needs cv::FaceDetectorYN (OpenCV 4.8 or later).
DEPEND="
	>=media-video/pipewire-1.4:=
	framing? ( >=media-libs/opencv-4.8:= )
"
RDEPEND="${DEPEND}"
BDEPEND="virtual/pkgconfig"

src_configure() {
	local emesonargs=(
		-Ddaemon=enabled
		-Dgpu=disabled
		$(meson_feature framing)
		-Dsystemduserunitdir=/usr/lib/systemd/user
	)
	meson_src_configure
}

src_install() {
	meson_src_install
	# Backends (cdn-backend-ave.so / cdn-backend-ane.so) install here;
	# without them the filter falls back to the built-in CPU backend.
	keepdir "/usr/$(get_libdir)/aurora-camera-denoise"
	insinto /usr/lib/systemd/user-preset
	newins "${FILESDIR}/80-aurora-camera-denoise.preset" 80-aurora-camera-denoise.preset
}

pkg_postinst() {
	elog "Enable the filter for all users with the shipped preset:"
	elog "  systemctl --global --preset-mode=enable-only preset aurora-camera-denoise.service"
}
