#!/usr/bin/env python3
"""Minimal zero-dependency Android Boot Image v0 builder (AOSP-compatible)."""
import argparse
import hashlib
import struct
from pathlib import Path


def pad(data: bytes, page_size: int) -> bytes:
    rem = len(data) % page_size
    return data if rem == 0 else data + b"\x00" * (page_size - rem)


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--kernel", required=True)
    p.add_argument("--ramdisk", required=True)
    p.add_argument("--base", default="0x00000000")
    p.add_argument("--kernel_offset", default="0x00008000")
    p.add_argument("--ramdisk_offset", default="0x01000000")
    p.add_argument("--second_offset", default="0x00f00000")
    p.add_argument("--tags_offset", default="0x00000100")
    p.add_argument("--pagesize", type=int, default=4096)
    p.add_argument("--header_version", type=int, default=0)
    p.add_argument("--cmdline", default="")
    p.add_argument("--board", default="")
    p.add_argument("-o", "--output", required=True)
    args = p.parse_args()

    if args.header_version != 0:
        raise SystemExit("mkbootimg_v0.py only supports header_version=0")

    base = int(args.base, 0)
    kernel_addr = base + int(args.kernel_offset, 0)
    ramdisk_addr = base + int(args.ramdisk_offset, 0)
    second_addr = base + int(args.second_offset, 0)
    tags_addr = base + int(args.tags_offset, 0)
    page_size = args.pagesize

    kernel = Path(args.kernel).read_bytes()
    ramdisk = Path(args.ramdisk).read_bytes()

    sha = hashlib.sha1()
    sha.update(kernel)
    sha.update(struct.pack("<I", len(kernel)))
    sha.update(ramdisk)
    sha.update(struct.pack("<I", len(ramdisk)))
    sha.update(b"")
    sha.update(struct.pack("<I", 0))
    digest = sha.digest().ljust(32, b"\x00")

    board = args.board.encode("ascii")[:15].ljust(16, b"\x00")
    cmd_bytes = args.cmdline.encode("ascii")
    if len(cmd_bytes) > 512 + 1024 - 1:
        raise SystemExit("cmdline too long")
    cmdline = cmd_bytes[:512].ljust(512, b"\x00")
    extra_cmdline = cmd_bytes[512:].ljust(1024, b"\x00")

    hdr = struct.pack(
        "<8s10I16s512s32s1024s",
        b"ANDROID!",
        len(kernel),
        kernel_addr,
        len(ramdisk),
        ramdisk_addr,
        0,
        second_addr,
        tags_addr,
        page_size,
        0,  # header_version
        0,  # os_version
        board,
        cmdline,
        digest,
        extra_cmdline,
    )
    assert len(hdr) == 1632

    out = pad(hdr, page_size) + pad(kernel, page_size) + pad(ramdisk, page_size)
    Path(args.output).write_bytes(out)


if __name__ == "__main__":
    main()
