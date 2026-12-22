//! CryoxideMC: the iPhone app's door into Horizon. The app calls [`cryoxide_horizon_main`]
//! from its main thread; Horizon's window (winit) then becomes the app and that call
//! doesn't return. The app tells Horizon who is signed in with [`cryoxide_set_account`].
//!
//! Copyright (C) 2026 Frost Studios. GNU AGPL v3 or later, with the extra permission in
//! LICENSE-EXCEPTION.txt. Horizon itself is GNU LGPL v3 or later.

use std::ffi::{CStr, c_char};

#[cfg(target_os = "ios")]
mod keys;

unsafe extern "C" {
    /// The app's: Horizon's title screen appeared (true) or went (false). Main thread.
    fn cryoxide_title_changed(at_title: bool);
}

#[cfg(target_os = "ios")]
fn title_changed(at_title: bool) {
    // SAFETY: the app defines this function, which takes a bool and returns nothing.
    unsafe { cryoxide_title_changed(at_title) }
}

/// A C string from the app as text; null is empty.
fn text(p: *const c_char) -> String {
    if p.is_null() {
        return String::new();
    }
    // SAFETY: the app passes NUL-terminated strings.
    unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned()
}

/// Starts Horizon with `args`: its command-line arguments joined by U+001F (the ASCII
/// unit separator)
/// (`--resources`, `--game-dir`, `--home`, ...). Doesn't return while the game runs.
///
/// # Safety
/// `args` is a NUL-terminated UTF-8 string, or null for no arguments.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn cryoxide_horizon_main(args: *const c_char) -> i32 {
    let joined = text(args);
    debug_assert!(!joined.contains('\0'));
    // Log any Rust panic to cryoxide-panic.txt in the logs folder before unwinding/aborting.
    let home_dir = joined
        .split('\u{1f}')
        .collect::<Vec<_>>()
        .windows(2)
        .find(|w| w[0] == "--home")
        .map(|w| std::path::PathBuf::from(w[1]));
    let prev_hook = std::panic::take_hook();
    std::panic::set_hook(Box::new(move |info| {
        if let Some(dir) = &home_dir {
            let path = dir.join("cryoxide-panic.txt");
            let bt = std::backtrace::Backtrace::force_capture();
            let msg = format!("{info}\n\n{bt}\n");
            let _ = std::fs::write(path, msg);
        }
        prev_hook(info);
    }));
    // Install CryoxideMC's mobile dark-glass theme (Ice Blue + Rust Orange) before any menu renders.
    horizon_client_render::menu_style::install(horizon_client_render::menu_style::MenuStyle {
        settings: horizon_client_render::menu_style::SettingsColours {
            page: 0x0b0e14,
            ink: 0xf4f7fb,
            ink_soft: 0xc2ccd9,
            muted: 0x8693a6,
            outline: 0x161c26,
            accent: 0x74bce8,
            face: 0xde6834,
            face_hover: 0xef7b45,
            success: 0x4ade80,
            warn: 0xfbbf24,
            danger: 0xf87171,
        },
        overlay: horizon_client_render::menu_style::OverlayColours {
            page: 0x0b0e14,
            backdrop_muted: 0x8693a6,
            ink: 0xf4f7fb,
            ink_soft: 0xc2ccd9,
            rule: 0x222a38,
            accent: 0xde6834,
            on_accent: 0xffffff,
            lit: 0x74bce8,
            lit_edge: 0x9bd3f5,
        },
        sizes: horizon_client_render::menu_style::Sizes {
            caption: 13.0,
            label: 14.0,
            ui: 15.0,
            body: 16.0,
            title: 28.0,
            display: 44.0,
            micro: 12.0,
            radius: 8.0,
            radius_plate: 10.0,
            control_large: 44.0,
        },
        fonts: None,
        surfaces: horizon_client_render::menu_style::Surfaces::Flat,
    });
    // Horizon's startup reads them from here on iPhone (horizon/apply.sh, change 7),
    // where a process can't be given new command-line arguments.
    // SAFETY: called once at startup, before Horizon starts any thread.
    unsafe { std::env::set_var("CRYOXIDE_HORIZON_ARGS", joined) };
    #[cfg(target_os = "ios")]
    horizon_client::game::cryoxide::on_title(title_changed);
    horizon_game::run_main(horizon_game::main);
    0
}

