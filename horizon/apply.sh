#!/bin/sh
# Applies CryoxideMC's changes to a Horizon checkout. Usage: horizon/apply.sh path/to/horizon
set -eu
H="$1"
here=$(cd "$(dirname "$0")" && pwd)
draw="$H/crates/horizon-client/src/title/draw.rs"
# 1. The title screen's version line.
perl -0pi -e 's/format!\("Horizon \{\} \(Rust\)"/format!("CryoxideMC {} (Rust)"/' "$draw"
grep -q 'format!("CryoxideMC {} (Rust)"' "$draw" || { echo "apply.sh: the version line in $draw has changed; update apply.sh" >&2; exit 1; }

# like_android FILE...: where Horizon already handles Android (no system clipboard
# crate, no winit keyboard extensions), handle iPhone the same way.
like_android() {
  for f in "$@"; do
    perl -pi -e 's/(?<!any\()target_os = "android"(?!, target_os = "ios")/any(target_os = "android", target_os = "ios")/g' "$f"
    grep -q 'any(target_os = "android", target_os = "ios")' "$f" || { echo "apply.sh: no Android gate in $f any more" >&2; exit 1; }
  done
}
# like_mac FILE...: where Horizon handles macOS for Apple's graphics (Metal, no
# Vulkan HDR metadata, no OpenGL fallback), handle every Apple system.
like_mac() {
  for f in "$@"; do
    # Only #[cfg] attributes and Cargo target tables: cfg!() checks pick the
    # Mac's keyboard names and window rules, which stay the Mac's.
    perl -pi -e 's/target_os = "macos"/target_vendor = "apple"/g if /#\[cfg|^\[target\./' "$f"
  done
}

# 2. iPhone has no system clipboard crate (arboard) and none of winit's
#    desktop keyboard extensions: treat it like Android. (Later: UIPasteboard.)
like_android \
  "$H/crates/horizon-client-input/Cargo.toml" \
  "$H/crates/horizon-client-input/src/clipboard.rs" \
  "$H/crates/horizon-client-input/src/keybinds.rs" \
  "$H/crates/horizon-client/src/game/runtime/window_handler.rs"

# 3. HDR metadata is a Vulkan call; on Apple systems it's skipped, as on the Mac.
like_mac "$H/crates/horizon-hdr/Cargo.toml" "$H/crates/horizon-hdr/src/lib.rs"

# 3b. The renderer opens its device through horizon-hdr only for Vulkan, and reads
#     the screen's HDR the Apple way, on every Apple system.
like_mac \
  "$H/crates/horizon-client-render/src/gfx/surface_setup.rs" \
  "$H/crates/horizon-client-render/src/gfx/device.rs" \
  "$H/crates/horizon-client-render/src/gfx.rs"

# 4. No OpenGL fallback on iPhone (wgpu's GL backend doesn't run there): only
#    the Mac's line becomes every Apple system's.
perl -pi -e "s/\[target.'cfg\(not\(target_os = \"macos\"\)\)'.dependencies\]/[target.'cfg(not(target_vendor = \"apple\"))'.dependencies]/" "$H/crates/horizon-client/Cargo.toml"
grep -q "cfg(not(target_vendor = \"apple\"))" "$H/crates/horizon-client/Cargo.toml" || { echo "apply.sh: OpenGL gate not found" >&2; exit 1; }

# 5. The Xbox controller's Bluetooth output goes through hidapi, which isn't
#    built for iPhone: those helpers are left out there, like the rest of the file.
dev="$H/crates/horizon-dualsense/src/xbox/device.rs"
perl -0pi -e 's/\n(fn write_bluetooth\()/\n#[cfg(not(target_os = "ios"))]\n$1/g; s/\n(fn log_open\()/\n#[cfg(not(target_os = "ios"))]\n$1/' "$dev"
[ "$(grep -c '^#\[cfg(not(target_os = "ios"))\]$' "$dev")" -ge 3 ] || { echo "apply.sh: xbox device gates not added" >&2; exit 1; }

