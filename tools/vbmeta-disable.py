#!/usr/bin/env python3
"""Make a copy of a stock vbmeta.img with AVB verification disabled (flags = 2).

Only needed if the bootloader refuses the Linux boot.img. On the author's phone
(bootloader unlocked, previously rooted with Magisk) it was NOT needed.

    python3 tools/vbmeta-disable.py vbmeta.img vbmeta-disabled.img
    heimdall flash --VBMETA vbmeta-disabled.img
"""
import struct
import sys

src, dst = sys.argv[1], sys.argv[2]
d = bytearray(open(src, "rb").read())
if d[:4] != b"AVB0":
    sys.exit("not an AVB vbmeta image")
old = struct.unpack_from(">I", d, 120)[0]
struct.pack_into(">I", d, 120, 2)  # AVB_VBMETA_IMAGE_FLAGS_VERIFICATION_DISABLED
open(dst, "wb").write(d)
print(f"flags {old} -> 2, wrote {dst} ({len(d)} bytes)")
