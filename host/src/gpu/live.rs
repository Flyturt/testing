//! Experimental Frontier SDR integration. Own-process graphics callbacks only.
//! Loaded by the normal mod loader after the host verifies all title sites.
use super::{home, phone, upload, Result};
use std::ffi::c_void;
use std::sync::{
    atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering::*},
    Mutex, OnceLock,
};
use std::time::{Duration, Instant};
use windows::{
    core::Interface,
    Win32::Graphics::{Direct3D::D3D_FEATURE_LEVEL_12_0, Direct3D12::*, Dxgi::Common::*, Dxgi::*},
};

type Barrier = unsafe extern "system" fn(*mut c_void, u32, *const D3D12_BARRIER_GROUP);
type Execute = unsafe extern "system" fn(*mut c_void, u32, *const *mut c_void);
static ORIGINAL: OnceLock<(Barrier, Execute)> = OnceLock::new();
static READY: AtomicBool = AtomicBool::new(false);
// Odd epochs permit home recognition. Even epochs belong to the game.
static EPOCH: AtomicU64 = AtomicU64::new(0);
static QUEUE: OnceLock<ID3D12CommandQueue> = OnceLock::new();
static INPUT_SESSION: AtomicU64 = AtomicU64::new(0);
static STATE: Mutex<Option<Bridge>> = Mutex::new(None);
static BUSY: AtomicUsize = AtomicUsize::new(0);
static LOCKED: AtomicUsize = AtomicUsize::new(0);
static NO_IMAGE: AtomicUsize = AtomicUsize::new(0);
static COPIES: AtomicUsize = AtomicUsize::new(0);

