# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

PYTHON_COMPAT=( python3_{11..14} )

inherit python-single-r1 systemd

COMMIT="b9a33b4ca07fc2826ba737204ab1c40de4399ef9"

DESCRIPTION="Fetch Apple audio tuning and switch Mac speakers to speakerguardd v2"
HOMEPAGE="https://github.com/aurora-silicon/speakerguardd/tree/v2/packaging/upgrade"
SRC_URI="https://codeload.github.com/aurora-silicon/speakerguardd/tar.gz/${COMMIT} -> speakerguardd-v2-${COMMIT}.tar.gz"
S="${WORKDIR}/speakerguardd-${COMMIT}"

LICENSE="MIT"
SLOT="0"
KEYWORDS="-* ~arm64"
REQUIRED_USE="${PYTHON_REQUIRED_USE}"

RDEPEND="
	${PYTHON_DEPS}
	$(python_gen_cond_dep '
		dev-python/cryptography[${PYTHON_USEDEP}]
	')
	app-arch/lzfse
	media-sound/alsa-utils
	media-sound/speakerguardd-v2
	sys-apps/systemd
	sys-apps/util-linux[caps]
"
BDEPEND="${PYTHON_DEPS}"

src_compile() {
	:
}

src_install() {
	emake -C packaging/upgrade install \
		DESTDIR="${D}" \
		PREFIX=/usr \
		UNITDIR="$(systemd_get_systemunitdir)"

	local up="${ED}/usr/lib/aurora-speaker-upgrade/aurora_speaker_upgrade/upgrade.py"
	sed -i 's#^LIBEXEC = ("/usr/libexec/speakerguardd-v2",#LIBEXEC = ("/usr/lib/speakerguardd-v2", "/usr/libexec/speakerguardd-v2",#' "${up}" || die
	grep -q '^LIBEXEC = ("/usr/lib/speakerguardd-v2",' "${up}" || die "LIBEXEC patch failed"

	python_fix_shebang "${ED}/usr/bin/aurora-speaker-upgrade"

	insinto /usr/lib/systemd/system-preset
	doins "${FILESDIR}/90-aurora-speaker-upgrade.preset"

	dodoc LICENSE
}

pkg_postinst() {
	elog "To preview tuning collection, compilation, and silent self-check:"
	elog "  sudo aurora-speaker-upgrade --check"
	elog "To switch this Mac's speakers to speakerguardd v2:"
	elog "  sudo aurora-speaker-upgrade"
	elog "Or enable automatic boot-time upgrade:"
	elog "  sudo systemctl enable aurora-speaker-upgrade.service"
}
