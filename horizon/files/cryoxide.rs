// game-module-visibility: pub
// game-module-cfg: target_os = "ios"
//! CryoxideMC (iPhone): Horizon waits for the launcher's Start before it opens its window
//! or loads anything, tells the app when the title screen appears or goes, and takes the
//! app's touch controls (a virtual controller: Horizon's own pad input), camera turns,
//! hotbar picks, and a hardware keyboard and mouse (GCKeyboard, GCMouse): keys as the
//! window's own key events, the mouse turning the view as a grabbed pointer does. A CryoxideMC
//! change to Horizon, under Horizon's licence (GNU LGPL v3 or later).
use super::*;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::{Condvar, Mutex};

static STARTED: AtomicBool = AtomicBool::new(false);
static START_GATE: (Mutex<bool>, Condvar) = (Mutex::new(false), Condvar::new());

/// The launcher's Start: Horizon opens its window and loads the game.
pub fn start() {
    STARTED.store(true, Ordering::Release);
    let (lock, ready) = &START_GATE;
    if let Ok(mut started) = lock.lock() {
        *started = true;
    }
    ready.notify_all();
}

/// Whether Start was tapped.
pub fn started() -> bool {
    STARTED.load(Ordering::Acquire)
}

/// Blocks the calling (worker) thread until Start: the resource loader waits here.
pub fn wait_for_start() {
    let (lock, ready) = &START_GATE;
    let Ok(mut started) = lock.lock() else { return };
    while !*started {
        match ready.wait(started) {
            Ok(guard) => started = guard,
            Err(_) => return,
        }
    }
}

static AT_TITLE: AtomicBool = AtomicBool::new(false);
static TITLE_LISTENER: Mutex<Option<fn(bool)>> = Mutex::new(None);

/// `listener(true)` when the title screen appears, `listener(false)` when it goes.
pub fn on_title(listener: fn(bool)) {
    if let Ok(mut slot) = TITLE_LISTENER.lock() {
        *slot = Some(listener);
    }
}

/// Whether the title screen is showing (no world open).
pub fn at_title() -> bool {
    AT_TITLE.load(Ordering::Relaxed)
}

/// What the touch controls hold: the virtual controller's buttons (`Button::bit`, the order
/// of `Button::ALL`), its left stick and triggers, the camera turn not yet applied, and a
/// hotbar slot picked.
#[derive(Default)]
struct Touch {
    buttons: u32,
    left: [f32; 2],
    triggers: [f32; 2],
    look: (f64, f64),
    slot: Option<u8>,
    /// The mouse: its turn (raw counts, as a grabbed pointer's), buttons held (bit 0 left,
    /// 1 right, 2 middle) and wheel steps not yet applied.
    mouse_look: (f64, f64),
    mouse_buttons: u8,
    wheel: (f64, f64),
    /// Hardware mouse movement & clicks while in menus / title screen.
    menu_mouse_delta: (f64, f64),
    menu_mouse_buttons: Vec<(u8, bool)>,
    /// Window events from the hardware keyboard, in order.
    events: Vec<winit::event::WindowEvent>,
}
static TOUCH: Mutex<Touch> = Mutex::new(Touch {
    buttons: 0,
    left: [0.0; 2],
    triggers: [0.0; 2],
    look: (0.0, 0.0),
    slot: None,
    mouse_look: (0.0, 0.0),
    mouse_buttons: 0,
    wheel: (0.0, 0.0),
    menu_mouse_delta: (0.0, 0.0),
    menu_mouse_buttons: Vec::new(),
    events: Vec::new(),
});
static PLAYING: AtomicBool = AtomicBool::new(false);
/// The hotbar as the app needs it: the GUI scale and the drawing size in pixels.
static HOTBAR: Mutex<(u32, u32, u32)> = Mutex::new((0, 0, 0));
/// `Entity.turn` units (0.15 degrees each) per point a finger drags.
const LOOK_PER_POINT: f64 = 3.0;

/// The touch controls' controller: buttons held, left stick ([x, y], right and up positive)
/// and triggers (0..1: use, attack).
pub fn touch_pad(buttons: u32, left: [f32; 2], triggers: [f32; 2]) {
    if let Ok(mut touch) = TOUCH.lock() {
        touch.buttons = buttons;
        touch.left = left;
        touch.triggers = triggers;
    }
}

/// A finger dragged the camera by (dx, dy) points.
pub fn touch_look(dx: f64, dy: f64) {
    if let Ok(mut touch) = TOUCH.lock() {
        touch.look.0 += dx;
        touch.look.1 += dy;
    }
}

/// A hotbar slot (0 to 8) tapped.
pub fn touch_slot(slot: u8) {
    if let Ok(mut touch) = TOUCH.lock() {
        touch.slot = Some(slot.min(8));
    }
}

/// A hardware key, as the window's own key event (built by the app's crate).
pub fn key_event(event: winit::event::WindowEvent) {
    if let Ok(mut touch) = TOUCH.lock() {
        touch.events.push(event);
    }
}