// Diagnostic runs only. Never write files from the graphics or event callbacks.
type TraceRow = (u128, &'static str, u64, u64, [u64; 4], usize);
static TRACE: OnceLock<(Instant, std::sync::mpsc::SyncSender<TraceRow>)> = OnceLock::new();
static DROPPED: AtomicUsize = AtomicUsize::new(0);

fn start_trace() {
    if std::env::var("IFRUIT_PHONE_TRACE").as_deref() != Ok("1") {
        return;
    }
    let Some(dir) = crate::win::DATA_DIR.get() else {
        return;
    };
    let path = dir.join("logs/phone-trace.csv");
    let Ok(mut file) = std::fs::File::create(path) else {
        log("Cannot create phone trace");
        return;
    };
    let (tx, rx) = std::sync::mpsc::sync_channel::<TraceRow>(4096);
    let start = Instant::now();
    if std::thread::Builder::new()
        .name("ifruit-trace".into())
        .spawn(move || {
            use std::io::Write;
            let mut file = std::io::BufWriter::new(&mut file);
            let _ = writeln!(file, "us,event,epoch,session,a,b,c,d,dropped");
            let mut last = Instant::now();
            for _ in 0..250000 {
                let Ok((us, kind, e, id, [a, b, c, d], lost)) =
                    rx.recv_timeout(Duration::from_secs(300))
                else {
                    break;
                };
                if writeln!(file, "{us},{kind},{e},{id},{a},{b},{c},{d},{lost}").is_err() {
                    break;
                }
                if last.elapsed() >= Duration::from_millis(100) {
                    let _ = file.flush();
                    last = Instant::now();
                }
            }
        })
        .is_ok()
    {
        let _ = TRACE.set((start, tx));
        trace(
            "start",
            [
                std::time::SystemTime::now()
                    .duration_since(std::time::UNIX_EPOCH)
                    .unwrap_or_default()
                    .as_millis() as u64,
                0,
                0,
                0,
            ],
        );
    }
}
pub(crate) fn trace(kind: &'static str, fields: [u64; 4]) {
    if let Some((start, tx)) = TRACE.get() {
        if tx
            .try_send((
                start.elapsed().as_micros(),
                kind,
                EPOCH.load(Relaxed),
                INPUT_SESSION.load(Relaxed),
                fields,
                DROPPED.load(Relaxed),
            ))
            .is_err()
        {
            DROPPED.fetch_add(1, Relaxed);
        }
    }
}

fn log(s: &str) {
    if let Some(dir) = crate::win::DATA_DIR.get() {
        crate::log::log_line(dir, &format!("[GPU] {s}"));
    }
}
fn transition(epoch: u64, event: &str) -> u64 {
    let candidate = match event {
        "media_focus" => true,
        // A native tile has its own selectable flow. Never obscure its launch.
        "tile_focus_0" | "tile_focus_1" | "tile_focus_2" | "tile_focus_3" | "exit" | "launch"
        | "menu" | "app_exit" | "focus" | "native_back" => false,
        _ => return epoch,
    };
    epoch.wrapping_add(u64::from(candidate != (epoch & 1 != 0)))
}

fn revoke(epoch: u64) {
    if epoch & 1 != 0 {
        let _ = EPOCH.compare_exchange(epoch, epoch.wrapping_add(1), AcqRel, Acquire);
    }
}

pub(crate) fn input_session() -> u64 {
    let epoch = EPOCH.load(Acquire);
    if epoch & 1 == 0 || !READY.load(Acquire) || INPUT_EPOCH.load(Acquire) != epoch {
        return 0;
    }
    INPUT_SESSION.load(Acquire)
}

pub(crate) fn navigate(id: u64, key: u32) {
    if id != 0 && id == input_session() {
        let accepted = phone::ifruit_phone_input_v1(id, key);
        trace("control", [id, key as u64, accepted as u64, 0]);
    }
}

pub(crate) fn select_media() -> bool {
    let id = input_session();
    if id == 0 {
        return false;
    }
    // A full queue must never turn a UI selection into a Windows media action.
    let accepted = phone::ifruit_phone_input_v1(id, 4);
    trace("control", [id, 4, accepted as u64, 0]);
    true
}

// Two Frontier trials observed this action on Back. Only yield the preview,
// never suppress, synthesize or reinterpret the event for the native phone.
const BACK_ACTION: u32 = 0xde4d_21cb;
fn live_kind(kind: &str, param: u32) -> &str {
    if kind == "action" && param == BACK_ACTION {
        "native_back"
    } else {
        kind
    }
}

// STACK_CCtl contains three horizontally wrapping buttons. Use the actual
// focus change, not the physical D-pad, to avoid duplicate input.
fn horizontal(previous: u32, current: u32) -> Option<u32> {
    if previous >= 3 || current >= 3 || previous == current {
        return None;
    }
    Some(if (previous + 1) % 3 == current { 3 } else { 2 })
}
pub(crate) fn phone_event(kind: &str, index: u32, param: u32) {
    static LAST: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(u32::MAX);
    if !READY.load(Acquire) {
        return;
    }
    let kind = live_kind(kind, param);
    if kind == "native_back" {
        crate::media::shoulders::set_focus(false);
    }
    let prior = EPOCH.fetch_update(AcqRel, Acquire, |epoch| {
        let next = transition(epoch, kind);
        (next != epoch).then_some(next)
    });
    if kind == "media_focus" {
        let previous = LAST.swap(index, AcqRel);
        if prior.is_err() {
            if let Some(key) = horizontal(previous, index) {
                navigate(input_session(), key);
            }
        }
    } else if prior.is_ok() {
        LAST.store(u32::MAX, Release);
    }
}

static INPUT_EPOCH: AtomicU64 = AtomicU64::new(0);

// A lane cannot be touched again before its own queue signal completes.
// Separate fences permit recording and submitting lists in different orders.
struct Submission {
    fence: ID3D12Fence,
    list: AtomicUsize,
    ticket: AtomicU64,
}
static SIGNALS: OnceLock<Vec<Submission>> = OnceLock::new();
const LANES: usize = 4;
struct Lane {
    upload: ID3D12Resource,
    target: Option<ID3D12Resource>,
    ticket: u64,
}
// Opening animations can briefly match the grid and then obscure it.
// Stay read-only until three successive completed pairs agree.
#[derive(Default)]
struct HomeEvidence(u8);
impl HomeEvidence {
    fn observe(&mut self, matched: bool) -> bool {
        self.0 = if matched { self.0.saturating_add(1) } else { 0 };
        self.0 >= 3
    }
}

struct Bridge {
    device: ID3D12Device,
    lanes: Vec<Lane>,
    samples: [ID3D12Resource; 2],
    owners: [Option<usize>; 2],
    target: Option<ID3D12Resource>,
    epoch: u64,
    ticket: u64,
    evidence: HomeEvidence,
    snapshot: phone::Snapshot,
    captured: usize,
    session: u64,
    last: Instant,
}

impl Bridge {
    unsafe fn new(device: ID3D12Device) -> Result<Self> {
        let desc = D3D12_RESOURCE_DESC {
            Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
            Width: home::SIZE as u64,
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
        let sample = || {
            upload::allocate(
                &device,
                D3D12_HEAP_TYPE_READBACK,
                &desc,
                D3D12_RESOURCE_STATE_COPY_DEST,
            )
        };
        let mut lanes = Vec::new();
        let mut signals = Vec::new();
        for _ in 0..LANES {
            lanes.push(Lane {
                upload: upload::allocate(
                    &device,
                    D3D12_HEAP_TYPE_UPLOAD,
                    &desc,
                    D3D12_RESOURCE_STATE_GENERIC_READ,
                )?,
                target: None,
                ticket: 0,
            });
            signals.push(Submission {
                fence: device.CreateFence(0, D3D12_FENCE_FLAG_NONE)?,
                list: AtomicUsize::new(0),
                ticket: AtomicU64::new(0),
            });
        }
        SIGNALS.set(signals).map_err(|_| "Already registered")?;
        Ok(Self {
            lanes,
            owners: [None; 2],
            samples: [sample()?, sample()?],
            device,
            target: None,
            epoch: 0,
            ticket: 0,
            evidence: HomeEvidence::default(),
            snapshot: phone::Snapshot::default(),
            captured: 0,
            session: 0,
            last: Instant::now(),
        })
    }
    fn close(&mut self) {
        INPUT_SESSION.store(0, Release);
        if self.session != 0 {
            trace(
                "close",
                [
                    self.session,
                    self.epoch,
                    self.ticket,
                    self.last.elapsed().as_millis() as u64,
                ],
            );
            phone::ifruit_phone_close_v1(self.session);
            self.session = 0;
        }
        self.captured = 0;
        self.evidence = HomeEvidence::default();
        self.snapshot = phone::Snapshot::default();
        self.target = None;
    }
    unsafe fn retire(&mut self) {
        let Some(signals) = SIGNALS.get() else { return };
        for (i, lane) in self.lanes.iter_mut().enumerate() {
            if lane.target.is_none() || signals[i].list.load(Acquire) != 0 {
                continue;
            }
            let completed = signals[i].fence.GetCompletedValue();
            if completed == u64::MAX {
                READY.store(false, Release);
                return;
            }
            if completed >= lane.ticket {
                lane.target = None;
                for owner in &mut self.owners {
                    if *owner == Some(i) {
                        *owner = None;
                    }
                }
            }
        }
    }

    unsafe fn poll(&mut self) {
        self.retire();
        if self.epoch & 1 == 0 || self.epoch != EPOCH.load(Acquire) {
            self.close();
            return;
        }
        if self.last.elapsed() > Duration::from_secs(2) {
            revoke(self.epoch);
            self.close();
            return;
        }
        if self.owners.iter().any(Option::is_some) || self.captured != 2 {
            return;
        }
        let Some(texture) = self.target.as_ref() else {
            return;
        };
        let mut mapped = [std::ptr::null_mut(); 2];
        let range = D3D12_RANGE {
            Begin: 0,
            End: home::SIZE,
        };
        for i in 0..2 {
            if self.samples[i]
                .Map(0, Some(&range), Some(&mut mapped[i]))
                .is_err()
            {
                if i == 1 {
                    self.samples[0].Unmap(0, Some(&D3D12_RANGE::default()));
                }
                self.captured = 0;
                self.evidence = HomeEvidence::default();
                if self.session != 0 {
                    revoke(self.epoch);
                    self.close();
                }
                return;
            }
        }
        let pair = home::Candidate {
            previous: mapped[0].cast(),
            current: mapped[1].cast(),
            bytes: home::SIZE,
        };
        let selected = home::ifruit_phone_select_v1(&pair, 1, 1);
        trace(
            "pair",
            [selected as u64, self.ticket, self.session, self.epoch],
        );
        for sample in &self.samples {
            sample.Unmap(0, Some(&D3D12_RANGE::default()));
        }
        self.captured = 0;
        if self.session != 0 {
            if selected != 1 {
                self.close();
                revoke(self.epoch);
                log("Native content changed, yielding phone");
            }
        } else if self.evidence.observe(selected == 1)
            && self.epoch == EPOCH.load(Acquire)
            && self.epoch & 1 != 0
        {
            self.session = phone::ifruit_phone_open_v1(texture.as_raw());
            trace("open", [self.session, self.ticket, self.epoch, 0]);
            if self.session != 0 {
                log("Native home confirmed on three completed pairs");
            }
        }
    }
    unsafe fn record(
        &mut self,
        list: *mut c_void,
        b: &D3D12_TEXTURE_BARRIER,
        texture: &ID3D12Resource,
    ) {
        self.retire();
        let epoch = EPOCH.load(Acquire);
        if epoch & 1 == 0 || !READY.load(Acquire) {
            return;
        }
        if self.epoch != epoch {
            self.close();
            self.epoch = epoch;
        }
        if let Some(current) = &self.target {
            if current != texture {
                trace("changed", [self.ticket, 0, 0, 0]);
                self.close();
                revoke(self.epoch);
                return;
            }
        } else {
            let mut device: Option<ID3D12Device> = None;
            if texture.GetDevice(&mut device).is_err() || device.as_ref() != Some(&self.device) {
                return;
            }
            self.target = Some(texture.clone());
        }
        self.last = Instant::now();
        // Inspect freshly drawn pixels before replacing them. Recheck ownership
        // even on the same resource, e.g. when a native call takes over.
        let Some(signals) = SIGNALS.get() else { return };
        let Some(i) = self.lanes.iter().position(|lane| lane.target.is_none()) else {
            BUSY.fetch_add(1, Relaxed);
            return;
        };
        let mut recorded = false;
        if self.captured < 2 && self.owners[self.captured].is_none() {
            if phone::record_native(b, list, self.samples[self.captured].as_raw()) != 1 {
                return;
            }
            self.owners[self.captured] = Some(i);
            self.captured += 1;
            recorded = true;
        }
        let lane = &mut self.lanes[i];
        if self.session != 0 && EPOCH.load(Acquire) == epoch {
            let n = phone::draw_live(
                self.session,
                b,
                list,
                lane.upload.as_raw(),
                &mut self.snapshot,
            );
            trace(
                "draw",
                [n as i64 as u64, i as u64, self.ticket + 1, self.session],
            );
            if n > 0 {
                recorded = true;
                COPIES.fetch_add(1, Relaxed);
                INPUT_SESSION.store(self.session, Release);
                INPUT_EPOCH.store(self.epoch, Release);
            } else if n == 0 {
                NO_IMAGE.fetch_add(1, Relaxed);
            } else {
                revoke(self.epoch);
                INPUT_SESSION.store(0, Release);
            }
        }
        if recorded {
            self.ticket += 1;
            lane.ticket = self.ticket;
            lane.target = Some(texture.clone());
            signals[i].ticket.store(self.ticket, Release);
            signals[i].list.store(list as usize, Release);
        }
    }
}

// Copies record into the same list. Never re-enter for our own transitions.
unsafe extern "system" fn barrier(
    list: *mut c_void,
    count: u32,
    groups: *const D3D12_BARRIER_GROUP,
) {
    let Some(&(original, _)) = ORIGINAL.get() else {
        return;
    };
    if READY.load(Relaxed)
        && (EPOCH.load(Acquire) & 1 != 0 || TRACE.get().is_some())
        && count > 0
        && !groups.is_null()
    {
        for group in std::slice::from_raw_parts(groups, count as usize) {
            if group.Type != D3D12_BARRIER_TYPE_TEXTURE || group.NumBarriers == 0 {
                continue;
            }
            for b in std::slice::from_raw_parts(
                group.Anonymous.pTextureBarriers,
                group.NumBarriers as usize,
            ) {
                let forward = b.LayoutBefore == D3D12_BARRIER_LAYOUT_RENDER_TARGET
                    && (b.LayoutAfter == D3D12_BARRIER_LAYOUT_GENERIC_READ
                        || b.LayoutAfter == D3D12_BARRIER_LAYOUT_SHADER_RESOURCE);
                if !forward && (TRACE.get().is_none() || EPOCH.load(Acquire) & 1 == 0) {
                    continue;
                }
                let Some(texture) = b.pResource.as_ref() else {
                    continue;
                };
                let d = texture.GetDesc();
                if d.Width != 512 || d.Height != 1024 {
                    continue;
                }
                if d.Format != DXGI_FORMAT_R8G8B8A8_UNORM_SRGB {
                    if TRACE.get().is_some() && EPOCH.load(Acquire) & 1 != 0 {
                        trace(
                            "other_format",
                            [
                                d.Format.0 as u64,
                                b.LayoutBefore.0 as u64,
                                b.LayoutAfter.0 as u64,
                                0,
                            ],
                        );
                    }
                    continue;
                }
                if TRACE.get().is_some() {
                    use std::hash::{Hash, Hasher};
                    let mut tag = std::collections::hash_map::DefaultHasher::new();
                    texture.as_raw().hash(&mut tag);
                    if !forward {
                        trace(
                            "transition",
                            [
                                tag.finish(),
                                b.LayoutBefore.0 as u64,
                                b.LayoutAfter.0 as u64,
                                (b.AccessBefore.0 as u64) << 32 | b.AccessAfter.0 as u64,
                            ],
                        );
                        continue;
                    }
                    trace(
                        "target",
                        [
                            tag.finish(),
                            b.LayoutAfter.0 as u64,
                            b.AccessAfter.0 as u64,
                            b.SyncAfter.0 as u64,
                        ],
                    );
                }
                if EPOCH.load(Acquire) & 1 == 0 {
                    continue;
                }
                if let Ok(mut state) = STATE.try_lock() {
                    if let Some(s) = state.as_mut() {
                        s.record(list, b, texture);
                    }
                } else {
                    LOCKED.fetch_add(1, Relaxed);
                }
            }
        }
    }
    original(list, count, groups);
}

unsafe extern "system" fn execute(queue: *mut c_void, count: u32, lists: *const *mut c_void) {
    let Some(&(_, original)) = ORIGINAL.get() else {
        return;
    };
    original(queue, count, lists);
    if TRACE.get().is_some() && EPOCH.load(Acquire) & 1 != 0 {
        trace("batch", [count as u64, 0, 0, 0]);
    }
    if count == 0 || lists.is_null() || !READY.load(Acquire) {
        return;
    }
    let Some(signals) = SIGNALS.get() else { return };
    for slot in signals {
        let list = slot.list.load(Acquire);
        if list == 0
            || !std::slice::from_raw_parts(lists, count as usize)
                .iter()
                .any(|&p| p as usize == list)
        {
            continue;
        }
        let Some(q) = ID3D12CommandQueue::from_raw_borrowed(&queue) else {
            return;
        };
        if QUEUE.get_or_init(|| q.clone()) != q
            || q.Signal(&slot.fence, slot.ticket.load(Acquire)).is_err()
        {
            READY.store(false, Release);
            return;
        }
        trace("submit", [slot.ticket.load(Acquire), count as u64, 0, 0]);
        slot.list.store(0, Release);
    }
}

// Use only SDK-named dispatch fields in the current Frontier process.
// No title addresses, launcher files or executable instructions are changed.
#[link(name = "kernel32")]
extern "system" {
    fn GetModuleHandleA(name: *const u8) -> usize;
    fn GetModuleHandleExA(flags: u32, address: *const u8, module: *mut usize) -> i32;
    fn VirtualProtect(address: *mut c_void, len: usize, flags: u32, previous: *mut u32) -> i32;
}
unsafe fn install(core: usize) -> Result<()> {
    let factory: IDXGIFactory6 = CreateDXGIFactory2(DXGI_CREATE_FACTORY_FLAGS(0))?;
    let adapter: IDXGIAdapter1 =
        factory.EnumAdapterByGpuPreference(0, DXGI_GPU_PREFERENCE_HIGH_PERFORMANCE)?;
    let mut device: Option<ID3D12Device> = None;
    D3D12CreateDevice(&adapter, D3D_FEATURE_LEVEL_12_0, &mut device)?;
    let device = device.ok_or("Missing device")?;
    let queue: ID3D12CommandQueue =
        device.CreateCommandQueue(&D3D12_COMMAND_QUEUE_DESC::default())?;
    let allocator: ID3D12CommandAllocator =
        device.CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT)?;
    let list: ID3D12GraphicsCommandList7 =
        device.CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, &allocator, None)?;
    list.Close()?;
    let lt = Interface::vtable(&list);
    let qt = Interface::vtable(&queue);
    let old = (lt.Barrier, qt.ExecuteCommandLists);
    let entries = [
        (
            std::ptr::addr_of!(qt.ExecuteCommandLists) as usize,
            old.1 as usize,
            execute as *const () as usize,
        ),
        (
            std::ptr::addr_of!(lt.Barrier) as usize,
            old.0 as usize,
            barrier as *const () as usize,
        ),
    ];
    for (field, method, _) in entries {
        for p in [field, method] {
            let mut owner = 0;
            if GetModuleHandleExA(6, p as *const u8, &mut owner) == 0 || owner != core {
                return Err("Unexpected D3D12 interface owner".into());
            }
        }
    }
    let bridge = Bridge::new(device)?;
    *STATE.lock().map_err(|_| "State unavailable")? = Some(bridge);
    ORIGINAL.set(old).map_err(|_| "Already registered")?;
    for (field, method, callback) in entries {
        let mut previous = 0;
        let address = field as *mut c_void;
        let len = std::mem::size_of::<usize>();
        if VirtualProtect(address, len, 4, &mut previous) == 0 {
            return Err("D3D12 dispatch unavailable".into());
        }
        let result =
            (*(field as *const AtomicUsize)).compare_exchange(method, callback, SeqCst, SeqCst);
        let mut unused = 0;
        if VirtualProtect(address, len, previous, &mut unused) == 0 || result.is_err() {
            return Err("D3D12 dispatch changed".into());
        }
    }
    READY.store(true, Release);
    trace("ready", [0; 4]);
    Ok(())
}

