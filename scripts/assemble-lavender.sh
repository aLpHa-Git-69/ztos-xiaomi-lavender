#!/usr/bin/env bash
# Assemble flashable ztOS images for Xiaomi Redmi Note 7 (xiaomi-lavender)
# from a built ztOS aarch64 GSI tarball and extracted postmarketOS kernel/firmware/initramfs.
set -euo pipefail

GSI_TAR="${GSI_TAR:?GSI_TAR must point to ztos-gsi-*-aarch64.tar.zst}"
PMOS_DIR="${PMOS_DIR:?PMOS_DIR must point to extracted pmaports lavender artifacts}"
REPO_DIR="${REPO_DIR:-$(cd "$(dirname "$0")/.." && pwd)}"
OUT_DIR="${OUT_DIR:-$REPO_DIR/out}"
WORK_DIR="${WORK_DIR:-$REPO_DIR/work}"
ZTOS_USER="${ZTOS_USER:-zerone}"
ZTOS_PASS="${ZTOS_PASS:-toor}"
SSH_PUBKEY="${SSH_PUBKEY:-}"

ROOT="$WORK_DIR/root"
DEV_DIR="$REPO_DIR/device/xiaomi-lavender"

cleanup() {
    set +e
    if [ -d "$ROOT" ]; then
        umount -l "$ROOT/tmp" 2>/dev/null || true
        umount -l "$ROOT/sys" 2>/dev/null || true
        umount -l "$ROOT/proc" 2>/dev/null || true
        umount -lR "$ROOT/dev" 2>/dev/null || true
        umount -l "$ROOT" 2>/dev/null || true
    fi
}
trap cleanup EXIT

echo "=== [1/7] Unpacking ztOS GSI ($GSI_TAR) ==="
rm -rf "$ROOT" "$OUT_DIR"
mkdir -p "$ROOT" "$OUT_DIR"
tar --zstd --numeric-owner -xpf "$GSI_TAR" -C "$ROOT"

echo "=== [2/7] Installing SDM660 mainline kernel modules, firmware, and ALSA UCM ==="
mkdir -p "$ROOT/usr/lib/modules" "$ROOT/usr/lib/firmware" "$ROOT/boot"

if [ -d "$PMOS_DIR/usr/lib/modules" ]; then
    cp -a --no-preserve=ownership "$PMOS_DIR/usr/lib/modules/." "$ROOT/usr/lib/modules/"
elif [ -d "$PMOS_DIR/lib/modules" ]; then
    cp -a --no-preserve=ownership "$PMOS_DIR/lib/modules/." "$ROOT/usr/lib/modules/"
else
    echo "ERROR: no kernel modules found in $PMOS_DIR" >&2
    exit 1
fi

KVER="$(basename "$(ls -d "$ROOT/usr/lib/modules/"* | head -n1)")"
echo "Detected kernel version: $KVER"

for fw_src in "$PMOS_DIR/usr/lib/firmware" "$PMOS_DIR/lib/firmware"; do
    if [ -d "$fw_src" ]; then
        cp -a --no-preserve=ownership "$fw_src/." "$ROOT/usr/lib/firmware/"
    fi
done

# Expose postmarketOS-scoped firmware blobs (notably a512_zap.mbn) directly at /usr/lib/firmware
# so early msm/adreno probe succeeds even before msm-firmware-loader.service finishes.
if [ -d "$ROOT/usr/lib/firmware/postmarketos" ]; then
    for blob in "$ROOT/usr/lib/firmware/postmarketos/"*; do
        [ -e "$blob" ] || continue
        base="$(basename "$blob")"
        if [ ! -e "$ROOT/usr/lib/firmware/$base" ]; then
            ln -s "postmarketos/$base" "$ROOT/usr/lib/firmware/$base"
        fi
    done
fi

if [ -d "$PMOS_DIR/usr/share/alsa/ucm2" ]; then
    mkdir -p "$ROOT/usr/share/alsa/ucm2"
    cp -a --no-preserve=ownership "$PMOS_DIR/usr/share/alsa/ucm2/." "$ROOT/usr/share/alsa/ucm2/"
fi

for sbin_script in msm-firmware-loader.sh msm-firmware-loader-unpack.sh; do
    if [ -f "$PMOS_DIR/usr/sbin/$sbin_script" ]; then
        install -Dm755 "$PMOS_DIR/usr/sbin/$sbin_script" "$ROOT/usr/sbin/$sbin_script"
    fi
done

if [ -f "$PMOS_DIR/kernel.config" ]; then
    install -Dm644 "$PMOS_DIR/kernel.config" "$ROOT/boot/config-$KVER"
fi