# 6. iOS gives the main thread a fixed 1 MiB stack, which no link setting
#    changes. Horizon wants 136 MiB there only for mods (WebAssembly guests),
#    and CryoxideMC runs none yet, so the check is skipped on iPhone.
gs="$H/crates/horizon-guest-stack/src/lib.rs"
grep -q 'cfg(target_os = "ios")\]' "$gs" || perl -0pi -e 's|(fn prepare\(\) -> std::io::Result<\(\)> \{\n    // Executable link settings reserve the same stack on Windows and macOS.\n)|$1    #[cfg(target_os = "ios")]\n    return Ok(());\n|' "$gs"
grep -q 'cfg(target_os = "ios")\]' "$gs" || { echo "apply.sh: guest stack check not found" >&2; exit 1; }

# 7. A process on iPhone can't be given command-line arguments, so the app puts
#    them in CRYOXIDE_HORIZON_ARGS (separated by U+001F) and startup adds them.
en="$H/crates/horizon-client/src/entry.rs"
grep -q CRYOXIDE_HORIZON_ARGS "$en" || perl -0pi -e 's|(        command.args\(std::env::args_os\(\).skip\(1\)\);\n)|$1        #[cfg(target_os = "ios")]\n        if let Some(extra) = std::env::var_os("CRYOXIDE_HORIZON_ARGS") {\n            command.args(extra.to_string_lossy().split(\x27\\u{1f}\x27).filter(\|a\| !a.is_empty()));\n        }\n|' "$en"
grep -q CRYOXIDE_HORIZON_ARGS "$en" || { echo "apply.sh: startup arguments line not found" >&2; exit 1; }

# 9. The signed-in account can change while the game runs (the player signs in or
#    out from the app's account button on the title screen), so it's held in a
#    lock, not set once.
au="$H/crates/horizon-client-render/src/auth.rs"
grep -q 'pub fn clear_current' "$au" || perl -0pi -e 's|static CURRENT: OnceLock<Arc<AuthSession>> = OnceLock::new\(\);\n\n/// The account this game was started with \(set once at start\).\npub fn set_current\(session: AuthSession\) \{\n    let _ = CURRENT.set\(Arc::new\(session\)\);\n\}\npub fn current\(\) -> Option<Arc<AuthSession>> \{\n    CURRENT.get\(\).cloned\(\)\n\}|static CURRENT: std::sync::RwLock<Option<Arc<AuthSession>>> = std::sync::RwLock::new(None);\n\n/// The account in use: set at start, and again when the player signs in or out in\n/// CryoxideMC\x27s launcher.\npub fn set_current(session: AuthSession) {\n    if let Ok(mut current) = CURRENT.write() {\n        *current = Some(Arc::new(session));\n    }\n}\n/// Signed out: no account.\npub fn clear_current() {\n    if let Ok(mut current) = CURRENT.write() {\n        *current = None;\n    }\n}\npub fn current() -> Option<Arc<AuthSession>> {\n    CURRENT.read().ok().and_then(\|current\| current.clone())\n}|' "$au"
grep -q 'pub fn clear_current' "$au" || { echo "apply.sh: the account store in auth.rs has changed" >&2; exit 1; }
[ "$(grep -c 'OnceLock' "$au")" = 1 ] && perl -pi -e 's/sync::\{Arc, Mutex, OnceLock\},/sync::{Arc, Mutex},/' "$au"

# 10. The title-screen signal (the app shows its ad there only): one game module,
#     run each idle step on iPhone.
cp "$here/files/cryoxide.rs" "$H/crates/horizon-client/src/game/runtime/cryoxide.rs"
wh="$H/crates/horizon-client/src/game/runtime/window_handler.rs"
grep -q 'cryoxide_poll' "$wh" || perl -0pi -e 's|(    fn about_to_wait\(&mut self, event_loop: &ActiveEventLoop\) \{\n)(        self.idle\(event_loop\);\n)|$1        #[cfg(target_os = "ios")]\n        self.cryoxide_poll(event_loop);\n$2|' "$wh"
grep -q 'cryoxide_poll' "$wh" || { echo "apply.sh: about_to_wait has changed" >&2; exit 1; }

