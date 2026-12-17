//! Controller polling for the Now Playing volume shortcut.
//!
//! VODKA owns controller state and SDL/XInput access. Polling those devices
//! from a background thread can contend with game input and freeze UI menus,
//! so volume shoulder shortcuts are intentionally disabled.

use std::path::PathBuf;
use std::sync::atomic::{AtomicUsize, Ordering};

static FOCUS: AtomicUsize = AtomicUsize::new(0);

pub fn set_focus(active: bool) {
    let active_bit = usize::from(active);
    FOCUS.store(active_bit, Ordering::Release);
}

pub fn focused() -> bool {
    FOCUS.load(Ordering::Acquire) != 0
}

pub fn start(dir: PathBuf) {
    FOCUS.store(0, Ordering::Release);
    crate::log::log_line(
        &dir,
        "[MEDIA] shoulder input disabled; controller polling avoided",
    );
}