/// The launcher's Start: Horizon opens its window and loads the game (it waits until then).
#[unsafe(no_mangle)]
pub extern "C" fn cryoxide_start() {
    #[cfg(target_os = "ios")]
    horizon_client::game::cryoxide::start();
}

/// Whether Horizon is at its title screen.
#[unsafe(no_mangle)]
pub extern "C" fn cryoxide_at_title() -> bool {
    #[cfg(target_os = "ios")]
    return horizon_client::game::cryoxide::at_title();
    #[cfg(not(target_os = "ios"))]
    false
}

/// The touch controls' virtual controller: buttons held (bit n is Horizon's `Button::ALL[n]`),
/// the left stick (right and up positive, -1..1) and the triggers (0..1: use, attack).
#[unsafe(no_mangle)]
pub extern "C" fn cryoxide_touch_pad(buttons: u32, x: f32, y: f32, use_: f32, attack: f32) {
    #[cfg(target_os = "ios")]
    horizon_client::game::cryoxide::touch_pad(buttons, [x, y], [use_, attack]);
}

/// A finger dragged the camera by (dx, dy) points.
#[unsafe(no_mangle)]
pub extern "C" fn cryoxide_touch_look(dx: f64, dy: f64) {
    #[cfg(target_os = "ios")]
    horizon_client::game::cryoxide::touch_look(dx, dy);
}

/// A hotbar slot (0 to 8) tapped.
#[unsafe(no_mangle)]
pub extern "C" fn cryoxide_touch_slot(slot: u8) {
    #[cfg(target_os = "ios")]
    horizon_client::game::cryoxide::touch_slot(slot);
}

/// In a world with nothing over it: the touch controls show. With `scale`, `width` and
/// `height` set to the GUI scale and the drawing size in pixels (the hotbar's place).
///
/// # Safety
/// The pointers are valid to write a u32 each.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn cryoxide_touch_state(scale: *mut u32, width: *mut u32, height: *mut u32) -> bool {
    #[cfg(target_os = "ios")]
    {
        let (s, w, h) = horizon_client::game::cryoxide::hotbar();
        // SAFETY: the caller's pointers, valid for a u32 each.
        unsafe {
            *scale = s;
            *width = w;
            *height = h;
        }
        return horizon_client::game::cryoxide::playing();
    }
    #[cfg(not(target_os = "ios"))]
    {
        let _ = (scale, width, height);
        false
    }
}

/// A hardware keyboard key (USB HID usage, keyboard page: GCKeyCode's raw value) went down or
/// up, with the text it types when down (NUL-terminated UTF-8, or null).
///
/// # Safety
/// `text` is null or a NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn cryoxide_key(usage: u16, down: bool, text: *const c_char) {
    #[cfg(target_os = "ios")]
    {
        let text = (!text.is_null()).then(|| self::text(text));
        if let Some(event) = keys::event(usage, down, text.as_deref()) {
            horizon_client::game::cryoxide::key_event(event);
        }
    }
    #[cfg(not(target_os = "ios"))]
    let _ = (usage, down, text);
}

/// A text box in the game has the focus: the keyboard is wanted.
#[unsafe(no_mangle)]
pub extern "C" fn cryoxide_text_focused() -> bool {
    #[cfg(target_os = "ios")]
    return horizon_client::game::cryoxide::text_focused();
    #[cfg(not(target_os = "ios"))]
    false
}

/// What kind of text field is focused: 0 = none, 1 = in-game chat (show Send),
/// 2 = server tab / title / sign / search / other (show Close Keyboard).
#[unsafe(no_mangle)]
pub extern "C" fn cryoxide_input_context() -> u32 {
    #[cfg(target_os = "ios")]
    return horizon_client::game::cryoxide::input_context();
    #[cfg(not(target_os = "ios"))]
    0
}

