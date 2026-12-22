//! A hardware keyboard on iPhone and iPad (the app's GCKeyboard): each key becomes the window
//! event a desktop keyboard gives, so Horizon handles it the same way in play, menus and chat.
//! winit makes no key events for one on iOS.
use std::mem::MaybeUninit;
use std::ptr::addr_of_mut;
use winit::event::{DeviceId, ElementState, KeyEvent, WindowEvent};
use winit::keyboard::{Key, KeyCode, KeyLocation, NamedKey, PhysicalKey, SmolStr};

/// The window event for USB HID keyboard usage `usage` (page 7, as GCKeyCode's raw value)
/// going down or up, with the text it types (a layout's, from the app) when down.
pub fn event(usage: u16, down: bool, text: Option<&str>) -> Option<WindowEvent> {
    let code = code(usage)?;
    let text = text.filter(|t| !t.is_empty() && down).map(SmolStr::new);
    let logical = match named(code) {
        Some(named) => Key::Named(named),
        None => Key::Character(text.clone().unwrap_or_else(|| SmolStr::new(""))),
    };
    let location = match code {
        KeyCode::ShiftLeft | KeyCode::ControlLeft | KeyCode::AltLeft | KeyCode::SuperLeft => KeyLocation::Left,
        KeyCode::ShiftRight | KeyCode::ControlRight | KeyCode::AltRight | KeyCode::SuperRight => KeyLocation::Right,
        _ => KeyLocation::Standard,
    };
    Some(WindowEvent::KeyboardInput {
        device_id: DeviceId::dummy(),
        event: key_event(PhysicalKey::Code(code), logical, text, location, down),
        is_synthetic: false,
    })
}

// `KeyEvent`'s last field is winit's own `platform_specific`, which only winit can name. On iOS
// it is `KeyEventExtra {}`, holding nothing: same size with and without it is the check.
const _: () = assert!(
    size_of::<KeyEvent>()
        == size_of::<(PhysicalKey, Key, Option<SmolStr>, KeyLocation, ElementState, bool)>()
);

fn key_event(
    physical: PhysicalKey,
    logical: Key,
    text: Option<SmolStr>,
    location: KeyLocation,
    down: bool,
) -> KeyEvent {
    let mut event = MaybeUninit::<KeyEvent>::uninit();
    let p = event.as_mut_ptr();
    // SAFETY: every field but `platform_specific` is written; that one holds nothing (the size
    // check above), so it needs no bytes, and the event is whole.
    unsafe {
        addr_of_mut!((*p).physical_key).write(physical);
        addr_of_mut!((*p).logical_key).write(logical);
        addr_of_mut!((*p).text).write(text);
        addr_of_mut!((*p).location).write(location);
        addr_of_mut!((*p).state).write(if down { ElementState::Pressed } else { ElementState::Released });
        addr_of_mut!((*p).repeat).write(false);
        event.assume_init()
    }
}