echo "=== [3/7] Installing xiaomi-lavender ztOSIAL device layer & overlay ==="
mkdir -p "$ROOT/vendor/ztos"
install -Dm644 "$DEV_DIR/vendor/ztos/manifest.toml" "$ROOT/vendor/ztos/manifest.toml"

cp -a --no-preserve=ownership "$DEV_DIR/overlay/." "$ROOT/"
chmod 755 "$ROOT/usr/local/sbin/zboot-usb-gadget"
chmod 755 "$ROOT/usr/local/sbin/lavender-bt-mac"
chmod 755 "$ROOT/usr/local/sbin/lavender-bt-agent"
chmod 755 "$ROOT/etc/profile.d/sdm660-adreno-quirks.sh"
install -Dm755 "$REPO_DIR/scripts/patch-ztmetro-lavender.py" "$ROOT/tmp/patch-ztmetro-lavender.py"
# Note: postmarketOS initramfs already resizes pmOS_root to fill userdata on first boot,
# so we do not arm /etc/zboot-firstboot (which tries to shrink by 1 MiB).

echo "=== [3b/7] Fetching Qualcomm remoteproc userspace sources (qrtr, rmtfs, tqftpserv, pd-mapper, diag) ==="
QCOM_SRC="$WORK_DIR/qcom-src"
rm -rf "$QCOM_SRC"
mkdir -p "$QCOM_SRC"
for repo in qrtr rmtfs tqftpserv pd-mapper diag; do
    git clone --depth 1 "https://github.com/linux-msm/${repo}.git" "$QCOM_SRC/$repo"
done

echo "=== [4/7] Configuring rootfs & building Qualcomm daemons inside native ARM64 chroot ==="
mount --bind "$ROOT" "$ROOT"
mount --rbind /dev "$ROOT/dev"
mount --make-rslave "$ROOT/dev"
mount -t proc proc "$ROOT/proc"
mount -t sysfs sysfs "$ROOT/sys"
mount -t tmpfs tmpfs "$ROOT/tmp"

cp -a "$QCOM_SRC" "$ROOT/tmp/qcom-src"
rm -f "$ROOT/etc/resolv.conf"
cp -L /etc/resolv.conf "$ROOT/etc/resolv.conf"

chroot "$ROOT" /usr/bin/env -i \
    PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    HOME=/root LANG=C.UTF-8 \
    ZTOS_USER="$ZTOS_USER" ZTOS_PASS="$ZTOS_PASS" KVER="$KVER" SSH_PUBKEY="$SSH_PUBKEY" \
    /bin/bash -eu <<'CHROOT_EOF'
echo "ztos-lavender" > /etc/hostname

echo "--- Installing BlueZ, python-dbus, and build tools (meson, ninja) ---"
pacman --disable-sandbox --noconfirm -Sy --needed bluez bluez-utils python-dbus meson ninja

echo "--- Building & installing linux-msm qrtr ---"
cd /tmp/qcom-src/qrtr
meson setup build --prefix=/usr --libdir=lib --buildtype=release
ninja -C build
ninja -C build install
ldconfig

echo "--- Building & installing linux-msm rmtfs ---"
cd /tmp/qcom-src/rmtfs
touch qmi_rmtfs.c qmi_rmtfs.h 2>/dev/null || true
make -j"$(nproc)" prefix=/usr
make prefix=/usr install
sed -i '/^\[Unit\]/a After=msm-firmware-loader.service qrtr-ns.service' /usr/lib/systemd/system/rmtfs.service

echo "--- Building & installing linux-msm tqftpserv ---"
cd /tmp/qcom-src/tqftpserv
meson setup build --prefix=/usr --libdir=lib --buildtype=release
ninja -C build
ninja -C build install

echo "--- Building & installing linux-msm pd-mapper ---"
cd /tmp/qcom-src/pd-mapper
touch servreg_loc.c servreg_loc.h 2>/dev/null || true
make -j"$(nproc)" prefix=/usr
make prefix=/usr install

echo "--- Building & installing linux-msm diag-router ---"
cd /tmp/qcom-src/diag
make -j"$(nproc)" diag-router
install -Dm755 diag-router /usr/bin/diag-router
ldconfig

echo "--- Patching and rebuilding ztmetro/ztsettings for xiaomi-lavender ---"
if [ -d /usr/src/ztmetro ] && [ -f /tmp/patch-ztmetro-lavender.py ]; then
    python3 /tmp/patch-ztmetro-lavender.py /usr/src/ztmetro
    make -C /usr/src/ztmetro -j"$(nproc)" ztmetro settings/ztsettings
    install -Dm755 /usr/src/ztmetro/ztmetro /usr/local/bin/ztmetro
    install -Dm755 /usr/src/ztmetro/settings/ztsettings /usr/local/bin/ztsettings
    rm -f /tmp/patch-ztmetro-lavender.py
