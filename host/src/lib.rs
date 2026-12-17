//! iFruit Store host mod (`ifruit_store.dll`).
//!
//! Startup responsibilities:
//! - Resolve portable data directory (`mods\ifruit\` or `IFRUIT_DATA_DIR`).
//! - Spawn a background thread (never blocking `DllMain` / loader lock).
//! - Enumerate loaded modules via Toolhelp32 until the prepared game image
//!   (loaded by VODKA / `larp` via `LoadLibraryExW`) is found.
//! - Verify expected byte signatures read-only and log results to `logs\host.log`.

pub mod detour;
pub mod ev_hook;
pub mod frame;
#[cfg(windows)]
mod gpu;
pub mod ipc;
pub mod layout;
pub mod load_hook;
pub mod log;
pub mod manifest;
pub mod media;
pub mod paths;
pub mod phone_edits;
pub mod rbf;
#[cfg(windows)]
mod renderer;
pub mod sig;
pub mod store;
pub mod supervisor;
pub mod ui_edit;

pub const VERSION: &str = env!("CARGO_PKG_VERSION");

#[cfg(windows)]
pub(crate) fn is_readable_range_pub(addr: usize, len: usize) -> bool {
    win::is_readable_range(addr, len)
}

#[cfg(windows)]
mod win {
    use std::ffi::c_void;
    use std::path::PathBuf;
    use std::sync::OnceLock;
    use std::time::Duration;

    use crate::{log, paths, sig, VERSION};

    const DLL_PROCESS_ATTACH: u32 = 1;
    const MEM_COMMIT: u32 = 0x1000;
    const PAGE_NOACCESS: u32 = 0x01;
    const PAGE_GUARD: u32 = 0x100;
    const TH32CS_SNAPMODULE: u32 = 0x0000_0008;
    const INVALID_HANDLE_VALUE: *mut c_void = -1isize as *mut c_void;
    const MAX_MODULE_NAME32: usize = 255;
    const MAX_PATH: usize = 260;
    const POLL_INTERVAL_MS: u64 = 250;
    const MAX_ATTEMPTS: u32 = 120; // ~30 seconds

    #[repr(C)]
    #[derive(Default)]
    struct MemoryBasicInformation {
        base_address: usize,
        allocation_base: usize,
        allocation_protect: u32,
        partition_id: u16,
        _pad: u16,
        region_size: usize,
        state: u32,
        protect: u32,
        type_: u32,
    }

    #[repr(C)]
    struct ModuleEntry32W {
        dw_size: u32,
        th32_module_id: u32,
        th32_process_id: u32,
        glblcnt_usage: u32,
        proccnt_usage: u32,
        mod_base_addr: *mut u8,
        mod_base_size: u32,
        h_module: *mut c_void,
        sz_module: [u16; MAX_MODULE_NAME32 + 1],
        sz_exe_path: [u16; MAX_PATH],
    }

    impl Default for ModuleEntry32W {
        fn default() -> Self {
            Self {
                dw_size: std::mem::size_of::<Self>() as u32,
                th32_module_id: 0,
                th32_process_id: 0,
                glblcnt_usage: 0,
                proccnt_usage: 0,
                mod_base_addr: std::ptr::null_mut(),
                mod_base_size: 0,
                h_module: std::ptr::null_mut(),
                sz_module: [0; MAX_MODULE_NAME32 + 1],
                sz_exe_path: [0; MAX_PATH],
            }
        }
    }

