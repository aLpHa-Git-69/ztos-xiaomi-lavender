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

- **CI Run #4 (`51950471157`)**: Succeeded in **10m44s**! Built the full `ztos-lavender-rootfs.img.zst` (1.43 GiB sparse ext4, `7.2.15-sdm660`, `ztos-ial check` = `ok`) and published `v0.2.3-lavender-1`. Caught Ubuntu 24.04 `mkbootimg` missing `gki` module (`ModuleNotFoundError`).
- **CI Run #5 (`51951895612`, `boot_only=true`)**: Added zero-dependency `scripts/mkbootimg_v0.py` and succeeded in **1m57s**, publishing `ztos-lavender-boot-{tianma,shenchao,boe}.img` + `SHA256SUMS-boot.txt` to `v0.2.3-lavender-1`.

### Phase 3 — First Boot & Live Diagnostics (`v0.2.3-lavender-1`)
- **Flashing fix**: Lavender's ABL requires `fastboot erase dtbo` and `vbmeta` with `VERIFICATION_DISABLED` (`flags=2`); `fastboot boot` is unsupported on lavender ABL (`Load Error`), whereas `fastboot flash boot` + `fastboot reboot` boots cleanly!
- **Boot #1 Result**: **Booted to ztMETRO on Adreno 512 (`FD512`, OpenGL ES 3.1 Mesa 26.3.3, 1080×2340 @ 60Hz)!**
  - Confirmed physical panel from `/proc/cmdline`: **`shenchao`** (`qcom,mdss_dsi_nt36672a_shenchao_fhdplus_video`).
  - Live over USB NCM SSH (`fe80::5a:42ff:fe00:1%eth0`).
  - Hardware probed: GPU (`FD512`), touchscreen (`nt36672a-ts`), keys, haptics (`spmi_haptics`), backlight (`pm660l`), battery (`qcom-battery`), charger (`pm660-charger`), Bluetooth (`hci0` QCA firmware loaded), ADSP/CDSP, Venus video codecs, IIO sensors (`qcom-smgr-{accel,gyro,mag,prox}`), audio card (`Xiaomi Redmi Note 7` earpiece/3.5mm/mic).
- **Issues identified in Boot #1 & fixed for `v0.2.3-lavender-2`**:
  1. `Display1` / `Haptics1` / `Power1` manifest bindings (`node = "/sys/class/backlight/backlight"`, `device = "spmi_haptics"`, `current_sign = -1`).
  2. Wi-Fi (`wlan0`) offline -> compile & enable `linux-msm` `qrtr`, `rmtfs`, `tqftpserv`, `pd-mapper`.
  3. Bluetooth daemon missing -> install & enable `bluez` + `bluez-utils`.
  4. `sudo` rejected `toor` due to RTC behind CI build date (`password changed in future`) -> `chage -d 1 zerone`.
  5. `zboot-firstboot` `resize2fs` failed (`clean with errors` ext4 bitmap checksum) -> `-O ^orphan_file` + `e2fsck -fy` before `img2simg`.
  6. `zboot-usb-gadget` hardcoded `usb0` -> match MAC `02:5a:42:00:00:01` across `usb*` and mark `usb*` unmanaged in NetworkManager.
  7. Default `flash.sh` panel switched to `shenchao` + `fastboot erase dtbo`.
- **Known Upstream Mainline Limits (`linux-postmarketos-qcom-sdm660`)**: Camera, cellular/calls/SMS/GPS, bottom loudspeaker amp (3.5mm headphones + earpiece + mic supported), Waydroid binder (ATL supported).

### Phase 4 — `v0.2.3-lavender-2` Live Verification & Hotfixes (Complete)
- **CI Run #8 (`51961560309`)**: Succeeded cleanly and published `v0.2.3-lavender-2` (with 4× retry `gh release upload`).
- **Flashed (`shenchao` DTB + `rootfs.img`) & Booted cleanly**:
  - Storage: `/dev/mmcblk1p66` expanded cleanly to **22 GiB** (17 GiB free).
  - `sudo`: fixed (`chage -d 1 zerone` resolved PAM future-password rejection).
  - Brightness (`Display1`): `/sys/class/backlight/backlight` (`MaxLevel = 4095`).
  - Haptics (`Haptics1`): `/dev/input/event4` (`spmi_haptics`).
  - Wi-Fi (`wlan0`): came up via `rmtfs` + `tqftpserv` + `pd-mapper`!
- **Two live issues diagnosed via `dmesg` & fixed**:
  1. **Wi-Fi dying after ~20 min**: `4080000.remoteproc: fatal error received: dog_hb.c:266:Task starvation: diag` -> compiled & enabled `linux-msm/diag` (`diag-router.service`) to drain modem diag channels + disabled NM Wi-Fi powersave (`wifi.powersave=2`) & scan MAC randomization (`wifi.scan-rand-mac-address=no`).
  2. **Bluetooth `No default controller available`**: WCN3990 `hci0` boots without a public BD_ADDR -> added `lavender-bt-mac.service` (`btmgmt --index 0 public-addr <deterministic-mac>`), verified live (`Powered: yes`).
  3. **`zboot-firstboot` harmless error**: postmarketOS initramfs already resizes `pmOS_root` to 100% of `userdata`, so `/etc/zboot-firstboot` is no longer armed.

### Phase 5 — Settings, Services, Bluetooth & Haptics Polish (Complete)
- **Device & Services (`ztoscoru`)**: Replaced Galaxy S9 `/etc/ztoscoru/components` (`zrn-led`, `zrn-haptic`, `zrn-hotplug`, `ztoscirrusaudio`, `ztoscsf-*`, Samsung `cbd` modem) with `xiaomi-lavender`'s real mainline drivers (`msm`, `panel_novatek_nt36672a`, `novatek_nvt_ts`, `qcom_spmi_haptics`, `qcom_wled`, `ath10k_snoc`, `hci_uart`, `qcom_smgr`, `snd_soc_msm8916_digital`) and Qualcomm/ztOS daemons; masked Samsung's `ztoscorenetworking-modem.service`. All 17 lavender components show `running`.
- **Device Info (`ztsettings.c`)**: Replaced hardcoded Galaxy S9 strings (`Exynos 9810`, `Mali-G72 MP18`, `Super AMOLED 1440x2960`, `UFS 2.1`, `M3 Cheetah`, `Cortex-A55`) with Qualcomm Snapdragon 660 / Kryo 260 / Adreno 512 / IPS LCD 1080×2340 / eMMC 5.1 / OpenGL ES 3.1.
- **Bluetooth (`ztsettings.c` + `lavender-bt-agent`)**: Fixed BlueZ 5.88 double `Paired:` / `Connected:` (`BREDR.Connected`) parsing bug that made connected devices display as disconnected; enabled `Pairable: yes` in `lavender-bt-mac` and added `lavender-bt-agent.service` (`DisplayYesNo` D-Bus agent) for phone-to-phone SSP pairing.
- **Haptics (`zrnvibe.h` + `ztmetro.c`)**: Added `spmi_haptics` matching in `zrnvibe.h` and tuned `HAPS[]` pulse durations/levels (28–90 ms at 78–100%) for lavender's ERM motor (`HAP_TYPE_ERM`).
- **Camera**: Confirmed `/dev/video*` has only Venus enc/dec; lavender camera sensors/CAMSS have no mainline Linux driver yet (`sdm660-mainline/linux`).
