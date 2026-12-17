//! Corroborate native home ownership using two completed RGBA8 readbacks.
//! Never use this visual match alone to infer that a phone is open.
use std::slice;

pub(super) const SIZE: usize = 512 * 1024 * 4;

#[repr(C)]
pub struct Candidate {
    pub(super) previous: *const u8,
    pub(super) current: *const u8,
    pub(super) bytes: usize,
}

// Sample around the icon artwork to avoid white glyphs and focus borders.
fn matches_grid(frame: &[u8], top: usize, compact: bool) -> bool {
    let icon = |x: usize, y: usize, color: fn(i32, i32, i32) -> bool| {
        let mut hits = 0;
        for (dx, dy) in [(0, 27), (18, 19), (25, 0), (18, -19)] {
            for sign in [-1, 1] {
                let col = (x as i32 + sign * dx) as usize;
                let row = (y as i32 + sign * dy) as usize;
                let i = (row * 512 + col) * 4;
                if color(frame[i].into(), frame[i + 1].into(), frame[i + 2].into()) {
                    hits += 1;
                }
            }
        }
        hits >= 4
    };
    let green = |r: i32, g: i32, b: i32| g > r + 40 && g > b + 22;
    let red = |r: i32, g: i32, b: i32| r > g + 55 && r > b + 45;
    let orange = |r: i32, g: i32, b: i32| r > b + 65 && g > b + 24 && r > g;
    let blue = |r: i32, g: i32, b: i32| b > r + 40 && b > g + 12;
    if !icon(99, top, |r, g, b| b > r + 35 && g > r + 24) {
        return false;
    }
    if compact {
        // The ten-icon layout keeps its column order when the media card moves it down.
        icon(204, top, green)
            && icon(308, top, |r, g, b| r.max(g).max(b) < 70)
            && icon(204, top + 118, orange)
            && icon(308, top + 118, red)
            && icon(412, top + 118, blue)
    } else {
        icon(308, top, green)
            && icon(99, top + 235, red)
            && icon(99, top + 118, |r, g, b| b > g + 50 && b > r + 30)
            && icon(412, top + 118, orange)
            && icon(204, top + 235, blue)
    }
}

// SAFETY: Trusted native provider only. Each pair must belong to one unchanged
// resource across consecutive native frames, before compositing. All pointers
// must remain readable for the call. Return a one-based index or zero.
#[no_mangle]
pub unsafe extern "system" fn ifruit_phone_select_v1(
    candidates: *const Candidate,
    count: usize,
    native_home: i32,
) -> usize {
    if native_home != 1 || candidates.is_null() || !(1..=32).contains(&count) {
        return 0;
    }
    let mut selected = 0;
    for (index, c) in slice::from_raw_parts(candidates, count).iter().enumerate() {
        if c.bytes != SIZE || c.previous.is_null() || c.current.is_null() || c.previous == c.current
        {
            return 0;
        }
        let previous = slice::from_raw_parts(c.previous, SIZE);
        let current = slice::from_raw_parts(c.current, SIZE);
        if [(365, true), (414, true), (414, false)]
            .into_iter()
            .any(|(start, compact)| {
                (start..=start + 16).step_by(2).any(|top| {
                    matches_grid(current, top, compact) && matches_grid(previous, top, compact)
                })
            })
        {
            if selected != 0 {
                return 0;
            }
            selected = index + 1;
        }
    }
    selected
}

#[cfg(test)]
mod tests {
    use super::*;

    fn grid(icons: [(usize, usize, [u8; 3]); 6]) -> Vec<u8> {
        let mut frame = vec![0u8; SIZE];
        for (x, y, rgb) in icons {
            for row in y - 30..=y + 30 {
                for col in x - 30..=x + 30 {
                    let i = (row * 512 + col) * 4;
                    frame[i..i + 3].copy_from_slice(&rgb);
                }
            }
        }
        frame
    }

    fn widget() -> Vec<u8> {
        grid([
            (308, 421, [30, 190, 60]),
            (99, 656, [240, 40, 50]),
            (99, 421, [40, 170, 225]),
            (99, 539, [110, 30, 210]),
            (412, 539, [235, 155, 20]),
            (204, 656, [40, 150, 225]),
        ])
    }

    #[test]
    fn stock_home_must_persist_across_both_readbacks() {
        let stock = grid([
            (99, 373, [40, 170, 225]),
            (204, 373, [30, 190, 60]),
            (308, 373, [20, 20, 20]),
            (204, 491, [235, 155, 20]),
            (308, 491, [240, 40, 50]),
            (412, 491, [40, 150, 225]),
        ]);
        let select = |next: &[u8]| {
            let candidate = Candidate {
                previous: stock.as_ptr(),
                current: next.as_ptr(),
                bytes: SIZE,
            };
            unsafe { ifruit_phone_select_v1(&candidate, 1, 1) }
        };
        assert_eq!(select(&stock.clone()), 1);
        assert_eq!(select(&widget()), 0);
        let mut shifted = stock.clone();
        shifted.rotate_right(48 * 2048);
        assert_eq!(select(&shifted), 0);
        let next = shifted.clone();
        let pair = Candidate {
            previous: shifted.as_ptr(),
            current: next.as_ptr(),
            bytes: SIZE,
        };
        assert_eq!(unsafe { ifruit_phone_select_v1(&pair, 1, 1) }, 1);
        let mut missing_camera = stock.clone();
        missing_camera[340 * 2048..405 * 2048]
            .chunks_exact_mut(2048)
            .for_each(|row| row[275 * 4..340 * 4].fill(200));
        assert_eq!(select(&missing_camera), 0);
    }

    #[test]
    fn requires_unique_stable_native_home() {
        let frame = widget();
        let second = frame.clone();
        let off = vec![0; SIZE];
        let pair = |current: &[u8]| Candidate {
            previous: frame.as_ptr(),
            current: current.as_ptr(),
            bytes: SIZE,
        };
        let select = |batch: &[Candidate], owner| unsafe {
            ifruit_phone_select_v1(batch.as_ptr(), batch.len(), owner)
        };
        assert_eq!(select(&[pair(&off), pair(&second)], 1), 2);
        assert_eq!(select(&[pair(&second), pair(&second)], 1), 0);
        assert_eq!(select(&[pair(&second)], 0), 0);
        assert_eq!(select(&[pair(&off)], 1), 0);
        assert_eq!(select(&[pair(&frame)], 1), 0);
        assert_eq!(select(&[], 1), 0);
    }
}
