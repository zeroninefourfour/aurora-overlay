# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

PYTHON_COMPAT=( python3_{11..14} )

CRATES="
	adler2@2.0.1
	autocfg@1.5.1
	bitflags@2.13.2
	block-buffer@0.10.4
	cfg-if@1.0.5
	chacha20@0.10.2
	core_detect@1.0.0
	cpufeatures@0.2.17
	cpufeatures@0.3.1
	crc32fast@1.5.4
	crypto-common@0.1.7
	digest@0.10.7
	filetime@0.2.29
	flate2@1.1.10
	generic-array@0.14.7
	getrandom@0.4.3
	itoa@1.0.18
	libc@0.2.191
	libm@0.2.16
	memchr@2.8.3
	miniz_oxide@0.9.1
	num-traits@0.2.19
	proc-macro2@1.0.107
	proptest@1.12.0
	quote@1.0.47
	r-efi@6.0.0
	rand@0.10.3
	rand_core@0.10.1
	rand_xorshift@0.5.0
	regex-syntax@0.8.11
	serde@1.0.229
	serde_core@1.0.229
	serde_derive@1.0.229
	serde_json@1.0.154
	sha2@0.10.9
	simd-adler32@0.3.10
	syn@3.0.9
	tar@0.4.46
	typenum@1.20.1
	unarray@0.1.4
	unicode-ident@1.0.27
	version_check@0.9.5
	zmij@1.0.23
"

inherit cargo python-single-r1 systemd

COMMIT="9d5f572d732cf6aa50efe0da24b0b89085f198e6"

DESCRIPTION="In-graph speaker protection for Apple Silicon Macs (speakerguardd 1.0)"
HOMEPAGE="https://github.com/aurora-silicon/speakerguardd"
SRC_URI="
	https://codeload.github.com/aurora-silicon/speakerguardd/tar.gz/${COMMIT} -> ${PN}-${COMMIT}.tar.gz
	${CARGO_CRATE_URIS}
"
S="${WORKDIR}/speakerguardd-${COMMIT}"

LICENSE="MIT"
SLOT="0"
KEYWORDS="-* ~arm64"
REQUIRED_USE="${PYTHON_REQUIRED_USE}"

RDEPEND="
	${PYTHON_DEPS}
	media-libs/aurora-audio
	media-sound/alsa-utils
	media-video/pipewire[lv2]
	sys-apps/systemd
	sys-apps/util-linux[caps]
	!sys-apps/speakersafetyd
"
BDEPEND="${PYTHON_DEPS}"

# speakerguardd#422 (a49badc4, merged as d1374a5f): the session tests no
# longer read the build host's device tree, which failed the CardOrder waits.
# alarm-aurora applies it too; drop it with the next pin past d1374a5f.
PATCHES=(
	"${FILESDIR}/0001-session-keep-the-host-device-tree-out-of-the-CardOrder-waits.patch"
)

pkg_setup() {
	python-single-r1_pkg_setup
	rust_pkg_setup
}

src_prepare() {
	default
	# The upstream units, under their own names, with the programs where this
	# package installs them; the script also asserts their wiring (gate,
	# ordering, capabilities) so a unit change upstream fails the build here.
	"${PYTHON}" "${FILESDIR}/gen-units.py" || die "unit generation failed"
}

src_compile() {
	cargo_src_compile -p sgv2-core -p sgv2-lv2 -p sgv2-supervisor -p aurora-speaker-tuning
}

src_test() {
	cargo_src_test -p sgv2-core -p sgv2-lv2 -p sgv2-supervisor -p aurora-speaker-tuning

	local t
	for t in provision wiring verify session; do
		"${PYTHON}" -I "packaging/session/test_${t}.py" || die "test_${t}.py failed"
	done
}

src_install() {
	local lx="/usr/lib/speakerguardd-v2"
	local target_dir="$(cargo_target_dir)"

	exeinto "${lx}"
	doexe "${target_dir}/speakerguardd"
	dobin "${target_dir}/aurora-speaker-tuning"

	insinto /usr/$(get_libdir)/lv2/sgv2.lv2
	doins crates/sgv2-lv2/lv2/sgv2.lv2/*.ttl
	exeinto /usr/$(get_libdir)/lv2/sgv2.lv2
	doexe "${target_dir}/libsgv2_lv2.so"
	# Every plugin the bundle names must be the library installed beside it.
	if grep -ho 'lv2:binary <[^>]*>' crates/sgv2-lv2/lv2/sgv2.lv2/*.ttl | grep -v '<libsgv2_lv2.so>'; then
		die "The sgv2 bundle names a library this package does not install"
	fi

	exeinto "${lx}"
	doexe packaging/session/{speakerguardd-provision,speakerguardd-gate,speakerguardd-selfcheck,speakerguardd-session}
	insinto "${lx}"
	doins packaging/session/{wiring.py,gen.py}

	insinto /usr/share/speakerguardd
	doins packaging/session/{gate.json,parity.json}
	insinto /usr/share/speakerguardd/pipewire
	doins packaging/pipewire/sgv2-*.conf
	insinto /usr/share/speakerguardd/wireplumber
	doins packaging/wireplumber/60-sgv2-*.conf

	systemd_dounit \
		speakerguardd-v2.service \
		speakerguardd-v2-provision.service \
		speakerguardd-v2-selfcheck.service \
		speakerguardd-v2-switchtest.service \
		speakerguardd-v2-seat.service \
		speakerguardd-v2-seat.path \
		speakerguardd-v2-sleep.service \
		speakerguardd-v2-mic.service

	systemd_douserunit \
		speakerguardd-v2-session.service \
		speakerguardd-v2-graph.service

	dosym ../speakerguardd-v2-graph.service "$(systemd_get_userunitdir)/pipewire.service.wants/speakerguardd-v2-graph.service"
	dosym ../speakerguardd-v2-session.service "$(systemd_get_userunitdir)/pipewire.service.wants/speakerguardd-v2-session.service"

	dodoc README.md docs/DESIGN.md docs/NEW-PLATFORM.md packaging/etc/speakerguardd.conf.example
}

pkg_postinst() {
	elog "Enable speakerguardd-v2 system and user units:"
	elog "  systemctl enable --now speakerguardd-v2.service speakerguardd-v2-seat.path speakerguardd-v2-mic.service"
	elog "  systemctl enable speakerguardd-v2-sleep.service"
	elog "  systemctl --user enable --now speakerguardd-v2-graph.service speakerguardd-v2-session.service"
	elog "Make sure Aurora PipeWire patches (patches/portage/media-video/pipewire) are applied."
}
