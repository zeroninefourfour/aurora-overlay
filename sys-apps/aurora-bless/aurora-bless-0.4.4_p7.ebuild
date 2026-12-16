# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2
#
# Port of alarm-aurora aurora-bless 0.4.4.aurora7 (shared sources.json
# pin; the Arch package uses a git checkout, here the same commit as a
# tarball so the Manifest pins it). One Gentoo package installs the
# workspace binaries the Arch split packages ship:
#   aurora-bless      (+ asahi-bless symlink) — replaces
#                     sys-apps/asahi-bless
#   aurora-nvram      (+ asahi-nvram symlink) — replaces asahi-nvram
#   aurora-btsync     (+ asahi-btsync symlink, the sync, resolve and
#                     connect services, udev rule) — replaces
#                     net-misc/asahi-btsync
#   aurora-panel-nits (panel brightness via NVRAM, + its units)
#   aurora-wifisync   (USE=wifisync; macOS Wi-Fi networks into
#                     NetworkManager, + service and udev rule)
# The asahi-* command names keep working through the symlinks (not for
# wifisync: alarm ships no asahi-wifisync symlink either).
# The crate was renamed upstream: the workspace member that builds the
# startup-volume selector is now aurora-bless (it was asahi-bless).

EAPI=8

CRATES="
	adler32@1.2.0
	anstream@0.6.18
	anstyle-parse@0.2.6
	anstyle-query@1.1.2
	anstyle-wincon@3.0.6
	anstyle@1.0.10
	bitflags@2.6.0
	cfg-if@1.0.0
	cfg_aliases@0.2.1
	clap@4.5.21
	clap_builder@4.5.21
	clap_derive@4.5.18
	clap_lex@0.7.3
	colorchoice@1.0.3
	crc-catalog@2.4.0
	crc32fast@1.4.2
	crc@3.2.1
	dbus@0.9.7
	getrandom@0.2.15
	gpt@3.1.0
	heck@0.5.0
	is_terminal_polyfill@1.70.1
	libc@0.2.164
	libdbus-sys@0.2.5
	log@0.4.22
	nix@0.29.0
	pkg-config@0.3.31
	proc-macro2@1.0.92
	quote@1.0.37
	strsim@0.11.1
	syn@2.0.89
	unicode-ident@1.0.14
	utf8parse@0.2.2
	uuid@1.11.0
	wasi@0.11.0+wasi-snapshot-preview1
	winapi-i686-pc-windows-gnu@0.4.0
	winapi-x86_64-pc-windows-gnu@0.4.0
	winapi@0.3.9
	windows-sys@0.59.0
	windows-targets@0.52.6
	windows_aarch64_gnullvm@0.52.6
	windows_aarch64_msvc@0.52.6
	windows_i686_gnu@0.52.6
	windows_i686_gnullvm@0.52.6
	windows_i686_msvc@0.52.6
	windows_x86_64_gnu@0.52.6
	windows_x86_64_gnullvm@0.52.6
	windows_x86_64_msvc@0.52.6"

inherit cargo optfeature systemd

# 0.4.4.aurora7
COMMIT="b9b9d159792cb99e6d3ba6d6c8797a0371bedd8c"

DESCRIPTION="Aurora startup-volume selector, NVRAM and Bluetooth sync tools"
HOMEPAGE="https://github.com/aurora-silicon/aurora-bless"

SRC_URI="https://codeload.github.com/aurora-silicon/aurora-bless/tar.gz/${COMMIT} -> ${PN}-${COMMIT}.tar.gz
	${CARGO_CRATE_URIS}"
S="${WORKDIR}/${PN}-${COMMIT}"

LICENSE="MIT"
SLOT="0"
KEYWORDS="-* ~arm64"
IUSE="+wifisync"

RDEPEND="
	net-wireless/bluez
	sys-apps/dbus
	sys-apps/systemd
	!sys-apps/asahi-bless
	!sys-apps/asahi-nvram
	!net-misc/asahi-btsync
"
DEPEND="${RDEPEND}"
BDEPEND="virtual/pkgconfig"

src_compile() {
	local pkgs=( -p aurora-bless -p aurora-nvram -p aurora-btsync -p aurora-panel-nits )
	use wifisync && pkgs+=( -p aurora-wifisync )

	cargo build --locked --release --offline "${pkgs[@]}" || die "cargo build failed"
}

src_test() {
	local pkgs=( -p aurora-bless -p apple-nvram -p aurora-nvram -p aurora-btsync -p aurora-panel-nits )
	use wifisync && pkgs+=( -p aurora-wifisync )

	cargo test --locked --offline "${pkgs[@]}" || die "cargo test failed"
}

src_install() {
	local bin="target/release"
	local unitdir="$(systemd_get_systemunitdir)"

	dobin "${bin}/aurora-bless"
	dosym aurora-bless /usr/bin/asahi-bless

	dobin "${bin}/aurora-nvram"
	dosym aurora-nvram /usr/bin/asahi-nvram

	dobin "${bin}/aurora-btsync"
	dosym aurora-btsync /usr/bin/asahi-btsync
	systemd_dounit aurora-btsync/etc/systemd/system/aurora-btsync{,-resolve,-connect}.service
	dosym aurora-btsync.service "${unitdir}/asahi-btsync.service"
	# macOS input devices are paged again after every resume
	dosym ../aurora-btsync-connect.service \
		"${unitdir}/suspend.target.wants/aurora-btsync-connect.service"
	insinto /usr/lib/udev/rules.d
	doins aurora-btsync/etc/udev/rules.d/96-aurora-btsync.rules

	if use wifisync; then
		dobin "${bin}/aurora-wifisync"
		systemd_dounit aurora-wifisync/etc/systemd/system/aurora-wifisync.service
		doins aurora-wifisync/etc/udev/rules.d/96-aurora-wifisync.rules
		newdoc aurora-wifisync/README.md aurora-wifisync-README.md
	fi

	emake -C aurora-panel-nits install DESTDIR="${D}" PREFIX=/usr \
		BIN="${S}/${bin}/aurora-panel-nits"

	dodoc README.md NEO.md
	newdoc aurora-nvram/README.md aurora-nvram-README.md
	newdoc aurora-btsync/README.md aurora-btsync-README.md
	newdoc aurora-panel-nits/README.md aurora-panel-nits-README.md
}

pkg_postinst() {
	use wifisync && optfeature \
		"joining the Wi-Fi networks saved in macOS (aurora-wifisync writes NetworkManager keyfiles)" \
		net-misc/networkmanager
}