/// The mouse moved (dx, dy) counts, right and down positive.
pub fn mouse_move(dx: f64, dy: f64) {
    if let Ok(mut touch) = TOUCH.lock() {
        touch.mouse_look.0 += dx;
        touch.mouse_look.1 += dy;
    }
}

/// A mouse button (0 left, 1 right, 2 middle) went down or up.
pub fn mouse_button(button: u8, down: bool) {
    if let Ok(mut touch) = TOUCH.lock() {
        let bit = 1 << button.min(7);
        if down {
            touch.mouse_buttons |= bit;
        } else {
            touch.mouse_buttons &= !bit;
        }
    }
}

/// Hardware mouse movement while in a menu or on the title screen.
pub fn menu_mouse_move(dx: f64, dy: f64) {
    if let Ok(mut touch) = TOUCH.lock() {
        touch.menu_mouse_delta.0 += dx;
        touch.menu_mouse_delta.1 += dy;
    }
}

/// Hardware mouse button while in a menu or on the title screen.
pub fn menu_mouse_button(button: u8, down: bool) {
    if let Ok(mut touch) = TOUCH.lock() {
        touch.menu_mouse_buttons.push((button, down));
    }
}

/// The wheel turned (dx, dy) steps, up positive.
pub fn mouse_wheel(dx: f64, dy: f64) {
    if let Ok(mut touch) = TOUCH.lock() {
        touch.wheel.0 += dx;
        touch.wheel.1 += dy;
    }
}

/// A screen is open over a world (inventory, chest, chat, pause): the app offers Back.
static MENU_OVER_WORLD: AtomicBool = AtomicBool::new(false);
/// Any screen is up (the title too): the app draws the pointer.
static POINTER_SHOWN: AtomicBool = AtomicBool::new(false);
/// Specifically the Pause menu is open (hide Back button, show Cryoxide Customize button).
static PAUSED_SCREEN: AtomicBool = AtomicBool::new(false);
/// The game's pointer in pixels, for the app to draw (iPhone shows none).
static POINTER: Mutex<(f32, f32)> = Mutex::new((0.0, 0.0));

/// Bit 1: a screen is open over a world. Bit 2: the pointer is wanted (any screen, the title
/// too). Bit 4: specifically the Pause menu (`Screen::Paused`). And where the pointer is in pixels.
pub fn menu_over_world() -> (u32, f32, f32) {
    let (x, y) = POINTER.lock().map(|p| *p).unwrap_or_default();
    let flags = MENU_OVER_WORLD.load(Ordering::Relaxed) as u32
        | ((POINTER_SHOWN.load(Ordering::Relaxed) as u32) << 1)
        | ((PAUSED_SCREEN.load(Ordering::Relaxed) as u32) << 2);
    (flags, x, y)
}

/// In play, the crosshair is on an entity: a tap hits it rather than using the held item.
static AIMING_AT_ENTITY: AtomicBool = AtomicBool::new(false);

pub fn aiming_at_entity() -> bool {
    AIMING_AT_ENTITY.load(Ordering::Relaxed)
}

static TEXT_FOCUSED: AtomicBool = AtomicBool::new(false);

/// A text box (chat, a sign, a search) has the focus: the app offers the keyboard.
pub fn text_focused() -> bool {
    TEXT_FOCUSED.load(Ordering::Relaxed)
}

/// What kind of text field is focused: 0 = none, 1 = in-game chat (show Send),
/// 2 = server tab / title / sign / search / other (show Close Keyboard).
static INPUT_CONTEXT: AtomicU32 = AtomicU32::new(0);
static INPUT_TEXT: Mutex<String> = Mutex::new(String::new());
static IN_BED: AtomicBool = AtomicBool::new(false);

pub fn input_context() -> u32 {
    INPUT_CONTEXT.load(Ordering::Relaxed)
}

pub fn input_text() -> String {
    INPUT_TEXT.lock().map(|s| s.clone()).unwrap_or_default()
}

pub fn in_bed() -> bool {
    IN_BED.load(Ordering::Relaxed)
}

/// Live HUD telemetry for the Mod Bar: (fps, x, y, z, has_pos).
static HUD_STATS: Mutex<(f32, f64, f64, f64, bool)> = Mutex::new((0.0, 0.0, 0.0, 0.0, false));

pub fn hud_stats() -> (f32, f64, f64, f64, bool) {
    HUD_STATS.lock().map(|s| *s).unwrap_or_default()
}

/// Live presence for the Friends service: ("menu" | "singleplayer" | "server", server_address).
static PRESENCE: Mutex<(String, String)> = Mutex::new((String::new(), String::new()));

pub fn presence_state() -> (String, String) {
    PRESENCE
        .lock()
        .map(|p| {
            let status = if p.0.is_empty() {
                "menu".to_owned()
            } else {
                p.0.clone()
            };
            (status, p.1.clone())
        })
        .unwrap_or_else(|_| ("menu".to_owned(), String::new()))
}

