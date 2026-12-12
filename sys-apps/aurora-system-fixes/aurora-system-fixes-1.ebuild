# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit systemd udev

DESCRIPTION="Aurora Apple Silicon udev rules, hwdb, libinput quirks, ANE /dev/accel permissions, and systemd drop-ins"
HOMEPAGE="https://github.com/aurora-silicon/alarm-aurora"
S="${WORKDIR}"

LICENSE="MIT"
SLOT="0"
KEYWORDS="-* ~arm64"

RDEPEND="
	>=net-wireless/bluez-5.87
	net-wireless/iw
	sys-apps/aurora-bless
	sys-apps/ethtool
	sys-apps/systemd
	sys-process/procps
"

src_install() {
	udev_dorules \
		"${FILESDIR}/61-aurora-dmi-id.rules" \
		"${FILESDIR}/62-aurora-gpu-render-only.rules" \
		"${FILESDIR}/63-aurora-wake-for-network.rules" \
		"${FILESDIR}/64-aurora-trackpad-clicks.rules"

	exeinto /usr/lib/aurora
	doexe "${FILESDIR}/aurora-wake-for-network"

	insinto /usr/share/libinput
	doins "${FILESDIR}/60-aurora-trackpad-palms.quirks"

	insinto /usr/share/glib-2.0/schemas
	doins "${FILESDIR}/60_aurora-apple-keys.gschema.override"

	insinto /usr/lib/udev/hwdb.d
	doins "${FILESDIR}/60-aurora-dmi-vendor.hwdb" "${FILESDIR}/60-aurora-gpu-switcheroo.hwdb"

	insinto /usr/lib/systemd/system.conf.d
	doins "${FILESDIR}/90-aurora-reboot-watchdog.conf"

	insinto /usr/lib/systemd/user/app.slice.d
	doins "${FILESDIR}/10-aurora-oomd.conf"
	insinto /usr/lib/systemd/oomd.conf.d
	doins "${FILESDIR}/10-aurora-oomd-defaults.conf"

	insinto /usr/lib/systemd/system/user.slice.d
	newins "${FILESDIR}/50-aurora-user-slice-protect.conf" 50-aurora-session-protect.conf
	insinto /usr/lib/systemd/system/user-.slice.d
	newins "${FILESDIR}/50-aurora-user-slice-protect.conf" 50-aurora-session-protect.conf
	insinto /usr/lib/systemd/system/user@.service.d
	newins "${FILESDIR}/50-aurora-session-protect-user-service.conf" 50-aurora-session-protect.conf
	insinto /usr/lib/systemd/user/session.slice.d
	doins "${FILESDIR}/50-aurora-session-protect.conf"

	systemd_dounit "${FILESDIR}/aurora-power-defaults.service"

	insinto /usr/lib/NetworkManager/conf.d
	doins "${FILESDIR}/85-aurora-brcmfmac-powersave.conf"

	insinto /usr/lib/systemd/system/var-swap-swapfile2.swap.d
	doins "${FILESDIR}/50-after-swapfile.conf"

	local unit
	for unit in malcontent-timerd malcontent-timer-extension-agent malcontent-webd; do
		insinto "/usr/lib/systemd/system/${unit}.service.d"
		newins "${FILESDIR}/malcontent-signal.conf" 50-aurora-signal.conf
	done
	insinto /usr/lib/systemd/system/malcontent-webd-update.service.d
	newins "${FILESDIR}/malcontent-webd-update-signal.conf" 50-aurora-signal.conf

	for unit in drkonqi-coredump-cleanup.timer drkonqi-sentry-postman.path; do
		insinto "/usr/lib/systemd/user/${unit}.d"
		newins "${FILESDIR}/drkonqi-ordering.conf" 50-aurora-ordering.conf
	done

	insinto /usr/lib/systemd/system/NetworkManager-dispatcher.service.d
	newins "${FILESDIR}/nm-dispatcher-persist.conf" 50-aurora-persist.conf
}

pkg_postinst() {
	udev_reload
	elog "To apply ANE /dev/accel group permissions and hwdb updates immediately:"
	elog "  systemd-sysusers aurora-accel.conf && systemd-hwdb update && udevadm trigger --subsystem-match=accel --action=add"
	elog "Enable power defaults service:"
	elog "  systemctl enable --now aurora-power-defaults.service"
}

pkg_postrm() {
	udev_reload
}