# 11. Touches work Horizon's screens as a mouse does: a touch moves the pointer
#     there and presses, lifting the finger releases. The game draws at the safe
#     area's size, centred on the screen (the app keeps the picture unstretched), so
#     a touch is moved into the drawing first (cryoxide_drawing_point).
grep -q 'WindowEvent::Touch(touch)' "$wh" || perl -0pi -e 's|(    fn window_event\(&mut self, event_loop: &ActiveEventLoop, id: WindowId, event: WindowEvent\) \{\n)|$1        #[cfg(target_os = "ios")]\n        if let WindowEvent::Touch(touch) = &event {\n            let (device_id, position) = (touch.device_id, self.cryoxide_drawing_point(touch.location));\n            let moved = WindowEvent::CursorMoved { device_id, position };\n            let press = \|state\| WindowEvent::MouseInput {\n                device_id,\n                state,\n                button: winit::event::MouseButton::Left,\n            };\n            match touch.phase {\n                winit::event::TouchPhase::Started => {\n                    self.window_event(event_loop, id, moved);\n                    self.window_event(event_loop, id, press(winit::event::ElementState::Pressed));\n                }\n                winit::event::TouchPhase::Moved => self.window_event(event_loop, id, moved),\n                winit::event::TouchPhase::Ended \| winit::event::TouchPhase::Cancelled => {\n                    self.window_event(event_loop, id, moved);\n                    self.window_event(event_loop, id, press(winit::event::ElementState::Released));\n                }\n            }\n            return;\n        }\n|' "$wh"
grep -q 'WindowEvent::Touch(touch)' "$wh" || { echo "apply.sh: window_event has changed" >&2; exit 1; }

# 12. Nothing starts until the launcher's Start: the resource loader waits for it, and
#     the loading screen opens no window (the app's launcher is on screen) until then.
sm="$H/crates/horizon-client/src/game/interface/startup_menu.rs"
grep -q 'cryoxide::wait_for_start' "$sm" || perl -0pi -e 's#(        \.name\("resource-loader"\.into\(\)\)\n        \.spawn\(move \|\| \{\n)#$1            \#[cfg(target_os = "ios")]\n            super::cryoxide::wait_for_start();\n#' "$sm"
grep -q 'cryoxide::wait_for_start' "$sm" || { echo "apply.sh: spawn_loader has changed" >&2; exit 1; }
ls="$H/crates/horizon-client/src/game/runtime/loading_screen.rs"
grep -q 'cryoxide::started' "$ls" || perl -0pi -e 's|(    pub\(super\) fn resumed\(&mut self, event_loop: &ActiveEventLoop\) \{\n        if self\.window\.is_some\(\) \{\n            return;\n        \}\n)|$1        #[cfg(target_os = "ios")]\n        if !super::cryoxide::started() {\n            return;\n        }\n|' "$ls"
grep -q 'cryoxide_waiting' "$ls" || perl -0pi -e 's|(            App::Loading\(loading\) => \{\n)(                loading\.about_to_wait\(event_loop\);\n)|$1                // cryoxide_waiting: on iPhone, check for Start ten times a second, then open\n                // the window that resumed skipped.\n                #[cfg(target_os = "ios")]\n                {\n                    if !super::cryoxide::started() {\n                        event_loop.set_control_flow(ControlFlow::WaitUntil(\n                            Instant::now() + Duration::from_millis(100),\n                        ));\n                        return;\n                    }\n                    if loading.window.is_none() {\n                        loading.resumed(event_loop);\n                    }\n                }\n$2|' "$ls"
[ "$(grep -c 'cryoxide::started' "$ls")" -ge 2 ] || { echo "apply.sh: the loading screen has changed" >&2; exit 1; }

