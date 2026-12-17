//! Trusted in-process graphics provider boundary. Never accept pointers through app IPC.
//! The provider owns target identification, command submission and fence-based lifetime.
use super::{home, upload::Target};
use std::ffi::c_void;
use std::sync::{
    atomic::{AtomicBool, AtomicI32, AtomicU64, Ordering},
    mpsc::{sync_channel, RecvTimeoutError, SyncSender},
    Arc, Mutex,
};
use std::time::Duration;
use windows::{core::Interface, Win32::Graphics::Direct3D12::*};

static NEXT: AtomicU64 = AtomicU64::new(1);
static ACTIVE: Mutex<Option<Session>> = Mutex::new(None);
static RENDERING: AtomicBool = AtomicBool::new(false);

struct WorkerGuard;
impl Drop for WorkerGuard {
    fn drop(&mut self) {
        RENDERING.store(false, Ordering::Release);
    }
}

#[no_mangle]
pub extern "system" fn ifruit_phone_idle_v1() -> i32 {
    i32::from(ACTIVE.try_lock().is_ok_and(|s| s.is_none()) && !RENDERING.load(Ordering::Acquire))
}
const KEYS: [&str; 10] = [
    "ArrowUp",
    "ArrowDown",
    "ArrowLeft",
    "ArrowRight",
    "Enter",
    "Escape",
    "[",
    "]",
    "PreviousControl",
    "NextControl",
];

// Renderer wire order. A launcher link is not a callable game function.
fn original_route(code: u8) -> Option<&'static str> {
    match code {
        1 => Some("to_app_text_messenger"),
        2 => Some("to_app_contacts"),
        3 => Some("to_app_camera"),
        4 => Some("to_app_calls"),
        _ => None,
    }
}

#[derive(Default)]
struct Output {
    frame: Mutex<(i32, Arc<[u8]>)>,
    status: AtomicI32,
}

struct Session {
    id: u64,
    resource: ID3D12Resource,
    target: Target,
    device: ID3D12Device,
    enhanced: bool,
    output: Arc<Output>,
    input: SyncSender<&'static str>,
}

// SAFETY: Only a native provider may call these functions. The pointer must be a
// valid ID3D12Resource for the confirmed phone, never a guess based on dimensions.
#[no_mangle]
pub unsafe extern "system" fn ifruit_phone_open_v1(texture: *mut c_void) -> u64 {
    let Some(root) = crate::win::DATA_DIR.get() else {
        return 0;
    };
    let Ok(mut active) = ACTIVE.try_lock() else {
        return 0;
    };
    if active.is_some() || RENDERING.load(Ordering::Acquire) {
        return 0;
    }
    let Some(resource) = ID3D12Resource::from_raw_borrowed(&texture) else {
        return 0;
    };
    let desc = resource.GetDesc();
    if desc.Width != 512 || desc.Height != 1024 {
        return 0;
    }
    let mut device: Option<ID3D12Device> = None;
    if resource.GetDevice(&mut device).is_err() {
        return 0;
    }
    let Some(device) = device else {
        return 0;
    };
    let Ok(target) = Target::from_texture(&device, resource.clone()) else {
        return 0;
    };
    let id = NEXT.fetch_add(1, Ordering::Relaxed);
    if id == 0 {
        return 0;
    }
    let (input, rx) = sync_channel(8);
    let output = Arc::new(Output::default());
    let worker = output.clone();
    RENDERING.store(true, Ordering::Release);
    let guard = WorkerGuard;
    let spawned = std::thread::Builder::new()
        .name("ifruit-phone".into())
        .spawn(move || {
            let _guard = guard;
            if Arc::strong_count(&worker) == 1 {
                return;
            }
            let result = crate::renderer::render(root, |frame| {
                let (_, _, pixels) = frame
                    .image()
                    .ok_or_else(|| std::io::Error::other("No phone frame"))?;
                let complete = Arc::<[u8]>::from(pixels);
                let old = {
                    let mut current = worker
                        .frame
                        .lock()
                        .map_err(|_| std::io::Error::other("Frame unavailable"))?;
                    current.0 = current.0.checked_add(1).unwrap_or(1);
                    std::mem::replace(&mut current.1, complete)
                };
                drop(old);
                if Arc::strong_count(&worker) == 1 {
                    return Ok(None);
                }
                Ok(match rx.recv_timeout(Duration::from_secs(1)) {
                    Ok(key) => Some(key),
                    Err(RecvTimeoutError::Timeout) => Some("refresh"),
                    Err(RecvTimeoutError::Disconnected) => None,
                })
            });
            let status = match result {
                Ok(code) => {
                    if let Some(route) = original_route(code) {
                        crate::log::log_line(
                            root,
                            &format!(
                            "[GPU] Requested {route}, yielding to native phone for manual selection"
                        ),
                        );
                    }
                    -1 - i32::from(code)
                }
                Err(error) => {
                    crate::log::log_line(root, &format!("Phone renderer unavailable: {error}"));
                    -1
                }
            };
            worker.status.store(status, Ordering::Release);
        });
    if spawned.is_err() {
        return 0;
    }
    let mut features = D3D12_FEATURE_DATA_D3D12_OPTIONS12::default();
    let enhanced = device
        .CheckFeatureSupport(
            D3D12_FEATURE_D3D12_OPTIONS12,
            std::ptr::from_mut(&mut features).cast(),
            std::mem::size_of_val(&features) as u32,
        )
        .is_ok()
        && features.EnhancedBarriersSupported.as_bool();
    *active = Some(Session {
        id,
        resource: resource.clone(),
        target,
        device,
        enhanced,
        output,
        input,
    });
    id
}