pub(crate) fn start() {
    start_trace();
    let Ok(path) = std::env::current_exe() else {
        return;
    };
    if !matches!(
        path.file_name().and_then(|s| s.to_str()),
        Some("larp-diag.exe" | "larp.exe")
    ) {
        return;
    }
    let _ = std::thread::Builder::new()
        .name("ifruit-frontier".into())
        .spawn(|| {
            let mut core = 0;
            for _ in 0..180 {
                core = unsafe { GetModuleHandleA(b"D3D12Core.dll\0".as_ptr()) };
                if core != 0 {
                    break;
                }
                std::thread::sleep(Duration::from_secs(1));
            }
            if core == 0 {
                log("No graphics runtime");
                return;
            }
            std::thread::sleep(Duration::from_secs(5));
            if let Err(e) = unsafe { install(core) } {
                log(&format!("Disabled: {e}"));
                return;
            }
            log("Frontier graphics adapter ready");
            let mut last_count = 0;
            while READY.load(Acquire) {
                std::thread::sleep(Duration::from_millis(6));
                let Ok(mut state) = STATE.try_lock() else {
                    continue;
                };
                let Some(s) = state.as_mut() else { return };
                unsafe {
                    s.poll();
                }
                let count = COPIES.load(Relaxed);
                if s.session == 0 && count != last_count {
                    let recorded = count - last_count;
                    last_count = count;
                    drop(state);
                    log(&format!("Phone session ended, {recorded} copies recorded, busy={} locked={} no_image={}",
                        BUSY.swap(0, Relaxed), LOCKED.swap(0, Relaxed), NO_IMAGE.swap(0, Relaxed)));
                }
            }
            INPUT_SESSION.store(0, Release);
            if let Ok(mut state) = STATE.lock() {
                if let Some(s) = state.as_mut() {
                    s.close();
                }
            }
            log("Graphics adapter stopped");
        });
}