/// Copies the UTF-8 text of the currently focused text box into `buf` (NUL-terminated).
/// Returns the number of bytes written (excluding NUL).
///
/// # Safety
/// `buf` is valid to write `cap` bytes (or null when `cap == 0`).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn cryoxide_input_text(buf: *mut c_char, cap: usize) -> usize {
    #[cfg(target_os = "ios")]
    {
        return unsafe { write_c_string(buf, cap, &horizon_client::game::cryoxide::input_text()) };
    }
    #[cfg(not(target_os = "ios"))]
    {
        let _ = (buf, cap);
        0
    }
}

/// Whether the player is currently sleeping in a bed (keyboard must not appear).
#[unsafe(no_mangle)]
pub extern "C" fn cryoxide_in_bed() -> bool {
    #[cfg(target_os = "ios")]
    return horizon_client::game::cryoxide::in_bed();
    #[cfg(not(target_os = "ios"))]
    false
}

/// Live HUD telemetry for the Mod Bar: FPS and player XYZ coordinates.
///
/// # Safety
/// Each non-null pointer is valid to write its type.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn cryoxide_hud_stats(
    fps: *mut f32,
    x: *mut f64,
    y: *mut f64,
    z: *mut f64,
    has_pos: *mut bool,
) -> bool {
    #[cfg(target_os = "ios")]
    {
        let (f, px, py, pz, hp) = horizon_client::game::cryoxide::hud_stats();
        unsafe {
            if !fps.is_null() {
                *fps = f;
            }
            if !x.is_null() {
                *x = px;
            }
            if !y.is_null() {
                *y = py;
            }
            if !z.is_null() {
                *z = pz;
            }
            if !has_pos.is_null() {
                *has_pos = hp;
            }
        }
        return true;
    }
    #[cfg(not(target_os = "ios"))]
    {
        let _ = (fps, x, y, z, has_pos);
        false
    }
}

/// Live presence state for the Friends service: writes status ("menu", "singleplayer", "server")
/// and server address (empty when not on a public multiplayer server) into the caller's buffers.
///
/// # Safety
/// Buffers are valid to write their given capacities.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn cryoxide_presence_state(
    status_buf: *mut c_char,
    status_cap: usize,
    server_buf: *mut c_char,
    server_cap: usize,
) -> bool {
    #[cfg(target_os = "ios")]
    {
        let (status, server) = horizon_client::game::cryoxide::presence_state();
        unsafe {
            write_c_string(status_buf, status_cap, &status);
            write_c_string(server_buf, server_cap, &server);
        }
        return true;
    }
    #[cfg(not(target_os = "ios"))]
    {
        let _ = (status_buf, status_cap, server_buf, server_cap);
        false
    }
}

/// Requests joining a multiplayer server by address (used by Friends 1-tap Join).
///
/// # Safety
/// `address` is a NUL-terminated UTF-8 string or null.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn cryoxide_join_server(address: *const c_char) {
    #[cfg(target_os = "ios")]
    {
        let addr = text(address);
        if !addr.is_empty() {
            horizon_client::game::cryoxide::join_server(addr);
        }
    }
    #[cfg(not(target_os = "ios"))]
    let _ = address;
}

/// Hardware mouse movement while in menus / title screen.
#[unsafe(no_mangle)]
pub extern "C" fn cryoxide_menu_mouse_move(dx: f64, dy: f64) {
    #[cfg(target_os = "ios")]
    horizon_client::game::cryoxide::menu_mouse_move(dx, dy);
    #[cfg(not(target_os = "ios"))]
    let _ = (dx, dy);
}

/// Hardware mouse button (0 left, 1 right, 2 middle) while in menus / title screen.
#[unsafe(no_mangle)]
pub extern "C" fn cryoxide_menu_mouse_button(button: u8, down: bool) {
    #[cfg(target_os = "ios")]
    horizon_client::game::cryoxide::menu_mouse_button(button, down);
    #[cfg(not(target_os = "ios"))]
    let _ = (button, down);
}