    #[link(name = "kernel32")]
    extern "system" {
        fn GetCurrentProcessId() -> u32;
        fn GetModuleHandleW(lp_module_name: *const u16) -> *mut c_void;
        fn GetModuleFileNameW(
            h_module: *mut c_void,
            lp_filename: *mut u16,
            n_size: u32,
        ) -> u32;
        fn DisableThreadLibraryCalls(h_lib_module: *mut c_void) -> i32;
        fn CreateThread(
            lp_thread_attributes: *mut c_void,
            dw_stack_size: usize,
            lp_start_address: unsafe extern "system" fn(*mut c_void) -> u32,
            lp_parameter: *mut c_void,
            dw_creation_flags: u32,
            lp_thread_id: *mut u32,
        ) -> *mut c_void;
        fn CloseHandle(h_object: *mut c_void) -> i32;
        fn VirtualQuery(
            lp_address: *const c_void,
            lp_buffer: *mut MemoryBasicInformation,
            dw_length: usize,
        ) -> usize;
        fn CreateToolhelp32Snapshot(dw_flags: u32, th32_process_id: u32) -> *mut c_void;
        fn Module32FirstW(h_snapshot: *mut c_void, lpme: *mut ModuleEntry32W) -> i32;
        fn Module32NextW(h_snapshot: *mut c_void, lpme: *mut ModuleEntry32W) -> i32;
    }

    pub(super) static DATA_DIR: OnceLock<PathBuf> = OnceLock::new();

    fn utf16_nul_to_string(buf: &[u16]) -> String {
        let len = buf.iter().position(|&c| c == 0).unwrap_or(buf.len());
        String::from_utf16_lossy(&buf[..len])
    }

    fn module_dir(hmodule: *mut c_void) -> Option<PathBuf> {
        let mut buf = vec![0u16; 32768];
        let len = unsafe { GetModuleFileNameW(hmodule, buf.as_mut_ptr(), buf.len() as u32) };
        if len == 0 {
            return None;
        }
        let path_str = String::from_utf16_lossy(&buf[..len as usize]);
        PathBuf::from(path_str).parent().map(PathBuf::from)
    }

    pub(crate) fn is_readable_range(addr: usize, len: usize) -> bool {
        if addr == 0 || len == 0 {
            return false;
        }
        let mut mbi = MemoryBasicInformation::default();
        let ret = unsafe {
            VirtualQuery(
                addr as *const c_void,
                &mut mbi,
                std::mem::size_of::<MemoryBasicInformation>(),
            )
        };
        if ret == 0 || mbi.state != MEM_COMMIT {
            return false;
        }
        if (mbi.protect & (PAGE_NOACCESS | PAGE_GUARD)) != 0 {
            return false;
        }
        let end = match addr.checked_add(len) {
            Some(e) => e,
            None => return false,
        };
        let region_end = match mbi.base_address.checked_add(mbi.region_size) {
            Some(e) => e,
            None => return false,
        };
        end <= region_end
    }

    struct FoundModule {
        name: String,
        base: usize,
        size: u32,
    }

    fn find_game_module(host_base: usize) -> Option<FoundModule> {
        let pid = unsafe { GetCurrentProcessId() };
        let snap = unsafe { CreateToolhelp32Snapshot(TH32CS_SNAPMODULE, pid) };
        if snap == INVALID_HANDLE_VALUE || snap.is_null() {
            return None;
        }

        let mut entry = ModuleEntry32W::default();
        let mut found = None;
        let mut largest_other: Option<FoundModule> = None;

        if unsafe { Module32FirstW(snap, &mut entry) } != 0 {
            loop {
                let base = entry.mod_base_addr as usize;
                let size = entry.mod_base_size;
                let name = utf16_nul_to_string(&entry.sz_module);
                let lower = name.to_ascii_lowercase();

                if base != host_base {
                    if lower.contains("scarlett") || lower.contains("game_scarlett") {
                        found = Some(FoundModule { name, base, size });
                        break;
                    }
                    // Fallback: the game image is ~185 MB, far larger than normal DLLs.
                    if size > 64 * 1024 * 1024 {
                        let replace = largest_other
                            .as_ref()
                            .map(|prev| size > prev.size)
                            .unwrap_or(true);
                        if replace {
                            largest_other = Some(FoundModule { name, base, size });
                        }
                    }
                }

                entry.dw_size = std::mem::size_of::<ModuleEntry32W>() as u32;
                if unsafe { Module32NextW(snap, &mut entry) } == 0 {
                    break;
                }
            }
        }

        unsafe {
            CloseHandle(snap);
        }
        found.or(largest_other)
    }

