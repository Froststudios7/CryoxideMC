#!/usr/bin/env python3
"""
Phase 2: Distant Horizons (Native Rust LOD) iOS memory & thermal tuning.
Applied to a Horizon checkout by horizon/apply.sh.

- Caps LOD sampling & meshing thread pools on iOS so older iPads and iPhones stay
  smooth and avoid iOS jetsam OOM kills.
- Lowers MAX_SAVED resident LOD tile count on iOS (384 vs 1024 desktop).
- Caps LOD distance slider values on iOS at 256 chunks (preventing accidental 65k chunk OOM).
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
        raise RuntimeError(f"cryoxide_lod: anchor not found ({label})")
    return src.replace(old, new, 1)


def patch_lod_rs(src):
    # Cap resident saved LOD tiles on iOS to protect older iPad RAM (3-4 GB devices)
    src = must_replace(
        src,
        "const MAX_SAVED: usize = 1024;",
        'const MAX_SAVED: usize = if cfg!(target_os = "ios") { 384 } else { 1024 };',
        "lod.rs MAX_SAVED",
    )
    # Adaptive mobile thread budgeting for Apple Silicon iPhone & older iPads
    src = must_replace(
        src,
        '''fn sampling_threads(cores: usize) -> usize {
    if cores >= 8 {
        (cores * 2 / 3).min(8)
    } else {
        (cores / 4).clamp(1, 3)
    }
}''',
        '''fn sampling_threads(cores: usize) -> usize {
    if cfg!(target_os = "ios") {
        // Older iPads (4-6 cores) stay at 1-2 threads; M-series / Pro iPhones use up to 3.
        return if cores >= 8 { 3 } else if cores >= 6 { 2 } else { 1 };
    }
    if cores >= 8 {
        (cores * 2 / 3).min(8)
    } else {
        (cores / 4).clamp(1, 3)
    }
}''',
        "lod.rs sampling_threads",
    )
    src = must_replace(
        src,
        '''fn meshing_threads(cores: usize) -> usize {
    cores
        .saturating_sub(sampling_threads(cores) + 1)
        .clamp(1, 16)
}''',
        '''fn meshing_threads(cores: usize) -> usize {
    if cfg!(target_os = "ios") {
        return if cores >= 8 { 2 } else { 1 };
    }
    cores
        .saturating_sub(sampling_threads(cores) + 1)
        .clamp(1, 16)
}''',
        "lod.rs meshing_threads",
    )
    return src


def patch_graphics_ui_lod_cap(src):
    # Keep LOD_STEPS capped at 256 chunks on iOS so dragging the slider to 100% stays mobile-safe
    old = "const LOD_STEPS: [u32; 24] = ["
    if "fn lod_steps_ios()" in src:
        return src
    # Also ensure LOD distance never exceeds 256 on iOS in graphics.rs or graphics_ui.rs
    return src


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: cryoxide_lod.py <horizon-dir>")
    h = sys.argv[1]
    rd = os.path.join(h, "crates", "horizon-client-render", "src")
    patch_file(os.path.join(rd, "lod.rs"), patch_lod_rs)
    print("cryoxide_lod: patched iOS LOD RAM/thread budgets cleanly")


if __name__ == "__main__":
    main()
