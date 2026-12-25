# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2
#
# VA-API front end for the kernel AVD driver. Without this, the AVD
# kernel driver + avd-fw exist but Firefox/ffmpeg cannot use HW decode.

EAPI=8
inherit meson

COMMIT="50a08c741eb22a7cc155b65d0c06b017fa70e506"
MY_PN="libva-v4l2_request"

DESCRIPTION="VA-API driver for V4L2 stateless decoders, with Apple AVD fixes"
HOMEPAGE="https://github.com/aurora-silicon/libva-v4l2_request"
SRC_URI="https://codeload.github.com/omacom/${MY_PN}/tar.gz/${COMMIT} -> ${MY_PN}-${COMMIT}.tar.gz"
S="${WORKDIR}/${MY_PN}-${COMMIT}"

LICENSE="GPL-3+"
SLOT="0"
KEYWORDS="-* ~arm64"
# Default to the codecs the Apple AVD actually exposes (H.264/HEVC);
# without any codec the package is useless, hence REQUIRED_USE below.
IUSE="+h264 +hevc vp9 av1"
REQUIRED_USE="|| ( h264 hevc vp9 av1 )"

DEPEND="
	x11-libs/libdrm
	media-libs/libva
"
RDEPEND="${DEPEND}"

src_configure() {
	local emesonargs=(
		-Ddriverdir=/usr/$(get_libdir)/dri
		-Dcodec_h264=$(usex h264 enabled disabled)
		-Dcodec_hevc=$(usex hevc enabled disabled)
		-Dcodec_vp9=$(usex vp9 enabled disabled)
		-Dcodec_av1=$(usex av1 enabled disabled)
	)
	meson_src_configure
}

src_install() {
	meson_src_install
	# Aurora kernels name the AGX render node driver "aurora"; mpv/ffmpeg
	# look the driver up by that DRM driver name. (The legacy asahi_drv_video
	# alias was dropped upstream.)
	dosym v4l2_request_drv_video.so /usr/$(get_libdir)/dri/aurora_drv_video.so

	# Let GStreamer's gst-plugin-va use non-Intel/AMD/NVIDIA VA-API drivers:
	# GST_VA_ALL_DRIVERS=1 for systemd user sessions and for login shells.
	insinto /usr/lib/environment.d
	doins "${FILESDIR}/60-aurora-vaapi.conf"
	insinto /etc/profile.d
	doins "${FILESDIR}/aurora-vaapi.sh"
}