    fn verify_all(data_dir: &PathBuf, m: &FoundModule) {
        log::log_line(
            data_dir,
            &format!(
                "game module found: '{}' base={:#x} size={} bytes ({:.1} MB)",
                m.name,
                m.base,
                m.size,
                m.size as f64 / (1024.0 * 1024.0)
            ),
        );

        let mut ok_count = 0usize;
        for site in sig::KNOWN_SITES {
            let addr = match m.base.checked_add(site.rva) {
                Some(a) => a,
                None => {
                    log::log_line(
                        data_dir,
                        &format!("sig check {} @ +{:#x}: OVERFLOW", site.name, site.rva),
                    );
                    continue;
                }
            };
            if !is_readable_range(addr, site.signature.len()) {
                log::log_line(
                    data_dir,
                    &format!("sig check {} @ +{:#x}: UNREADABLE", site.name, site.rva),
                );
                continue;
            }
            let ok = unsafe { sig::verify_site(m.base, site) };
            let status = if ok {
                ok_count += 1;
                "OK"
            } else {
                "MISMATCH"
            };
            log::log_line(
                data_dir,
                &format!("sig check {} @ +{:#x}: {status}", site.name, site.rva),
            );
        }

        log::log_line(
            data_dir,
            &format!(
                "v{VERSION} read-only check complete: {ok_count}/{} signatures matched",
                sig::KNOWN_SITES.len()
            ),
        );

        if ok_count == sig::KNOWN_SITES.len() {
            match crate::load_hook::win::install(data_dir, m.base) {
                Ok(()) => log::log_line(
                    data_dir,
                    "[LOAD] installed live RBF0 hook on +0x9df920",
                ),
                Err(e) => log::log_line(
                    data_dir,
                    &format!("[LOAD] failed to install hook: {e:?}"),
                ),
            }

            crate::ev_hook::win::install(data_dir, m.base);
            let live = std::env::var("IFRUIT_LIVE_FRONTIER")
                .map(|value| value == "1")
                .unwrap_or(option_env!("IFRUIT_BUILD_FRONTIER_PREVIEW") == Some("1"));
            if live {
                crate::gpu::live::start();
            }
        }
    }

