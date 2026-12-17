//! D3D12 upload for owned test targets and explicitly supplied phone surfaces.
use super::Result;
use std::mem::ManuallyDrop;
use windows::{
    core::Interface,
    Win32::Graphics::{Direct3D12::*, Dxgi::Common::*},
};

pub(super) unsafe fn allocate(
    device: &ID3D12Device,
    heap: D3D12_HEAP_TYPE,
    desc: &D3D12_RESOURCE_DESC,
    state: D3D12_RESOURCE_STATES,
) -> Result<ID3D12Resource> {
    let mut resource = None;
    let props = D3D12_HEAP_PROPERTIES {
        Type: heap,
        CreationNodeMask: 1,
        VisibleNodeMask: 1,
        ..Default::default()
    };
    device.CreateCommittedResource(
        &props,
        D3D12_HEAP_FLAG_NONE,
        desc,
        state,
        None,
        &mut resource,
    )?;
    Ok(resource.ok_or("Resource creation returned no object")?)
}

pub struct Target {
    texture: ID3D12Resource,
    layout: D3D12_PLACED_SUBRESOURCE_FOOTPRINT,
    bytes: u64,
    row: usize,
    height: usize,
}
impl Target {
    pub unsafe fn new(device: &ID3D12Device, w: u32, h: u32) -> Result<Self> {
        if !(1..=1024).contains(&w) || !(1..=2048).contains(&h) {
            return Err("Invalid target dimensions".into());
        }
        let desc = D3D12_RESOURCE_DESC {
            Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
            Width: w.into(),
            Height: h,
            DepthOrArraySize: 1,
            MipLevels: 1,
            Format: DXGI_FORMAT_R8G8B8A8_UNORM_SRGB,
            SampleDesc: DXGI_SAMPLE_DESC {
                Count: 1,
                Quality: 0,
            },
            Flags: D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET,
            ..Default::default()
        };
        let texture = allocate(
            device,
            D3D12_HEAP_TYPE_DEFAULT,
            &desc,
            D3D12_RESOURCE_STATE_RENDER_TARGET,
        )?;
        Self::from_texture(device, texture)
    }

    pub unsafe fn from_texture(device: &ID3D12Device, texture: ID3D12Resource) -> Result<Self> {
        let desc = texture.GetDesc();
        if desc.Dimension != D3D12_RESOURCE_DIMENSION_TEXTURE2D
            || desc.Format != DXGI_FORMAT_R8G8B8A8_UNORM_SRGB
            || desc.MipLevels != 1
            || desc.DepthOrArraySize != 1
            || desc.SampleDesc.Count != 1
            || desc.SampleDesc.Quality != 0
            || !desc.Flags.contains(D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET)
            || !(1..=1024).contains(&desc.Width)
            || !(1..=2048).contains(&desc.Height)
        {
            return Err("Unsupported phone surface".into());
        }
        let (w, h) = (desc.Width, desc.Height);
        let mut layout = D3D12_PLACED_SUBRESOURCE_FOOTPRINT::default();
        let (mut bytes, mut rows, mut row) = (0, 0, 0);
        device.GetCopyableFootprints(
            &desc,
            0,
            1,
            0,
            Some(&mut layout),
            Some(&mut rows),
            Some(&mut row),
            Some(&mut bytes),
        );
        let pitch = layout.Footprint.RowPitch as u64;
        if bytes == u64::MAX
            || layout.Offset != 0
            || rows != h
            || row != w * 4
            || pitch < row
            || pitch % 256 != 0
            || bytes < pitch * (h as u64 - 1) + row
        {
            return Err("Invalid copy footprint".into());
        }
        Ok(Self {
            texture,
            layout,
            bytes,
            row: row as usize,
            height: h as usize,
        })
    }
    // The owner must have established RENDER_TARGET on the same direct queue.
    // Leave it in exactly that state for the next operation.
    pub unsafe fn record_upload(&self, list: &ID3D12GraphicsCommandList, src: &ID3D12Resource) {
        self.transition(
            list,
            D3D12_RESOURCE_STATE_RENDER_TARGET,
            D3D12_RESOURCE_STATE_COPY_DEST,
        );
        self.copy(list, src, true);
        self.transition(
            list,
            D3D12_RESOURCE_STATE_COPY_DEST,
            D3D12_RESOURCE_STATE_RENDER_TARGET,
        );
    }