#[no_mangle]
pub extern "system" fn ifruit_phone_input_v1(id: u64, key: u32) -> i32 {
    let Some(key) = KEYS.get(key as usize) else {
        return 0;
    };
    let Ok(active) = ACTIVE.try_lock() else {
        return 0;
    };
    let Some(session) = active.as_ref().filter(|s| s.id == id) else {
        return 0;
    };
    i32::from(
        session.output.status.load(Ordering::Acquire) == 0 && session.input.try_send(key).is_ok(),
    )
}

// SAFETY: Supply valid interfaces on the same device, outside a render pass.
// The command list must be recording. The dedicated upload buffer must be
// available for exclusive CPU writes and retained until the submission completes.
#[no_mangle]
pub unsafe extern "system" fn ifruit_phone_draw_v1(
    id: u64,
    texture: *mut c_void,
    commands: *mut c_void,
    buffer: *mut c_void,
    state: i32,
) -> i32 {
    if state != D3D12_RESOURCE_STATE_RENDER_TARGET.0 {
        return -1;
    }
    draw(id, texture, commands, buffer, false, None)
}

// SAFETY: The provider owns a live, single, unsplit texture barrier on this
// direct list. Always issue the original barrier afterwards, even on failure.
#[no_mangle]
pub unsafe extern "system" fn ifruit_phone_before_barrier_v1(
    id: u64,
    barrier: *const D3D12_TEXTURE_BARRIER,
    commands: *mut c_void,
    buffer: *mut c_void,
) -> i32 {
    let Some(texture) = barrier.as_ref().and_then(boundary) else {
        return -1;
    };
    draw(id, texture.as_raw(), commands, buffer, true, None)
}

fn boundary(b: &D3D12_TEXTURE_BARRIER) -> Option<&ID3D12Resource> {
    let r = b.Subresources;
    // Frontier logs the title request before barriers::side translates it.
    // Its host transition permits shader reads and copies together.
    let shader_read = b.LayoutAfter == D3D12_BARRIER_LAYOUT_SHADER_RESOURCE
        && b.AccessAfter == D3D12_BARRIER_ACCESS_SHADER_RESOURCE
        && b.SyncAfter == D3D12_BARRIER_SYNC_ALL_SHADING;
    let frontier_read = b.LayoutAfter == D3D12_BARRIER_LAYOUT_GENERIC_READ
        && b.AccessAfter
            == (D3D12_BARRIER_ACCESS_SHADER_RESOURCE | D3D12_BARRIER_ACCESS_COPY_SOURCE)
        && b.SyncAfter == (D3D12_BARRIER_SYNC_ALL_SHADING | D3D12_BARRIER_SYNC_COPY);
    if b.LayoutBefore != D3D12_BARRIER_LAYOUT_RENDER_TARGET
        || !(shader_read || frontier_read)
        || b.AccessBefore != D3D12_BARRIER_ACCESS_RENDER_TARGET
        || b.SyncBefore != D3D12_BARRIER_SYNC_RENDER_TARGET
        || b.Flags != D3D12_TEXTURE_BARRIER_FLAG_NONE
        || !matches!(r.IndexOrFirstMipLevel, 0 | u32::MAX)
        || r.NumMipLevels != 0
    {
        return None;
    }
    b.pResource.as_ref()
}