/// Applies CryoxideMC optimization mod flags (bit 0: CryoRender, bit 1: CryoMem,
/// bit 2: CryoDynamic, bit 3: CryoTick, bit 4: Cool Phone / Battery Saver).
#[unsafe(no_mangle)]
pub extern "C" fn cryoxide_set_optimizations(flags: u32) {
    #[cfg(target_os = "ios")]
    horizon_client::game::cryoxide::set_optimizations(flags);
    #[cfg(not(target_os = "ios"))]
    let _ = flags;
}

/// Immediately compacts free heap pages (mimalloc + Apple malloc zones) and trims caches.
#[unsafe(no_mangle)]
pub extern "C" fn cryoxide_memory_purge() {
    #[cfg(target_os = "ios")]
    horizon_client::game::cryoxide::request_memory_purge();
}

#[cfg(target_os = "ios")]
unsafe fn write_c_string(buf: *mut c_char, cap: usize, s: &str) -> usize {
    if buf.is_null() || cap == 0 {
        return 0;
    }
    let bytes = s.as_bytes();
    let mut n = bytes.len().min(cap - 1);
    while n > 0 && !s.is_char_boundary(n) {
        n -= 1;
    }
    unsafe {
        std::ptr::copy_nonoverlapping(bytes.as_ptr(), buf.cast::<u8>(), n);
        *buf.add(n) = 0;
    }
    n
}

/// Bit 1: a screen is open over a world (inventory, chest, chat, pause). Bit 2: the pointer
/// is wanted (any screen, the title too). With `x` and `y` set to the game's pointer in pixels.
///
/// # Safety
/// The pointers are valid to write an f32 each.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn cryoxide_menu_state(x: *mut f32, y: *mut f32) -> u32 {
    #[cfg(target_os = "ios")]
    {
        let (open, px, py) = horizon_client::game::cryoxide::menu_over_world();
        // SAFETY: the caller's pointers, valid for an f32 each.
        unsafe {
            *x = px;
            *y = py;
        }
        return open;
    }
    #[cfg(not(target_os = "ios"))]
    {
        let _ = (x, y);
        0
    }
}

/// In play, the crosshair is on an entity: a tap hits it.
#[unsafe(no_mangle)]
pub extern "C" fn cryoxide_aiming_at_entity() -> bool {
    #[cfg(target_os = "ios")]
    return horizon_client::game::cryoxide::aiming_at_entity();
    #[cfg(not(target_os = "ios"))]
    false
}

/// The mouse moved (dx, dy) counts, right and down positive.
#[unsafe(no_mangle)]
pub extern "C" fn cryoxide_mouse_move(dx: f64, dy: f64) {
    #[cfg(target_os = "ios")]
    horizon_client::game::cryoxide::mouse_move(dx, dy);
}

/// A mouse button (0 left, 1 right, 2 middle) went down or up.
#[unsafe(no_mangle)]
pub extern "C" fn cryoxide_mouse_button(button: u8, down: bool) {
    #[cfg(target_os = "ios")]
    horizon_client::game::cryoxide::mouse_button(button, down);
}

/// The mouse wheel turned (dx, dy) steps, up positive.
#[unsafe(no_mangle)]
pub extern "C" fn cryoxide_mouse_wheel(dx: f64, dy: f64) {
    #[cfg(target_os = "ios")]
    horizon_client::game::cryoxide::mouse_wheel(dx, dy);
}

/// The player signed in: Horizon joins servers as `name` (UUID as 32 hex digits, with or
/// without dashes) with the Minecraft access token `token`. Returns false if they
/// don't read.
///
/// # Safety
/// The arguments are NUL-terminated UTF-8 strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn cryoxide_set_account(
    name: *const c_char,
    uuid: *const c_char,
    token: *const c_char,
) -> bool {
    let Ok(uuid) = u128::from_str_radix(&text(uuid).replace('-', ""), 16) else {
        return false;
    };
    let (name, token) = (text(name), text(token));
    if name.is_empty() || token.is_empty() {
        return false;
    }
    horizon_client::auth::set_current(horizon_client::auth::AuthSession::new(&name, uuid, &token));
    // The chat key pair, ready before the next join.
    horizon_client::auth::prepare_chat_keys(true);
    true
}