# 13. Setup on iPhone with no PC: Horizon's preparer runs inside the app. iPhone apps can't
#     start programs, so its `java` processes and exporter worker JVMs become calls into the
#     app's one Java VM (OpenJDK Mobile, Zero interpreter, no JIT): jvm_ios.rs and
#     worker_ios.rs. The data generator runs from the extracted server jar with an absolute
#     output folder, as the process's working directory can't follow each step.
hp="$H/crates/horizon-prepare/src"
cp "$here/files/jvm_ios.rs" "$hp/jvm_ios.rs"
cp "$here/files/worker_ios.rs" "$hp/worker_ios.rs"
grep -q 'worker_ios.rs' "$hp/lib.rs" || perl -0pi -e 's|\nmod worker;\n|\n#[cfg(not(target_os = "ios"))]\nmod worker;\n#[cfg(target_os = "ios")]\n#[path = "worker_ios.rs"]\nmod worker;\n#[cfg(target_os = "ios")]\npub mod jvm_ios;\n|' "$hp/lib.rs"
grep -q 'worker_ios.rs' "$hp/lib.rs" || { echo "apply.sh: horizon-prepare's modules have changed" >&2; exit 1; }
grep -q 'jvm_ios::jdk' "$hp/java.rs" || perl -0pi -e 's|(fn find_tools\(major: i64, more: &\[PathBuf\], compiler: bool\) -> Result<Jdk, String> \{\n)|$1    #[cfg(target_os = "ios")]\n    return crate::jvm_ios::jdk(compiler);\n|' "$hp/java.rs"
grep -q 'jvm_ios::java' "$hp/java.rs" || perl -0pi -e 's|(    pub fn java\(&self, args: &\[String\], cwd: Option<&Path>, log: &fs::File\) -> Result<\(\), String> \{\n)|$1        #[cfg(target_os = "ios")]\n        return crate::jvm_ios::java(args, cwd, log);\n|' "$hp/java.rs"
[ "$(grep -c 'jvm_ios::' "$hp/java.rs")" = 2 ] || { echo "apply.sh: horizon-prepare's java.rs has changed" >&2; exit 1; }
grep -q 'server_from_client || cfg!(target_os = "ios")' "$hp/lib.rs" || perl -0pi -e 's#(            let args = if run\.server_from_client) \{\n(                vec!\[\n                    "-cp"\.into\(\),\n                    run\.server_classpath\.clone\(\),\n                    "net\.minecraft\.data\.Main"\.into\(\),\n                    "--reports"\.into\(\),\n                    "--output"\.into\(\),\n)                    "out"\.into\(\),#$1 || cfg!(target_os = "ios") {\n$2                    arg(&datagen.join("out")),#' "$hp/lib.rs"
grep -q 'server_from_client || cfg!(target_os = "ios")' "$hp/lib.rs" || { echo "apply.sh: the data generator step has changed" >&2; exit 1; }

# 14. Setup keeps its progress: when the server exporter lane finishes, its manifest entries
#     are saved, so a run cut short later (out of memory on a phone) doesn't make the next one
#     export them all again (files/prepare_progress.py).
python3 "$here/files/prepare_progress.py" "$hp/lib.rs"
grep -q 'const PROGRESS: &str' "$hp/lib.rs" || { echo "apply.sh: couldn't add setup progress to horizon-prepare" >&2; exit 1; }

# 15. iPhone draws with Metal, as a Mac does: Horizon asked iOS for Vulkan then OpenGL, which it
#     doesn't have. The display reader stays off (UIKit, like AppKit, answers on the main
#     thread only), and the graphics menu offers only Auto. When the window can't start, the
#     loading screen says why once instead of opening another window every frame (iPhone
#     apps can't exit, so the loop that ends on that error never ended).
rd="$H/crates/horizon-client-render/src"
grep -q 'os == "macos" || os == "ios"' "$rd/gfx/device.rs" || perl -0pi -e 's#    if os == "macos" \|\| wgpu_backend \{#    if os == "macos" || os == "ios" || wgpu_backend {#' "$rd/gfx/device.rs"
grep -q 'os == "macos" || os == "ios"' "$rd/gfx/device.rs" || { echo "apply.sh: the renderer's backend order has changed" >&2; exit 1; }
grep -q 'any(target_os = "macos", target_os = "ios")' "$rd/gfx/output_apply.rs" || perl -0pi -e 's|(    fn start\(surface: &Arc<wgpu::Surface<.static>>, adapter: &wgpu::Adapter\) -> Option<Self> \{\n        if cfg!\()target_os = "macos"\)|$1any(target_os = "macos", target_os = "ios"))|' "$rd/gfx/output_apply.rs"
grep -q 'any(target_os = "macos", target_os = "ios")' "$rd/gfx/output_apply.rs" || { echo "apply.sh: the display reader has changed" >&2; exit 1; }
perl -0pi -e 's|(        \} else if cfg!\()target_os = "macos"(\) \{\n            &MACOS)|$1any(target_os = "macos", target_os = "ios")$2|' "$rd/graphics.rs"
grep -q 'cryoxide_window_failed' "$ls" || perl -0pi -e 's|(                    if loading\.window\.is_none\(\)) \{\n                        loading\.resumed\(event_loop\);\n                    \}\n|$1 && loading.error.is_none() {\n                        loading.resumed(event_loop);\n                        // cryoxide_window_failed: said once; the error stays, so no retry.\n                        if let Some(error) = &loading.error {\n                            log::error!("Horizon couldn\x27t open its window: {error}");\n                        }\n                    }\n|' "$ls"
grep -q 'cryoxide_window_failed' "$ls" || { echo "apply.sh: the loading screen's Start wait has changed" >&2; exit 1; }