unsafe fn readback_device(buffer: &ID3D12Resource) -> Option<ID3D12Device> {
    let desc = buffer.GetDesc();
    let mut props = D3D12_HEAP_PROPERTIES::default();
    if desc.Dimension != D3D12_RESOURCE_DIMENSION_BUFFER
        || desc.Width < home::SIZE as u64
        || buffer.GetHeapProperties(Some(&mut props), None).is_err()
        || props.Type != D3D12_HEAP_TYPE_READBACK
    {
        return None;
    }
    let mut device = None;
    buffer.GetDevice(&mut device).ok()?;
    device
}

// SAFETY: The graphics owner supplies a live, freshly rendered candidate and
// an exclusive readback buffer. Keep both alive through submission and fence
// completion. Issue the original barrier afterwards, regardless of the result.
#[no_mangle]
pub unsafe extern "system" fn ifruit_phone_capture_v1(
    barrier: *const D3D12_TEXTURE_BARRIER,
    commands: *mut c_void,
    buffer: *mut c_void,
) -> i32 {
    let Ok(active) = ACTIVE.try_lock() else {
        return 0;
    };
    if active.is_some() {
        return 0;
    }
    record_native(barrier, commands, buffer)
}

// Internal capture also supports periodic pre-composite ownership checks.
pub(super) unsafe fn record_native(
    barrier: *const D3D12_TEXTURE_BARRIER,
    commands: *mut c_void,
    buffer: *mut c_void,
) -> i32 {
    let Some(texture) = barrier.as_ref().and_then(boundary) else {
        return -1;
    };
    let Some(list) = ID3D12GraphicsCommandList::from_raw_borrowed(&commands) else {
        return -1;
    };
    let Some(dst) = ID3D12Resource::from_raw_borrowed(&buffer) else {
        return -1;
    };
    let Some(device) = readback_device(dst) else {
        return -1;
    };
    let mut list_device: Option<ID3D12Device> = None;
    let mut texture_device: Option<ID3D12Device> = None;
    let desc = texture.GetDesc();
    if desc.Width != 512
        || desc.Height != 1024
        || list.GetType() != D3D12_COMMAND_LIST_TYPE_DIRECT
        || list.GetDevice(&mut list_device).is_err()
        || list_device.as_ref() != Some(&device)
        || texture.GetDevice(&mut texture_device).is_err()
        || texture_device.as_ref() != Some(&device)
    {
        return -1;
    }
    let Ok(list) = list.cast::<ID3D12GraphicsCommandList7>() else {
        return -1;
    };
    let Ok(target) = Target::from_texture(&device, texture.clone()) else {
        return -1;
    };
    if target.pitch() != 2048 {
        return -1;
    }
    target.record_enhanced_copy(&list, dst, false);
    1
}

#[repr(C)]
pub struct Capture {
    texture: *mut c_void,
    buffer: *mut c_void,
}

#[repr(C)]
pub struct Batch {
    generation: u64,
    frame: u64,
    ticket: u64,
    samples: *const Capture,
    count: usize,
}

impl Batch {
    fn follows(&self, prior: &Self, generation: u64) -> bool {
        generation != 0
            && prior.generation == generation
            && self.generation == generation
            && prior.frame.checked_add(1) == Some(self.frame)
            && prior.ticket != 0
            && prior.ticket < self.ticket
            && (1..=32).contains(&prior.count)
            && prior.count == self.count
            && !prior.samples.is_null()
            && !self.samples.is_null()
    }

    fn ready(&self, completed: u64) -> bool {
        completed != u64::MAX && completed >= self.ticket
    }
}

struct Mapped<'a>(&'a ID3D12Resource, *const u8);
impl Drop for Mapped<'_> {
    fn drop(&mut self) {
        unsafe { self.0.Unmap(0, Some(&D3D12_RANGE::default())) }
    }
}

