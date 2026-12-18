//! Localhost IPC server (`127.0.0.1:9121`) for out-of-process iFruit apps.
//!
//! Uses newline-delimited JSON over TCP bound strictly to `127.0.0.1` so any
//! language (Python, Node.js, Rust, Go, C#) can connect with zero external
//! dependencies.

use std::collections::{HashMap, VecDeque};
use std::io::{BufRead, BufReader, Write};
use std::net::{TcpListener, TcpStream};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

pub const DEFAULT_PORT: u16 = 9121;
pub const MAX_APPS: usize = 8;
pub const MAX_INTS: usize = 7;
pub const MAX_TEXTS: usize = 10;
pub const MAX_TEXT_LEN: usize = 511;
pub const MAX_EVENTS: usize = 64;
pub const APP_TIMEOUT: Duration = Duration::from_secs(4);

/// Lock-free mirror of "the open layout app has a staged view the UI has not drawn yet".
/// Written under the registry lock (IPC thread or UI thread), read without it by the
/// UI thread so hot hooks never need the mutex just to learn there is nothing to draw.
pub static VIEW_PENDING: AtomicBool = AtomicBool::new(false);

/// Monotonic count of staged views for the currently open layout app.
/// The UI thread snapshots this immediately before queuing an action and waits
/// only when the revision advances, so an already-dirty view cannot end the wait.
pub static VIEW_REVISION: AtomicU64 = AtomicU64::new(0);

/// A live phone UI event captured from `EV` (`+0x1b96760`, `CELLPHONE` channel).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PhoneEvent {
    pub kind: &'static str,
    pub index: u32,
    pub param: u32,
    pub item: u32,
}

#[derive(Debug, Clone)]
pub struct AppState {
    pub slug: String,
    pub name: String,
    pub version: String,
    pub token: String,
    pub ints: [i32; MAX_INTS],
    pub texts: Vec<String>,
    pub page: u8,
    layout: Option<crate::layout::Layout>,
    dirty: bool,
    pub last_seen: Instant,
    last_event_seq: u64,
}

impl AppState {
    fn new(slug: String, name: String, version: String, token: String, event_seq: u64) -> Self {
        Self {
            slug,
            name,
            version,
            token,
            ints: [0; MAX_INTS],
            texts: vec![String::new(); MAX_TEXTS],
            page: 0,
            layout: None,
            dirty: false,
            last_seen: Instant::now(),
            last_event_seq: event_seq,
        }
    }
}

#[derive(Debug, Default)]
pub struct AppRegistry {
    apps: HashMap<String, AppState>,
    children: HashMap<String, std::process::Child>,
    restart_guard: crate::supervisor::RestartGuard,
    next_token: u64,
    data_dir: Option<std::path::PathBuf>,
    events: VecDeque<(u64, PhoneEvent, Option<String>, u8)>,
    next_event_seq: u64,
    custom_screen_open: bool,
    open_slug: Option<String>,
    visible_page: u8,
    store_notice: Option<String>,
    store_rows: Vec<crate::store::LocalApp>,
    store_page: usize,
}

impl AppRegistry {
    pub fn new() -> Self {
        Self::default()
    }

    /// Creates a registry bound to `data_dir` so `reload` can rescan local apps and `store.txt` live.
    pub fn with_data_dir(data_dir: std::path::PathBuf) -> Self {
        Self {
            apps: HashMap::new(),
            children: HashMap::new(),
            restart_guard: crate::supervisor::RestartGuard::new(),
            next_token: 0,
            data_dir: Some(data_dir),
            events: VecDeque::new(),
            next_event_seq: 0,
            custom_screen_open: false,
            open_slug: None,
            visible_page: 0,
            store_notice: None,
            store_rows: Vec::new(),
            store_page: 0,
        }
    }

    /// Tracks whether our dedicated `app_custom` screen is currently open on the phone.
    pub fn set_custom_screen_open(&mut self, open: bool) {
        self.custom_screen_open = open;
        self.open_slug = None;
        self.visible_page = 0;
        self.sync_view_pending();
    }

    fn read_layout(&self, slug: &str) -> Option<crate::layout::Layout> {
        let dir = self.data_dir.as_ref()?;
        match crate::layout::Layout::load(&dir.join("apps").join(slug)) {
            Ok(layout) => layout,
            Err(error) => {
                crate::log::log_line(
                    dir,
                    &format!("[LAYOUT] {slug}: {error}. Using standard screen."),
                );
                None
            }
        }
    }

    /// The screen often loads before a newly started client registers.
    pub fn open_client(&mut self, slug: &str) -> Option<(crate::layout::Layout, Vec<String>)> {
        self.custom_screen_open = true;
        self.open_slug = Some(slug.to_owned());
        self.visible_page = 0;
        self.sync_view_pending();
        if let Some(app) = self.apps.get_mut(slug) {
            let layout = app.layout.clone()?;
            self.visible_page = app.page;
            app.dirty = false;
            let display = layout.display_page(app.page as usize, &app.texts);
            self.sync_view_pending();
            return Some((layout, display));
        }
        let layout = self.read_layout(slug)?;
        let initial = layout.display_page(0, &layout.pages[0]);
        Some((layout, initial))
    }

    pub fn take_view_update(&mut self) -> Option<Vec<String>> {
        let app = self.apps.get_mut(self.open_slug.as_ref()?)?;
        if !app.dirty || app.layout.is_none() {
            return None;
        }
        app.dirty = false;
        self.visible_page = app.page;
        let view = app.layout.as_ref()?.display_page(app.page as usize, &app.texts);
        self.sync_view_pending();
        Some(view)
    }

    pub fn custom_screen_open(&self) -> bool {
        self.custom_screen_open
    }

    /// Enqueues a live phone event for apps to consume via `poll_events` (bounded ring buffer).
    pub fn push_phone_event(&mut self, ev: PhoneEvent, target: Option<String>) {
        self.next_event_seq += 1;
        if self.events.len() >= MAX_EVENTS {
            self.events.pop_front();
        }
        self.events
            .push_back((self.next_event_seq, ev, target, self.visible_page));
    }

    /// Advance the cursor even when an event belongs to another app.
    fn events_since(&self, since_seq: u64, slug: &str) -> (Vec<(PhoneEvent, u8)>, u64) {
        let mut out = Vec::new();
        let mut newest = since_seq;
        for (seq, ev, target, page) in &self.events {
            if *seq > since_seq {
                if target.as_deref().is_none_or(|t| t == slug) {
                    out.push((ev.clone(), *page));
                }
                newest = *seq;
            }
        }
        (out, newest)
    }

    /// Registers an already-spawned out-of-process child (e.g. from host autostart)
    /// so `stop_app` and `set_enabled(false)` can terminate it cleanly.
    pub fn register_child(&mut self, slug: String, child: std::process::Child) {
        self.children.insert(slug, child);
    }

