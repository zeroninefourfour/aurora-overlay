# gentoo-aurora — Aurora Silicon driver stack as a Gentoo overlay

Gentoo installation itself is **out of scope** here (the Asahi Gentoo
guide + `asahi-gentoosupport` already cover it). This overlay is the
**Aurora Silicon delta over Asahi** — kernel, Mesa, AVD, Aura/U-Boot,
SEP/Touch ID, ANE userspace, speaker protection, hardware utilities,
4K userpages / FEX emulation, and Portage user patches.

All versions/commits are pinned from `scripts/sources.json` and
upstream `aurora-silicon/alarm-aurora`. Base layer required:
`::gentoo` + `asahi-overlay` (`masters = gentoo asahi` in
`metadata/layout.conf`).

## Component & driver map

| Component | Where it lives | Gentoo package / set |
|---|---|---|
| Kernel (AGX GPU, DCP display, ISP camera, AOP, SEP, ANE, ASoC audio, SMC, DART, AIC, USB4 / DP Alt, VRR) | In-tree kernel drivers | `sys-kernel/aurora-sources` 7.3.0 (`e5ad520`) + `files/aurora-universal.config` (16K pages, `CTXR_EXECMEM`) |
| GPU userspace (OpenGL / Vulkan 1.4 Honeykrisp) | Mesa | `media-libs/mesa-aurora` 27.0.0 + `dev-util/mesa_clc` 27.0.0 |
| Flatpak GPU acceleration | Freedesktop 25.08/26.08 GL extension | `media-libs/aurora-flatpak-gl` 27.0.0 (opt-in) |
| Video decode (AVD) | Kernel + open firmware + VA-API | `sys-firmware/avd-fw` + `media-libs/libva-v4l2-request-avd` |
| Boot chain (Stage 2) | Aura (m1n1 fork) + U-Boot + early-KMS | `sys-boot/aura`, `sys-boot/uboot-aurora`, `sys-apps/aurora-boot` (dracut `98aurora-early-kms`) |
| Wi-Fi / BT / peripheral firmware | Extracted from your own macOS | `sys-firmware/asahi-firmware` (`::asahi`), `sys-firmware/aurora-firmware`, `sys-firmware/aurora-wifi-firmware` |
| Networking | NetworkManager + WoL wake fix | `net-misc/networkmanager-aurora` |
| Audio & speaker protection | UCM + DSP graphs + protection daemon + tuning fetcher | `media-libs/alsa-ucm-conf-aurora`, `media-libs/aurora-audio`, `media-sound/speakerguardd-v2`, `media-sound/aurora-speaker-upgrade` (`app-arch/lzfse`) — speakerguardd v2 is the only speaker stack |
| **SEP & Touch ID** | libfprint/fprintd + xART + PAM + FIDO2/SSH/LUKS2 | `@aurora-sep` (`sys-auth/aurora-sep`, `libfprint-aurora`, `fprintd-aurora`, `aurora-xart`, `aurora-touchid-rearm`, `aurora-sep-host-state`, `aurora-fido`, `aurora-sep-sk`, `aurora-sep-luks`) |
| **Apple Neural Engine (ANE)** | Kernel `DRM_ACCEL_ANE` + userspace tools & MIL compiler | `@aurora-ane` (`dev-util/omarchy-ane-tools`, `dev-util/mil-hwx-compiler`) |
| **Hardware & platform tools** | NVRAM/bless/BT/Wi-Fi sync, ALS, camera denoise, HDMI-CEC, udev/oomd fixes, AirDrop, eGPU | `@aurora-tools` (`aurora-bless`, `aurora-system-fixes`, `aurora-kbd-light`, `aurora-camera-denoise`, `aurora-cec`, `aurora-diag`), plus opt-in `net-wireless/omdrop-awdl`, `x11-misc/aurora-nvidia-egpu`, `aurora-m5-platform-config`, `aurora-neo-platform-config` |
| **4K userpages & x86 emulation** | `userpages 4k` launcher + Aurora FEX fork | `@aurora-compat` (`sys-apps/aurora-userpages`, `app-emulation/fex-emu-aurora`) |
| **Desktop & multimedia patches** | UPower + Portage user patches (`/etc/portage/patches/`) | `sys-power/upower-aurora` + `scripts/install-desktop-patches.sh` (PipeWire, Mutter, KWin, GSD, iio-sensor-proxy, power-profiles-daemon, FFmpeg/GStreamer ProRes, QEMU 16K) |

---

## Quick installation

### 1. Enable repositories