/// HID usage (keyboard page) to winit's key code.
fn code(usage: u16) -> Option<KeyCode> {
    use KeyCode::*;
    const LETTERS: [KeyCode; 26] = [
        KeyA, KeyB, KeyC, KeyD, KeyE, KeyF, KeyG, KeyH, KeyI, KeyJ, KeyK, KeyL, KeyM, KeyN, KeyO,
        KeyP, KeyQ, KeyR, KeyS, KeyT, KeyU, KeyV, KeyW, KeyX, KeyY, KeyZ,
    ];
    const DIGITS: [KeyCode; 10] = [Digit1, Digit2, Digit3, Digit4, Digit5, Digit6, Digit7, Digit8, Digit9, Digit0];
    const F: [KeyCode; 12] = [F1, F2, F3, F4, F5, F6, F7, F8, F9, F10, F11, F12];
    Some(match usage {
        0x04..=0x1D => LETTERS[usize::from(usage - 0x04)],
        0x1E..=0x27 => DIGITS[usize::from(usage - 0x1E)],
        0x28 => Enter,
        0x29 => Escape,
        0x2A => Backspace,
        0x2B => Tab,
        0x2C => Space,
        0x2D => Minus,
        0x2E => Equal,
        0x2F => BracketLeft,
        0x30 => BracketRight,
        0x31 => Backslash,
        0x33 => Semicolon,
        0x34 => Quote,
        0x35 => Backquote,
        0x36 => Comma,
        0x37 => Period,
        0x38 => Slash,
        0x39 => CapsLock,
        0x3A..=0x45 => F[usize::from(usage - 0x3A)],
        0x46 => PrintScreen,
        0x47 => ScrollLock,
        0x48 => Pause,
        0x49 => Insert,
        0x4A => Home,
        0x4B => PageUp,
        0x4C => Delete,
        0x4D => End,
        0x4E => PageDown,
        0x4F => ArrowRight,
        0x50 => ArrowLeft,
        0x51 => ArrowDown,
        0x52 => ArrowUp,
        0x53 => NumLock,
        0x54 => NumpadDivide,
        0x55 => NumpadMultiply,
        0x56 => NumpadSubtract,
        0x57 => NumpadAdd,
        0x58 => NumpadEnter,
        0x59 => Numpad1,
        0x5A => Numpad2,
        0x5B => Numpad3,
        0x5C => Numpad4,
        0x5D => Numpad5,
        0x5E => Numpad6,
        0x5F => Numpad7,
        0x60 => Numpad8,
        0x61 => Numpad9,
        0x62 => Numpad0,
        0x63 => NumpadDecimal,
        0x64 => IntlBackslash,
        0xE0 => ControlLeft,
        0xE1 => ShiftLeft,
        0xE2 => AltLeft,
        0xE3 => SuperLeft,
        0xE4 => ControlRight,
        0xE5 => ShiftRight,
        0xE6 => AltRight,
        0xE7 => SuperRight,
        _ => return None,
    })
}

/// The named logical key for a key that types nothing.
fn named(code: KeyCode) -> Option<NamedKey> {
    use KeyCode as K;
    Some(match code {
        K::Enter | K::NumpadEnter => NamedKey::Enter,
        K::Escape => NamedKey::Escape,
        K::Backspace => NamedKey::Backspace,
        K::Tab => NamedKey::Tab,
        K::Space => NamedKey::Space,
        K::CapsLock => NamedKey::CapsLock,
        K::F1 => NamedKey::F1,
        K::F2 => NamedKey::F2,
        K::F3 => NamedKey::F3,
        K::F4 => NamedKey::F4,
        K::F5 => NamedKey::F5,
        K::F6 => NamedKey::F6,
        K::F7 => NamedKey::F7,
        K::F8 => NamedKey::F8,
        K::F9 => NamedKey::F9,
        K::F10 => NamedKey::F10,
        K::F11 => NamedKey::F11,
        K::F12 => NamedKey::F12,
        K::PrintScreen => NamedKey::PrintScreen,
        K::ScrollLock => NamedKey::ScrollLock,
        K::Pause => NamedKey::Pause,
        K::Insert => NamedKey::Insert,
        K::Home => NamedKey::Home,
        K::PageUp => NamedKey::PageUp,
        K::Delete => NamedKey::Delete,
        K::End => NamedKey::End,
        K::PageDown => NamedKey::PageDown,
        K::ArrowRight => NamedKey::ArrowRight,
        K::ArrowLeft => NamedKey::ArrowLeft,
        K::ArrowDown => NamedKey::ArrowDown,
        K::ArrowUp => NamedKey::ArrowUp,
        K::NumLock => NamedKey::NumLock,
        K::ShiftLeft | K::ShiftRight => NamedKey::Shift,
        K::ControlLeft | K::ControlRight => NamedKey::Control,
        K::AltLeft | K::AltRight => NamedKey::Alt,
        K::SuperLeft | K::SuperRight => NamedKey::Super,
        _ => return None,
    })
}
