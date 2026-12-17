//! Phone rendering and the separate, isolated D3D12 acceptance test.
mod home;
pub(crate) mod live;
mod phone;
mod upload;

use std::time::{Duration, Instant};
use windows::Win32::Graphics::{Direct3D::D3D_FEATURE_LEVEL_11_0, Direct3D12::*, Dxgi::*};

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

pub(super) struct SurfaceCheck {
    queue: ID3D12CommandQueue,
    fence: ID3D12Fence,
    target: upload::Target,
    slots: Vec<(upload::Slot, Vec<u8>)>,
    sent: u64,
    verified: u64,
}

impl SurfaceCheck {
    pub fn new() -> Result<Self> {
        unsafe {
            let factory: IDXGIFactory6 = CreateDXGIFactory2(DXGI_CREATE_FACTORY_FLAGS(0))?;
            let adapter: IDXGIAdapter1 =
                factory.EnumAdapterByGpuPreference(0, DXGI_GPU_PREFERENCE_HIGH_PERFORMANCE)?;
            if adapter.GetDesc1()?.Flags & DXGI_ADAPTER_FLAG_SOFTWARE.0 as u32 != 0 {
                return Err("Hardware adapter unavailable".into());
            }
            let mut device: Option<ID3D12Device> = None;
            D3D12CreateDevice(&adapter, D3D_FEATURE_LEVEL_11_0, &mut device)?;
            let device = device.ok_or("Missing D3D12 device")?;
            let queue = device.CreateCommandQueue(&D3D12_COMMAND_QUEUE_DESC::default())?;
            let fence = device.CreateFence(0, D3D12_FENCE_FLAG_NONE)?;
            let target = upload::Target::new(&device, 512, 1024)?;
            let mut slots = Vec::new();
            for _ in 0..3 {
                slots.push((upload::Slot::new(&device, &target)?, Vec::new()));
            }
            Ok(Self {
                queue,
                fence,
                target,
                slots,
                sent: 0,
                verified: 0,
            })
        }
    }

    fn collect(&mut self) -> Result<()> {
        let completed = unsafe { self.fence.GetCompletedValue() };
        if completed == u64::MAX {
            return Err("GPU removed".into());
        }
        for (slot, reference) in &mut self.slots {
            if slot.ready(completed).is_some() {
                unsafe {
                    slot.verify(&self.target, reference)?;
                }
                self.verified += 1;
            }
        }
        Ok(())
    }

    pub fn submit(&mut self, pixels: &[u8]) -> Result<bool> {
        self.collect()?;
        let Some((slot, reference)) = self.slots.iter_mut().find(|(slot, _)| slot.available())
        else {
            return Ok(false);
        };
        let next = self.sent + 1;
        unsafe {
            slot.submit(&mut self.target, pixels, &self.queue, &self.fence, next)?;
        }
        self.sent = next;
        reference.clear();
        reference.extend_from_slice(pixels);
        Ok(true)
    }

    // Only the offline check worker drains readbacks, never a game thread.
    pub fn finish(&mut self) -> Result<u64> {
        let deadline = Instant::now() + Duration::from_secs(3);
        while self.verified != self.sent {
            self.collect()?;
            if Instant::now() >= deadline {
                return Err("GPU validation timed out".into());
            }
            std::thread::sleep(Duration::from_millis(1));
        }
        Ok(self.verified)
    }
}