#[cfg(test)]
mod tests {
    use super::{horizontal, live_kind, transition, BACK_ACTION};

    #[test]
    fn opening_animation_requires_a_new_stable_sequence() {
        let mut home = super::HomeEvidence::default();
        for matched in [true, true, false, true, true] {
            assert!(!home.observe(matched));
        }
        assert!(home.observe(true));
        assert!(!home.observe(false));
    }

    #[test]
    fn native_focus_tracks_the_wrapping_transport_row() {
        for (i, j) in [(0, 1), (1, 2), (2, 0)] {
            assert_eq!(horizontal(i, j), Some(3));
            assert_eq!(horizontal(j, i), Some(2));
            assert_eq!(horizontal(j, j), None);
        }
        assert_eq!(horizontal(u32::MAX, 0), None);
        assert_eq!(horizontal(1, 3), None);
        assert_eq!(transition(1, live_kind("action", BACK_ACTION)), 2);
        assert_eq!(transition(1, live_kind("action", 0)), 1);
        assert_eq!(transition(1, live_kind("media_focus", BACK_ACTION)), 1);
    }

    #[test]
    fn native_interruptions_require_new_home_evidence() {
        let mut e = 0;
        for _ in 0..100 {
            for event in [
                "launch",
                "native_back",
                "menu",
                "exit",
                "app_exit",
                "focus",
                "tile_focus_0",
                "tile_focus_3",
            ] {
                let open = transition(e, "media_focus");
                assert_eq!(open, e + 1);
                for duplicate in ["media_focus", "media_prev"] {
                    assert_eq!(transition(open, duplicate), open);
                }
                e = transition(open, event);
                assert_eq!(e, open + 1);
                assert_eq!(transition(e, "app_exit"), e);
                assert_eq!(transition(e, "tile_focus_0"), e);
            }
        }
    }
}
