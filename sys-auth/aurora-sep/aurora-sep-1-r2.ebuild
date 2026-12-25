# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2
#
# Port of alarm-aurora's aurora-sep integration package.
# Arch libalpm hook (aurora-sep-touchid-pam.hook) is omitted; run
# /usr/libexec/aurora/touchid-pam directly when configuring PAM.

EAPI=8

PYTHON_COMPAT=( python3_{11..15} )
inherit python-single-r1 systemd

DESCRIPTION="Apple Secure Enclave (SEP) trusted-key and Touch ID integration for Aurora"
HOMEPAGE="https://github.com/aurora-silicon/linux"
S="${WORKDIR}"

LICENSE="GPL-2"
SLOT="0"
KEYWORDS="-* ~arm64"
REQUIRED_USE="${PYTHON_REQUIRED_USE}"

RDEPEND="
	${PYTHON_DEPS}
	sys-apps/aurora-xart
	sys-apps/coreutils
	sys-apps/gawk
	sys-apps/grep
	sys-apps/keyutils
	sys-apps/kmod
	sys-apps/systemd
	sys-apps/util-linux
	>=sys-auth/fprintd-aurora-1.94.5
	>=sys-auth/libfprint-aurora-1.94.100:2
	sys-auth/aurora-sep-host-state
	sys-auth/aurora-touchid-rearm
"

src_install() {
	local unitdir="/usr/lib/systemd/system"

	exeinto /usr/libexec
	newexe "${FILESDIR}/load-driver" aurora-sep-load
	doexe "${FILESDIR}/aurora-sep-ready"
	doexe "${FILESDIR}/aurora-sep-greeter-fingerprint"
	newexe "${FILESDIR}/sensor-present" aurora-sep-sensor-present
	doexe "${FILESDIR}/aurora-sep-identity-mirror"

	dobin "${FILESDIR}/aurora-sep"
	dobin "${FILESDIR}/aurora-touchid-setup"

	exeinto /usr/libexec/aurora
	doexe "${FILESDIR}/extract-mesa-calibration"
	doexe "${FILESDIR}/touchid-setup-needed"
	doexe "${FILESDIR}/touchid-pam"

	local u
	for u in aurora-sep.service aurora-sep-ready.service aurora-sep.timer 		aurora-sep-greeter-fingerprint.service aurora-touchid-setup.service aurora-sep-identity-mirror.service; do
		sed -e 's|/usr/local/sbin/|/usr/libexec/|g' 			-e 's|^ExecStart=/usr/sbin/|ExecStart=/usr/bin/|' \
			-e "s|/usr/share/doc/aurora-sep/|/usr/share/doc/${PF}/|g" 			"${FILESDIR}/${u}" > "${T}/${u}" || die
		systemd_dounit "${T}/${u}"
	done

	insinto /usr/lib/modprobe.d
	doins "${FILESDIR}/aurora-sep-load.conf"

	insinto "${unitdir}/fprintd.service.d"
	newins "${FILESDIR}/fprintd-aurora.conf" aurora-sep.conf
	sed 's|@FPRINTD@|/usr/libexec/fprintd|' 		"${FILESDIR}/fprintd-no-timeout.conf.in" > "${T}/50-aurora-sep-no-timeout.conf" || die
	doins "${T}/50-aurora-sep-no-timeout.conf"

	insinto /usr/lib/systemd/system-preset
	newins - 80-aurora-sep.preset <<-EOF
		enable aurora-sep.timer
	EOF

	insinto /usr/lib/systemd/logind.conf.d
	newins "${FILESDIR}/logind-aurora-sep.conf" 05-aurora-sep.conf

	insinto /usr/lib/systemd/sleep.conf.d
	doins "${FILESDIR}/20-aurora-suspend.conf"

	local s
	for s in systemd-suspend systemd-hybrid-sleep systemd-suspend-then-hibernate; do
		insinto "${unitdir}/${s}.service.d"
		newins "${FILESDIR}/sleep-aurora-sep.conf" aurora-sep.conf
	done

	insinto /etc/xdg
	doins "${FILESDIR}/powerdevilrc"

	dodoc "${FILESDIR}/README.md" "${FILESDIR}/XART-SAFETY.md" "${FILESDIR}/OS-IDENTITY.md"
}

pkg_postinst() {
	elog "Enable the SEP timer with: systemctl enable --now aurora-sep.timer"
	elog "To wire Touch ID into PAM (sudo/polkit), inspect and run:"
	elog "  /usr/libexec/aurora/touchid-pam"
	elog "Read /usr/share/doc/${PF}/XART-SAFETY.md before resetting xART state."
}
