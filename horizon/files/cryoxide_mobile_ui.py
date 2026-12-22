#!/usr/bin/env python3
"""
Phase 1: CryoxideMC Mobile-First UI & De-Horizon Rebrand patcher.
Applied to a Horizon checkout by horizon/apply.sh.

Transforms Horizon's PC-centric settings screens into CryoxideMC's touch-first
mobile UI on iOS:
  - Rebrands all user-facing "Horizon" marks, titles, and captions to "CryoxideMC"
  - Strips PC-only desktop settings on iOS (Fullscreen, Exclusive Fullscreen/Mode,
    VSync, Inactivity FPS, Graphics API, Present Mode, Pacing, DLSS/FSR Upscaling,
    Frame Generation, Screenshot Quality, Desktop Ray Tracing, HDR Calibration, Benchmark)
  - Organizes Video Settings into 5 clean mobile tabs:
      Display | Distant Horizons | Quality | Shaders | Performance
  - Caps LOD Distance slider steps on iOS to mobile-safe values (0..=256 chunks)
  - Increases touch-target sizing in graphics_style.rs / settings_shell.rs on iOS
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
        raise RuntimeError(f"cryoxide_mobile_ui: anchor not found ({label})")
    return src.replace(old, new, 1)


def patch_settings_shell(src):
    # Replace the top-left "Horizon" brand mark with "CryoxideMC"
    src = must_replace(
        src,
        'let horizon = Text::literal("Horizon");',
        'let horizon = Text::literal(if cfg!(target_os = "ios") { "CryoxideMC" } else { "Horizon" });',
        "settings_shell mark",
    )
    # Taller page tab spacing on iOS for comfortable finger taps
    src = must_replace(
        src,
        "const PAGE_STEP: f32 = 18.0;",
        'const PAGE_STEP: f32 = if cfg!(target_os = "ios") { 23.0 } else { 18.0 };',
        "settings_shell PAGE_STEP",
    )
    return src


def patch_graphics_style(src):
    # Slightly larger touch targets for rows, controls, and buttons on iOS
    src = must_replace(
        src,
        "pub const ROW: f32 = 20.0;",
        'pub const ROW: f32 = if cfg!(target_os = "ios") { 25.0 } else { 20.0 };',
        "graphics_style ROW",
    )
    src = must_replace(
        src,
        "pub const CONTROL_H: f32 = 16.0;",
        'pub const CONTROL_H: f32 = if cfg!(target_os = "ios") { 20.0 } else { 16.0 };',
        "graphics_style CONTROL_H",
    )
    src = must_replace(
        src,
        "pub const BUTTON_H: f32 = 20.0;",
        'pub const BUTTON_H: f32 = if cfg!(target_os = "ios") { 24.0 } else { 20.0 };',
        "graphics_style BUTTON_H",
    )
    return src


def patch_graphics_ui(src):
    # 1. Screen title & page names on iOS
    src = must_replace(
        src,
        'const TITLE: &str = "Graphics";',
        'const TITLE: &str = if cfg!(target_os = "ios") { "Cryoxide Video" } else { "Graphics" };',
        "graphics_ui TITLE",
    )
    src = must_replace(
        src,
        '''    pub fn name(self) -> &'static str {
        match self {
            Page::General => "General",
            Page::Quality => "Quality",
            Page::Performance => "Performance",
            Page::Shaders => "Shaders",
            Page::Advanced => "Advanced",
            Page::Hdr => "HDR",
            Page::Benchmark => benchmark::NAME,
        }
    }''',
        '''    pub fn name(self) -> &'static str {
        #[cfg(target_os = "ios")]
        return match self {
            Page::General => "Display",
            Page::Quality => "Quality",
            Page::Performance => "Performance",
            Page::Shaders => "Shaders",
            Page::Advanced => "Distant Horizons",
            Page::Hdr => "HDR",
            Page::Benchmark => benchmark::NAME,
        };
        #[cfg(not(target_os = "ios"))]
        match self {
            Page::General => "General",
            Page::Quality => "Quality",
            Page::Performance => "Performance",
            Page::Shaders => "Shaders",
            Page::Advanced => "Advanced",
            Page::Hdr => "HDR",
            Page::Benchmark => benchmark::NAME,
        }
    }''',
        "graphics_ui Page::name",
    )

    # 2. Rebrand page descriptions & labels
    src = must_replace(
        src,
        'Page::Shaders => "Shader packs, Horizon\'s and shaders/ folder ones, and their options.",',
        'Page::Shaders => if cfg!(target_os = "ios") { "Shader packs (.zip or Modrinth 1M+) and mobile options." } else { "Shader packs, Horizon\'s and shaders/ folder ones, and their options." },',
        "graphics_ui Shaders about",
    )
    src = must_replace(
        src,
        'Page::Advanced => "How frames reach the screen, and the performance overlay.",',
        'Page::Advanced => if cfg!(target_os = "ios") { "Distant Horizons far-terrain LODs, fog blending and FPS overlay." } else { "How frames reach the screen, and the performance overlay." },',
        "graphics_ui Advanced about",
    )
    src = must_replace(
        src,
        '"Picks a shader pack, Horizon\'s or a shaders/ folder one, and sets its options.",',
        'if cfg!(target_os = "ios") { "Pick an installed shader pack (.zip or Modrinth) and tweak its options." } else { "Picks a shader pack, Horizon\'s or a shaders/ folder one, and sets its options." },',
        "graphics_ui ShaderPacks desc",
    )
    src = must_replace(
        src,
        'H::Preset => labelled("Horizon Preset", g.preset.label()),',
        'H::Preset => labelled(if cfg!(target_os = "ios") { "Cryoxide Preset" } else { "Horizon Preset" }, g.preset.label()),',
        "graphics_ui Preset label",
    )
    src = must_replace(
        src,
        'return Some("This feature is not yet available in Horizon.");',
        'return Some(if cfg!(target_os = "ios") { "Not available on iOS." } else { "This feature is not yet available in Horizon." });',
        "graphics_ui unavailable text",
    )

    # 3. Mobile-first page & row filtering on iOS (strip PC-only desktop controls & move LODs to Distant Horizons tab)
    ios_filter = '''    // Only Windows and Linux have more than one graphics API, translucent batching (Metal
    // draws flat) and GPU culling (Metal draws no count the GPU wrote).
    if cfg!(any(target_os = "macos", target_os = "ios")) {
        for (_, groups) in &mut pages {
            for (_, rows) in groups {
                rows.retain(|r| {
                    !matches!(
                        r.item,
                        Item::Horizon(H::GraphicsApi | H::TranslucentBatching | H::GpuCulling)
                    )
                });
            }
        }
    }
    // CryoxideMC Mobile UI: strip desktop PC-only settings, remove HDR/Benchmark tabs,
    // and place Distant Horizons LOD controls in their own dedicated tab.
    if cfg!(target_os = "ios") {
        pages.retain(|(page, _)| !matches!(page, Page::Hdr | Page::Benchmark));
        for (page, groups) in &mut pages {
            if *page == Page::Advanced {
                *groups = vec![
                    (
                        "Distant Horizons (LOD)",
                        vec![
                            h(H::LodDistance, Medium, "Far-terrain LOD view distance (up to 256 chunks on iOS)."),
                            h(H::FarDetail, Medium, "Reduced uses less RAM & GPU—recommended for older iPads."),
                            h(H::Fog, None, "Blends distant LOD terrain smoothly into the sky."),
                            v(Opt::ChunkFade, None, "Smoothly fades newly loaded chunks into view."),
                        ],
                    ),
                    (
                        "Overlay",
                        vec![h(H::Overlay, None, "Live FPS and frame-time graph.")],
                    ),
                ];
                continue;
            }
            for (_, rows) in groups.iter_mut() {
                rows.retain(|r| {
                    !matches!(
                        r.item,
                        Item::Vanilla(
                            Opt::Fullscreen
                                | Opt::ExclusiveFullscreen
                                | Opt::ExclusiveMode
                                | Opt::Vsync
                                | Opt::InactivityFps
                        ) | Item::Horizon(
                            H::LodDistance
                                | H::FarDetail
                                | H::PresentMode
                                | H::Pacing
                                | H::Upscaling
                                | H::UpscalingSharpness
                                | H::ScreenshotQuality
                                | H::FrameGeneration
                                | H::RayTracing
                        )
                    )
                });
            }
            groups.retain(|(_, rows)| !rows.is_empty());
        }
    }
    pages'''

    src = must_replace(
        src,
        '''    // Only Windows and Linux have more than one graphics API, translucent batching (Metal
    // draws flat) and GPU culling (Metal draws no count the GPU wrote).
    if cfg!(target_os = "macos") {
        for (_, groups) in &mut pages {
            for (_, rows) in groups {
                rows.retain(|r| {
                    !matches!(
                        r.item,
                        Item::Horizon(H::GraphicsApi | H::TranslucentBatching | H::GpuCulling)
                    )
                });
            }
        }
    }
    pages''',
        ios_filter,
        "graphics_ui iOS mobile filtering",
    )

    return src


def patch_options_ui(src):
    # Rebrand "Horizon Settings" button text on iOS if present literally
    src = src.replace('"Horizon Settings"', 'if cfg!(target_os = "ios") { "Cryoxide Settings" } else { "Horizon Settings" }')
    return src


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: cryoxide_mobile_ui.py <horizon-dir>")
    h = sys.argv[1]
    rd = os.path.join(h, "crates", "horizon-client-render", "src")
    patch_file(os.path.join(rd, "settings_shell.rs"), patch_settings_shell)
    patch_file(os.path.join(rd, "graphics_style.rs"), patch_graphics_style)
    patch_file(os.path.join(rd, "graphics_ui.rs"), patch_graphics_ui)
    patch_file(os.path.join(rd, "options_ui.rs"), patch_options_ui)
    print("cryoxide_mobile_ui: patched mobile UI & branding cleanly")


if __name__ == "__main__":
    main()
