# ztOS for Xiaomi Redmi Note 7 (`xiaomi-lavender`)

Reproducible device layer and GitHub Actions build pipeline to boot [Zerone-Laboratories/ztOS](https://github.com/Zerone-Laboratories/ztOS) (**ztMETRO** shell on Arch Linux ARM + **ztOSIAL**) on the **Xiaomi Redmi Note 7 (`lavender`, Qualcomm SDM660)**.

## Architecture
- **Userspace / GSI**: Built natively on ARM64 (`ubuntu-24.04-arm`) from `Zerone-Laboratories/ztOS` (`installer/ztos build --target gsi --arch aarch64`).
- **Kernel & Firmware**: postmarketOS mainline `linux-postmarketos-qcom-sdm660` (Linux 7.2.15, `sdm660-mainline/linux`), `firmware-xiaomi-lavender`, `firmware-qcom-adreno-a530`, `soc-qcom-sdm660`, `alsa-ucm-conf-qcom-sdm660`, and `msm-firmware-loader`.
- **Initramfs**: postmarketOS `mkinitfs` (reused as in `ztconflo`), mounting `LABEL=pmOS_root` on `userdata`.
- **Boot Images**: Three panel-specific Android `boot.img` outputs (`tianma`, `shenchao`, `boe`) with the matching DTB appended (`append_dtb = true`) and `cmdline="msm.prefer_mdp5=false"`.
- **Default Credentials**: `zerone` / `toor` (sudo enabled; USB NCM SSH at `172.16.42.1` + ACM serial on `ttyGS0`).

## Flashing (Fastboot)
> **Warning**: Flashing `userdata` erases all existing user data on the phone.

```sh
# 1. Decompress the sparse rootfs image
zstd -d ztos-lavender-rootfs.img.zst -o rootfs.img

# 2. Flash disabled vbmeta (if not already disabled), boot (pick your panel), and userdata
fastboot flash --disable-verity --disable-verification vbmeta vbmeta-disabled.img
fastboot flash boot ztos-lavender-boot-tianma.img   # or shenchao / boe
fastboot flash userdata rootfs.img
fastboot reboot
```

See [PROGRESS.md](PROGRESS.md) for the full bring-up log and test results.