```sh
# Prerequisite: asahi overlay (masters = gentoo asahi)
eselect repository enable asahi && emaint sync -r asahi

# /etc/portage/repos.conf/gentoo-aurora.conf
cat <<'EOF' | sudo tee /etc/portage/repos.conf/gentoo-aurora.conf
[gentoo-aurora]
location = /var/db/repos/gentoo-aurora
sync-type = git
sync-uri = https://github.com/zeroninefourfour/aurora-overlay
EOF

sudo emaint sync -r gentoo-aurora
```

### 2. Keywords & USE flags

```sh
# /etc/portage/package.accept_keywords/aurora
echo '*/*::gentoo-aurora ~arm64' | sudo tee /etc/portage/package.accept_keywords/aurora
# Optional: sys-apps/bolt (for Thunderbolt/USB4 PCIe authorization) has no ~arm64 keyword in ::gentoo yet
echo 'sys-apps/bolt **' | sudo tee -a /etc/portage/package.accept_keywords/aurora
```

Add the required USE flags in `/etc/portage/package.use/aurora`:

```
net-wireless/wpa_supplicant dbus        # networkmanager-aurora[wifi,-iwd]
media-video/pipewire extra lv2 sound-server  # aurora-audio / speakerguardd-v2
media-libs/lsp-plugins lv2              # aurora-audio's LV2 chain
media-libs/libglvnd X                   # lsp-plugins[X] chain
x11-libs/cairo X                        # lsp-plugins[X] chain
sys-apps/systemd policykit              # power-profiles-daemon / polkit
sys-apps/util-linux caps                # setpriv for speakerguardd-v2
net-libs/gnutls pkcs11                  # uboot-aurora (mkeficapsule)
dev-lang/rust rust-src rust_sysroots_aarch64_unknown_none      # aurora-sources + aura
dev-lang/rust-bin rust-src rust_sysroots_aarch64_unknown_none  # if using rust-bin
```

### 3. Install core drivers, kernel, and boot chain

```sh
sudo emerge -av @aurora-m2-air    # per-model set, or @aurora-drivers / sys-apps/aurora-meta
```

Build `sys-kernel/aurora-sources` using `aurora-universal.config` as
your base `.config` (do **not** start from the generic Gentoo arm64
config — you would lose Apple drivers, 16K pages, and `CTXR_EXECMEM`),
merge Gentoo requirements, and validate with
`sys-kernel/aurora-sources/files/validate-config.py`.

Update ESP Stage 2 and initramfs, then reboot:

```sh
# sys-boot/aura symlinks /usr/lib/asahi-boot/m1n1.bin -> aura.bin so update-m1n1 bundles Aura + uboot-aurora + DTBs
sudo update-m1n1
sudo dracut --force
sudo grub-mkconfig -o /boot/grub/grub.cfg
sudo reboot
```

---

## Component guides

### SEP & Touch ID (`@aurora-sep`)

Requires `sys-kernel/aurora-sources` with `apple_sep` built as a
loadable module (default in `aurora-universal.config`).

```sh
sudo emerge -av @aurora-sep
```

1. **Enable systemd services and perform a full reboot** (SEP handoff cannot be re-run by reloading the module):
   ```sh
   sudo systemctl enable \
     aurora-sep.timer \
     aurora-sep-host-state-repair.service \
     aurora-touchid-setup.service \
     aurora-sep-ready.service \
     aurora-touchid-rearm.socket \
     aurora-touchid-boot.service
   sudo reboot
   ```
2. **Verify calibration and SEP state**:
   ```sh
   sudo aurora-touchid-setup --check
   systemctl status aurora-sep.service aurora-sep-ready.service
   aurora-xart status
   ```
3. **Enroll fingerprints and wire PAM** (Gentoo has no pacman hook, so run `touchid-pam` manually once; keep a root shell open while testing `sudo`):
   ```sh
   fprintd-enroll -f right-index-finger <USER>
   sudo /usr/libexec/aurora/touchid-pam
   ```
   - Adds `-auth sufficient pam_fprintd.so` to `/etc/pam.d/sudo` and `/etc/pam.d/polkit-1`, and `-auth optional pam_aurora_touchid.so` to `/etc/pam.d/system-auth` (re-run if `sys-auth/pambase` updates `system-auth`; undo with `--remove`).
   - Lock screens (GDM / KDE Plasma) work automatically; login screens stay password-only by default so keyrings unlock. Optional GDM login fingerprint: `sudo systemctl enable --now aurora-sep-greeter-fingerprint.service`.