# 16. Touch controls drive the game through Horizon's virtual controller (the one
#     `horizon-ctl pad` uses): cryoxide.rs sets its state each idle step.
pm="$H/crates/horizon-client/src/game/interface/pad/mod.rs"
grep -q 'pub(in crate::game) injected: PadState' "$pm" || perl -0pi -e 's|\n    injected: PadState,\n|\n    pub(in crate::game) injected: PadState,\n|' "$pm"
grep -q 'pub(in crate::game) injected: PadState' "$pm" || { echo "apply.sh: the virtual controller has changed" >&2; exit 1; }

# 17. The on-screen keyboard types: winit gives its characters as keys with no key code (the
#     text boxes skip those) and Return as "\n"; cryoxide::soft_key makes them the input
#     method's text and the Enter key.
grep -q 'cryoxide::soft_key' "$wh" || perl -0pi -e 's|(    fn window_event\(&mut self, event_loop: &ActiveEventLoop, id: WindowId, event: WindowEvent\) \{\n)|$1        #[cfg(target_os = "ios")]\n        let Some(event) = super::cryoxide::soft_key(event) else {\n            return;\n        };\n|' "$wh"
grep -q 'cryoxide::soft_key' "$wh" || { echo "apply.sh: window_event has changed (soft keyboard)" >&2; exit 1; }

# 18. No second keyboard in chat: Horizon's gamepad OSK must never open on iOS (iOS has its
#     own native soft keyboard).
pmenu="$H/crates/horizon-client/src/game/interface/pad_menu.rs"
grep -q 'cryoxide_no_osk' "$pmenu" || perl -0pi -e 's|(    fn pad_open_keyboard\(&mut self\) \{\n)|$1        // cryoxide_no_osk: iOS uses its native keyboard.\n        #[cfg(target_os = "ios")]\n        return;\n|' "$pmenu"
grep -q 'cryoxide_no_osk' "$pmenu" || { echo "apply.sh: pad_open_keyboard has changed" >&2; exit 1; }

# 19. Sleeping in a bed must not pop up the iOS keyboard (InBedChatScreen opens Screen::Chat).
ime="$H/crates/horizon-client/src/game/interface/ime.rs"
grep -q 'cryoxide_no_bed_ime' "$ime" || perl -0pi -e 's|(        match self\.screen \{\n)(            Screen::Chat \| Screen::CommandBlock \| Screen::Social => true,\n)|$1            // cryoxide_no_bed_ime: do not auto-open the iOS keyboard while sleeping in bed.\n            Screen::Chat if cfg!(target_os = "ios") && (self.ui.in_bed_chat \|\| self.sleeping.is_some()) => false,\n$2|' "$ime"
grep -q 'cryoxide_no_bed_ime' "$ime" || { echo "apply.sh: ime.rs has changed" >&2; exit 1; }