/// Optimization mod bitflags pushed from Swift (ControlsConfig) before startup and live in-game:
/// - bit 0 (1):  CryoRender (Sodium + EntityCulling + ImmediatelyFast-style)
/// - bit 1 (2):  CryoMem (FerriteCore-style texture budget cap, SDR buffers, heap compaction)
/// - bit 2 (4):  CryoDynamic (Dynamic Resolution 75-100% targeting 60 FPS)
/// - bit 3 (8):  CryoTick (Lithium-style Parallel Tick + efficient frame pacing)
/// - bit 4 (16): Cool Phone / Battery Saver (30 FPS menus, 60 FPS cap, lighter thread pools)
/// Default: CryoRender + CryoMem + CryoDynamic + CryoTick ON (0b01111 = 15).
static OPT_FLAGS: AtomicU32 = AtomicU32::new(0b0_1111);
static OPT_DIRTY: AtomicBool = AtomicBool::new(true);
static PURGE_REQUESTED: AtomicBool = AtomicBool::new(false);
static LAST_COMPACT: Mutex<Option<std::time::Instant>> = Mutex::new(None);

const OPT_CRYO_RENDER: u32 = 1 << 0;
const OPT_CRYO_MEM: u32 = 1 << 1;
const OPT_CRYO_DYNAMIC: u32 = 1 << 2;
const OPT_CRYO_TICK: u32 = 1 << 3;
const OPT_COOL_MODE: u32 = 1 << 4;

/// Updates the active optimization mod flags from Swift (effective at startup and live in-game).
pub fn set_optimizations(flags: u32) {
    OPT_FLAGS.store(flags, Ordering::Relaxed);
    OPT_DIRTY.store(true, Ordering::Relaxed);
}

/// Requests an immediate FerriteCore-style heap & cache compaction (also triggered on iOS memory warnings).
pub fn request_memory_purge() {
    PURGE_REQUESTED.store(true, Ordering::Relaxed);
    horizon_threads::release_free_memory();
}

/// Applies CryoRender / CryoMem / CryoDynamic / CryoTick flags onto Horizon's `Settings`.
fn apply_opt_flags(settings: &mut horizon_client::settings::Settings, flags: u32) {
    use horizon_client::graphics::{
        EntityCullingMode, GpuCullingMode, HdrMode, LeafCullingMode, Pacing, ParallelTickMode,
        ParticleCullingMode,
    };
    let g = &mut settings.horizon;

    // 1. CryoRender (Sodium + EntityCulling + ImmediatelyFast-style)
    if flags & OPT_CRYO_RENDER != 0 {
        g.cave_culling = true;
        g.gpu_culling = GpuCullingMode::Auto;
        g.entity_culling = EntityCullingMode::Asynchronous;
        g.entity_culling_precheck = 32;
        g.particle_culling = ParticleCullingMode::Asynchronous;
        g.leaf_culling = LeafCullingMode::Hidden;
        g.translucent_batching = true;
        g.cache_chests = true;
        g.cache_shulker_boxes = true;
        g.cache_signs = true;
        g.cache_decorated_pots = true;
        g.cache_bells = true;
        g.cache_banners = true;
        g.cache_copper_golem_statues = true;
        g.chunk_updates = 4;
        g.upload_budget_kib = 1536;
    } else {
        g.gpu_culling = GpuCullingMode::Off;
        g.entity_culling = EntityCullingMode::Off;
        g.particle_culling = ParticleCullingMode::Off;
        g.leaf_culling = LeafCullingMode::Off;
        g.cache_chests = false;
        g.cache_shulker_boxes = false;
        g.cache_decorated_pots = false;
        g.cache_bells = false;
        g.cache_banners = false;
        g.cache_copper_golem_statues = false;
        g.chunk_updates = 0;
        g.upload_budget_kib = 0;
    }

    // 2. CryoMem (FerriteCore-style RAM & Anti-Jetsam protection for iOS)
    if flags & OPT_CRYO_MEM != 0 {
        g.texture_budget_mib = 96;
        g.pbr_budget_mib = 16;
        g.hdr = HdrMode::Off;
        g.lod_distance = 0;
        settings.menu_blur = 0;
        if settings.render_distance > 12 {
            settings.render_distance = 12;
        }
        if settings.simulation_distance > 8 {
            settings.simulation_distance = 8;
        }
    } else {
        g.texture_budget_mib = 0;
        g.pbr_budget_mib = 0;
        settings.menu_blur = 0;
    }

    // 3. CryoDynamic (Dynamic Resolution scaling 75%..100% targeting 60 FPS)
    if flags & OPT_CRYO_DYNAMIC != 0 {
        g.dynamic_resolution = true;
        g.resolution_scale = 75;
        g.target_fps = 60;
    } else {
        g.dynamic_resolution = false;
        g.resolution_scale = 100;
    }

    // 4. CryoTick (Lithium-style Parallel Tick & efficient frame pacing)
    if flags & OPT_CRYO_TICK != 0 {
        g.parallel_tick = ParallelTickMode::Auto;
        g.pacing = Pacing::Efficient;
    } else {
        g.parallel_tick = ParallelTickMode::Off;
    }

    // 5. Cool Phone / Battery Saver mode
    g.battery = flags & OPT_COOL_MODE != 0;
}