4. **Optional SEP add-ons** (included in `@aurora-sep`):
   - **FIDO2 / WebAuthn (`aurora-fido`)**: opt in with `sudo aurora-fido enable`.
   - **OpenSSH `ecdsa-sk` (`aurora-sep-sk`)**: `sudo usermod -aG sep-key <USER>` (see `/usr/share/doc/aurora-sep-sk-*/ssh-sk.md`).
   - **LUKS2 disk unlock (`aurora-sep-luks`)**: enroll per volume with `aurora-sep-cryptenroll` / `aurora-sep-fde` (see `/usr/share/doc/aurora-sep-luks-*/luks-sep.md`).
   - **Safety**: read `/usr/share/doc/aurora-sep-1/XART-SAFETY.md` before running `sudo aurora-xart reset-touchid`.

### Apple Neural Engine / ANE (`@aurora-ane`)

`aurora-universal.config` enables `CONFIG_DRM_ACCEL=y` and
`CONFIG_DRM_ACCEL_ANE=m` (`/dev/accel/accel*`).

```sh
sudo emerge -av @aurora-ane
```

Installs:
- `dev-util/omarchy-ane-tools`: ANE userspace tools plus udev rule (`70-aurora-accel.rules`) and `accel` group (`aurora-accel.conf`) for `/dev/accel/accel*`.
- `dev-util/mil-hwx-compiler`: open MIL-to-ANE HWX/ANEC compiler with an isolated GNUstep/libobjc2 runtime.

Apply group permissions immediately (or reboot):

```sh
sudo systemd-sysusers aurora-accel.conf
sudo usermod -aG accel <USER>
sudo udevadm control --reload-rules
sudo udevadm trigger --subsystem-match=accel --action=add
```

For GPU LLM inference (e.g. `llama.cpp`), `media-libs/mesa-aurora` provides Vulkan 1.4 (`ggml-vulkan`).

### Thunderbolt / USB4 & HDMI Docks

- **Authorization**: install `sys-apps/bolt` (with `sys-apps/bolt **` in `package.accept_keywords`). `bolt.service` is a **static** unit activated automatically by udev/D-Bus — do not run `systemctl enable bolt.service`.
- **Dynamic ACIO behavior**: on Apple Silicon (`drivers/thunderbolt/apple.c`), the ACIO block stays powered off with no USB4 domain until a real Thunderbolt 3/4/5 or USB4 device is plugged in. `boltctl domains` being empty with nothing (or only a USB-C DP Alt Mode hub) connected is normal.
- **External displays**: ensure `sys-apps/aurora-boot` is installed and `sudo dracut --force` has been run so `98aurora-early-kms` brings up the Type-C / DCP display chain in the initrd.

### Audio & speaker protection (`speakerguardd-v2`)

Running built-in speakers unprotected can physically damage them.
`speakerguardd v2` is the only speaker stack (`speakersafetyd`, `speakersafetyd-aurora-profiles` and `speakerguardd` 0.1 are retired upstream; `media-libs/aurora-audio` installs no Asahi speaker graph and pulls this stack in):

- **`media-sound/speakerguardd-v2` + `media-sound/aurora-speaker-upgrade`**: in-graph LV2 speaker protection (`speakerguardd 1.0`). `aurora-speaker-upgrade` pulls in `app-arch/lzfse` and `speakerguardd-v2`, fetches your Mac's Apple audio tuning bundle from the pinned macOS restore image, extracts calibration, runs the silent self-check, and switches the speakers over. Apply the Aurora PipeWire patches first, then:
  ```sh
  sudo emerge -av media-sound/aurora-speaker-upgrade
  sudo aurora-speaker-upgrade --check   # dry run: fetch, compile & self-check
  sudo aurora-speaker-upgrade           # switch speakers if self-check passes
  ```
  (Or enable `aurora-speaker-upgrade.service` for boot-time migration, and `speakerguardd-v2.{service,seat.path,mic.service,sleep.service}` + user `speakerguardd-v2-{graph,session}.service`.)
- **Legacy `sys-apps/speakersafetyd` is no longer used by any package here** and cannot be installed next to `speakerguardd-v2` (blocker). A Mac that v2 does not qualify keeps its speakers at the kernel floor.

### Hardware & platform tools (`@aurora-tools`)

```sh
sudo emerge -av @aurora-tools
```

Includes:
- `sys-apps/aurora-bless` (`aurora-bless`, `aurora-nvram`, `aurora-btsync`, `aurora-wifisync`, `aurora-panel-nits` + `asahi-*` compat symlinks)
- `sys-apps/aurora-system-fixes` (udev rules, hwdb, libinput palm quirks, reboot watchdog, oomd compositor protection, brcmfmac powersave)
- `sys-apps/aurora-kbd-light` (ALS-driven keyboard backlight & display brightness)
- `media-video/aurora-camera-denoise` (PipeWire camera denoiser)
- `sys-apps/aurora-cec` (built-in HDMI-CEC via `media-libs/libv4l[utils]`)
- `sys-apps/aurora-diag` (hardware diagnostics)