// SAFETY: Serialized owner callback. Both complete batches must have been
// recorded by capture_v1 on one queue and signalled on its monotonic fence.
// The provider holds all COM references and leases each buffer until return.
// Pass generation zero outside native home. Invalidate on close or device loss.
#[no_mangle]
pub unsafe extern "system" fn ifruit_phone_bind_v1(
    generation: u64,
    fence: *mut c_void,
    previous: *const Batch,
    current: *const Batch,
) -> u64 {
    let (Some(a), Some(b), Some(fence)) = (
        previous.as_ref(),
        current.as_ref(),
        ID3D12Fence::from_raw_borrowed(&fence),
    ) else {
        return 0;
    };
    if !b.follows(a, generation) || !b.ready(fence.GetCompletedValue()) {
        return 0;
    }
    let mut device: Option<ID3D12Device> = None;
    if fence.GetDevice(&mut device).is_err() || device.is_none() {
        return 0;
    }
    let first = std::slice::from_raw_parts(a.samples, a.count);
    let last = std::slice::from_raw_parts(b.samples, b.count);
    let mut leases: Vec<Mapped> = Vec::with_capacity(2 * a.count);
    let mut pairs = Vec::with_capacity(a.count);
    for (i, sample) in last.iter().enumerate() {
        let Some(texture) = ID3D12Resource::from_raw_borrowed(&sample.texture) else {
            return 0;
        };
        let mut owner: Option<ID3D12Device> = None;
        if texture.GetDevice(&mut owner).is_err()
            || owner != device
            || last[..i].iter().any(|s| s.texture == sample.texture)
        {
            return 0;
        }
        let Some(old) = first.iter().find(|s| s.texture == sample.texture) else {
            return 0;
        };
        for entry in [old, sample] {
            let Some(buf) = ID3D12Resource::from_raw_borrowed(&entry.buffer) else {
                return 0;
            };
            if leases.iter().any(|m| m.0 == buf) || readback_device(buf) != device {
                return 0;
            }
            let mut data = std::ptr::null_mut();
            let range = D3D12_RANGE {
                Begin: 0,
                End: home::SIZE,
            };
            if buf.Map(0, Some(&range), Some(&mut data)).is_err() {
                return 0;
            }
            leases.push(Mapped(buf, data.cast()));
        }
        pairs.push(home::Candidate {
            previous: leases[2 * i].1,
            current: leases[2 * i + 1].1,
            bytes: home::SIZE,
        });
    }
    let selected = home::ifruit_phone_select_v1(pairs.as_ptr(), pairs.len(), 1);
    drop(leases);
    if selected == 0 {
        return 0;
    }
    ifruit_phone_open_v1(last[selected - 1].texture)
}

// Only the live adapter retains a frame across recording opportunities.
// A cache belongs to one renderer session. No GPU resource is retained here.
#[derive(Default)]
pub(super) struct Snapshot {
    session: u64,
    image: Option<(i32, Arc<[u8]>)>,
}

impl Snapshot {
    fn latest(&mut self, id: u64, output: &Output) -> Option<(i32, Arc<[u8]>)> {
        if self.session != id {
            self.session = id;
            self.image = None;
        }
        match output.frame.try_lock() {
            Ok(frame) if frame.0 > 0 => self.image = Some(frame.clone()),
            Err(std::sync::TryLockError::WouldBlock) => (),
            _ => self.image = None,
        }
        self.image.clone()
    }
}

pub(super) unsafe fn draw_live(
    id: u64,
    barrier: &D3D12_TEXTURE_BARRIER,
    list: *mut c_void,
    buffer: *mut c_void,
    cache: &mut Snapshot,
) -> i32 {
    let Some(texture) = boundary(barrier) else {
        return -1;
    };
    draw(id, texture.as_raw(), list, buffer, true, Some(cache))
}

