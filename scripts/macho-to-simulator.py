"""Marks arm64 Mach-O objects as the iOS Simulator's: each LC_BUILD_VERSION's platform,
iOS (2), becomes iOS Simulator (7), in place. The code is the same arm64 on both
(scripts/jdk-to-simulator.sh). Fails on an object with no LC_BUILD_VERSION.

    python3 macho-to-simulator.py <object.o>...

Copyright (C) 2026 Frost Studios. GNU AGPL v3 or later.
"""
import struct
import sys

MH_MAGIC_64 = 0xFEEDFACF
LC_BUILD_VERSION = 0x32
LC_VERSION_MIN_IPHONEOS = 0x25
IOS, IOS_SIMULATOR = 2, 7

for path in sys.argv[1:]:
    with open(path, "r+b") as f:
        data = bytearray(f.read())
        magic, _, _, _, ncmds, _, _, _ = struct.unpack_from("<IiiIIIII", data, 0)
        if magic != MH_MAGIC_64:
            sys.exit(f"{path}: not a 64-bit Mach-O object")
        offset, marked = 32, False
        for _ in range(ncmds):
            cmd, size = struct.unpack_from("<II", data, offset)
            if cmd == LC_VERSION_MIN_IPHONEOS:
                sys.exit(f"{path}: has LC_VERSION_MIN_IPHONEOS, which can't be changed in place")
            if cmd == LC_BUILD_VERSION:
                (platform,) = struct.unpack_from("<I", data, offset + 8)
                if platform not in (IOS, IOS_SIMULATOR):
                    sys.exit(f"{path}: built for platform {platform}, not iOS")
                struct.pack_into("<I", data, offset + 8, IOS_SIMULATOR)
                marked = True
            offset += size
        if not marked:
            sys.exit(f"{path}: no LC_BUILD_VERSION")
        f.seek(0)
        f.write(data)