/// A server address requested by the Friends UI for 1-tap joining.
static PENDING_JOIN: Mutex<Option<String>> = Mutex::new(None);

pub fn join_server(address: String) {
    let trimmed = address.trim().to_owned();
    if trimmed.is_empty() {
        return;
    }
    if let Ok(mut slot) = PENDING_JOIN.lock() {
        *slot = Some(trimmed);
    }
}

/// The on-screen keyboard's keys as Horizon reads them. winit gives each typed character as a
/// key with no key code, which the text boxes skip, and Return as "\n": a character becomes
/// the input method's committed text (as a desktop IME's reaches the box), and Return the
/// Enter key. None drops the event (a character's release).
pub(super) fn soft_key(event: winit::event::WindowEvent) -> Option<winit::event::WindowEvent> {
    use winit::event::{ElementState, Ime, WindowEvent};
    use winit::keyboard::{Key, KeyCode, NamedKey, PhysicalKey};
    let WindowEvent::KeyboardInput {
        device_id,
        mut event,
        is_synthetic,
    } = event
    else {
        return Some(event);
    };
    if !matches!(event.physical_key, PhysicalKey::Unidentified(_)) {
        return Some(WindowEvent::KeyboardInput {
            device_id,
            event,
            is_synthetic,
        });
    }
    let Key::Character(text) = &event.logical_key else {
        return Some(WindowEvent::KeyboardInput {
            device_id,
            event,
            is_synthetic,
        });
    };
    if text == "\n" || text == "\r" {
        event.physical_key = PhysicalKey::Code(KeyCode::Enter);
        event.logical_key = Key::Named(NamedKey::Enter);
        event.text = None;
        return Some(WindowEvent::KeyboardInput {
            device_id,
            event,
            is_synthetic,
        });
    }
    (event.state == ElementState::Pressed).then(|| WindowEvent::Ime(Ime::Commit(text.to_string())))
}

/// In a world with nothing over it: the touch controls show.
pub fn playing() -> bool {
    PLAYING.load(Ordering::Relaxed)
}

/// (GUI scale, drawing width, drawing height): where the hotbar is.
pub fn hotbar() -> (u32, u32, u32) {
    HOTBAR.lock().map(|h| *h).unwrap_or_default()
}

/// Maps a physical touch location on the full-screen window to the renderer's drawing coordinates.
/// Once the renderer is sized to `window.outer_size()` (full screen), dx and dy are 0.
pub(super) fn drawing_point_for(
    window: Option<&Arc<Window>>,
    renderer: Option<&Renderer>,
    at: winit::dpi::PhysicalPosition<f64>,
) -> winit::dpi::PhysicalPosition<f64> {
    let Some(window) = window else {
        return at;
    };
    let outer = window.outer_size();
    let (rw, rh) = renderer.map_or((outer.width, outer.height), |r| {
        (r.config.width, r.config.height)
    });
    let dx = (f64::from(outer.width) - f64::from(rw)).max(0.0) / 2.0;
    let dy = (f64::from(outer.height) - f64::from(rh)).max(0.0) / 2.0;
    winit::dpi::PhysicalPosition::new(at.x - dx, at.y - dy)
}

/// Ensures the Metal surface always matches the full edge-to-edge screen (`window.outer_size()`),
/// so Minecraft goes full screen immediately without needing to tilt the phone.
pub(super) fn sync_fullscreen_surface(window: Option<&Arc<Window>>, renderer: Option<&mut Renderer>) {
    let (Some(window), Some(renderer)) = (window, renderer) else {
        return;
    };
    let outer = window.outer_size();
    if outer.width > 0
        && outer.height > 0
        && (renderer.config.width != outer.width || renderer.config.height != outer.height)
    {
        renderer.resize(outer.width, outer.height);
    }
}

/// Upgrades a winit `Resized` event on iOS from safe-area `inner_size` to full-screen `outer_size`.
pub(super) fn fullscreen_resized(
    window: Option<&Arc<Window>>,
    event: winit::event::WindowEvent,
) -> winit::event::WindowEvent {
    if let winit::event::WindowEvent::Resized(size) = event {
        if let Some(window) = window {
            let outer = window.outer_size();
            if outer.width > 0 && outer.height > 0 {
                return winit::event::WindowEvent::Resized(outer);
            }
        }
        return winit::event::WindowEvent::Resized(size);
    }
    event
}