    unsafe extern "system" fn worker(_param: *mut c_void) -> u32 {
        let Some(data_dir) = DATA_DIR.get() else {
            return 1;
        };

        if let Err(e) = paths::ensure_layout(data_dir) {
            log::log_line(data_dir,&format!("Cannot prepare iFruit folders: {e}"));
            return 1;
        }
        // Standalone acceptance run, with neither game hooks nor app startup.
        if std::env::var_os("IFRUIT_RENDERER_CHECK").as_deref() == Some(std::ffi::OsStr::new("provider")) {
            return 0;
        }
        if std::env::var_os("IFRUIT_RENDERER_CHECK").as_deref() == Some(std::ffi::OsStr::new("1")) {
            return match crate::renderer::check(data_dir) {
                Ok(()) => { log::log_line(data_dir, "Renderer check passed"); 0 }
                Err(e) => { log::log_line(data_dir, &format!("Renderer check failed: {e}")); 1 }
            };
        }
        log::log_line(
            data_dir,
            &format!("iFruit Store host v{VERSION} loaded (data_dir={})", data_dir.display()),
        );

        let store_path = data_dir.join("store.txt");
        if let Ok(contents) = std::fs::read_to_string(&store_path) {
            let urls = crate::store::parse_store_txt(&contents);
            log::log_line(
                data_dir,
                &format!("store.txt loaded: {} valid HTTPS source(s)", urls.len()),
            );

        } else {
            log::log_line(data_dir, "store.txt not present (local apps only)");
        }

        let local_apps = crate::store::scan_local_apps(data_dir);
        log::log_line(
            data_dir,
            &format!("local apps discovered: {}", local_apps.len()),
        );
        for app in &local_apps {
            log::log_line(
                data_dir,
                &format!(
                    "  app '{}' ({}) v{} runtime={:?}",
                    app.manifest.slug, app.manifest.name, app.manifest.version, app.manifest.runtime
                ),
            );
        }

        let registry = std::sync::Arc::new(std::sync::Mutex::new(
            crate::ipc::AppRegistry::with_data_dir(data_dir.clone()),
        ));
        crate::load_hook::win::set_registry(std::sync::Arc::clone(&registry));
        crate::ev_hook::win::set_registry(std::sync::Arc::clone(&registry));
        crate::media::start(data_dir.clone());
        match crate::ipc::spawn_server(crate::ipc::DEFAULT_PORT, std::sync::Arc::clone(&registry)) {
            Ok(()) => log::log_line(
                data_dir,
                &format!("IPC server listening on 127.0.0.1:{}", crate::ipc::DEFAULT_PORT),
            ),
            Err(e) => log::log_line(
                data_dir,
                &format!("IPC server failed to bind 127.0.0.1:{}: {e}", crate::ipc::DEFAULT_PORT),
            ),
        }

        // Launch out-of-process apps marked `autostart: true` (bounded by RestartGuard).
        let mut guard = crate::supervisor::RestartGuard::new();
        for app in &local_apps {
            if !app.enabled || !app.manifest.autostart {
                continue;
            }
            if !guard.allow_launch(&app.manifest.slug) {
                continue;
            }
            match crate::supervisor::spawn_app(&app.dir, &app.manifest, data_dir) {
                Ok(child) => {
                    let pid = child.id();
                    if let Ok(mut reg) = registry.lock() {
                        reg.register_child(app.manifest.slug.clone(), child);
                    }
                    log::log_line(
                        data_dir,
                        &format!("autostarted '{}' (pid={pid})", app.manifest.slug),
                    );
                }
                Err(e) => log::log_line(
                    data_dir,
                    &format!("autostart failed for '{}': {e}", app.manifest.slug),
                ),
            }
        }

        let host_base = unsafe { GetModuleHandleW(std::ptr::null()) } as usize;
        log::log_line(
            data_dir,
            &format!("iFruit Store host v{VERSION} waiting for game module (host_base={host_base:#x})"),
        );

        for attempt in 1..=MAX_ATTEMPTS {
            if let Some(m) = find_game_module(host_base) {
                log::log_line(data_dir, &format!("game module ready on attempt {attempt}"));
                verify_all(data_dir, &m);
                return 0;
            }
            std::thread::sleep(Duration::from_millis(POLL_INTERVAL_MS));
        }

        log::log_line(
            data_dir,
            "timed out waiting for game module; disabling cleanly",
        );
        0
    }

    fn init(hmodule: *mut c_void) {
        let env_override = std::env::var("IFRUIT_DATA_DIR").ok();
        let dll_dir = module_dir(hmodule);
        let data_dir = paths::resolve_data_dir(env_override.as_deref(), dll_dir.as_deref());

        let _ = DATA_DIR.set(data_dir.clone());

        let thread = unsafe {
            CreateThread(
                std::ptr::null_mut(),
                0,
                worker,
                std::ptr::null_mut(),
                0,
                std::ptr::null_mut(),
            )
        };
        if !thread.is_null() {
            unsafe {
                CloseHandle(thread);
            }
        } else {
            log::log_line(&data_dir, "ERROR: failed to spawn watcher thread");
        }
    }

    #[no_mangle]
    pub extern "system" fn DllMain(
        hmodule: *mut c_void,
        ul_reason_for_call: u32,
        _lp_reserved: *mut c_void,
    ) -> i32 {
        if ul_reason_for_call == DLL_PROCESS_ATTACH {
            unsafe {
                DisableThreadLibraryCalls(hmodule);
            }
            init(hmodule);
        }
        1
    }
}
