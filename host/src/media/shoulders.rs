//! Read VODKA's existing controller state without opening devices or consuming input.
use super::{dispatch, MediaCmd};
use std::ffi::c_void;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::Duration;

// A new focus session always needs a fresh baseline, even after a quick close/reopen.
static FOCUS: AtomicUsize = AtomicUsize::new(0);

pub fn set_focus(active: bool) {
    let _ = FOCUS.fetch_update(Ordering::AcqRel, Ordering::Acquire, |v| {
        ((v & 1 != 0) != active).then(|| v.wrapping_add(1))
    });
}

pub fn focused() -> bool {
    FOCUS.load(Ordering::Acquire) & 1 != 0
}

#[link(name = "kernel32")]
extern "system" {
    fn GetModuleHandleA(name: *const u8) -> usize;
    fn GetProcAddress(module: usize, symbol: *const u8) -> *const c_void;
}
#[link(name = "user32")]
extern "system" {
    fn GetForegroundWindow() -> usize;
    fn GetWindowThreadProcessId(window: usize, pid: *mut u32) -> u32;
}

#[repr(C)]
#[derive(Default)]
struct State {
    packet: u32,
    buttons: u16,
    triggers: [u8; 2],
    sticks: [i16; 4],
}
#[link(name = "xinput")]
extern "system" {
    fn XInputGetState(slot: u32, state: *mut State) -> u32;
}

struct Sdl {
    lock: unsafe extern "C" fn(),
    unlock: unsafe extern "C" fn(),
    ids: unsafe extern "C" fn(*mut i32) -> *mut u32,
    free: unsafe extern "C" fn(*mut u32),
    pad: unsafe extern "C" fn(u32) -> *mut c_void,
    button: unsafe extern "C" fn(*mut c_void, i32) -> bool,
}

impl Sdl {
    fn loaded() -> Option<Self> {
        let module = unsafe { GetModuleHandleA(b"SDL3.dll\0".as_ptr()) };
        if module == 0 {
            return None;
        }
        macro_rules! symbol {
            ($name:literal,$ty:ty) => {{
                let p = unsafe { GetProcAddress(module, concat!($name, "\0").as_ptr()) };
                if p.is_null() {
                    return None;
                }
                unsafe { std::mem::transmute::<*const c_void, $ty>(p) }
            }};
        }
        Some(Self {
            lock: symbol!("SDL_LockJoysticks", unsafe extern "C" fn()),
            unlock: symbol!("SDL_UnlockJoysticks", unsafe extern "C" fn()),
            ids: symbol!(
                "SDL_GetGamepads",
                unsafe extern "C" fn(*mut i32) -> *mut u32
            ),
            free: symbol!("SDL_free", unsafe extern "C" fn(*mut u32)),
            pad: symbol!(
                "SDL_GetGamepadFromID",
                unsafe extern "C" fn(u32) -> *mut c_void
            ),
            button: symbol!(
                "SDL_GetGamepadButton",
                unsafe extern "C" fn(*mut c_void, i32) -> bool
            ),
        })
    }

    fn shoulders(&self) -> Option<u8> {
        let mut count = 0;
        let mut bits = None;
        // Hold the joystick lock from lookup through both reads so unplug/close
        // cannot invalidate the borrowed handle. The launcher owns the gamepads.
        unsafe {
            (self.lock)();
            let ids = (self.ids)(&mut count);
            if !ids.is_null() {
                for i in 0..count {
                    let pad = (self.pad)(*ids.add(i as usize));
                    if !pad.is_null() {
                        let lb = (self.button)(pad, 9);
                        let rb = (self.button)(pad, 10);
                        bits = Some(bits.unwrap_or(0) | lb as u8 | ((rb as u8) << 1));
                    }
                }
                (self.free)(ids);
            }
            (self.unlock)();
        }
        bits
    }
}

fn xinput() -> Option<u8> {
    let mut state = State::default();
    let mut bits = None;
    for slot in 0..4 {
        if unsafe { XInputGetState(slot, &mut state) } == 0 {
            bits = Some(bits.unwrap_or(0) | ((state.buttons >> 8) as u8 & 3));
        }
    }
    bits
}

fn press(previous: Option<(usize, u8)>, epoch: usize, buttons: u8) -> Option<MediaCmd> {
    if epoch & 1 == 0 || previous != Some((epoch, 0)) {
        return None;
    }
    match buttons {
        1 => Some(MediaCmd::VolDown),
        2 => Some(MediaCmd::VolUp),
        _ => None,
    }
}

pub fn start(dir: std::path::PathBuf) {
    std::thread::spawn(move || {
        let mut previous = None;
        let mut sdl = None;
        let mut source = "";
        loop {
            let epoch = FOCUS.load(Ordering::Acquire);
            if epoch & 1 == 0 {
                previous = None;
                std::thread::sleep(Duration::from_millis(40));
                continue;
            }
            let mut pid = 0;
            unsafe { GetWindowThreadProcessId(GetForegroundWindow(), &mut pid) };
            if pid != std::process::id() {
                previous = None;
                std::thread::sleep(Duration::from_millis(60));
                continue;
            }
            if sdl.is_none() {
                sdl = Sdl::loaded();
            }
            let (backend, buttons) = match sdl.as_ref().and_then(Sdl::shoulders) {
                Some(bits) => ("SDL3", Some(bits)),
                None => match xinput() {
                    Some(bits) => ("XInput", Some(bits)),
                    None => ("no gamepad", None),
                },
            };
            if backend != source {
                previous = None;
                source = backend;
                crate::log::log_line(&dir, &format!("[MEDIA] shoulder input: {backend}"));
            }
            if let Some(bits) = buttons {
                if let Some(cmd) = press(previous, epoch, bits) {
                    if FOCUS.load(Ordering::Acquire) == epoch {
                        dispatch(cmd);
                    }
                }
            }
            previous = buttons.map(|b| (epoch, b));
            std::thread::sleep(Duration::from_millis(if buttons.is_some() {
                12
            } else {
                250
            }));
        }
    });
}

#[test]
fn one_step_per_press_only_after_release_in_same_focus_session() {
    assert_eq!(press(None, 1, 1), None);
    assert_eq!(press(Some((1, 0)), 1, 1), Some(MediaCmd::VolDown));
    assert_eq!(press(Some((1, 0)), 1, 2), Some(MediaCmd::VolUp));
    assert_eq!(press(Some((1, 0)), 1, 3), None);
    assert_eq!(press(Some((1, 1)), 1, 1), None);
    assert_eq!(press(Some((1, 0)), 3, 2), None);
    assert_eq!(press(Some((2, 0)), 2, 1), None);
}
