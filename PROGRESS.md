# ztOS Bring-Up Progress — Xiaomi Redmi Note 7 (`xiaomi-lavender`)

## Hardware Profile
- **Codename**: `xiaomi-lavender` (Xiaomi Redmi Note 7, 2019)
- **SoC / GPU**: Qualcomm SDM660 / Adreno 512 (`freedreno`, `DRM_MSM=m`)
- **Display**: `1080x2340` (`tianma` / `shenchao` Novatek NT36672A, or `boe` TD4320)
- **Memory / Storage**: 3 GB RAM / 32 GB eMMC (`userdata` rootfs)
- **Mainline Kernel**: `linux-postmarketos-qcom-sdm660` 7.2.15 (`sdm660-mainline/linux`)

## Bring-Up Log

### Phase 1 — Research & Compatibility Audit (Complete)
- Verified `xiaomi-lavender` is listed as an accelerated `freedreno` fastboot cross-port candidate in `Zerone-Laboratories/ztOS` (`docs/devices/cross-ports.json`).
- Audited `pmaports` `device-xiaomi-lavender` and `linux-postmarketos-qcom-sdm660` (`v7.2.15-sdm660`):
  - Hard ztOS GSI kernel contract (`CGROUPS`, `MEMCG`, `CPUSETS`, `NAMESPACES`, `PSI`, `DRM_MSM`) passes completely.
  - Soft features (`ZRAM`, `MEMFD_CREATE`, `VETH`, `BRIDGE`, `NF_TABLES`, `INPUT_FF_MEMLESS`, `USB_CONFIGFS_NCM/ECM/RNDIS/ACM`) are enabled.
  - `ANDROID_BINDER_IPC` / `ANDROID_BINDERFS` are absent -> set `binder = "none"` in `/vendor/ztos/manifest.toml`.
- Identified and addressed device quirks upfront:
  - Multi-variant panel DTBs (`tianma`, `shenchao`, `boe`) -> emit all 3 `boot.img` variants.
  - Adreno 512 Mesa blit bug -> set `FD_MESA_DEBUG=noblit` in `/etc/environment` and `/etc/profile.d/sdm660-adreno-quirks.sh`.
  - Adreno 512 ZAP firmware (`a512_zap.mbn`) -> symlink `/usr/lib/firmware/postmarketos/a512_zap.mbn` to `/usr/lib/firmware/a512_zap.mbn` and enable `msm-firmware-loader.service` before `systemd-udevd.service`.
  - USB gadget conflict guard -> unbind any leftover initramfs gadget before binding `zboot` (`172.16.42.1/24` NCM + `ttyGS0` ACM).

### Phase 2 — Device Layer & GitHub Actions Pipeline (In Progress)
- Created `device/xiaomi-lavender/` overlay, ztOSIAL manifest, assembly script (`scripts/assemble-lavender.sh`), and native ARM64 workflow (`.github/workflows/build-ztos-lavender.yml`).
- **CI Run #1 (`51948373225`)**: Built the full ztOS aarch64 GSI natively in 2.7 min, failed only at `bsdtar` packing because leftover `/etc/pacman.d/gnupg/S.gpg-agent*` Unix domain sockets emitted a pax warning without a trailing newline right before `STAGE-OK`. Fixed by stripping stale Unix sockets before `bsdtar`.
- **CI Run #2 (`51948966449`)**: Native ARM64 ztOS GSI build succeeded cleanly! `pmbootstrap 3.13.1` rejected the redirected `gitlab.postmarketos.org` remote URL and expected `https://gitlab.nura.eco/nura/pmaports.git`. Updated clone URLs.
- **CI Run #3 (`51949596220`)**: GSI + `pmbootstrap install --no-image` (SDM660 7.2.15 kernel, firmware, NT36672A initramfs) succeeded in 28s! Bonus BOE initramfs step failed because `apk del` purged `deviceinfo` before `apk add` ran. Switched to atomic `apk add '!device-xiaomi-lavender-kernel-tianma' device-xiaomi-lavender-kernel-boe && mkinitfs` and triggered CI Run #4.

### Phase 3 — Flashing & First Boot (Pending)
- Pending build completion and connecting `lavender` over USB.
