# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2
#
# Port of alarm-aurora aurora-flatpak-gl (pinned to the same Aurora Mesa
# snapshot as media-libs/mesa-aurora).
#
# Flatpak applications load OpenGL/Vulkan from their Freedesktop runtime's
# GL extension rather than host Mesa. On linux-aurora 7.3+, the kernel DRM
# driver is named "aurora" rather than "asahi", so Flathub's stock
# org.freedesktop.Platform.GL.default falls back to llvmpipe.
#
# Upstream builds org.freedesktop.Platform.GL.aurora via flatpak-builder
# (which downloads Freedesktop SDKs + LLVM sources and spawns bubblewrap).
# Because Portage's network-sandbox / usersandbox / pid-sandbox intentionally
# prohibit nested bwrap and network access in src_compile, this package
# installs the pinned build recipe, validator, environment drop-ins, and the
# `aurora-flatpak-gl` lifecycle helper. Build and enable on the host after
# emerging:
#   sudo aurora-flatpak-gl build
#   sudo aurora-flatpak-gl enable

EAPI=8

DESCRIPTION="Aurora Mesa Flatpak GL extension builder and manager (Freedesktop 25.08/26.08)"
HOMEPAGE="https://github.com/aurora-silicon/alarm-aurora"
S="${WORKDIR}"

# Must stay in lockstep with media-libs/mesa-aurora-${PV} and scripts/sources.json.
COMMIT="d4ad4a4dce6d1d23ecd897d6d73fadf9ab618614"
MESA_SHA256="6f8d930b3d846af6416dab55c82a9ccf8ec0d4cbbbe739016262268d7dc9ec4b"

LICENSE="MIT"
SLOT="0"
KEYWORDS="-* ~arm64"

RDEPEND="
	~media-libs/mesa-aurora-${PV}
	dev-lang/python:3
	dev-util/flatpak-builder[yaml]
	dev-util/ostree
	sys-apps/dbus
	sys-apps/flatpak
	sys-apps/util-linux
"

src_install() {
	exeinto /usr/libexec/aurora-flatpak-gl
	doexe "${FILESDIR}/aurora-flatpak-gl"
	dosym ../libexec/aurora-flatpak-gl/aurora-flatpak-gl /usr/bin/aurora-flatpak-gl

	insinto /usr/share/aurora-flatpak-gl
	doins \
		"${FILESDIR}/org.freedesktop.Platform.GL.aurora.yml.in" \
		"${FILESDIR}/validate-repository.py"

	exeinto /usr/share/aurora-flatpak-gl
	doexe \
		"${FILESDIR}/build-extension.sh" \
		"${FILESDIR}/validate-repo.sh"

	cat > "${T}/pin.env" <<-EOF || die
		AURORA_MESA_VERSION=${PV}
		AURORA_MESA_COMMIT=${COMMIT}
		AURORA_MESA_SHA256=${MESA_SHA256}
	EOF
	insinto /usr/share/aurora-flatpak-gl
	doins "${T}/pin.env"

	insinto /usr/lib/environment.d
	doins "${FILESDIR}/60-aurora-flatpak-gl.conf"

	insinto /etc/profile.d
	doins "${FILESDIR}/aurora-flatpak-gl.sh"

	keepdir /var/lib/aurora-flatpak-gl
}

pkg_postinst() {
	local repo="${EROOT}/var/lib/aurora-flatpak-gl/repo"
	local matched=0
	if [[ -d "${repo}/objects" ]]; then
		local stamp
		for stamp in "${repo}"/aurora-mesa-commit.*; do
			if [[ -f "${stamp}" && "$(<"${stamp}")" == "${COMMIT}" ]]; then
				matched=1
			fi
		done
	fi

	if [[ -z "${ROOT}" && ${matched} -eq 1 ]]; then
		einfo "Existing OSTree repository matches Mesa ${COMMIT:0:10}; refreshing Flatpak GL extension..."
		/usr/libexec/aurora-flatpak-gl/aurora-flatpak-gl enable \
			|| ewarn "aurora-flatpak-gl enable failed; run 'sudo aurora-flatpak-gl enable' to retry."
	else
		elog "Build and activate org.freedesktop.Platform.GL.aurora for Mesa ${PV} (${COMMIT:0:10}):"
		elog "  sudo aurora-flatpak-gl build          # builds 25.08 and 26.08 (or pass e.g. '26.08' only)"
		elog "  sudo aurora-flatpak-gl enable         # installs & pins extension + global Flatpak overrides"
		elog "Log out and back in so FLATPAK_GL_DRIVERS=aurora:default:host takes effect."
	fi
}

pkg_prerm() {
	if [[ -z "${ROOT}" && -z "${REPLACED_BY_VERSION}" ]]; then
		/usr/libexec/aurora-flatpak-gl/aurora-flatpak-gl disable \
			|| ewarn "aurora-flatpak-gl disable returned non-zero; inspect 'flatpak list --system --runtime'."
	fi
}