    // Keep the provider's original render-target to shader-resource barrier intact.
    // The target has exactly one subresource. A zeroed range selects index 0.
    pub unsafe fn record_enhanced_copy(
        &self,
        list: &ID3D12GraphicsCommandList7,
        buffer: &ID3D12Resource,
        upload: bool,
    ) {
        let mut transition = D3D12_TEXTURE_BARRIER {
            SyncBefore: D3D12_BARRIER_SYNC_RENDER_TARGET,
            SyncAfter: D3D12_BARRIER_SYNC_COPY,
            AccessBefore: D3D12_BARRIER_ACCESS_RENDER_TARGET,
            AccessAfter: if upload {
                D3D12_BARRIER_ACCESS_COPY_DEST
            } else {
                D3D12_BARRIER_ACCESS_COPY_SOURCE
            },
            LayoutBefore: D3D12_BARRIER_LAYOUT_RENDER_TARGET,
            LayoutAfter: if upload {
                D3D12_BARRIER_LAYOUT_COPY_DEST
            } else {
                D3D12_BARRIER_LAYOUT_COPY_SOURCE
            },
            pResource: ManuallyDrop::new(Some(self.texture.clone())),
            ..Default::default()
        };
        let emit = |barrier: &D3D12_TEXTURE_BARRIER| {
            list.Barrier(&[D3D12_BARRIER_GROUP {
                Type: D3D12_BARRIER_TYPE_TEXTURE,
                NumBarriers: 1,
                Anonymous: D3D12_BARRIER_GROUP_0 {
                    pTextureBarriers: barrier,
                },
            }]);
        };
        emit(&transition);
        self.copy(list, buffer, upload);
        std::mem::swap(&mut transition.SyncBefore, &mut transition.SyncAfter);
        std::mem::swap(&mut transition.AccessBefore, &mut transition.AccessAfter);
        std::mem::swap(&mut transition.LayoutBefore, &mut transition.LayoutAfter);
        emit(&transition);
        ManuallyDrop::drop(&mut transition.pResource);
    }

    unsafe fn record_validation(&self, list: &ID3D12GraphicsCommandList, dst: &ID3D12Resource) {
        self.transition(
            list,
            D3D12_RESOURCE_STATE_RENDER_TARGET,
            D3D12_RESOURCE_STATE_COPY_SOURCE,
        );
        self.copy(list, dst, false);
        self.transition(
            list,
            D3D12_RESOURCE_STATE_COPY_SOURCE,
            D3D12_RESOURCE_STATE_RENDER_TARGET,
        );
    }

    pub unsafe fn stage(&self, src: &ID3D12Resource, pixels: &[u8]) -> Result<()> {
        if pixels.len() != self.row * self.height || src.GetDesc().Width < self.bytes {
            return Err("Incompatible upload buffer".into());
        }
        let mut ptr = std::ptr::null_mut();
        let empty = D3D12_RANGE::default();
        src.Map(0, Some(&empty), Some(&mut ptr))?;
        for (y, line) in pixels.chunks_exact(self.row).enumerate() {
            std::ptr::copy_nonoverlapping(
                line.as_ptr(),
                ptr.cast::<u8>().add(y * self.pitch()),
                self.row,
            );
        }
        src.Unmap(0, None);
        Ok(())
    }