# 20. Title screen mouse works from second 0 (during Loading/StartupMenu) and stays smooth
#     without starving UIKit touch delivery, plus IME typing on startup server screens.
grep -q 'cryoxide_cursor' "$sm" || perl -0pi -e 's|(    pub\(super\) fn handoff\(&mut self, game: &mut Game<._>\) \{\n)|    #[cfg(target_os = "ios")]\n    pub(super) fn cryoxide_cursor(&self) -> (f32, f32) { self.cursor }\n    #[cfg(target_os = "ios")]\n    pub(super) fn cryoxide_pointer(&self) -> (f64, f64) { self.pointer }\n    #[cfg(target_os = "ios")]\n    pub(super) fn cryoxide_text_state(&mut self) -> (bool, String) {\n        if self.options_open {\n            return (self.options.typing(), String::new());\n        }\n        if let Some(title) = self.title.as_mut() {\n            let focused = title.has_caret_field() \|\| title.focused_field().is_some();\n            if !focused { return (false, String::new()); }\n            let mut preview = None;\n            title.edit_focused_text_field(\|f\| preview = Some(f.value.clone()));\n            if let Some(t) = preview { return (true, t); }\n            if let Some((_, v, _)) = title.focused_field() { return (true, v.clone()); }\n            return (true, String::new());\n        }\n        (false, String::new())\n    }\n    #[cfg(target_os = "ios")]\n    pub(super) fn cryoxide_queue_server(&mut self, address: String, name: String) {\n        self.pending = Some(PendingWorldEntry::Server {\n            address,\n            name,\n            cookies: None,\n            lan: false,\n            realm: false,\n            quick_play: false,\n        });\n    }\n$1|' "$sm"
grep -q 'cryoxide_cursor' "$sm" || { echo "apply.sh: startup_menu.rs helpers failed" >&2; exit 1; }

grep -q 'cryoxide_startup_ime' "$sm" || perl -0pi -e 's|(            WindowEvent::CloseRequested => \{\n)|            // cryoxide_startup_ime: commit iOS soft keyboard text during startup menus.\n            #[cfg(target_os = "ios")]\n            WindowEvent::Ime(winit::event::Ime::Commit(text)) => {\n                let clean: String = text.chars().filter(\|c\| !c.is_control()).collect();\n                if !clean.is_empty() {\n                    if self.menu.options_open {\n                        if let Some(gui) = &self.gui {\n                            self.menu.options.type_text(&gui.atlas, &clean);\n                        }\n                    } else if let Some(title) = &mut self.menu.title {\n                        if title.has_caret_field() {\n                            title.type_text(&clean);\n                        } else if let Some((_, value, max)) = title.focused_field() {\n                            clipboard::append_limited(value, &clean, max);\n                            title.search_changed();\n                        }\n                    }\n                }\n            }\n$1|' "$sm"
grep -q 'cryoxide_startup_ime' "$sm" || { echo "apply.sh: startup_menu.rs IME patch failed" >&2; exit 1; }

grep -q 'cryoxide_touch_event' "$ls" || perl -0pi -e 's#(    pub\(super\) fn window_event\(\n        &mut self,\n        event_loop: &ActiveEventLoop,\n        id: WindowId,\n        mut event: WindowEvent,\n    \) \{\n        if self\.window\.as_ref\(\)\.is_none_or\(\|w\| w\.id\(\) != id\) \{\n            return;\n        \}\n)#$1        \#[cfg(target_os = "ios")]\n        let Some(mut event) = super::cryoxide::soft_key(event) else {\n            return;\n        };\n        \#[cfg(target_os = "ios")]\n        if let WindowEvent::Touch(touch) = &event {\n            self.cryoxide_touch_event(event_loop, id, touch);\n            return;\n        }\n        \#[cfg(target_os = "ios")]\n        {\n            event = super::cryoxide::fullscreen_resized(self.window.as_ref(), event);\n        }\n#' "$ls"
grep -q 'cryoxide_touch_event' "$ls" || { echo "apply.sh: loading_screen.rs window_event patch failed" >&2; exit 1; }

grep -q 'cryoxide_poll_loading' "$ls" || perl -0pi -e 's#(        self\.poll_menu_realms\(event_loop\);\n)#        \#[cfg(target_os = "ios")]\n        self.cryoxide_poll_loading(event_loop);\n$1#' "$ls"
grep -q 'cryoxide_poll_loading' "$ls" || { echo "apply.sh: loading_screen.rs about_to_wait patch failed" >&2; exit 1; }

