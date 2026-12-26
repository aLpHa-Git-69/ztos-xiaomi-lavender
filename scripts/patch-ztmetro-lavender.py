#!/usr/bin/env python3
"""Patch ztMETRO / ztsettings / zrnvibe sources for Xiaomi Redmi Note 7 (xiaomi-lavender):
1. Fix BlueZ 5.88 double Paired:/Connected: lines in ztsettings.c BT_QUERY
   and use default DisplayYesNo agent for phone-to-phone Bluetooth pairing.
2. Replace hardcoded Galaxy S9 (Exynos 9810 / Mali-G72 / Super AMOLED / UFS 2.1)
   hardware strings in ztsettings.c with Xiaomi Redmi Note 7 (Snapdragon 660 / Adreno 512).
3. Support spmi_haptics (and generic FF_RUMBLE devices) in core/zrnvibe.h.
4. Tune HAPS[] pulse durations/levels in ztmetro.c for lavender's ERM vibration motor.
"""
import sys
from pathlib import Path

root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("/usr/src/ztmetro")


def patch_file(rel: str, replacements: list[tuple[str, str]]) -> None:
    p = root / rel
    txt = p.read_text()
    changed = 0
    for old, new in replacements:
        if new in txt:
            continue
        if old not in txt:
            print(f"WARNING: pattern not found in {rel}: {old[:70]!r}")
            continue
        txt = txt.replace(old, new, 1)
        changed += 1
    if changed:
        p.write_text(txt)
        print(f"Patched {rel} ({changed} changes)")
    else:
        print(f"No changes needed in {rel}")