fi

rm -rf /tmp/qcom-src
pacman --disable-sandbox --noconfirm -Scc >/dev/null 2>&1 || true

if [ "$ZTOS_USER" != "alarm" ] && id alarm >/dev/null 2>&1; then
    userdel -r alarm >/dev/null 2>&1 || userdel alarm >/dev/null 2>&1 || true
fi
if ! id "$ZTOS_USER" >/dev/null 2>&1; then
    useradd -m -u 1000 -G wheel,video,audio,input -s /bin/bash "$ZTOS_USER"
fi
printf '%s:%s\n' "$ZTOS_USER" "$ZTOS_PASS" | chpasswd
# Set shadow last-change day to 1 (1970-01-02) so sudo/PAM never reject passwords
# if the phone's RTC boots behind the CI build date before NTP syncs.
chage -d 1 "$ZTOS_USER"
passwd -l root >/dev/null 2>&1 || true

install -Dm440 /dev/stdin /etc/sudoers.d/10-wheel <<'SUDO'
%wheel ALL=(ALL:ALL) ALL
SUDO

install -d /etc/ztos
cat > /etc/ztos/user.conf <<USERCONF
ZTOS_USER=$ZTOS_USER
ZTOS_UID=$(id -u "$ZTOS_USER")
ZTOS_GID=$(id -g "$ZTOS_USER")
ZTOS_HOME=$(getent passwd "$ZTOS_USER" | cut -d: -f6)
USERCONF

if [ -x /usr/local/sbin/ztos-user-dropins ]; then
    /usr/local/sbin/ztos-user-dropins
fi

if [ -f /etc/ztos/session.env ]; then
    sed -i '/ZTMETRO_SCALE/d' /etc/ztos/session.env
fi

if [ -n "$SSH_PUBKEY" ]; then
    USER_HOME="$(getent passwd "$ZTOS_USER" | cut -d: -f6)"
    install -d -m 700 -o "$ZTOS_USER" -g "$ZTOS_USER" "$USER_HOME/.ssh"
    printf '%s\n' "$SSH_PUBKEY" > "$USER_HOME/.ssh/authorized_keys"
    chown "$ZTOS_USER:$ZTOS_USER" "$USER_HOME/.ssh/authorized_keys"
    chmod 600 "$USER_HOME/.ssh/authorized_keys"
fi

depmod -a "$KVER"

for u in greetd NetworkManager systemd-networkd sshd bluetooth \
         rmtfs tqftpserv pd-mapper diag-router lavender-bt-mac lavender-bt-agent \
         zboot-usb-gadget zrnperfd ztos-iald \
         msm-firmware-loader msm-firmware-loader-unpack serial-getty@ttyGS0; do
    systemctl enable "$u" >/dev/null 2>&1 || echo "note: could not enable $u"
done
systemctl mask ztoscorenetworking-modem.service >/dev/null 2>&1 || true
systemctl disable ztos-update-check.timer ztos-update-check.service >/dev/null 2>&1 || true
systemctl enable ModemManager >/dev/null 2>&1 || true

# Verify ztOSIAL manifest contract
if [ -x /usr/bin/ztos-ial ]; then
    echo "--- Running ztos-ial check --root / ---"
    /usr/bin/ztos-ial check --root /
else
    echo "WARNING: /usr/bin/ztos-ial not found in GSI"
fi
CHROOT_EOF

rm -f "$ROOT/etc/resolv.conf"
ln -sf /run/systemd/resolve/stub-resolv.conf "$ROOT/etc/resolv.conf"

cleanup
set -euo pipefail
trap - EXIT

echo "=== [5/7] Building clean sparse ext4 rootfs image (LABEL=pmOS_root) ==="
USED_BYTES="$(du -sb "$ROOT" | awk '{print $1}')"
SIZE_MB="$(( USED_BYTES / 1048576 * 13 / 10 + 512 ))"
echo "Rootfs directory size: $((USED_BYTES / 1048576)) MiB -> creating ${SIZE_MB} MiB ext4 image"

MKE2FS="/usr/sbin/mke2fs"
[ -x "$MKE2FS" ] || MKE2FS="/sbin/mke2fs"
[ -x "$MKE2FS" ] || MKE2FS="mke2fs"

"$MKE2FS" -q -t ext4 -L pmOS_root -m 1 -O ^orphan_file -d "$ROOT" -E root_owner=0:0 "$WORK_DIR/rootfs.raw.img" "${SIZE_MB}M"
rm -rf "$ROOT"

echo "Checking & fixing ext4 metadata so first-boot online resize2fs succeeds cleanly..."
e2fsck -fy "$WORK_DIR/rootfs.raw.img" || true
e2fsck -fn "$WORK_DIR/rootfs.raw.img"

