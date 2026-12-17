// SPDX-License-Identifier: GPL-3.0-or-later
//! Decode an owned or exclusively leased Pocket-iOS framebuffer snapshot.
//! Wire format reference: FaZeBuns/Pocket-iOS-GTA6, src/victory-phone/vphone_ios.rs.
//! Never pass a view concurrently modified by an external producer.

const MAGIC: u32 = 0x5650_4846;
const HEADER: usize = 64;

#[derive(Debug, PartialEq, Eq)]
pub enum FrameError {
    Header,
    Dimensions,
    Truncated,
}

#[derive(Default)]
pub struct PhoneFrame {
    sequence: Option<u32>,
    dimensions: (u32, u32),
    rgba: Vec<u8>,
}

impl PhoneFrame {
    /// Begin a new producer session. Never carry the previous image across sessions.
    pub fn reset(&mut self) {
        self.sequence = None;
        self.dimensions = (0, 0);
        self.rgba.clear();
    }

    pub fn image(&self) -> Option<(u32, u32, &[u8])> {
        self.sequence
            .map(|_| (self.dimensions.0, self.dimensions.1, self.rgba.as_slice()))
    }

    /// Return true only when a new opaque RGBA image is ready for upload.
    /// A rejected frame leaves the last good image intact.
    pub fn update(&mut self, snapshot: &[u8]) -> Result<bool, FrameError> {
        let header = snapshot.get(..HEADER).ok_or(FrameError::Header)?;
        let word =
            |offset: usize| u32::from_le_bytes(header[offset..offset + 4].try_into().unwrap());
        if word(0) != MAGIC {
            return Err(FrameError::Header);
        }
        let (width, height, seq) = (word(4), word(8), word(12));
        if seq == 0
            || self
                .sequence
                .is_some_and(|last| seq.wrapping_sub(last) as i32 <= 0)
        {
            return Ok(false);
        }
        if !(1..=1024).contains(&width) || !(1..=2048).contains(&height) {
            return Err(FrameError::Dimensions);
        }
        let bytes = (width * height * 4) as usize;
        let bgra = snapshot
            .get(HEADER..HEADER + bytes)
            .ok_or(FrameError::Truncated)?;
        self.rgba.resize(bytes, 0);
        for (src, dst) in bgra.chunks_exact(4).zip(self.rgba.chunks_exact_mut(4)) {
            dst.copy_from_slice(&[src[2], src[1], src[0], 255]);
        }
        self.dimensions = (width, height);
        self.sequence = Some(seq);
        Ok(true)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample(seq: u32) -> Vec<u8> {
        let mut frame = vec![0; HEADER];
        frame[..12].copy_from_slice(&[0x46, 0x48, 0x50, 0x56, 2, 0, 0, 0, 1, 0, 0, 0]);
        frame[12..16].copy_from_slice(&seq.to_le_bytes());
        frame.extend([5, 6, 7, 0, 100, 120, 140, 10]);
        frame
    }

    #[test]
    fn accepts_new_frames_only_and_resets_on_reconnect() {
        let mut frame = PhoneFrame::default();
        for (seq, expected) in [
            (0, false),
            (u32::MAX, true),
            (1, true),
            (1, false),
            (u32::MAX, false),
            (4, true),
        ] {
            assert_eq!(frame.update(&sample(seq)), Ok(expected));
        }
        frame.reset();
        assert!(frame.image().is_none());
        assert_eq!(frame.update(&sample(1)), Ok(true));
    }

    #[test]
    fn rejects_bad_input_without_replacing_the_image() {
        let mut frame = PhoneFrame::default();
        assert_eq!(frame.update(&sample(1)), Ok(true));
        let mut bad = sample(2);
        assert_eq!(frame.update(&bad[..63]), Err(FrameError::Header));
        assert_eq!(frame.update(&bad[..71]), Err(FrameError::Truncated));
        bad[4..8].fill(0xff);
        assert_eq!(frame.update(&bad), Err(FrameError::Dimensions));
        bad[4..8].fill(0);
        assert_eq!(frame.update(&bad), Err(FrameError::Dimensions));
        bad[0] = 0;
        assert_eq!(frame.update(&bad), Err(FrameError::Header));
        assert_eq!(
            frame.image(),
            Some((2, 1, &[7, 6, 5, 255, 140, 120, 100, 255][..]))
        );
        assert_eq!(frame.update(&sample(2)), Ok(true));
    }
}