    fn reap_exited(&mut self) {
        self.children
            .retain(|_, child| matches!(child.try_wait(), Ok(None)));
    }

    fn stop_child(&mut self, slug: &str) -> bool {
        if let Some(mut child) = self.children.remove(slug) {
            let _ = child.kill();
            let _ = child.wait();
            true
        } else {
            false
        }
    }

    /// Processes a single JSON message line and returns a JSON response line.
    pub fn handle_line(&mut self, line: &str) -> String {
        let reply = self.handle_line_inner(line);
        self.sync_view_pending();
        let req = serde_json::from_str::<serde_json::Value>(line).ok();
        if let Some(req) = req {
            let slug = req["slug"].as_str().unwrap_or_default();
            let msg_type = req["type"].as_str().unwrap_or_default();
            let staged = matches!(msg_type, "register" | "set_text" | "set_page" | "set_view");
            let ack = serde_json::from_str::<serde_json::Value>(&reply)
                .ok()
                .is_some_and(|value| value["type"].as_str() == Some("ack"));
            if staged
                && ack
                && self.view_pending()
                && self.open_slug.as_deref() == Some(slug)
            {
                VIEW_REVISION.fetch_add(1, Ordering::AcqRel);
            }
        }
        reply
    }

    /// Recomputes [`VIEW_PENDING`] from the registry state.
    fn sync_view_pending(&self) {
        VIEW_PENDING.store(self.view_pending(), Ordering::Release);
    }

    /// True when the open layout app has a staged view that has not been drawn yet.
    pub fn view_pending(&self) -> bool {
        self.open_slug
            .as_ref()
            .and_then(|slug| self.apps.get(slug))
            .is_some_and(|app| app.dirty && app.layout.is_some())
    }

