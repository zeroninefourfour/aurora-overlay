# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

PYTHON_COMPAT=( python3_{11..14} )
inherit python-single-r1 systemd

COMMIT="9b59420299203805b213f7f65fbcba1d7690177f"
PLUGIN_COMMIT="e5aa51a41f963e73b5a67914cae3c916a83739f1"

DESCRIPTION="AirDrop over firmware-native AWDL on Apple Silicon Macs (opt-in)"
HOMEPAGE="https://github.com/netmojo-systems/omdrop-awdl"
SRC_URI="
	https://codeload.github.com/netmojo-systems/omdrop-awdl/tar.gz/${COMMIT} -> omdrop-awdl-${COMMIT}.tar.gz
	https://codeload.github.com/netmojo-systems/omdrop-plugin/tar.gz/${PLUGIN_COMMIT} -> omdrop-plugin-${PLUGIN_COMMIT}.tar.gz
"
S="${WORKDIR}/omdrop-awdl-${COMMIT}"

LICENSE="GPL-2 MIT"
SLOT="0"
KEYWORDS="-* ~arm64"
REQUIRED_USE="${PYTHON_REQUIRED_USE}"

RDEPEND="
	${PYTHON_DEPS}
	$(python_gen_cond_dep '
		dev-python/ifaddr[${PYTHON_USEDEP}]
		dev-python/libarchive-c[${PYTHON_USEDEP}]
		dev-python/zeroconf[${PYTHON_USEDEP}]
	')
	app-shells/bash
	dev-libs/openssl:0
	net-misc/iputils
	net-wireless/iw
	sys-apps/coreutils
	sys-apps/iproute2
	sys-apps/systemd
	sys-apps/util-linux
	sys-auth/polkit
	sys-process/procps
"

PATCHES=(
	"${FILESDIR}/omdrop-awdl-0.10.5-stable-cloned-mac.patch"
	"${FILESDIR}/omdrop-awdl-0.10.5-follow-infra-channel.patch"
	"${FILESDIR}/omdrop-awdl-0.10.5-5ghz-social-channel.patch"
)

src_prepare() {
	default
	local r="${WORKDIR}/omdrop-plugin-${PLUGIN_COMMIT}/share/airdrop-receiver.service"
	sed -i \
		-e 's#@PLUGIN_DIR@#/usr/share/omdrop/receiver#g' \
		-e '0,/^ExecStartPre=/s##ExecStartPre=+/usr/bin/mkdir -p -m 0700 %h/.omdrop\nExecStartPre=+/usr/bin/mkdir -p %h/Downloads\n&#' \
		"${r}" || die
}

src_compile() { :; }

src_install() {
	local f
	for f in userspace/*; do
		[[ -f ${f} ]] || continue
		case "${f}" in
			*_*.py|*.sh)
				insinto /usr/lib/omdrop
				doins "${f}"
				;;
			*)
				exeinto /usr/lib/omdrop
				doexe "${f}"
				;;
		esac
	done
	exeinto /usr/lib/omdrop/radio
	doexe userspace/radio/*

	systemd_dounit packaging/awdl0.service packaging/awdl-warmup.service
	exeinto /usr/lib/systemd/system-sleep
	newexe packaging/omdrop-awdl-sleep omdrop-awdl

	insinto /usr/share/polkit-1/actions
	doins packaging/org.omarchy.omdrop.policy
	insinto /usr/lib/NetworkManager/conf.d
	doins packaging/99-awdl-unmanaged.conf

	dodoc README.md

	local r="${WORKDIR}/omdrop-plugin-${PLUGIN_COMMIT}"
	insinto /usr/share/omdrop/receiver/bin
	doins "${r}"/bin/{contacts.py,debugdump.py,identity.py,lifecycle.py,safeplist.py}
	exeinto /usr/share/omdrop/receiver/bin
	doexe "${r}"/bin/airdrop-serve.py
	insinto /usr/share/omdrop/receiver/bin/apple-ca
	doins "${r}"/bin/apple-ca/*.pem
	insinto /usr/share/omdrop/receiver/share/certs
	doins "${r}"/share/certs/apple_root_ca.pem
	insinto /usr/share/omdrop/receiver
	doins "${r}"/README.md

	systemd_douserunit "${r}"/share/airdrop-receiver.service
}

pkg_postinst() {
	elog "omdrop-awdl is installed disabled by default (opt-in)."
	elog "Enable awdl0.service and user airdrop-receiver.service when ready."
}