patch_file("settings/ztsettings.c", [
    # 1. Fix BlueZ 5.88 double Paired:/Connected: lines (BREDR.Connected / BREDR.Paired)
    (
        '"echo \\"$mac|$name|$(echo \\"$i\\" | sed -n \'s/.*Paired: //p\')|$(echo \\"$i\\" | sed -n \'s/.*Connected: //p\')|"',
        '"echo \\"$mac|$name|$(echo \\"$i\\" | sed -n \'s/^\\tPaired: //p\' | head -n1)|$(echo \\"$i\\" | sed -n \'s/^\\tConnected: //p\' | head -n1)|"',
    ),
    # 1b. Pair using system DisplayYesNo agent (works with both headsets and Android/iOS phones)
    (
        '"bluetoothctl --agent NoInputNoOutput pair %s >/dev/null 2>&1 && "',
        '"bluetoothctl pairable on >/dev/null 2>&1; bluetoothctl pair %s >/dev/null 2>&1 && "',
    ),
    # 1c. Also ensure pairable on when toggling BT on
    (
        '"bluetoothctl power on >/dev/null 2>&1; bluetoothctl discoverable on >/dev/null 2>&1; "',
        '"bluetoothctl power on >/dev/null 2>&1; bluetoothctl pairable on >/dev/null 2>&1; bluetoothctl discoverable on >/dev/null 2>&1; "',
    ),
    # 2. Replace hardcoded Galaxy S9 hardware strings with Xiaomi Redmi Note 7 (SDM660)
    (
        'snprintf(detail, sizeof(detail), "Exynos 9810 (8 cores), %s", app.cpu_gov);',
        'snprintf(detail, sizeof(detail), "Snapdragon 660 (8 cores), %s", app.cpu_gov);',
    ),
    (
        'snprintf(detail, sizeof(detail), "Mali-G72 MP18 (%s), 60 FPS", app.gpu_gov);',
        'snprintf(detail, sizeof(detail), "Adreno 512 (%s), 60 FPS", app.gpu_gov);',
    ),
    (
        'double f0 = p0_f[0] ? atoi(p0_f) / 1000.0 : 1794.0;\n\tdouble f4 = p4_f[0] ? atoi(p4_f) / 1000.0 : 2704.0;',
        'double f0 = p0_f[0] ? atoi(p0_f) / 1000.0 : 1843.0;\n\tdouble f4 = p4_f[0] ? atoi(p4_f) / 1000.0 : 2208.0;',
    ),
    (
        'zmc_text(cr, "Samsung Exynos 9810 (10nm LPP)", FONT_SEMILIGHT, 20, MARGIN, y + 18, 0);',
        'zmc_text(cr, "Qualcomm Snapdragon 660 (14nm LPP)", FONT_SEMILIGHT, 20, MARGIN, y + 18, 0);',
    ),
    (
        'zmc_text(cr, "LITTLE Cluster (Cores 0-3, Cortex-A55)", FONT_REGULAR, 13, MARGIN, y, 0);\n\tchar c0_str[64];\n\tsnprintf(c0_str, sizeof(c0_str), "%.0f MHz (350 - 1794 MHz)", f0);',
        'zmc_text(cr, "LITTLE Cluster (Cores 0-3, Kryo 260 Silver)", FONT_REGULAR, 13, MARGIN, y, 0);\n\tchar c0_str[64];\n\tsnprintf(c0_str, sizeof(c0_str), "%.0f MHz (633 - 1843 MHz)", f0);',
    ),
    (
        'zmc_text(cr, "BIG Cluster (Cores 4-7, M3 Cheetah)", FONT_REGULAR, 13, MARGIN, y, 0);\n\tchar c4_str[64];\n\tsnprintf(c4_str, sizeof(c4_str), "%.0f MHz (400 - 2704 MHz)", f4);',
        'zmc_text(cr, "BIG Cluster (Cores 4-7, Kryo 260 Gold)", FONT_REGULAR, 13, MARGIN, y, 0);\n\tchar c4_str[64];\n\tsnprintf(c4_str, sizeof(c4_str), "%.0f MHz (1113 - 2208 MHz)", f4);',
    ),
    (
        'zmc_text(cr, "UFS 2.1 Storage", FONT_REGULAR, 13, MARGIN, y, 0);',
        'zmc_text(cr, "eMMC 5.1 Storage", FONT_REGULAR, 13, MARGIN, y, 0);',
    ),
    (
        'zmc_text(cr, "ARM Mali-G72 MP18 (Bifrost)", FONT_SEMILIGHT, 21, MARGIN, y + 18, 0);',
        'zmc_text(cr, "Qualcomm Adreno 512 (Freedreno)", FONT_SEMILIGHT, 21, MARGIN, y + 18, 0);',
    ),
    (
        'snprintf(f_str, sizeof(f_str), "%.0f MHz (260, 455, 572 MHz)", mhz);',
        'snprintf(f_str, sizeof(f_str), "%.0f MHz (160 - 588 MHz)", mhz);',
    ),
    (
        'zmc_text(cr, "Super AMOLED 1440x2960 @ 60.00 Hz", FONT_REGULAR, 15, MARGIN, y + 20, 0);',
        'zmc_text(cr, "IPS LCD 1080x2340 @ 60.00 Hz", FONT_REGULAR, 15, MARGIN, y + 20, 0);',
    ),
    (
        'zmc_text(cr, "Wayland / wlroots 0.20 + OpenGL ES 2.0", FONT_REGULAR, 15, MARGIN, y + 20, 0);',
        'zmc_text(cr, "Wayland / wlroots 0.20 + OpenGL ES 3.1", FONT_REGULAR, 15, MARGIN, y + 20, 0);',
    ),
])

patch_file("core/zrnvibe.h", [
    (
        'if (!strcmp(name, "zrn-haptic")) {',
        'if (!strcmp(name, "zrn-haptic") || !strcmp(name, "spmi_haptics") || strstr(name, "haptic") || strstr(name, "vibrator")) {',
    ),
])

patch_file("ztmetro.c", [
    (
        'static const struct { int ms; double level; } HAPS[HAP_KINDS] = {\n'
        '\t{ 14, 0.385 }, { 18, 0.525 }, { 24, 0.63 }, { 38, 0.7 },\n'
        '\t/* a key of the keyboard: the shortest thing the motor can be felt to\n'
        '\t * do, and light, so that typing fast is a row of precise ticks */\n'
        '\t{ 7, 0.28 },\n'
        '};',
        'static const struct { int ms; double level; } HAPS[HAP_KINDS] = {\n'
        '\t/* Tuned for Xiaomi Redmi Note 7 (lavender) ERM vibration motor */\n'
        '\t{ 35, 0.85 }, { 45, 0.92 }, { 60, 1.00 }, { 90, 1.00 },\n'
        '\t{ 28, 0.78 },\n'
        '};',
    ),
])