    fn handle_line_inner(&mut self, line: &str) -> String {
        let Ok(req) = serde_json::from_str::<serde_json::Value>(line) else {
            return err_json("invalid_value");
        };
        let field = |key: &str| req[key].as_str().map(str::to_owned);
        let msg_type = field("type").unwrap_or_default();
        let slug = field("slug").unwrap_or_default();

        match msg_type.as_str() {
            "register" => {
                if !is_valid_slug(&slug) {
                    return err_json("invalid_slug");
                }
                if self.data_dir.is_some() && crate::store::built_in(&slug) {
                    return err_json("built_in");
                }
                if !self.apps.contains_key(&slug) && self.apps.len() >= MAX_APPS {
                    return err_json("max_apps_reached");
                }
                let name = field("name").unwrap_or_else(|| slug.clone());
                let name: String = name.chars().take(47).collect();
                let version = field("version").unwrap_or_else(|| "0.1".into());
                self.next_token += 1;
                let token = format!("tok_{}", self.next_token);
                let seq = self.next_event_seq;
                let mut app = AppState::new(slug.clone(), name, version, token.clone(), seq);
                app.layout = self.read_layout(&slug);
                if let Some(layout) = &app.layout {
                    app.texts = layout.pages[0].clone();
                    app.dirty = true;
                }
                let custom = app.layout.is_some();
                self.apps.insert(slug, app);
                serde_json::json!({"v":1,"type":"ack","token":token,"caps":1,"shown":false,"layout":custom}).to_string()
            }
            "ping" => {
                let Some(app) = self.get_authed_mut(&req, &slug) else {
                    return err_json("unauthorized");
                };
                app.last_seen = Instant::now();
                format!(
                    r#"{{"v":1,"type":"ack","token":"{}","caps":1,"shown":false}}"#,
                    escape_json(&app.token)
                )
            }
            "set_int" => {
                let Some(slot) = req["slot"]
                    .as_i64()
                    .filter(|&s| s >= 0 && (s as usize) < MAX_INTS)
                else {
                    return err_json("invalid_slot");
                };
                let Some(val) = req["value"].as_i64() else {
                    return err_json("invalid_value");
                };
                let Some(app) = self.get_authed_mut(&req, &slug) else {
                    return err_json("unauthorized");
                };
                app.ints[slot as usize] = val as i32;
                app.last_seen = Instant::now();
                r#"{"v":1,"type":"ack","ok":true}"#.to_string()
            }
            "set_text" => {
                let Some(slot) = req["slot"]
                    .as_i64()
                    .filter(|&s| s >= 0 && (s as usize) < crate::layout::MAX_LAYOUT_FIELDS)
                else {
                    return err_json("invalid_slot");
                };
                let Some(val) = field("value") else {
                    return err_json("invalid_value");
                };
                if val.len() > MAX_TEXT_LEN {
                    return err_json("text_too_long");
                }
                let Some(app) = self.get_authed_mut(&req, &slug) else {
                    return err_json("unauthorized");
                };
                if slot as usize >= app.texts.len() {
                    return err_json("invalid_slot");
                }
                if app.layout.is_some() && !crate::layout::valid_text(&val) {
                    return err_json("invalid_text");
                }
                if let Some(layout) = &app.layout {
                    let mut next = app.texts.clone();
                    next[slot as usize] = val.trim().to_owned();
                    if let Err(code) = layout.screen(app.page as usize).validate_fields(&next) {
                        return err_json(code);
                    }
                    app.texts = next;
                } else {
                    app.texts[slot as usize] = val;
                }
                app.dirty = true;
                app.last_seen = Instant::now();
                r#"{"v":1,"type":"ack","ok":true}"#.to_string()
            }
            "set_page" | "set_view" => {
                let Some(page) = req["page"].as_i64().filter(|&p| (0..16).contains(&p)) else {
                    return err_json("invalid_page");
                };
                let Some(app) = self.get_authed_mut(&req, &slug) else {
                    return err_json("unauthorized");
                };
                if let Some(layout) = &app.layout {
                    let Some(defaults) = layout.pages.get(page as usize) else {
                        return err_json("invalid_page");
                    };
                    let next = if msg_type == "set_view" {
                        match crate::layout::Layout::values(&req["texts"], defaults.len()) {
                            Ok(values) => values,
                            Err(code) => return err_json(code),
                        }
                    } else {
                        defaults.clone()
                    };
                    if let Err(code) = layout.screen(page as usize).validate_fields(&next) {
                        return err_json(code);
                    }
                    app.texts = next;
                    app.dirty = true;
                } else if msg_type == "set_view" {
                    return err_json("layout_required");
                }
                app.page = page as u8;
                app.last_seen = Instant::now();
                r#"{"v":1,"type":"ack","ok":true}"#.to_string()
            }
            "poll_events" => {
                let since = {
                    let Some(app) = self.get_authed_mut(&req, &slug) else {
                        return err_json("unauthorized");
                    };
                    app.last_seen = Instant::now();
                    app.last_event_seq
                };
                let (unread, newest) = self.events_since(since, &slug);
                if let Some(app) = self.apps.get_mut(&slug) {
                    app.last_event_seq = newest;
                }
                let items: Vec<String> = unread
                    .into_iter()
                    .map(|(e, page)| {
                        format!(
                            r#"{{"kind":"{}","index":{},"param":{},"item":{},"page":{}}}"#,
                            e.kind, e.index, e.param, e.item, page
                        )
                    })
                    .collect();
                format!(
                    r#"{{"v":1,"type":"events","custom_screen_open":{},"app_open":{},"events":[{}]}}"#,
                    self.custom_screen_open,
                    self.open_slug.as_deref() == Some(&slug),
                    items.join(",")
                )
            }
            "open_custom_screen" => {
                let hash = req["hash"]
                    .as_i64()
                    .map(|v| v as u32)
                    .unwrap_or(0x1395_4bfc);
                self.set_custom_screen_open(true);
                #[cfg(windows)]
                crate::ev_hook::win::request_flow_state(true, hash);
                format!(r#"{{"v":1,"type":"ack","queued":true,"target":"0x{hash:08x}"}}"#)
            }
            "close_custom_screen" => {
                self.set_custom_screen_open(false);
                #[cfg(windows)]
                crate::ev_hook::win::request_custom_screen(false);
                r#"{"v":1,"type":"ack","queued":true,"target":"home"}"#.to_string()
            }
            "list_apps" => {
                let mut slugs: Vec<&String> = self.apps.keys().collect();
                slugs.sort();
                let items: Vec<String> = slugs
                    .into_iter()
                    .filter_map(|k| self.apps.get(k))
                    .map(|a| {
                        format!(
                            r#"{{"slug":"{}","name":"{}","version":"{}"}}"#,
                            escape_json(&a.slug),
                            escape_json(&a.name),
                            escape_json(&a.version)
                        )
                    })
                    .collect();
                format!(r#"{{"v":1,"type":"apps","apps":[{}]}}"#, items.join(","))
            }
            "list_local_apps" => {
                let Some(ref dir) = self.data_dir else {
                    return err_json("no_data_dir");
                };
                let items: Vec<String> = crate::store::scan_local_apps(dir)
                    .into_iter()
                    .map(|a| {
                        let running = self.apps.contains_key(&a.manifest.slug);
                        format!(
                            r#"{{"slug":"{}","name":"{}","version":"{}","enabled":{},"running":{}}}"#,
                            escape_json(&a.manifest.slug),
                            escape_json(&a.manifest.name),
                            escape_json(&a.manifest.version),
                            a.enabled,
                            running
                        )
                    })
                    .collect();
                format!(
                    r#"{{"v":1,"type":"local_apps","apps":[{}]}}"#,
                    items.join(",")
                )
            }
            "set_enabled" => {
                let Some(ref dir) = self.data_dir else {
                    return err_json("no_data_dir");
                };
                if !is_valid_slug(&slug) {
                    return err_json("invalid_slug");
                }
                let Some(enabled) = req["enabled"].as_bool() else {
                    return err_json("invalid_value");
                };
                // IPC clients must not silently install a newly copied package.
                let apps = crate::store::scan_local_apps(dir);
                let Some(app) = apps.iter().find(|a| a.manifest.slug == slug) else {
                    return err_json("not_found");
                };
                if !app.installed {
                    if enabled {
                        return err_json("install_required");
                    }
                    return format!(r#"{{"v":1,"type":"ack","slug":"{slug}","enabled":false}}"#);
                }
                if enabled && !app.enabled && apps.iter().filter(|a| a.enabled).count() >= 3 {
                    return err_json("home_screen_full");
                }
                match crate::store::set_app_enabled(dir, &slug, enabled) {
                    Ok(true) => {
                        if !enabled {
                            self.apps.remove(&slug);
                            self.stop_child(&slug);
                        }
                        format!(
                            r#"{{"v":1,"type":"ack","slug":"{}","enabled":{enabled}}}"#,
                            escape_json(&slug)
                        )
                    }
                    Ok(false) => err_json("not_found"),
                    Err(_) => err_json("io_error"),
                }
            }
            "launch_app" => {
                let Some(dir) = self.data_dir.clone() else {
                    return err_json("no_data_dir");
                };
                if !is_valid_slug(&slug) {
                    return err_json("invalid_slug");
                }
                self.reap_exited();
                if self.children.contains_key(&slug) || self.apps.contains_key(&slug) {
                    return err_json("already_running");
                }
                let local = crate::store::scan_local_apps(&dir);
                let Some(app) = local.into_iter().find(|a| a.manifest.slug == slug) else {
                    return err_json("not_found");
                };
                if !app.enabled {
                    return err_json("disabled");
                }
                if !self.restart_guard.allow_launch(&slug) {
                    return err_json("crash_limit");
                }
                match crate::supervisor::spawn_app(&app.dir, &app.manifest, &dir) {
                    Ok(child) => {
                        let pid = child.id();
                        self.children.insert(slug.clone(), child);
                        format!(
                            r#"{{"v":1,"type":"ack","slug":"{}","launched":true,"pid":{pid}}}"#,
                            escape_json(&slug)
                        )
                    }
                    Err(_) => err_json("launch_failed"),
                }
            }
            "stop_app" => {
                if !is_valid_slug(&slug) {
                    return err_json("invalid_slug");
                }
                self.reap_exited();
                let stopped_child = self.stop_child(&slug);
                let removed_ipc = self.apps.remove(&slug).is_some();
                let stopped = stopped_child || removed_ipc;
                format!(
                    r#"{{"v":1,"type":"ack","slug":"{}","stopped":{stopped}}}"#,
                    escape_json(&slug)
                )
            }
            "reload" => {
                let Some(ref dir) = self.data_dir else {
                    return err_json("no_data_dir");
                };
                let local = crate::store::scan_local_apps(dir).len();
                let repos = std::fs::read_to_string(dir.join("store.txt"))
                    .map(|c| crate::store::parse_store_txt(&c).len())
                    .unwrap_or(0);
                format!(r#"{{"v":1,"type":"reloaded","local_apps":{local},"repos":{repos}}}"#)
            }
            "bye" => {
                if self.get_authed_mut(&req, &slug).is_none() {
                    return err_json("unauthorized");
                }
                self.apps.remove(&slug);
                r#"{"v":1,"type":"ack","removed":true}"#.to_string()
            }
            _ => err_json("unknown_type"),
        }
    }

    /// Removes apps that have not sent a keepalive within [`APP_TIMEOUT`].
    pub fn prune_stale(&mut self, now: Instant) -> usize {
        let before = self.apps.len();
        self.apps
            .retain(|_, app| now.duration_since(app.last_seen) <= APP_TIMEOUT);
        before - self.apps.len()
    }

    pub fn get(&self, slug: &str) -> Option<&AppState> {
        self.apps.get(slug)
    }

    pub fn len(&self) -> usize {
        self.apps.len()
    }

    pub fn is_empty(&self) -> bool {
        self.apps.is_empty()
    }

    /// Returns a live label string from an active IPC app (preferring
    /// `now_playing` when it has non-empty live media text, then `ifruit_store`,
    /// then sorted slug order), using `texts[0]` when non-empty or falling back
    /// to `name`.
    pub fn primary_label(&self) -> Option<String> {
        if let Some(np) = self.apps.get("now_playing") {
            let t = np.texts.first().map(|s| s.trim()).unwrap_or("");
            if !t.is_empty() && t != "Nothing Playing" {
                return Some(t.to_string());
            }
        }
        if let Some(store) = self.apps.get("ifruit_store") {
            let t = store.texts.first().map(|s| s.trim()).unwrap_or("");
            return Some(if !t.is_empty() {
                t.to_string()
            } else {
                store.name.clone()
            });
        }
        let mut slugs: Vec<&String> = self.apps.keys().collect();
        slugs.sort();
        let first = slugs.first()?;
        let app = self.apps.get(*first)?;
        let t = app.texts.first().map(|s| s.trim()).unwrap_or("");
        Some(if !t.is_empty() {
            t.to_string()
        } else {
            app.name.clone()
        })
    }

    /// Returns `(slug, name, version, enabled, running)` for all discovered local apps.
    pub fn catalog_apps(&self) -> Vec<(String, String, String, bool, bool)> {
        if let Some(ref dir) = self.data_dir {
            let local = crate::store::scan_local_apps(dir);
            return local
                .into_iter()
                .map(|a| {
                    let running = self.apps.contains_key(&a.manifest.slug);
                    (
                        a.manifest.slug,
                        a.manifest.name,
                        a.manifest.version,
                        a.enabled,
                        running,
                    )
                })
                .collect();
        }
        let mut slugs: Vec<&String> = self.apps.keys().collect();
        slugs.sort();
        slugs
            .into_iter()
            .filter_map(|k| self.apps.get(k))
            .map(|a| {
                (
                    a.slug.clone(),
                    a.name.clone(),
                    a.version.clone(),
                    true,
                    true,
                )
            })
            .collect()
    }

    /// Returns `(slug, name, version, enabled)` for building HomeScreen custom app tiles.
    pub fn tile_source_apps(&self) -> Vec<(String, String, String, bool)> {
        self.catalog_apps()
            .into_iter()
            .map(|(s, n, v, e, _)| (s, n, v, e))
            .collect()
    }

    /// Snapshot the catalog when opening the Store. An action must always address
    /// the app the user saw, even when a folder was added while the Store was open.
    pub fn open_store(&mut self) -> ((String, String), Vec<[String; 3]>, bool) {
        self.reap_exited();
        self.store_rows = self
            .data_dir
            .as_ref()
            .map(|d| crate::store::scan_local_apps(d))
            .unwrap_or_default();
        self.store_page = 0;
        self.store_notice = None;
        (
            self.store_banner_summary(),
            self.store_labels(),
            self.store_rows.len() > 4,
        )
    }

    pub fn store_banner_summary(&self) -> (String, String) {
        let active = self.store_rows.iter().filter(|a| a.enabled).count();
        let title = self.store_notice.clone().unwrap_or_else(|| {
            if self.store_rows.is_empty() {
                "Add your first app".into()
            } else {
                format!("{active} of 3 home screen slots used")
            }
        });
        let detail = if self.store_rows.len() > 4 {
            format!(
                "Page {} of {}   |   {active} of 3 enabled",
                self.store_page + 1,
                self.store_rows.len().div_ceil(4)
            )
        } else if self.store_rows.is_empty() {
            r"Place an unzipped app in mods\ifruit\apps".into()
        } else {
            "Select an app and press A.".into()
        };
        (title, detail)
    }

    pub fn store_labels(&self) -> Vec<[String; 3]> {
        (0..self.store_rows.len().min(4))
            .map(|slot| {
                let Some(app) = self.store_rows.get(4 * self.store_page + slot) else {
                    return ["No more apps".into(), " ".into(), " ".into()];
                };
                let action = if app.enabled {
                    "Disable"
                } else if app.installed {
                    "Enable"
                } else {
                    "Install"
                };
                let name: String = app.manifest.name.chars().take(21).collect();
                let version: String = app.manifest.version.chars().take(8).collect();
                let runtime = match app.manifest.runtime {
                    crate::manifest::Runtime::Python => "Python required",
                    crate::manifest::Runtime::Node => "Node.js required",
                    crate::manifest::Runtime::Exe => "Windows app",
                };
                [name, format!("v{version}  |  {runtime}"), action.into()]
            })
            .collect()
    }

    pub fn next_store_page(&mut self) {
        if self.store_rows.len() > 4 {
            self.store_page = (self.store_page + 1) % self.store_rows.len().div_ceil(4);
            self.store_notice = None;
        }
    }

    pub fn toggle_catalog_slot(&mut self, slot: usize) {
        let Some(dir) = self.data_dir.clone() else {
            return;
        };
        let index = self.store_page * 4 + slot;
        let Some(target) = self.store_rows.get(index).cloned() else {
            return;
        };
        self.reap_exited();
        let slug = target.manifest.slug.clone();
        let name: String = target.manifest.name.chars().take(24).collect();
        let fresh = crate::store::scan_local_apps(&dir);
        if !fresh.contains(&target) {
            self.store_notice = Some("App changed. Reopen the Store.".into());
            return;
        }
        let on = !target.enabled;
        if on && fresh.iter().filter(|a| a.enabled).count() >= 3 {
            self.store_notice = Some("Disable an app to free a slot.".into());
            return;
        }
        if on && !target.dir.join(&target.manifest.entrypoint).is_file() {
            self.store_notice = Some("Missing files. Unzip the app again.".into());
            return;
        }
        if !matches!(crate::store::set_app_enabled(&dir, &slug, on), Ok(true)) {
            self.store_notice = Some("Could not save your settings".into());
            return;
        }
        self.store_rows[index].enabled = on;
        self.store_rows[index].installed = true;
        if on {
            self.store_notice = Some(format!(
                "{name} {}",
                if target.installed {
                    "enabled"
                } else {
                    "installed"
                }
            ));
            if !self.start_enabled_app(&slug) {
                self.store_notice = Some("Could not start. See logs\\host.log".into());
            }
        } else {
            self.apps.remove(&slug);
            self.stop_child(&slug);
            self.store_notice = Some(format!("{name} disabled"));
        }
    }

    /// Also used when opening an installed app without autostart after a restart.
    pub fn start_enabled_app(&mut self, slug: &str) -> bool {
        let Some(dir) = self.data_dir.clone() else {
            return false;
        };
        self.reap_exited();
        let Some(app) = crate::store::scan_local_apps(&dir)
            .into_iter()
            .find(|a| a.manifest.slug == slug && a.enabled)
        else {
            return false;
        };
        if self.children.contains_key(slug) || self.apps.contains_key(slug) {
            return true;
        }
        if !self.restart_guard.allow_launch(slug) {
            return false;
        }
        match crate::supervisor::spawn_app(&app.dir, &app.manifest, &dir) {
            Ok(child) => {
                self.children.insert(slug.to_owned(), child);
                true
            }
            Err(e) => {
                crate::log::log_line(&dir, &format!("[STORE] {slug}: {e}"));
                false
            }
        }
    }

    /// Returns `(app_name, line1, line2)` for a third-party app screen opened from a tile.
    pub fn client_app_banner(&self, slug: &str) -> (String, String, String) {
        if let Some(app) = self.apps.get(slug) {
            let t0 = app.texts.first().map(|s| s.trim()).unwrap_or("");
            let t1 = app.texts.get(1).map(|s| s.trim()).unwrap_or("");
            let l1 = if !t0.is_empty() {
                t0.to_string()
            } else {
                format!("{} v{} active", app.name, app.version)
            };
            let l2 = if !t1.is_empty() {
                t1.to_string()
            } else {
                "Connected to 127.0.0.1:9121".to_string()
            };
            return (app.name.clone(), l1, l2);
        }
        if let Some(ref dir) = self.data_dir {
            if let Some(local) = crate::store::scan_local_apps(dir)
                .into_iter()
                .find(|a| a.manifest.slug == slug)
            {
                return (
                    local.manifest.name,
                    "Starting app...".to_string(),
                    format!("v{}  |  mods\\ifruit\\apps\\{slug}", local.manifest.version),
                );
            }
        }
        (
            slug.to_string(),
            "App disconnected".to_string(),
            "Check the app in iFruit Store".to_string(),
        )
    }

    fn get_authed_mut(&mut self, req: &serde_json::Value, slug: &str) -> Option<&mut AppState> {
        let token = req["token"].as_str()?;
        let app = self.apps.get_mut(slug)?;
        if app.token == token {
            Some(app)
        } else {
            None
        }
    }
}

/// Starts the localhost IPC listener thread on `127.0.0.1:<port>`.
pub fn spawn_server(port: u16, registry: Arc<Mutex<AppRegistry>>) -> std::io::Result<()> {
    let listener = TcpListener::bind(("127.0.0.1", port))?;
    std::thread::spawn(move || {
        for stream in listener.incoming().flatten() {
            let reg = Arc::clone(&registry);
            std::thread::spawn(move || handle_client(stream, reg));
        }
    });
    Ok(())
}

fn handle_client(stream: TcpStream, registry: Arc<Mutex<AppRegistry>>) {
    let _ = stream.set_read_timeout(Some(Duration::from_secs(10)));
    let Ok(mut writer) = stream.try_clone() else {
        return;
    };
    let reader = BufReader::new(stream);
    for line in reader.lines() {
        let Ok(line) = line else { break };
        if line.trim().is_empty() {
            continue;
        }
        let resp = registry
            .lock()
            .map(|mut r| r.handle_line(&line))
            .unwrap_or_else(|_| err_json("internal_error"));
        if writeln!(writer, "{resp}").is_err() {
            break;
        }
    }
}

fn is_valid_slug(s: &str) -> bool {
    (2..=23).contains(&s.len())
        && s.bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_')
}

fn err_json(code: &str) -> String {
    format!(r#"{{"v":1,"type":"error","code":"{}"}}"#, escape_json(code))
}

fn escape_json(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        match c {
            '"' => out.push_str(r#"\""#),
            '\\' => out.push_str(r#"\\"#),
            '\n' => out.push_str(r#"\n"#),
            '\r' => out.push_str(r#"\r"#),
            '\t' => out.push_str(r#"\t"#),
            _ => out.push(c),
        }
    }
    out
}

#[cfg(test)]
fn json_str(json: &str, key: &str) -> Option<String> {
    serde_json::from_str::<serde_json::Value>(json).ok()?[key]
        .as_str()
        .map(str::to_owned)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn extended_layout_accepts_slot_fifteen_and_routes_two_digit_actions() {
        use serde_json::{json, Value};
        let mut reg = AppRegistry::new();
        let ack: Value =
            serde_json::from_str(&reg.handle_line(r#"{"type":"register","slug":"extended"}"#))
                .unwrap();
        let request = |reg: &mut AppRegistry, mut msg: Value| -> Value {
            msg["slug"] = json!("extended");
            msg["token"] = ack["token"].clone();
            serde_json::from_str(&reg.handle_line(&msg.to_string())).unwrap()
        };
        let set = json!({"type":"set_text","slot":15,"value":"Updated"});
        assert_eq!(request(&mut reg, set.clone())["code"], "invalid_slot");
        let data = json!({"version":2,"rows":["text","text","text","text","quad","quad","quad"],"pages":[vec!["A";16]]});
        let layout = crate::layout::Layout::parse(data.to_string().as_bytes()).unwrap();
        let app = reg.apps.get_mut("extended").unwrap();
        app.texts = layout.pages[0].clone();
        app.layout = Some(layout);
        reg.open_client("extended").unwrap();
        assert_eq!(request(&mut reg, set)["type"], "ack");
        assert_eq!(reg.take_view_update().unwrap()[15], "Updated");
        reg.push_phone_event(
            PhoneEvent {
                kind: "client_act_11",
                index: 0,
                param: 0,
                item: 0,
            },
            Some("extended".into()),
        );
        let poll = request(&mut reg, json!({"type":"poll_events"}));
        assert_eq!(poll["events"][0]["kind"], "client_act_11");
    }

    #[test]
    fn independent_pages_validate_and_route_by_visible_page() {
        use serde_json::{json, Value};
        let spec = json!({
            "version":3, "rows":["switch","text"], "theme":{},
            "pages":[["Lamp","Off","Trash"],["Level","50"]],
            "screens":[
                {"rows":["switch","text"], "auto":true, "buttons":{}},
                {"rows":["range"], "auto":true, "buttons":{"1":{"fill":"blue"}}}
            ]
        });
        let layout = crate::layout::Layout::parse(spec.to_string().as_bytes()).unwrap();
        let doc = crate::phone_edits::build_layout_screen(1, "Home Assistant", &layout);
        let bytes = doc.serialize().unwrap();
        let text = String::from_utf8_lossy(&bytes);
        assert_eq!(text.matches("Next page").count(), 1);
        for (field, kind) in layout.indicators() {
            assert!(text.contains(&kind.marker(field)));
        }
        let mut reg = AppRegistry::new();
        let ack: Value = serde_json::from_str(
            &reg.handle_line(r#"{"type":"register","slug":"independent"}"#)
        ).unwrap();
        let app = reg.apps.get_mut("independent").unwrap();
        app.texts = layout.pages[0].clone();
        app.layout = Some(layout);
        let (_, initial) = reg.open_client("independent").unwrap();
        assert_eq!(initial, ["Lamp", "Off", "Trash", "Level", "50%", "0"]);
        let request = |reg: &mut AppRegistry, mut msg: Value| -> Value {
            msg["slug"] = json!("independent");
            msg["token"] = ack["token"].clone();
            serde_json::from_str(&reg.handle_line(&msg.to_string())).unwrap()
        };
        let invalid = json!({"type":"set_view","page":1,"texts":["Level","On"]});
        assert_eq!(request(&mut reg, invalid)["code"], "invalid_percentage");
        let valid = json!({"type":"set_view","page":1,"texts":["Level","75"]});
        assert_eq!(request(&mut reg, valid)["type"], "ack");
        assert_eq!(reg.take_view_update().unwrap()[4..], ["75%", "1"]);
        reg.push_phone_event(
            PhoneEvent { kind: "client_act_2", index: 0, param: 0, item: 0 },
            Some("independent".into()),
        );
        let poll = request(&mut reg, json!({"type":"poll_events"}));
        assert_eq!(poll["events"][0]["page"], 1);
        assert_eq!(request(&mut reg, json!({"type":"set_page","page":0}))["type"], "ack");
        assert_eq!(reg.take_view_update().unwrap(), initial);
    }

    #[test]
    fn staged_view_is_pending_until_taken_and_latest_wins() {
        use serde_json::{json, Value};
        let root = std::env::temp_dir().join(format!("ifruit_pending_{}", std::process::id()));
        let dir = root.join("apps/home_panel");
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(
            dir.join("layout.json"),
            include_bytes!("../../sdk/templates/home_panel/layout.json"),
        )
        .unwrap();
        let mut reg = AppRegistry::with_data_dir(root);
        let (layout, _) = reg.open_client("home_panel").unwrap();
        let ack: Value =
            serde_json::from_str(&reg.handle_line(r#"{"type":"register","slug":"home_panel"}"#))
                .unwrap();
        assert!(reg.view_pending(), "registering stages the defaults");
        assert!(reg.take_view_update().is_some());
        assert!(!reg.view_pending());
        for mark in ["On", "Off"] {
            let mut texts = layout.pages[1].clone();
            texts[3] = mark.into();
            let req = json!({"type":"set_view","slug":"home_panel","token":ack["token"],"page":1,"texts":texts});
            assert!(reg.handle_line(&req.to_string()).contains("ack"));
            assert!(reg.view_pending());
        }
        let shown = reg.take_view_update().expect("staged view");
        assert!(shown.iter().any(|t| t.contains("Off")), "latest set_view wins");
        assert!(!reg.view_pending());
        assert!(reg.take_view_update().is_none(), "nothing is drawn twice");
    }

    #[test]
    fn opening_unregistered_layout_clears_previous_pending_state() {
        let root = std::env::temp_dir().join(format!("ifruit_open_pending_{}", std::process::id()));
        let apps = root.join("apps");
        std::fs::create_dir_all(apps.join("registered")).unwrap();
        std::fs::create_dir_all(apps.join("unregistered")).unwrap();
        std::fs::write(
            apps.join("registered/layout.json"),
            include_bytes!("../../sdk/templates/home_panel/layout.json"),
        )
        .unwrap();
        std::fs::write(
            apps.join("unregistered/layout.json"),
            include_bytes!("../../sdk/templates/home_panel/layout.json"),
        )
        .unwrap();
        let mut reg = AppRegistry::with_data_dir(root);
        let _ = reg.handle_line(r#"{"type":"register","slug":"registered"}"#);
        reg.open_client("registered").unwrap();
        let request = r#"{"type":"set_page","slug":"registered","token":"tok_1","page":1}"#;
        let _ = reg.handle_line(request);
        assert!(reg.view_pending());

        reg.open_client("unregistered").unwrap();
        assert!(!reg.view_pending(), "opening an unregistered layout must clear prior pending state");
    }

    #[test]
    fn staged_view_revision_advances_for_the_open_app() {
        use serde_json::{json, Value};
        let root = std::env::temp_dir().join(format!("ifruit_revision_{}", std::process::id()));
        let dir = root.join("apps/home_panel");
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(
            dir.join("layout.json"),
            include_bytes!("../../sdk/templates/home_panel/layout.json"),
        )
        .unwrap();
        let mut reg = AppRegistry::with_data_dir(root);
        let (layout, _) = reg.open_client("home_panel").unwrap();
        let ack: Value =
            serde_json::from_str(&reg.handle_line(r#"{"type":"register","slug":"home_panel"}"#))
                .unwrap();
        let baseline = VIEW_REVISION.load(Ordering::Acquire);
        let texts = layout.pages[1].clone();
        let req = json!({"type":"set_view","slug":"home_panel","token":ack["token"],"page":1,"texts":texts});
        assert!(reg.handle_line(&req.to_string()).contains("ack"));
        assert!(VIEW_REVISION.load(Ordering::Acquire) > baseline);
    }

    #[test]
    fn layout_tracks_visible_page_and_rejects_partial_updates() {
        use serde_json::{json, Value};
        let root = std::env::temp_dir().join(format!("ifruit_panel_{}", std::process::id()));
        let dir = root.join("apps/home_panel");
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(
            dir.join("layout.json"),
            include_bytes!("../../sdk/templates/home_panel/layout.json"),
        )
        .unwrap();
        let mut reg = AppRegistry::with_data_dir(root);
        let (layout, initial) = reg.open_client("home_panel").unwrap();
        assert_eq!(initial, layout.display(&layout.pages[0]));
        let ack: Value =
            serde_json::from_str(&reg.handle_line(r#"{"type":"register","slug":"home_panel"}"#))
                .unwrap();
        assert_eq!(ack["layout"], true);
        let request = |reg: &mut AppRegistry, mut req: Value| -> Value {
            req["slug"] = json!("home_panel");
            req["token"] = ack["token"].clone();
            serde_json::from_str(&reg.handle_line(&req.to_string())).unwrap()
        };
        let poll = json!({"type":"poll_events"});
        assert_eq!(request(&mut reg, poll.clone())["app_open"], true);
        let other: Value =
            serde_json::from_str(&reg.handle_line(r#"{"type":"register","slug":"another_app"}"#))
                .unwrap();
        let other_poll: Value = serde_json::from_str(&reg.handle_line(
            &json!({"type":"poll_events","slug":"another_app","token":other["token"]}).to_string(),
        ))
        .unwrap();
        assert_eq!(other_poll["app_open"], false);
        assert_eq!(other_poll["custom_screen_open"], true);
        let mut texts = layout.pages[1].clone();
        texts[3] = "On".into();
        assert_eq!(
            request(&mut reg, json!({"type":"set_view","page":1,"texts":texts}))["type"],
            "ack"
        );
        for bad in [
            json!({"type":"set_page","page":2}),
            json!({"type":"set_page","page":0.5}),
            json!({"type":"set_text","slot":7,"value":"101"}),
            json!({"type":"set_view","page":0,"texts":["short"]}),
        ] {
            assert_eq!(request(&mut reg, bad)["type"], "error");
        }
        let press = |reg: &mut AppRegistry| {
            reg.push_phone_event(
                PhoneEvent {
                    kind: "client_act_3",
                    index: 0,
                    param: 0,
                    item: 0,
                },
                Some("home_panel".into()),
            )
        };
        press(&mut reg);
        assert_eq!(reg.take_view_update().unwrap(), layout.display(&texts));
        assert!(reg.take_view_update().is_none());
        press(&mut reg);
        let batch = request(&mut reg, poll.clone());
        assert_eq!(batch["events"][0]["page"], 0);
        assert_eq!(batch["events"][1]["page"], 1);
        request(&mut reg, json!({"type":"set_page","page":1}));
        assert_eq!(
            reg.take_view_update().unwrap(),
            layout.display(&layout.pages[1])
        );
        request(&mut reg, json!({"type":"close_custom_screen"}));
        assert_eq!(request(&mut reg, poll)["app_open"], false);
        std::fs::remove_file(dir.join("layout.json")).unwrap();
        std::fs::remove_dir(&dir).unwrap();
        std::fs::remove_dir(dir.parent().unwrap()).unwrap();
        std::fs::remove_dir(dir.parent().unwrap().parent().unwrap()).unwrap();
    }

    #[test]
    fn register_update_and_bye_lifecycle() {
        let mut reg = AppRegistry::new();
        let ack = reg.handle_line(
            r#"{"v":1,"type":"register","slug":"hello","name":"Hello World","version":"0.01"}"#,
        );
        assert!(ack.contains(r#""type":"ack""#));
        let token = json_str(&ack, "token").expect("token");

        let int_ack = reg.handle_line(&format!(
            r#"{{"v":1,"type":"set_int","slug":"hello","token":"{token}","slot":0,"value":42}}"#
        ));
        assert!(int_ack.contains(r#""ok":true"#));
        assert_eq!(reg.get("hello").unwrap().ints[0], 42);

        let txt_ack = reg.handle_line(&format!(
            r#"{{"v":1,"type":"set_text","slug":"hello","token":"{token}","slot":1,"value":"Tapped 42"}}"#
        ));
        assert!(txt_ack.contains(r#""ok":true"#));
        assert_eq!(reg.get("hello").unwrap().texts[1], "Tapped 42");

        let list = reg.handle_line(r#"{"v":1,"type":"list_apps"}"#);
        assert!(list.contains(r#""type":"apps""#));
        assert!(list.contains(r#""slug":"hello""#));

        let bad_tok = reg.handle_line(
            r#"{"v":1,"type":"set_int","slug":"hello","token":"wrong","slot":0,"value":99}"#,
        );
        assert!(bad_tok.contains("unauthorized"));
        assert_eq!(reg.get("hello").unwrap().ints[0], 42);

        let bye = reg.handle_line(&format!(
            r#"{{"v":1,"type":"bye","slug":"hello","token":"{token}"}}"#
        ));
        assert!(bye.contains(r#""removed":true"#));
        assert!(reg.is_empty());
    }

    #[test]
    fn disable_keeps_app_and_rejects_remote_deletion() {
        let root = std::env::temp_dir().join(format!(
            "ifruit_ipc_store_{}",
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let app_dir = root.join("apps").join("sample_app");
        std::fs::create_dir_all(&app_dir).unwrap();
        std::fs::write(
            app_dir.join("manifest.json"),
            r#"{"schema_version":1,"slug":"sample_app","name":"Sample","version":"0.1","author":"Test","description":"d","runtime":"python","entrypoint":"main.py","layout":"layout.json","autostart":false,"permissions":[]}"#,
        )
        .unwrap();

        let mut reg = AppRegistry::with_data_dir(root.clone());
        let list = reg.handle_line(r#"{"v":1,"type":"list_local_apps"}"#);
        assert!(list.contains(r#""slug":"sample_app""#));
        assert!(list.contains(r#""enabled":false"#));
        assert!(list.contains(r#""running":false"#));

        let dis =
            reg.handle_line(r#"{"v":1,"type":"set_enabled","slug":"sample_app","enabled":false}"#);
        assert!(dis.contains(r#""enabled":false"#));

        let list2 = reg.handle_line(r#"{"v":1,"type":"list_local_apps"}"#);
        assert!(list2.contains(r#""enabled":false"#));

        let del = reg.handle_line(r#"{"v":1,"type":"uninstall","slug":"sample_app"}"#);
        assert!(del.contains("unknown_type"));
        assert!(app_dir.join("manifest.json").is_file());

        let list3 = reg.handle_line(r#"{"v":1,"type":"list_local_apps"}"#);
        assert!(list3.contains("sample_app"));

        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn clean_install_requires_consent_and_preserves_settings() {
        let root = std::env::temp_dir().join(format!(
            "ifruit-clean-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        crate::paths::ensure_layout(&root).unwrap();
        for name in ["README.txt", "store.txt", "apps", "logs", "settings"] {
            assert!(root.join(name).exists());
        }
        let mut reg = AppRegistry::with_data_dir(root.clone());
        assert!(reg.open_store().1.is_empty());
        std::fs::write(root.join("store.txt"), "# my sources").unwrap();
        for slug in ["hello", "ifruit_store", "now_playing"] {
            let path = root.join("apps").join(slug);
            std::fs::create_dir_all(&path).unwrap();
            std::fs::write(path.join("manifest.json"),format!(r#"{{"schema_version":1,"slug":"{slug}","name":"Example","version":"1","runtime":"python","entrypoint":"main.py","autostart":true}}"#)).unwrap();
            std::fs::write(path.join("main.py"), "import time\ntime.sleep(10)\n").unwrap();
        }
        let (_, labels, _) = reg.open_store();
        assert_eq!(labels.len(), 1);
        assert!(labels[0][2] == "Install");
        assert!(!reg.start_enabled_app("hello"));
        assert!(reg
            .handle_line(r#"{"v":1,"type":"set_enabled","slug":"hello","enabled":true}"#)
            .contains("install_required"));
        assert!(reg.children.is_empty());
        reg.toggle_catalog_slot(0);
        let started = reg.children.contains_key("hello");
        let installed = reg.store_labels()[0][2] == "Disable";
        reg.toggle_catalog_slot(0);
        assert!(started && installed);
        assert!(reg.children.is_empty());
        assert!(reg.store_labels()[0][2] == "Enable");
        assert!(root.join("apps/hello/main.py").is_file());
        let config = root.join("settings/hello.txt");
        std::fs::write(&config, "# User comment\non\n").unwrap();
        crate::paths::ensure_layout(&root).unwrap();
        assert!(reg.open_store().1[0][2] == "Disable");
        assert_eq!(
            std::fs::read_to_string(&config).unwrap(),
            "# User comment\non\n"
        );
        assert_eq!(
            std::fs::read_to_string(root.join("store.txt")).unwrap(),
            "# my sources"
        );
        std::fs::write(&config, "on\noff\n").unwrap();
        assert!(!reg.start_enabled_app("hello"));
        std::fs::remove_dir_all(&root).unwrap();
    }

    #[test]
    fn primary_label_prefers_store_and_live_text() {
        let mut reg = AppRegistry::new();
        assert_eq!(reg.primary_label(), None);

        let a1 = reg.handle_line(r#"{"v":1,"type":"register","slug":"alpha","name":"Alpha App"}"#);
        let t1 = json_str(&a1, "token").unwrap();
        assert_eq!(reg.primary_label().as_deref(), Some("Alpha App"));

        let _ = reg.handle_line(&format!(
            r#"{{"v":1,"type":"set_text","slug":"alpha","token":"{t1}","slot":0,"value":"Live Alpha"}}"#
        ));
        assert_eq!(reg.primary_label().as_deref(), Some("Live Alpha"));

        let a2 = reg.handle_line(
            r#"{"v":1,"type":"register","slug":"ifruit_store","name":"iFruit Store"}"#,
        );
        let t2 = json_str(&a2, "token").unwrap();
        let _ = reg.handle_line(&format!(
            r#"{{"v":1,"type":"set_text","slug":"ifruit_store","token":"{t2}","slot":0,"value":"Local apps: 1/1"}}"#
        ));
        assert_eq!(reg.primary_label().as_deref(), Some("Local apps: 1/1"));
    }

    #[test]
    fn launch_and_stop_app_errors_and_ipc_cleanup() {
        let root = std::env::temp_dir().join(format!(
            "ifruit_ipc_launch_{}",
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let app_dir = root.join("apps").join("sleepy_app");
        std::fs::create_dir_all(&app_dir).unwrap();
        std::fs::write(
            app_dir.join("manifest.json"),
            r#"{"schema_version":1,"slug":"sleepy_app","name":"Sleepy","version":"0.1","author":"Test","description":"d","runtime":"python","entrypoint":"main.py","layout":"layout.json","autostart":false,"permissions":[]}"#,
        )
        .unwrap();

        let mut reg = AppRegistry::with_data_dir(root.clone());

        // Missing app fails cleanly.
        let missing = reg.handle_line(r#"{"v":1,"type":"launch_app","slug":"no_such_app"}"#);
        assert!(missing.contains("not_found"));

        // Disabled app refuses to launch.
        let _ =
            reg.handle_line(r#"{"v":1,"type":"set_enabled","slug":"sleepy_app","enabled":false}"#);
        let disabled = reg.handle_line(r#"{"v":1,"type":"launch_app","slug":"sleepy_app"}"#);
        assert!(disabled.contains("disabled"));

        // Stop removes an IPC-registered app cleanly.
        let _ = reg.handle_line(r#"{"v":1,"type":"register","slug":"sleepy_app","name":"Sleepy"}"#);
        let stop = reg.handle_line(r#"{"v":1,"type":"stop_app","slug":"sleepy_app"}"#);
        assert!(stop.contains(r#""stopped":true"#));
        assert!(reg.is_empty());

        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn rejects_invalid_slug_and_long_text() {
        let mut reg = AppRegistry::new();
        let bad = reg.handle_line(r#"{"v":1,"type":"register","slug":"BAD-SLUG","name":"X"}"#);
        assert!(bad.contains("invalid_slug"));

        let ack = reg.handle_line(r#"{"v":1,"type":"register","slug":"ok_app","name":"OK"}"#);
        let token = json_str(&ack, "token").unwrap();
        let long = "a".repeat(MAX_TEXT_LEN + 1);
        let err = reg.handle_line(&format!(
            r#"{{"v":1,"type":"set_text","slug":"ok_app","token":"{token}","slot":0,"value":"{long}"}}"#
        ));
        assert!(err.contains("text_too_long"));
    }

    #[test]
    fn action_stays_with_its_recipient_when_two_apps_poll_later() {
        let mut reg = AppRegistry::new();
        let mut polls = Vec::new();
        for slug in ["first", "second"] {
            let ack = reg.handle_line(&format!(r#"{{"type":"register","slug":"{slug}"}}"#));
            let token = json_str(&ack, "token").unwrap();
            polls.push(format!(
                r#"{{"type":"poll_events","slug":"{slug}","token":"{token}"}}"#
            ));
        }
        for (kind, target) in [("client_act_0", "first"), ("client_act_1", "second")] {
            reg.push_phone_event(
                PhoneEvent {
                    kind,
                    index: 0,
                    param: 0,
                    item: 0,
                },
                Some(target.into()),
            );
        }
        for i in [1, 0] {
            let result = reg.handle_line(&polls[i]);
            assert!(result.contains(&format!("client_act_{i}")));
            assert_eq!(result.matches("client_act_").count(), 1);
            assert!(reg.handle_line(&polls[i]).contains(r#""events":[]"#));
        }
    }

    #[test]
    fn poll_events_drains_and_bounds_queue() {
        let mut reg = AppRegistry::new();
        let ack = reg.handle_line(r#"{"v":1,"type":"register","slug":"ev_app","name":"EV"}"#);
        let token = json_str(&ack, "token").unwrap();

        let unauth =
            reg.handle_line(r#"{"v":1,"type":"poll_events","slug":"ev_app","token":"bad"}"#);
        assert!(unauth.contains("unauthorized"));

        for i in 0..(MAX_EVENTS as u32 + 5) {
            reg.push_phone_event(
                PhoneEvent {
                    kind: "focus",
                    index: i,
                    param: 0x1234,
                    item: 0,
                },
                None,
            );
        }
        let resp = reg.handle_line(&format!(
            r#"{{"v":1,"type":"poll_events","slug":"ev_app","token":"{token}"}}"#
        ));
        assert!(resp.contains(r#""type":"events""#));
        assert!(resp.contains(r#""index":5"#));
        assert!(!resp.contains(r#""index":4,"#));

        let empty = reg.handle_line(&format!(
            r#"{{"v":1,"type":"poll_events","slug":"ev_app","token":"{token}"}}"#
        ));
        assert_eq!(
            empty,
            r#"{"v":1,"type":"events","custom_screen_open":false,"app_open":false,"events":[]}"#
        );
    }
}
