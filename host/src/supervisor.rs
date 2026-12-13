//! Out-of-process app launch planning, Windows Job Object lifecycle binding,
//! and crash-limit tracking.
//!
//! Apps run as separate OS child processes (never injected into the game) and are
//! bound to a kill-on-close Windows Job Object so closing VODKA never leaves orphan processes.

use std::collections::HashMap;
use std::path::{Path, PathBuf};

use crate::manifest::{AppManifest, Runtime};

pub const MAX_LAUNCH_ATTEMPTS: u32 = 3;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LaunchSpec {
    pub program: String,
    pub args: Vec<String>,
    pub cwd: PathBuf,
}

/// Builds the OS command to start an out-of-process app from `app_dir`.
pub fn build_launch_spec(app_dir: &Path, manifest: &AppManifest) -> LaunchSpec {
    let entry_path = app_dir.join(&manifest.entrypoint);
    let entry_str = entry_path.to_string_lossy().into_owned();
    match manifest.runtime {
        Runtime::Exe => LaunchSpec {
            program: entry_str,
            args: Vec::new(),
            cwd: app_dir.to_path_buf(),
        },
        Runtime::Python => LaunchSpec {
            program: "python".to_string(),
            args: vec![entry_str],
            cwd: app_dir.to_path_buf(),
        },
        Runtime::Node => LaunchSpec {
            program: "node".to_string(),
            args: vec![entry_str],
            cwd: app_dir.to_path_buf(),
        },
    }
}

#[cfg(windows)]
mod job {
    use std::ffi::c_void;
    use std::os::windows::io::AsRawHandle;
    use std::sync::OnceLock;

    const JOB_OBJECT_EXTENDED_LIMIT_INFORMATION: i32 = 9;
    const JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE: u32 = 0x0000_2000;

    #[repr(C)]
    #[derive(Default)]
    struct IoCounters {
        read_operation_count: u64,
        write_operation_count: u64,
        other_operation_count: u64,
        read_transfer_count: u64,
        write_transfer_count: u64,
        other_transfer_count: u64,
    }

    #[repr(C)]
    #[derive(Default)]
    struct JobObjectBasicLimitInformation {
        per_process_user_time_limit: i64,
        per_job_user_time_limit: i64,
        limit_flags: u32,
        _pad0: u32,
        minimum_working_set_size: usize,
        maximum_working_set_size: usize,
        active_process_limit: u32,
        _pad1: u32,
        affinity: usize,
        priority_class: u32,
        scheduling_class: u32,
    }

    #[repr(C)]
    #[derive(Default)]
    struct JobObjectExtendedLimitInformation {
        basic_limit_information: JobObjectBasicLimitInformation,
        io_info: IoCounters,
        process_memory_limit: usize,
        job_memory_limit: usize,
        peak_process_memory_used: usize,
        peak_job_memory_used: usize,
    }

    #[link(name = "kernel32")]
    extern "system" {
        fn CreateJobObjectW(lp_job_attributes: *mut c_void, lp_name: *const u16) -> *mut c_void;
        fn SetInformationJobObject(
            h_job: *mut c_void,
            job_object_info_class: i32,
            lp_job_object_info: *const c_void,
            cb_job_object_info_length: u32,
        ) -> i32;
        fn AssignProcessToJobObject(h_job: *mut c_void, h_process: *mut c_void) -> i32;
    }

    static JOB_HANDLE: OnceLock<usize> = OnceLock::new();

    fn get_kill_on_close_job() -> Option<*mut c_void> {
        let h = *JOB_HANDLE.get_or_init(|| unsafe {
            let job = CreateJobObjectW(std::ptr::null_mut(), std::ptr::null());
            if job.is_null() {
                return 0;
            }
            let mut info = JobObjectExtendedLimitInformation::default();
            info.basic_limit_information.limit_flags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
            let ok = SetInformationJobObject(
                job,
                JOB_OBJECT_EXTENDED_LIMIT_INFORMATION,
                &info as *const _ as *const c_void,
                std::mem::size_of::<JobObjectExtendedLimitInformation>() as u32,
            );
            if ok == 0 {
                0
            } else {
                job as usize
            }
        });
        if h == 0 {
            None
        } else {
            Some(h as *mut c_void)
        }
    }

    pub fn bind_child(child: &std::process::Child) {
        if let Some(job) = get_kill_on_close_job() {
            unsafe {
                let _ = AssignProcessToJobObject(job, child.as_raw_handle() as *mut c_void);
            }
        }
    }
}

/// Binds a spawned child process to the host's kill-on-close Job Object on Windows.
pub fn bind_child_to_host_lifetime(child: &std::process::Child) {
    #[cfg(windows)]
    job::bind_child(child);
    #[cfg(not(windows))]
    let _ = child;
}

/// Spawns an out-of-process app child process, passing `IFRUIT_DATA_DIR`.
/// Uses `CREATE_NO_WINDOW` and a kill-on-close Job Object on Windows.
pub fn spawn_app(
    app_dir: &Path,
    manifest: &AppManifest,
    data_dir: &Path,
) -> std::io::Result<std::process::Child> {
    let spec = build_launch_spec(app_dir, manifest);
    let mut cmd = std::process::Command::new(&spec.program);
    cmd.args(&spec.args)
        .current_dir(&spec.cwd)
        .env("IFRUIT_DATA_DIR", data_dir);

    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        cmd.creation_flags(CREATE_NO_WINDOW);
    }

    let child = cmd.spawn()?;
    bind_child_to_host_lifetime(&child);
    Ok(child)
}

/// Tracks restart attempts per app slug so crashing apps stop cleanly.
#[derive(Debug, Default)]
pub struct RestartGuard {
    attempts: HashMap<String, u32>,
}

impl RestartGuard {
    pub fn new() -> Self {
        Self::default()
    }

    /// Returns `true` and records an attempt if the app may be launched.
    pub fn allow_launch(&mut self, slug: &str) -> bool {
        let count = self.attempts.entry(slug.to_string()).or_insert(0);
        if *count >= MAX_LAUNCH_ATTEMPTS {
            return false;
        }
        *count += 1;
        true
    }

    /// Resets the counter after an app has run stably.
    pub fn reset(&mut self, slug: &str) {
        self.attempts.remove(slug);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn builds_python_launch_spec() {
        let m = AppManifest {
            schema_version: 1,
            slug: "hello".into(),
            name: "Hello".into(),
            version: "0.01".into(),
            runtime: Runtime::Python,
            entrypoint: "main.py".into(),
            autostart: false,
        };
        let spec = build_launch_spec(Path::new("mods/ifruit/apps/hello"), &m);
        assert_eq!(spec.program, "python");
        assert_eq!(spec.args.len(), 1);
        assert!(spec.args[0].ends_with("main.py"));
    }

    #[test]
    fn restart_guard_stops_after_max_attempts() {
        let mut g = RestartGuard::new();
        assert!(g.allow_launch("hello"));
        assert!(g.allow_launch("hello"));
        assert!(g.allow_launch("hello"));
        assert!(!g.allow_launch("hello"));
        g.reset("hello");
        assert!(g.allow_launch("hello"));
    }
}
