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
# installs the pinned build recipe, validator, environment drop-ins, the
# per-user login helper and the `aurora-flatpak-gl` lifecycle helper. Build and
# enable on the host after emerging:
#   sudo aurora-flatpak-gl build
#   sudo aurora-flatpak-gl enable

EAPI=8

inherit systemd

DESCRIPTION="Aurora Mesa Flatpak GL extension builder and manager (Freedesktop 25.08/26.08)"
HOMEPAGE="https://github.com/aurora-silicon/alarm-aurora"
S="${WORKDIR}"

# Must stay in lockstep with media-libs/mesa-aurora-${PV} and scripts/sources.json.
COMMIT="ff856dd1b10b1cb9e487f07a34c029a606217626"
MESA_SHA256="6904a36b38ab8eca2c58209dadfaabb0666306f45b2e0104f1b5ffc03fee8f1c"

LICENSE="MIT"
SLOT="0"
KEYWORDS="-* ~arm64"

RDEPEND="
	~media-libs/mesa-aurora-${PV}
	dev-lang/python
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

	# Applies the host's driver defaults to user-installed Flatpaks at
	# login (alarm-aurora's aurora-flatpak-gl-user.service); the unit
	# copies the helper into the runtime directory and runs it from there.
	exeinto /usr/libexec/aurora-flatpak-gl
	doexe "${FILESDIR}/user-gl.py"
	sed -e 's|/usr/lib/aurora-flatpak-gl/user-gl.py|/usr/libexec/aurora-flatpak-gl/user-gl.py|' \
		"${FILESDIR}/aurora-flatpak-gl-user.service" > "${T}/aurora-flatpak-gl-user.service" || die
	systemd_douserunit "${T}/aurora-flatpak-gl-user.service"
	dosym ../aurora-flatpak-gl-user.service \
		"$(systemd_get_userunitdir)/default.target.wants/aurora-flatpak-gl-user.service"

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