Additional opt-in packages:
- `media-libs/aurora-flatpak-gl`: builds and installs `org.freedesktop.Platform.GL.aurora` (Freedesktop 25.08/26.08) so Flatpak apps get hardware OpenGL/Vulkan instead of `llvmpipe` on `linux-aurora 7.3+`. After emerging, run `sudo aurora-flatpak-gl build && sudo aurora-flatpak-gl enable` and log out/in.
- `net-wireless/omdrop-awdl`: AirDrop over firmware-native `awdl0` (installed disabled; enable `awdl0.service` and user `airdrop-receiver.service`).
- `x11-misc/aurora-nvidia-egpu`: Thunderbolt/USB4 NVIDIA eGPU helper.
- `sys-apps/aurora-m5-platform-config`: M5 deep-sleep lid policy.
- `sys-apps/aurora-neo-platform-config`: MacBook Neo (J700) NetworkManager and trackpad config.

### 4K userspace pages & x86 emulation (`@aurora-compat`)

```sh
sudo emerge -av @aurora-compat
sudo grub-mkconfig -o /boot/grub/grub.cfg
sudo reboot
```

- `sys-apps/aurora-userpages`: installs `/usr/bin/userpages` and `/etc/default/grub.d/50-aurora-user4k.cfg` (`user4k=on`). Run 4K-page apps on the 16K kernel with `userpages 4k COMMAND` (check with `userpages --status`).
- `app-emulation/fex-emu-aurora`: Aurora fork of FEX-Emu (blocks `app-emulation/FEX`). Run with `userpages 4k FEXBash` alongside a RootFS (e.g. `app-emulation/fex-rootfs-gentoo` from `::asahi`).

### Desktop, multimedia & system Portage patches

Install `sys-power/upower-aurora` and copy/symlink Aurora's user
patches into `/etc/portage/patches/`:

```sh
sudo emerge -av sys-power/upower-aurora
sudo bash /var/db/repos/gentoo-aurora/scripts/install-desktop-patches.sh
# Or select specific targets:
sudo bash /var/db/repos/gentoo-aurora/scripts/install-desktop-patches.sh media-video/pipewire media-video/ffmpeg
```

Included patch targets:
- `media-video/pipewire` (16 patches: speaker filter-graph volume/mute/latency, HDMI/DP ELD monitor naming, AirPlay RAOP)
- `x11-wm/mutter` (11 patches: VRR, HDR PQ, Thunderbolt eGPU hotplug)
- `kde-plasma/kwin` (4 patches: ambient white point, Mission Control key, DisplayLink dock crash fix)
- `gnome-base/gnome-settings-daemon` (3 patches)
- `gnome-extra/iio-sensor-proxy` (1 patch: ambient color temperature)
- `sys-power/power-profiles-daemon` (1 patch: non-ACPI `platform_profile` class)
- `media-video/ffmpeg` (3 patches: Apple ProRes V4L2 M2M hardware decode/encode)
- `media-plugins/gst-plugins-good` (3 patches: Apple ProRes V4L2 elements & capture format fix)
- `app-emulation/qemu` (3 patches: 64-bit guest mapping, AIO passthrough, `sigcontext.trapno` for x86_64 containers on 16K kernels)

Rebuild any affected packages (`emerge -1av ...`) after installing the
patches.

---

## Status & remaining gaps

All ebuilds in this overlay are dependency-checked against a Gentoo
`arm64` systemd stage3 VDB (`emerge -p` RC=0).

Intentionally not ported:
- `mesa-aurora-fex-guest`, `aurora-steam-native`, `aurora-proton` (require an x86_64/i686 cross-compiled multilib Mesa guest layer).
- `update-aura` (Arch `bootchain_arch.py` / mkinitcpio / Limine specific; Gentoo uses `update-m1n1` via `sys-boot/aura`'s symlink).
- `opencl-rusticl-aurora` / `vulkan-lavapipe-aurora` (enable the corresponding USE flags on `media-libs/mesa-aurora` directly on Gentoo).

---

## Maintaining the pins

Pins follow `aurora-silicon/alarm-aurora` via a scheduled workflow that opens a
`chore/upstream-sync` PR. CI fetches/unpacks the changed ebuilds and applies their
patches, flags stale copied payload files, and blocks a PR that would move only part of
the boot-chain train (kernel, aura, U-Boot, aurora-bless, Mesa). See
[docs/upstream-sync.md](docs/upstream-sync.md) for how to handle each report.
