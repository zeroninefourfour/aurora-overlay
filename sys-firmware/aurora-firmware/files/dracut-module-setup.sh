#!/bin/bash
# SPDX-License-Identifier: MIT
# Dracut port of alarm-aurora's mkinitcpio "aurora-vendor" hook
# (aurora-vendor.install as of aurora-firmware 20261018-18):
# extract vendor firmware from the ESP and admit Apple peripherals
# in the systemd initrd (keyboard/trackpad before the root prompt).

depends() {
	echo udev-rules systemd
	return 0
}

install() {
	inst_multiple bash mount umount mkdir tr cpio grep find modprobe udevadm \
		cp rm sha256sum
	# mt7932-fullmac pulls cfg80211 into the initrd before / is mounted;
	# without the regulatory database cfg80211 caches -ENODATA for the
	# whole boot (alarm-aurora aurora-vendor.install, 2026-11-25).
	local regdb dir
	for regdb in regulatory.db regulatory.db.p7s; do
		for dir in /usr/lib/firmware /lib/firmware; do
			if [[ -e ${dir}/${regdb} ]]; then
				inst_simple "${dir}/${regdb}" "/usr/lib/firmware/${regdb}"
				continue 2
			fi
		done
		dwarn "aurora-vendor: ${regdb} not found (install net-wireless/wireless-regdb)"
	done
	inst_simple /usr/lib/modprobe.d/aurora-firmware-order.conf \
		/usr/lib/modprobe.d/aurora-firmware-order.conf
	inst_script /usr/libexec/aurora/peripheral-firmware \
		/usr/libexec/aurora/peripheral-firmware
	inst_script /usr/libexec/aurora/load-vendor-firmware \
		/usr/libexec/aurora/load-vendor-firmware
	inst_simple /usr/lib/aurora/initrd/aurora-vendor-firmware.service \
		/usr/lib/systemd/system/aurora-vendor-firmware.service
	mkdir -p "${initdir}/usr/lib/systemd/system/initrd.target.wants"
	ln_r ../aurora-vendor-firmware.service \
		/usr/lib/systemd/system/initrd.target.wants/aurora-vendor-firmware.service
}

installkernel() {
	# The blacklisted drivers from aurora-firmware-order.conf: present
	# in the image, but only loaded explicitly by the admission script
	# once the firmware search path points at the extracted vendorfw.
	# instmods (without -c) skips a module the kernel does not have, which
	# is what alarm-aurora's optional entries ('mt7932-fullmac?',
	# 'mt7932_bt_pcie?', 'xhci-pci?') ask for: a kernel without the Neo
	# radios, or with xhci-pci built in, still gets a complete initramfs.
	# xhci-pci is a module on current Aurora kernels and is loaded after
	# the firmware handoff (blacklisted in aurora-firmware-order.conf).
	instmods aop mt7932-fullmac mt7932_bt_pcie dockchannel-hid xhci-pci vfat
}