    pub fn pitch(&self) -> usize {
        self.layout.Footprint.RowPitch as usize
    }
    unsafe fn transition(
        &self,
        list: &ID3D12GraphicsCommandList,
        before: D3D12_RESOURCE_STATES,
        after: D3D12_RESOURCE_STATES,
    ) {
        let mut barrier = D3D12_RESOURCE_BARRIER {
            Type: D3D12_RESOURCE_BARRIER_TYPE_TRANSITION,
            Flags: D3D12_RESOURCE_BARRIER_FLAG_NONE,
            Anonymous: D3D12_RESOURCE_BARRIER_0 {
                Transition: ManuallyDrop::new(D3D12_RESOURCE_TRANSITION_BARRIER {
                    pResource: ManuallyDrop::new(Some(self.texture.clone())),
                    Subresource: 0,
                    StateBefore: before,
                    StateAfter: after,
                }),
            },
        };
        list.ResourceBarrier(std::slice::from_ref(&barrier));
        // windows-rs represents COM references inside unions as ManuallyDrop.
        ManuallyDrop::drop(&mut (*barrier.Anonymous.Transition).pResource);
    }
    unsafe fn copy(&self, list: &ID3D12GraphicsCommandList, buffer: &ID3D12Resource, upload: bool) {
        let mut tex = D3D12_TEXTURE_COPY_LOCATION {
            pResource: ManuallyDrop::new(Some(self.texture.clone())),
            Type: D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX,
            Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 {
                SubresourceIndex: 0,
            },
        };
        let mut buf = D3D12_TEXTURE_COPY_LOCATION {
            pResource: ManuallyDrop::new(Some(buffer.clone())),
            Type: D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT,
            Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 {
                PlacedFootprint: self.layout,
            },
        };
        if upload {
            list.CopyTextureRegion(&tex, 0, 0, 0, &buf, None);
        } else {
            list.CopyTextureRegion(&buf, 0, 0, 0, &tex, None);
        }
        ManuallyDrop::drop(&mut tex.pResource);
        ManuallyDrop::drop(&mut buf.pResource);
    }
}

pub struct Slot {
    src: ID3D12Resource,
    dst: ID3D12Resource,
    allocator: ID3D12CommandAllocator,
    list: ID3D12GraphicsCommandList,
    pending: Option<u64>,
}
impl Slot {
    pub unsafe fn new(device: &ID3D12Device, target: &Target) -> Result<Self> {
        let desc = D3D12_RESOURCE_DESC {
            Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
            Width: target.bytes,
            Height: 1,
            DepthOrArraySize: 1,
            MipLevels: 1,
            Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
            SampleDesc: DXGI_SAMPLE_DESC {
                Count: 1,
                Quality: 0,
            },
            ..Default::default()
        };
        let src = allocate(
            device,
            D3D12_HEAP_TYPE_UPLOAD,
            &desc,
            D3D12_RESOURCE_STATE_GENERIC_READ,
        )?;
        let dst = allocate(
            device,
            D3D12_HEAP_TYPE_READBACK,
            &desc,
            D3D12_RESOURCE_STATE_COPY_DEST,
        )?;
        let allocator = device.CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT)?;
        let list: ID3D12GraphicsCommandList =
            device.CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, &allocator, None)?;
        list.Close()?;
        Ok(Self {
            src,
            dst,
            allocator,
            list,
            pending: None,
        })
    }
    pub fn available(&self) -> bool {
        self.pending.is_none()
    }
    pub fn ready(&self, completed: u64) -> Option<u64> {
        self.pending
            .filter(|&n| n <= completed && completed != u64::MAX)
    }
    pub unsafe fn submit(
        &mut self,
        target: &mut Target,
        pixels: &[u8],
        queue: &ID3D12CommandQueue,
        fence: &ID3D12Fence,
        seq: u64,
    ) -> Result<()> {
        if !self.available() || pixels.len() != target.row * target.height {
            return Err("Slot busy or source size mismatch".into());
        }
        target.stage(&self.src, pixels)?;
        self.allocator.Reset()?;
        self.list.Reset(&self.allocator, None)?;
        target.record_upload(&self.list, &self.src);
        target.record_validation(&self.list, &self.dst);
        self.list.Close()?;
        let command: ID3D12CommandList = self.list.cast()?;
        self.pending = Some(seq);
        queue.ExecuteCommandLists(&[Some(command)]);
        queue.Signal(fence, seq)?;
        Ok(())
    }
    // Call only after the queue fence confirms this slot's copy completed.
    pub unsafe fn verify(&mut self, target: &Target, pixels: &[u8]) -> Result<()> {
        let mut ptr = std::ptr::null_mut();
        self.dst.Map(0, None, Some(&mut ptr))?;
        let mismatch = pixels
            .chunks_exact(target.row)
            .enumerate()
            .find_map(|(y, row)| {
                let actual = std::slice::from_raw_parts(
                    ptr.cast::<u8>().add(y * target.pitch()),
                    target.row,
                );
                (actual != row).then_some(y)
            });
        self.dst.Unmap(0, Some(&D3D12_RANGE::default()));
        self.pending = None;
        if let Some(y) = mismatch {
            return Err(format!("Readback mismatch at row {y}").into());
        }
        Ok(())
    }
}