echo "Converting ext4 image to Android sparse format..."
img2simg "$WORK_DIR/rootfs.raw.img" "$WORK_DIR/rootfs.sparse.img"
rm -f "$WORK_DIR/rootfs.raw.img"

echo "Compressing sparse rootfs with zstd..."
zstd -T0 -15 "$WORK_DIR/rootfs.sparse.img" -o "$OUT_DIR/ztos-lavender-rootfs.img.zst"
rm -f "$WORK_DIR/rootfs.sparse.img"

echo "=== [6/7] Building panel-specific Android boot images ==="
VMLINUZ="$PMOS_DIR/boot/vmlinuz"
CMDLINE="msm.prefer_mdp5=false"

build_bootimg() {
    local panel="$1"
    local initramfs="$2"
    local dtb="$PMOS_DIR/boot/dtbs/qcom/sdm660-xiaomi-lavender-${panel}.dtb"
    local glued="$WORK_DIR/vmlinuz-${panel}.dtb"
    local out_img="$OUT_DIR/ztos-lavender-boot-${panel}.img"

    if [ ! -f "$dtb" ]; then
        echo "ERROR: missing DTB $dtb" >&2
        exit 1
    fi
    if [ ! -f "$initramfs" ]; then
        echo "ERROR: missing initramfs $initramfs" >&2
        exit 1
    fi

    cat "$VMLINUZ" "$dtb" > "$glued"
    python3 "$REPO_DIR/scripts/mkbootimg_v0.py" \
        --kernel "$glued" \
        --ramdisk "$initramfs" \
        --base 0x00000000 \
        --kernel_offset 0x00008000 \
        --ramdisk_offset 0x01000000 \
        --second_offset 0x00f00000 \
        --tags_offset 0x00000100 \
        --pagesize 4096 \
        --header_version 0 \
        --cmdline "$CMDLINE" \
        -o "$out_img"
    rm -f "$glued"
    ls -lh "$out_img"
}

build_bootimg tianma   "$PMOS_DIR/initramfs-nt36672a"
build_bootimg shenchao "$PMOS_DIR/initramfs-nt36672a"
build_bootimg boe      "$PMOS_DIR/initramfs-boe"

echo "=== [7/7] Generating disabled vbmeta, flash.sh, build.json, and checksums ==="
python3 - "$OUT_DIR/vbmeta-disabled.img" <<'PY'
import struct, sys
buf = bytearray(4096)
buf[0:4] = b"AVB0"
struct.pack_into(">II", buf, 4, 1, 0)       # avb version 1.0
struct.pack_into(">I", buf, 120, 2)         # VERIFICATION_DISABLED
tag = b"avbtool 1.1.0"
buf[128:128+len(tag)] = tag
with open(sys.argv[1], "wb") as f:
    f.write(buf)
PY

cat > "$OUT_DIR/flash.sh" <<'FLASH_EOF'
#!/bin/sh
# Flash ztOS to Xiaomi Redmi Note 7 (xiaomi-lavender) via fastboot.
# Usage: ./flash.sh [shenchao|tianma|boe]
set -eu
cd "$(dirname "$0")"
PANEL="${1:-shenchao}"
BOOT_IMG="ztos-lavender-boot-${PANEL}.img"
[ -f "$BOOT_IMG" ] || { echo "Missing $BOOT_IMG (valid panels: shenchao, tianma, boe)" >&2; exit 1; }

if [ ! -f rootfs.img ]; then
    echo "Decompressing ztos-lavender-rootfs.img.zst -> rootfs.img ..."
    zstd -d ztos-lavender-rootfs.img.zst -o rootfs.img
fi

echo "Erasing dtbo and flashing vbmeta (disabled), boot ($PANEL), and userdata..."
fastboot erase dtbo
fastboot flash vbmeta vbmeta-disabled.img
fastboot flash boot "$BOOT_IMG"
fastboot flash userdata rootfs.img
fastboot reboot
FLASH_EOF
chmod 755 "$OUT_DIR/flash.sh"

cat > "$OUT_DIR/build.json" <<JSON_EOF
{
  "codename": "xiaomi-lavender",
  "name": "Xiaomi Redmi Note 7",
  "soc": "sdm660",
  "kernel_version": "$KVER",
  "gsi": "$(basename "$GSI_TAR")",
  "built_utc": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "user": "$ZTOS_USER",
  "panels": ["shenchao", "tianma", "boe"]
}
JSON_EOF

(cd "$OUT_DIR" && sha256sum ztos-lavender-* vbmeta-disabled.img flash.sh build.json > SHA256SUMS.txt)
ls -lh "$OUT_DIR"
echo "Done! All xiaomi-lavender ztOS images are in $OUT_DIR"