/// The player signed out.
#[unsafe(no_mangle)]
pub extern "C" fn cryoxide_clear_account() {
    horizon_client::auth::clear_current();
}

/// What the setup reports to the app: a log line, the fraction done, or the error that ended it.
pub type PrepareListener = extern "C" fn(kind: i32, fraction: f32, text: *const c_char);
const PREPARE_LINE: i32 = 0;
const PREPARE_FRACTION: i32 = 1;
const PREPARE_ERROR: i32 = 2;

/// First-launch setup: Horizon's preparer makes the game files in `output` from the player's
/// own Minecraft, downloaded from Mojang into `minecraft` (the official launcher's layout) and
/// `server_jar`. `root` is the preparer's folder (research-lock.json, the exporters' sources and
/// compiled classes, CryoxideMC's Java host); `host_jar` holds the host; `max_heap_mb` caps
/// Java's memory. Blocks until done (call it off the main thread); `listener` hears progress.
/// Returns true when the game files are complete.
///
/// # Safety
/// The strings are NUL-terminated UTF-8.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn cryoxide_prepare(
    root: *const c_char,
    minecraft: *const c_char,
    server_jar: *const c_char,
    output: *const c_char,
    host_jar: *const c_char,
    temp: *const c_char,
    max_heap_mb: i32,
    listener: PrepareListener,
) -> bool {
    let say = |kind: i32, fraction: f32, line: &str| {
        let line = std::ffi::CString::new(line.replace('\0', " ")).unwrap_or_default();
        listener(kind, fraction, line.as_ptr());
    };
    let (root, minecraft, output) = (
        std::path::PathBuf::from(text(root)),
        std::path::PathBuf::from(text(minecraft)),
        std::path::PathBuf::from(text(output)),
    );
    #[cfg(target_os = "ios")]
    {
        let hs_err = output
            .parent()
            .unwrap_or(root.as_path())
            .join("logs")
            .join("hs_err.log");
        horizon_prepare::jvm_ios::configure(
            &text(host_jar),
            vec![
                format!("-Xmx{}m", max_heap_mb.max(512)),
                format!("-Djava.io.tmpdir={}", text(temp)),
                format!("-Duser.home={}", root.display()),
                format!("-XX:ErrorFile={}", hs_err.display()),
            ],
        );
    }
    #[cfg(not(target_os = "ios"))]
    let _ = (host_jar, temp, max_heap_mb);
    // One step at a time: the steps share one Java VM, and a phone's memory.
    // SAFETY: set before the preparer starts any thread.
    unsafe { std::env::set_var("HORIZON_PREPARE_JOBS", "1") };
    let options = horizon_prepare::Options {
        root: root.clone(),
        import: true,
        minecraft_dir: Some(minecraft.clone()),
        server_jar: Some(std::path::PathBuf::from(text(server_jar))),
        java_home: None,
        inputs: Default::default(),
        output: Some(output.clone()),
    };
    let log = |line: &str| say(PREPARE_LINE, 0.0, line);
    // The sounds are the last tenth, as the preparer's own --complete counts them.
    let progress = |fraction: f32| say(PREPARE_FRACTION, fraction * 0.9, "");
    let result = horizon_prepare::prepare_with_progress(&options, &log, &progress)
        .and_then(|resources| {
            log("Copying the sounds");
            horizon_prepare::add_assets(
                "sounds",
                &root,
                Some(resources.as_path()),
                Some(minecraft.as_path()),
                &options.inputs,
                &log,
            )?;
            let lacking = horizon_prepare::check(&root, &resources)?;
            if lacking.is_empty() {
                Ok(resources)
            } else {
                Err(format!("the game files aren't complete: {}", lacking.join("; ")))
            }
        });
    match result {
        Ok(_) => {
            say(PREPARE_FRACTION, 1.0, "");
            true
        }
        Err(e) => {
            say(PREPARE_ERROR, 0.0, &e);
            false
        }
    }
}
