# Aurora desktop patches for `::gentoo`

Instead of forking large desktop packages (`pipewire`, `mutter`, `kwin`,
`gnome-settings-daemon`, `iio-sensor-proxy`) that track upstream rapidly in
`::gentoo`, these patches are shipped in Portage `/etc/portage/patches/`
layout. `sys-power/upower-aurora` is a full ebuild in this overlay because
upstream carries its changes on a dedicated git branch.

## Included patch sets (synced from `alarm-aurora`)

| Gentoo atom | Patches | Purpose |
|---|---:|---|
| `media-video/pipewire` | 17 | Filter-graph latency/volume fixes, ALSA suspend/ELD fixes, RAOP AirPlay stability, async slot parity on driver change |
| `x11-wm/mutter` | 11 | Built-in panel VRR, PQ reference white, CIE-1931 backlight curve, touchpad scroll speed, multi-GPU hotplug |
| `kde-plasma/kwin` | 4 | Night Light ambient white point, Mission Control overview key, frame callback fix |
| `gnome-base/gnome-settings-daemon` | 3 | Ambient white point, logarithmic ambient brightness curve |
| `gnome-extra/iio-sensor-proxy` | 1 | Report ambient colour temperature over D-Bus |
| `sys-power/power-profiles-daemon` | 2 | Platform-profile class interface without ACPI, allow low-power without performance |
| `media-video/ffmpeg` | 7 | V4L2 mem2mem ProRes decoder/encoder (+ colour tags), V4L2 stride/format fixes, late H.264/HEVC global headers, V4L2 early EOF, HEVC V4L2 colour tags |
| `media-plugins/gst-plugins-good` | 3 | V4L2 ProRes decoder/encoder, supported capture-format switch, DTS offset / min-pts with B-frames |
| `app-emulation/qemu` | 3 | linux-user: 64-bit guest mappings inside the guest, Linux AIO passthrough, real trap number in i386 sigcontext |
| `x11-drivers/nvidia-drivers-620.85.02` | 2 | NVIDIA open kernel modules on Apple Silicon: 16K-page host / non-posted BAR `ioremap_np`, nvidia-drm mode-config mutex deadlock on master drop (eGPU) |

## Install

Use the helper script to copy or symlink the patch sets you need into
`/etc/portage/patches/`:

```sh
# Install all desktop patch sets (symlinks into this repo)
sudo ./scripts/install-desktop-patches.sh --symlink

# Or install only what matches your desktop (e.g. PipeWire + KDE)
sudo ./scripts/install-desktop-patches.sh media-video/pipewire kde-plasma/kwin
```

Then rebuild the affected packages (`emerge -1av media-video/pipewire ...`).
Note: Portage applies `/etc/portage/patches/<cat>/<pkg>/` to every version of
`<pkg>`. If a future `::gentoo` bump merges one of these patches upstream,
drop the superseded `.patch` file or scope the directory to a specific
`category/package-version`.

### NVIDIA (eGPU)

`alarm-aurora` ships these as `nvidia-open-aurora-dkms`. Gentoo's
`x11-drivers/nvidia-drivers` already builds the open modules from
`NVIDIA-kernel-module-source`, so the two Aurora patches are applied to that
build instead of shipping a second DKMS package. They are version-scoped
(`nvidia-drivers-620.85.02`, the version alarm-aurora pins) because they touch
the core module sources, and are rewritten to the `kernel-module-source/`
directory `nvidia-drivers` unpacks into (the upstream patches use the plain
repository layout). Both apply to Gentoo's tarball exactly as the originals do
to the `620.85.02` repository tree. After a `nvidia-drivers` bump, regenerate
them from `alarm-aurora/packages/nvidia-open-aurora-dkms` and rename the
directory. alarm-aurora's package depends on `x11-misc/aurora-nvidia-egpu`.
