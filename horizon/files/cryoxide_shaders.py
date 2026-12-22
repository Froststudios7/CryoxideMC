#!/usr/bin/env python3
"""
Phase 3: iOS Metal shader pack hardening for CryoxideMC.
Applied to a Horizon checkout by horizon/apply.sh.

- Caps desktop shadowMapResolution at 2048px on iOS Metal so heavyweight
  Modrinth 1M+ packs (Complementary, BSL, Photon, Rethinking Voxels, Kappa)
  do not OOM older iPads or iPhones.
"""
import os
import sys


def patch_file(path, fn):
    with open(path, "r", encoding="utf-8") as f:
        src = f.read()
    out = fn(src)
    if out != src:
        with open(path, "w", encoding="utf-8") as f:
            f.write(out)


def must_replace(src, old, new, label):
    if new in src:
        return src
    if old not in src:
        raise RuntimeError(f"cryoxide_shaders: anchor not found ({label})")
    return src.replace(old, new, 1)


def patch_config_rs(src):
    return must_replace(
        src,
        "s.resolution = (n as u32).min(16384);",
        's.resolution = (n as u32).min(if cfg!(target_os = "ios") { 2048 } else { 16384 });',
        "horizon-shaders config.rs shadowMapResolution cap",
    )


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: cryoxide_shaders.py <horizon-dir>")
    h = sys.argv[1]
    cfg = os.path.join(h, "crates", "horizon-shaders", "src", "config.rs")
    patch_file(cfg, patch_config_rs)
    print("cryoxide_shaders: patched iOS Metal shadow resolution cap cleanly")


if __name__ == "__main__":
    main()