unsafe fn draw(
    id: u64,
    texture: *mut c_void,
    commands: *mut c_void,
    buffer: *mut c_void,
    enhanced: bool,
    cache: Option<&mut Snapshot>,
) -> i32 {
    let Ok(active) = ACTIVE.try_lock() else {
        return 0;
    };
    let Some(session) = active.as_ref().filter(|s| s.id == id) else {
        return -1;
    };
    if session.resource.as_raw() != texture || (enhanced && !session.enhanced) {
        return -1;
    }
    let status = session.output.status.load(Ordering::Acquire);
    if status != 0 {
        return status;
    }
    let Some(list) = ID3D12GraphicsCommandList::from_raw_borrowed(&commands) else {
        return -1;
    };
    let Some(src) = ID3D12Resource::from_raw_borrowed(&buffer) else {
        return -1;
    };
    if list.GetType() != D3D12_COMMAND_LIST_TYPE_DIRECT
        || src.GetDesc().Dimension != D3D12_RESOURCE_DIMENSION_BUFFER
    {
        return -1;
    }
    let mut props = D3D12_HEAP_PROPERTIES::default();
    if src.GetHeapProperties(Some(&mut props), None).is_err()
        || props.Type != D3D12_HEAP_TYPE_UPLOAD
    {
        return -1;
    }
    let mut src_device: Option<ID3D12Device> = None;
    let mut list_device: Option<ID3D12Device> = None;
    if src.GetDevice(&mut src_device).is_err()
        || list.GetDevice(&mut list_device).is_err()
        || src_device.as_ref() != Some(&session.device)
        || list_device.as_ref() != Some(&session.device)
    {
        return -1;
    }
    let mut temporary = Snapshot::default();
    let Some(current) = cache.unwrap_or(&mut temporary).latest(id, &session.output) else {
        return 0;
    };
    if session.target.stage(src, &current.1).is_err() {
        return -1;
    }
    if enhanced {
        let Ok(list7) = list.cast::<ID3D12GraphicsCommandList7>() else {
            return -1;
        };
        session.target.record_enhanced_copy(&list7, src, true);
    } else {
        session.target.record_upload(list, src);
    }
    current.0
}

#[no_mangle]
pub extern "system" fn ifruit_phone_close_v1(id: u64) -> i32 {
    // Serial provider callbacks can close even while the renderer waits on input.
    let Ok(mut active) = ACTIVE.lock() else {
        return 0;
    };
    if active.as_ref().is_some_and(|s| s.id == id) {
        *active = None;
        return 1;
    }
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn completed_image_survives_publication_but_not_reopening() {
        let output = Output::default();
        let mut snapshot = Snapshot::default();
        assert!(snapshot.latest(1, &output).is_none());
        *output.frame.lock().unwrap() = (1, Arc::from([42]));
        assert_eq!(snapshot.latest(1, &output).unwrap().0, 1);
        let mut writer = output.frame.lock().unwrap();
        *writer = (2, Arc::from([43]));
        assert_eq!(snapshot.latest(1, &output).unwrap().1[0], 42);
        assert!(snapshot.latest(2, &output).is_none());
        drop(writer);
        assert_eq!(snapshot.latest(2, &output).unwrap().1[0], 43);
    }

    #[test]
    fn handoff_order_matches_embedded_launcher() {
        assert!(include_str!("../../../research/design/prototype/app.js")
            .contains("['Messages','Contacts','Camera','Phone']"));
        assert_eq!(original_route(0), None);
        assert_eq!(original_route(1), Some("to_app_text_messenger"));
        assert_eq!(original_route(2), Some("to_app_contacts"));
        assert_eq!(original_route(3), Some("to_app_camera"));
        assert_eq!(original_route(4), Some("to_app_calls"));
        assert_eq!(original_route(5), None);
    }

    #[test]
    fn capture_requires_one_continuous_home_and_ordered_submissions() {
        let sample = Capture {
            texture: std::ptr::null_mut(),
            buffer: std::ptr::null_mut(),
        };
        let batch = |generation, frame, ticket, count| Batch {
            generation,
            frame,
            ticket,
            samples: &sample,
            count,
        };
        let prior = batch(7, 40, 100, 1);
        let next = batch(7, 41, 104, 1);
        assert!(next.follows(&prior, 7));
        assert!(!next.follows(&prior, 0));
        assert!(!next.follows(&prior, 8));
        assert!(!next.follows(&batch(6, 40, 100, 1), 7));
        assert!(!next.follows(&batch(7, 39, 100, 1), 7));
        assert!(!next.follows(&batch(7, 40, 104, 1), 7));
        assert!(!next.follows(&batch(7, 40, 100, 2), 7));
        assert!(!batch(7, 0, 104, 1).follows(&batch(7, u64::MAX, 100, 1), 7));
        assert!(!next.ready(103));
        assert!(next.ready(104));
        assert!(!next.ready(u64::MAX));
    }
}