fn mouse_button_from_u8(button: u8) -> winit::event::MouseButton {
    match button {
        1 => winit::event::MouseButton::Right,
        2 => winit::event::MouseButton::Middle,
        _ => winit::event::MouseButton::Left,
    }
}

fn store_input_text(text: String) {
    if let Ok(mut slot) = INPUT_TEXT.lock() {
        *slot = text;
    }
}

fn store_presence(status: &str, server: &str) {
    if let Ok(mut slot) = PRESENCE.lock() {
        if slot.0 != status {
            slot.0.clear();
            slot.0.push_str(status);
        }
        if slot.1 != server {
            slot.1.clear();
            slot.1.push_str(server);
        }
    }
}

/// Tracks IME state during the startup loading screen so typing in Multiplayer / Add Server
/// works immediately without waiting ~30 seconds for resource handoff.
static LOADING_IME_ALLOWED: AtomicBool = AtomicBool::new(false);

impl Loading {
    /// Converts iOS touches on the startup title screen into mouse move + left click immediately.
    pub(super) fn cryoxide_touch_event(
        &mut self,
        event_loop: &ActiveEventLoop,
        id: WindowId,
        touch: &winit::event::Touch,
    ) {
        let device_id = touch.device_id;
        let position = drawing_point_for(self.window.as_ref(), self.renderer.as_ref(), touch.location);
        let moved = winit::event::WindowEvent::CursorMoved {
            device_id,
            position,
        };
        let press = |state| winit::event::WindowEvent::MouseInput {
            device_id,
            state,
            button: winit::event::MouseButton::Left,
        };
        match touch.phase {
            winit::event::TouchPhase::Started => {
                self.window_event(event_loop, id, moved);
                self.window_event(event_loop, id, press(winit::event::ElementState::Pressed));
            }
            winit::event::TouchPhase::Moved => {
                self.window_event(event_loop, id, moved);
            }
            winit::event::TouchPhase::Ended | winit::event::TouchPhase::Cancelled => {
                self.window_event(event_loop, id, moved);
                self.window_event(event_loop, id, press(winit::event::ElementState::Released));
            }
        }
    }

    /// Runs each idle step during startup loading so the pointer, keyboard, fullscreen surface,
    /// and hardware mouse work from frame 1 (no 30-second wait).
    pub(super) fn cryoxide_poll_loading(&mut self, event_loop: &ActiveEventLoop) {
        if OPT_DIRTY.swap(false, Ordering::Relaxed) {
            let flags = OPT_FLAGS.load(Ordering::Relaxed);
            apply_opt_flags(&mut self.settings, flags);
            self.apply_menu_settings();
        }
        sync_fullscreen_surface(self.window.as_ref(), self.renderer.as_mut());
        PLAYING.store(false, Ordering::Relaxed);
        MENU_OVER_WORLD.store(false, Ordering::Relaxed);
        PAUSED_SCREEN.store(false, Ordering::Relaxed);
        IN_BED.store(false, Ordering::Relaxed);
        POINTER_SHOWN.store(self.window.is_some(), Ordering::Relaxed);
        store_presence("menu", "");

        if let Some(renderer) = self.renderer.as_ref() {
            let size = [renderer.config.width, renderer.config.height];
            let batch = HudBatch::new(size, self.settings.gui_scale_inputs());
            let scale = batch.scale;
            if let Ok(mut hotbar) = HOTBAR.lock() {
                *hotbar = (scale as u32, size[0], size[1]);
            }
            let cursor = self.menu.cryoxide_cursor();
            if let Ok(mut pointer) = POINTER.lock() {
                *pointer = (cursor.0 * scale, cursor.1 * scale);
            }
        }

        // Sync IME & live text preview on the startup title/server screens.
        let (focused, preview) = self.menu.cryoxide_text_state();
        TEXT_FOCUSED.store(focused, Ordering::Relaxed);
        INPUT_CONTEXT.store(if focused { 2 } else { 0 }, Ordering::Relaxed);
        store_input_text(preview);
        if LOADING_IME_ALLOWED.swap(focused, Ordering::Relaxed) != focused
            && let Some(window) = &self.window
        {
            window.set_ime_allowed(focused);
        }

        // Queue a 1-tap server join requested from Friends before handoff.
        if self.menu.pending.is_none()
            && let Some(addr) = PENDING_JOIN.lock().ok().and_then(|mut s| s.take())
        {
            let name = self
                .options
                .as_ref()
                .map(|o| o.player_name())
                .unwrap_or_else(|| "Player".to_owned());
            self.menu.cryoxide_queue_server(addr, name);
        }

        // Forward hardware keyboard, scroll wheel, and hardware mouse events to the startup menu.
        let (events, wheel, delta, buttons) = {
            let Ok(mut touch) = TOUCH.lock() else { return };
            let events = std::mem::take(&mut touch.events);
            let wheel = std::mem::take(&mut touch.wheel);
            let delta = std::mem::take(&mut touch.menu_mouse_delta);
            let buttons = std::mem::take(&mut touch.menu_mouse_buttons);
            (events, wheel, delta, buttons)
        };
        let Some(id) = self.window.as_ref().map(|w| w.id()) else {
            return;
        };
        if delta != (0.0, 0.0) {
            let (w, h) = self
                .renderer
                .as_ref()
                .map_or((1280.0, 720.0), |r| (f64::from(r.config.width), f64::from(r.config.height)));
            let cur = self.menu.cryoxide_pointer();
            let nx = (cur.0 + delta.0).clamp(0.0, (w - 1.0).max(0.0));
            let ny = (cur.1 + delta.1).clamp(0.0, (h - 1.0).max(0.0));
            let moved = winit::event::WindowEvent::CursorMoved {
                device_id: winit::event::DeviceId::dummy(),
                position: winit::dpi::PhysicalPosition::new(nx, ny),
            };
            self.window_event(event_loop, id, moved);
        }
        for (btn, down) in buttons {
            let ev = winit::event::WindowEvent::MouseInput {
                device_id: winit::event::DeviceId::dummy(),
                state: if down {
                    winit::event::ElementState::Pressed
                } else {
                    winit::event::ElementState::Released
                },
                button: mouse_button_from_u8(btn),
            };
            self.window_event(event_loop, id, ev);
        }
        for event in events {
            self.window_event(event_loop, id, event);
        }
        if wheel != (0.0, 0.0) {
            let event = winit::event::WindowEvent::MouseWheel {
                device_id: winit::event::DeviceId::dummy(),
                delta: winit::event::MouseScrollDelta::LineDelta(wheel.0 as f32, wheel.1 as f32),
                phase: winit::event::TouchPhase::Moved,
            };
            self.window_event(event_loop, id, event);
        }
    }
}

