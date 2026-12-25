# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit systemd udev

DESCRIPTION="Aurora Apple Silicon udev rules, hwdb, accel permissions and systemd drop-ins"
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
		"${FILESDIR}/63-aurora-wake-usb-hid.rules" \
		"${FILESDIR}/64-aurora-trackpad-clicks.rules" \
		"${FILESDIR}/66-aurora-ddc-i2c.rules" \
		"${FILESDIR}/70-aurora-accel.rules"

	# Group for /dev/accel (the Neural Engine); systemd-sysusers.service
	# creates it at boot, ahead of systemd-udevd.
	insinto /usr/lib/sysusers.d
	newins "${FILESDIR}/aurora-accel.sysusers" aurora-accel.conf

	exeinto /usr/lib/aurora
	doexe "${FILESDIR}/aurora-wake-for-network"

	insinto /usr/share/glib-2.0/schemas
	doins "${FILESDIR}/60_aurora-apple-keys.gschema.override"

	insinto /usr/lib/udev/hwdb.d
	doins "${FILESDIR}/60-aurora-dmi-vendor.hwdb" "${FILESDIR}/60-aurora-gpu-switcheroo.hwdb"

	insinto /usr/lib/systemd/system.conf.d
	doins "${FILESDIR}/90-aurora-reboot-watchdog.conf" \
		"${FILESDIR}/90-aurora-mount-ratelimit.conf" \
		"${FILESDIR}/90-aurora-shutdown-timeouts.conf"
	insinto /usr/lib/systemd/user.conf.d
	newins "${FILESDIR}/90-aurora-user-shutdown-timeouts.conf" 90-aurora-shutdown-timeouts.conf

	# Mount binfmt_misc before local-fs.target completes, so
	# systemd-binfmt does not stall sysinit.target on the automount.
	insinto /usr/lib/systemd/system/systemd-binfmt.service.d
	newins "${FILESDIR}/binfmt-eager-mount.conf" 50-aurora-eager-mount.conf

	# 16 KiB page kernels: mTHP defaults (see the file).
	insinto /usr/lib/tmpfiles.d
	doins "${FILESDIR}/99-aurora-mthp-2m.conf"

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
	elog "To apply the ANE /dev/accel group permissions, hwdb updates and the"
	elog "THP defaults without a reboot:"
	elog "  systemd-sysusers aurora-accel.conf && systemd-hwdb update && udevadm trigger --subsystem-match=accel --action=add && systemd-tmpfiles --create 99-aurora-mthp-2m.conf"
	elog "Enable power defaults service:"
	elog "  systemctl enable --now aurora-power-defaults.service"
}

pkg_postrm() {
	udev_reload
}