# On iOS, avoid ControlFlow::Poll on the title/loading screen so UIKit touch delivery isn't starved.
grep -q 'cryoxide_ios_flow' "$ls" || perl -0pi -e 's#(        event_loop\.set_control_flow\(ControlFlow::Poll\);\n)#        // cryoxide_ios_flow: yield briefly on iOS so UIKit touch events never lag.\n        \#[cfg(target_os = "ios")]\n        event_loop.set_control_flow(ControlFlow::WaitUntil(Instant::now() + Duration::from_millis(16)));\n        \#[cfg(not(target_os = "ios"))]\n$1#' "$ls"
grep -q 'cryoxide_ios_flow' "$ls" || { echo "apply.sh: loading_screen.rs control flow patch failed" >&2; exit 1; }

grep -q 'cryoxide_fullscreen_resized' "$wh" || perl -0pi -e 's#(        let key = if self\.window\.as_ref\(\)\.is_some_and\(\|w\| w\.id\(\) == id\))#        // cryoxide_fullscreen_resized: always resize to full edge-to-edge outer_size on iOS.\n        \#[cfg(target_os = "ios")]\n        let event = super::cryoxide::fullscreen_resized(self.window.as_ref(), event);\n$1#' "$wh"
grep -q 'cryoxide_fullscreen_resized' "$wh" || { echo "apply.sh: window_handler.rs resized patch failed" >&2; exit 1; }

grep -q 'cryoxide_menu_flow' "$wh" || perl -0pi -e 's|(        event_loop\.set_control_flow\(event_loop::redraw_flow\(\n            &mut self\.frame_drawn,\n            self\.options\.offscreen,\n            Instant::now\(\),\n        \)\);\n)|        // cryoxide_menu_flow: yield briefly on iOS menus/title so touch/mouse stays silky smooth.\n        #[cfg(target_os = "ios")]\n        if !self.playing() {\n            self.frame_drawn = false;\n            event_loop.set_control_flow(ControlFlow::WaitUntil(Instant::now() + Duration::from_millis(16)));\n            return;\n        }\n$1|' "$wh"
grep -q 'cryoxide_menu_flow' "$wh" || { echo "apply.sh: window_handler.rs menu flow patch failed" >&2; exit 1; }

# 21. Always full screen on iOS: size the Metal swapchain to window.outer_size() (edge-to-edge)
#     instead of safe-area window.inner_size().
ss="$H/crates/horizon-client-render/src/gfx/surface_setup.rs"
grep -q 'cryoxide_outer_size' "$ss" || perl -0pi -e 's|(                caps,\n)                window\.inner_size\(\),\n|$1                // cryoxide_outer_size: full edge-to-edge screen on iOS.\n                if cfg!(target_os = "ios") { window.outer_size() } else { window.inner_size() },\n|' "$ss"
grep -q 'cryoxide_outer_size' "$ss" || { echo "apply.sh: surface_setup.rs outer_size patch failed" >&2; exit 1; }

# 22. Cryoxide Mobile-First UI & De-Horizon Rebrand: mobile Video Settings tabs,
#     touch-friendly row/button sizes, CryoxideMC header mark, and PC-only clutter removed.
python3 "$here/files/cryoxide_mobile_ui.py" "$H"

# 23. Distant Horizons (Native Rust LOD) tuned for iPhone & older iPads (RAM/thread caps).
python3 "$here/files/cryoxide_lod.py" "$H"

# 24. iOS Metal shader pack hardening (caps desktop shadowMapResolution at 2048px on iOS).
python3 "$here/files/cryoxide_shaders.py" "$H"

# 8. CryoxideMC's own crate, the static library the app links, in the workspace.
rm -rf "$H/crates/cryoxide-horizon"
cp -R "$here/cryoxide-horizon" "$H/crates/cryoxide-horizon"
grep -q '"crates/cryoxide-horizon"' "$H/Cargo.toml" || perl -0pi -e 's|members = \[\n|members = [\n    "crates/cryoxide-horizon",\n|' "$H/Cargo.toml"
grep -q '"crates/cryoxide-horizon"' "$H/Cargo.toml" || { echo "apply.sh: couldn't add cryoxide-horizon to the workspace" >&2; exit 1; }

echo "CryoxideMC changes applied to $H"