impl Game<'_> {
    /// Reads the live text in the currently focused text box so the iOS keyboard bar can display it.
    fn cryoxide_focused_text(&mut self) -> String {
        if !self.ime_allowed {
            return String::new();
        }
        if self.title_input_active()
            && let Some(title) = self.title.as_mut()
        {
            let mut text = None;
            title.edit_focused_text_field(|field| {
                text = Some(field.value.clone());
            });
            if let Some(t) = text {
                return t;
            }
            if let Some((_, value, _)) = title.focused_field() {
                return value.clone();
            }
            return String::new();
        }
        match self.screen {
            Screen::Chat => self
                .ui
                .chat_screen
                .as_ref()
                .map(|s| s.input.value.clone())
                .unwrap_or_default(),
            Screen::CommandBlock => self
                .command_block_screen
                .as_ref()
                .map(|s| s.command.input.value.clone())
                .unwrap_or_default(),
            Screen::Social => self.social.search.value.clone(),
            Screen::DebugOptions => self
                .debug_options
                .as_ref()
                .map(|s| s.search.value.clone())
                .unwrap_or_default(),
            Screen::Creative if self.creative_screen.tab().search => {
                self.creative_screen.search.value.clone()
            }
            Screen::Inventory if self.recipe_search_focused() => self
                .recipe_ui
                .search
                .as_ref()
                .map(|s| s.value.clone())
                .unwrap_or_default(),
            Screen::Inventory if self.station_typing() => self
                .station
                .as_ref()
                .map(|s| s.rename.value.clone())
                .unwrap_or_default(),
            _ => String::new(),
        }
    }

    /// The touch controls, each idle step: in play their controller drives the game, as
    /// `horizon-ctl pad` does; out of it everything they held lets go.
    fn cryoxide_touch(&mut self, event_loop: &ActiveEventLoop) {
        let playing = self.playing() && self.player.is_some();
        let was = PLAYING.swap(playing, Ordering::Relaxed);
        if let (Some(scale), Some(renderer)) = (self.gui_scale(), self.renderer.as_ref())
            && let Ok(mut hotbar) = HOTBAR.lock()
        {
            *hotbar = (scale, renderer.config.width, renderer.config.height);
        }
        let Ok(mut touch) = TOUCH.lock() else { return };
        // The keyboard's keys, everywhere: play, menus, chat.
        let events = std::mem::take(&mut touch.events);
        let wheel = std::mem::take(&mut touch.wheel);
        let menu_delta = std::mem::take(&mut touch.menu_mouse_delta);
        let menu_buttons = std::mem::take(&mut touch.menu_mouse_buttons);
        if !playing {
            if was {
                self.pad.injected = horizon_client::gamepad::PadState::default();
            }
            // Out of play the controls let go; the wheel and hardware mouse work menus.
            *touch = Touch::default();
            drop(touch);
            self.cryoxide_menu_mouse(event_loop, menu_delta, menu_buttons);
            self.cryoxide_window_events(event_loop, events, wheel);
            return;
        }
        if !was {
            // Touch play has no controller to show the buttons of.
            self.settings.controller.guide_detail = horizon_client::gamepad::GuideDetail::Off;
        }
        // Let the iOS touch controls manage Hold vs Toggle sneak cleanly without double-toggling.
        self.settings.controller.toggle_sneak = false;
        self.settings.toggle_crouch = false;

        // The mouse plays through the same controller: left attacks, right uses, the middle
        // button picks the block (a click on iPhone would only try to grab the pointer).
        use horizon_client::gamepad::Button;
        let mouse = touch.mouse_buttons;
        let mut buttons = touch.buttons;
        if mouse & 4 != 0 {
            buttons |= 1 << Button::DPadLeft as u32;
        }
        self.pad.injected = horizon_client::gamepad::PadState {
            buttons,
            left: touch.left,
            right: [0.0; 2],
            triggers: [
                if mouse & 2 != 0 { 1.0 } else { touch.triggers[0] },
                if mouse & 1 != 0 { 1.0 } else { touch.triggers[1] },
            ],
        };
        // The wheel steps through the hotbar, down to the right (`Inventory.swapPaint`).
        let steps = wheel.1.round() as i64;
        if steps != 0 {
            self.selected = (self.selected as i64 - steps).rem_euclid(9) as usize;
        }
        let (mx, my) = std::mem::take(&mut touch.mouse_look);
        let (dx, dy) = std::mem::take(&mut touch.look);
        if let Some(slot) = touch.slot.take() {
            self.selected = usize::from(slot);
        }
        drop(touch);
        if dx != 0.0 || dy != 0.0 {
            self.look_turn(dx * LOOK_PER_POINT, dy * LOOK_PER_POINT);
        }
        if mx != 0.0 || my != 0.0 {
            // MouseHandler.turnPlayer's scale from Mouse Sensitivity.
            let f = f64::from(self.settings.sensitivity) * 0.6 + 0.2;
            let scale = f * f * f * 8.0;
            let my = if self.settings.invert_y { -my } else { my };
            self.look_turn(mx * scale, my * scale);
        }
        self.cryoxide_window_events(event_loop, events, (0.0, 0.0));
    }

    /// Drives the menu cursor from a hardware Bluetooth/USB mouse when not in gameplay.
    fn cryoxide_menu_mouse(
        &mut self,
        event_loop: &ActiveEventLoop,
        delta: (f64, f64),
        buttons: Vec<(u8, bool)>,
    ) {
        use winit::application::ApplicationHandler as _;
        let Some(id) = self.window.as_ref().map(|w| w.id()) else {
            return;
        };
        if delta != (0.0, 0.0) {
            let (w, h) = self
                .renderer
                .as_ref()
                .map_or((1280.0, 720.0), |r| (f64::from(r.config.width), f64::from(r.config.height)));
            let scale = f64::from(self.gui_scale().unwrap_or(1));
            let cur_x = f64::from(self.cursor.0) * scale;
            let cur_y = f64::from(self.cursor.1) * scale;
            let nx = (cur_x + delta.0).clamp(0.0, (w - 1.0).max(0.0));
            let ny = (cur_y + delta.1).clamp(0.0, (h - 1.0).max(0.0));
            let moved = winit::event::WindowEvent::CursorMoved {
                device_id: winit::event::DeviceId::dummy(),
                position: winit::dpi::PhysicalPosition::new(nx, ny),
            };
            self.window_event(event_loop, id, moved);
        }
        for (btn, down) in buttons {
            let ev = winit::event::WindowEvent::MouseInput {
                device_id: winit::event::DeviceId::dummy(),
                state: if down {
                    winit::event::ElementState::Pressed
                } else {
                    winit::event::ElementState::Released
                },
                button: mouse_button_from_u8(btn),
            };
            self.window_event(event_loop, id, ev);
        }
    }

    /// Hands the keyboard's key events, and a wheel turn, to the window's own handling.
    fn cryoxide_window_events(
        &mut self,
        event_loop: &ActiveEventLoop,
        events: Vec<winit::event::WindowEvent>,
        wheel: (f64, f64),
    ) {
        use winit::application::ApplicationHandler as _;
        let Some(id) = self.window.as_ref().map(|w| w.id()) else {
            return;
        };
        for event in events {
            self.window_event(event_loop, id, event);
        }
        if wheel != (0.0, 0.0) {
            let event = winit::event::WindowEvent::MouseWheel {
                device_id: winit::event::DeviceId::dummy(),
                delta: winit::event::MouseScrollDelta::LineDelta(wheel.0 as f32, wheel.1 as f32),
                phase: winit::event::TouchPhase::Moved,
            };
            self.window_event(event_loop, id, event);
        }
    }

    /// A touch on the screen, mapped into the game's drawing.
    pub(super) fn cryoxide_drawing_point(
        &self,
        at: winit::dpi::PhysicalPosition<f64>,
    ) -> winit::dpi::PhysicalPosition<f64> {
        drawing_point_for(self.window.as_ref(), self.renderer.as_ref(), at)
    }

    pub(super) fn cryoxide_poll(&mut self, event_loop: &ActiveEventLoop) {
        sync_fullscreen_surface(self.window.as_ref(), self.renderer.as_mut());

        // Apply CryoRender / CryoMem / CryoDynamic / CryoTick changes live whenever toggled.
        let opt_flags = OPT_FLAGS.load(Ordering::Relaxed);
        if OPT_DIRTY.swap(false, Ordering::Relaxed) {
            apply_opt_flags(&mut self.settings, opt_flags);
            self.apply_settings();
        }

        // CryoMem active heap & cache compaction: runs on explicit purge / iOS memory warnings,
        // and periodically every 30s when CryoMem is enabled.
        let manual_purge = PURGE_REQUESTED.swap(false, Ordering::Relaxed);
        let periodic_purge = (opt_flags & OPT_CRYO_MEM != 0)
            && LAST_COMPACT
                .lock()
                .ok()
                .is_some_and(|slot| slot.is_none_or(|t| t.elapsed() >= Duration::from_secs(30)));
        if manual_purge || periodic_purge {
            if let Ok(mut slot) = LAST_COMPACT.lock() {
                *slot = Some(std::time::Instant::now());
            }
            if manual_purge {
                self.kept_block_entities.get_mut().clear();
                self.text_patches.get_mut().clear();
            }
            self.text_patches.get_mut().shrink_to_fit();
            horizon_threads::release_free_memory();
        }

        // Clear any stray Horizon gamepad OSK on iOS (iOS native keyboard is used instead).
        if self.pad.menu.osk.is_some() {
            self.pad.menu.osk = None;
        }
        // Disable expensive full-resolution HDR Metal menu blur on iOS to prevent GPU memory
        // spikes / Jetsam crashes when opening Inventory or other screens.
        if self.settings.menu_blur != 0 {
            self.settings.menu_blur = 0;
        }

        let in_bed = self.ui.in_bed_chat || self.sleeping.is_some();
        IN_BED.store(in_bed, Ordering::Relaxed);
        TEXT_FOCUSED.store(self.ime_allowed, Ordering::Relaxed);
        let ctx = if !self.ime_allowed {
            0
        } else if self.screen == Screen::Chat
            && self.title.is_none()
            && !in_bed
            && !self.dialog_open()
        {
            1 // In-game chat: show Send
        } else {
            2 // Server tab / title / sign / search / other: show Close Keyboard
        };
        INPUT_CONTEXT.store(ctx, Ordering::Relaxed);
        let preview = self.cryoxide_focused_text();
        store_input_text(preview);

        // Live HUD telemetry (FPS + player XYZ) for the Mod Bar.
        if let Ok(mut stats) = HUD_STATS.lock() {
            let (x, y, z, has_pos) = match self.player.as_ref().filter(|_| self.title.is_none()) {
                Some(p) => (p.position.x, p.position.y, p.position.z, true),
                None => (0.0, 0.0, 0.0, false),
            };
            *stats = (self.fps, x, y, z, has_pos);
        }

        // Live presence for the Friends service.
        if self.remote.as_ref().is_some_and(|r| r.external_server) {
            let addr = if self.server_is_lan() {
                ""
            } else {
                self.server_address().unwrap_or("")
            };
            store_presence("server", addr);
        } else if self.player.is_some() && self.title.is_none() {
            store_presence("singleplayer", "");
        } else {
            store_presence("menu", "");
        }

        // Handle a 1-tap server join requested from the Friends UI.
        if self.title.is_some()
            && let Some(addr) = PENDING_JOIN.lock().ok().and_then(|mut s| s.take())
        {
            let name = self.options.player_name();
            if let Err(e) = self.connect_server_with_options(&addr, &name, None, false, false) {
                log::warn!("CryoxideMC friends join {addr}: {e}");
            }
        }

        let aiming = self.playing()
            && matches!(
                self.crosshair_target(),
                Some(mod_api::CrosshairTarget::Entity { .. })
            );
        AIMING_AT_ENTITY.store(aiming, Ordering::Relaxed);
        MENU_OVER_WORLD.store(
            self.player.is_some() && self.title.is_none() && !self.playing(),
            Ordering::Relaxed,
        );
        PAUSED_SCREEN.store(
            self.player.is_some() && self.title.is_none() && self.screen == Screen::Paused,
            Ordering::Relaxed,
        );
        POINTER_SHOWN.store(self.window.is_some() && !self.playing(), Ordering::Relaxed);
        if let (Some(scale), Ok(mut pointer)) = (self.gui_scale(), POINTER.lock()) {
            *pointer = (self.cursor.0 * scale as f32, self.cursor.1 * scale as f32);
        }
        self.cryoxide_touch(event_loop);
        let now = self.title.is_some();
        if AT_TITLE.swap(now, Ordering::Relaxed) != now {
            let listener = TITLE_LISTENER.lock().ok().and_then(|slot| *slot);
            if let Some(listener) = listener {
                listener(now);
            }
        }
    }
}
