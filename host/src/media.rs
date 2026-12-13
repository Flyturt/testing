//! Built-in native `Now Playing` media & volume controller (`host/src/media.rs`).
//!
//! Runs inside `ifruit_store.dll` with:
//! - One persistent hidden PowerShell WinRT SMTC bridge (`CREATE_NO_WINDOW`,
//!   bound to our kill-on-close Job Object) for ~15 ms `Play/Pause`, `Next`, `Prev`,
//!   and 1-second live metadata polling (TIDAL, Spotify, Chrome, VLC, Apple Music).
//! - Core Audio per-session volume and transport-only media key fallback.

#[cfg(windows)]
pub(crate) mod shoulders;

use std::sync::mpsc::{self, SyncSender};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MediaCmd {
    TogglePlayPause,
    Next,
    Prev,
    VolUp,
    VolDown,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MediaDisplay {
    pub playing: bool,
    pub header: String,
    pub title: String,
    pub subtitle: String,
    pub play_glyph: &'static str,
}

impl Default for MediaDisplay {
    fn default() -> Self {
        Self {
            playing: false,
            header: "NOW PLAYING".to_string(),
            title: "Nothing playing".to_string(),
            subtitle: "Open TIDAL, Spotify or YouTube".to_string(),
            play_glyph: ">",
        }
    }
}

#[derive(Debug, Default)]
struct RawMediaState {
    has_session: bool,
    playing: bool,
    title: String,
    artist: String,
    source_app: String,
    flash_msg: Option<(String, Instant)>,
}

impl RawMediaState {
    fn to_display(&self) -> MediaDisplay {
        let mut display = self.track_display();
        #[cfg(windows)]
        if shoulders::focused()
            && !self
                .flash_msg
                .as_ref()
                .is_some_and(|(_, until)| Instant::now() < *until)
        {
            display.subtitle = "LB  Lower volume    RB  Raise volume".into();
        }
        display
    }

    fn track_display(&self) -> MediaDisplay {
        let app_tag = friendly_app_name(&self.source_app);
        let header = if app_tag.is_empty() {
            "NOW PLAYING".to_string()
        } else {
            format!("NOW PLAYING  -  {app_tag}")
        };

        let clean_title = collapse_ws(&self.title);
        let clean_artist = collapse_ws(&self.artist);

        if !self.has_session || (clean_title.is_empty() && clean_artist.is_empty()) {
            let sub = if let Some((ref msg, until)) = self.flash_msg {
                if Instant::now() < until {
                    msg.clone()
                } else {
                    "Open TIDAL, Spotify or YouTube".to_string()
                }
            } else {
                "Open TIDAL, Spotify or YouTube".to_string()
            };
            return MediaDisplay {
                playing: false,
                header,
                title: "Nothing playing".to_string(),
                subtitle: sub,
                play_glyph: ">",
            };
        }

        let prefix = if self.playing { "> " } else { "|| " };
        let body = if !clean_artist.is_empty() && !clean_title.is_empty() {
            format!("{clean_artist} - {clean_title}")
        } else if !clean_title.is_empty() {
            clean_title.clone()
        } else {
            clean_artist.clone()
        };
        let mut title = format!("{prefix}{body}");
        if title.chars().count() > 46 {
            let truncated: String = title.chars().take(43).collect();
            title = format!("{}...", truncated.trim_end());
        }

        let subtitle = if let Some((ref msg, until)) = self.flash_msg {
            if Instant::now() < until {
                msg.clone()
            } else {
                default_subtitle(self.playing, &clean_artist, app_tag)
            }
        } else {
            default_subtitle(self.playing, &clean_artist, app_tag)
        };

        MediaDisplay {
            playing: self.playing,
            header,
            title,
            subtitle,
            play_glyph: if self.playing { "||" } else { ">" },
        }
    }
}

fn default_subtitle(playing: bool, artist: &str, app_tag: &str) -> String {
    let state = if playing { "Playing" } else { "Paused" };
    if !artist.is_empty() {
        format!("{state}  -  {artist}")
    } else if !app_tag.is_empty() {
        format!("{state}  -  {app_tag}")
    } else {
        state.to_string()
    }
}

fn collapse_ws(s: &str) -> String {
    s.split_whitespace().collect::<Vec<_>>().join(" ")
}

pub fn friendly_app_name(app_id: &str) -> &'static str {
    let lower = app_id.to_ascii_lowercase();
    if lower.contains("tidal") || lower.contains("wimpmusic") {
        "TIDAL"
    } else if lower.contains("spotify") {
        "SPOTIFY"
    } else if lower.contains("chrome") {
        "CHROME"
    } else if lower.contains("msedge") || lower.contains("edge") {
        "EDGE"
    } else if lower.contains("firefox") {
        "FIREFOX"
    } else if lower.contains("vlc") {
        "VLC"
    } else if lower.contains("applemusic") || lower.contains("itunes") {
        "APPLE MUSIC"
    } else {
        ""
    }
}

static MEDIA_STATE: OnceLock<Mutex<RawMediaState>> = OnceLock::new();
static CMD_TX: OnceLock<SyncSender<MediaCmd>> = OnceLock::new();

fn state_lock() -> &'static Mutex<RawMediaState> {
    MEDIA_STATE.get_or_init(|| Mutex::new(RawMediaState::default()))
}

/// Non-blocking snapshot for `LOAD` and `hook_rt` (never blocks the UI thread).
pub fn snapshot() -> Option<MediaDisplay> {
    let guard = state_lock().try_lock().ok()?;
    Some(guard.to_display())
}

/// Blocking snapshot for screen construction inside `LOAD`.
pub fn snapshot_blocking() -> MediaDisplay {
    state_lock()
        .lock()
        .map(|g| g.to_display())
        .unwrap_or_default()
}

/// Dispatches a media or volume button press from `hook_ev` with instant optimistic UI feedback.
pub fn dispatch(cmd: MediaCmd) {
    if let Ok(mut guard) = state_lock().try_lock() {
        match cmd {
            MediaCmd::TogglePlayPause => {
                if guard.has_session {
                    guard.playing = !guard.playing;
                }
            }
            MediaCmd::VolUp | MediaCmd::VolDown => {}
            MediaCmd::Next => {
                guard.flash_msg = Some((
                    "Next track >>".to_string(),
                    Instant::now() + Duration::from_millis(900),
                ));
            }
            MediaCmd::Prev => {
                guard.flash_msg = Some((
                    "<< Previous track".to_string(),
                    Instant::now() + Duration::from_millis(900),
                ));
            }
        }
    }
    if let Some(tx) = CMD_TX.get() {
        let _ = tx.try_send(cmd);
    }
}

/// Parses one JSON line emitted by the persistent SMTC PowerShell bridge.
pub fn parse_smtc_json(line: &str) -> Option<(bool, bool, String, String, String, bool)> {
    let ok = json_bool_field(line, "ok").unwrap_or(false);
    let acted = json_bool_field(line, "acted").unwrap_or(false);
    if !ok {
        return Some((
            false,
            false,
            String::new(),
            String::new(),
            String::new(),
            acted,
        ));
    }
    let status = json_str_field(line, "status").unwrap_or_default();
    let playing = status.eq_ignore_ascii_case("playing");
    let title = json_str_field(line, "title").unwrap_or_default();
    let artist = json_str_field(line, "artist").unwrap_or_default();
    let app = json_str_field(line, "app").unwrap_or_default();
    Some((true, playing, title, artist, app, acted))
}

fn json_bool_field(json: &str, key: &str) -> Option<bool> {
    let needle = format!("\"{key}\"");
    let start = json.find(&needle)? + needle.len();
    let rest = json[start..].trim_start().strip_prefix(':')?.trim_start();
    if rest.starts_with("true") {
        Some(true)
    } else if rest.starts_with("false") {
        Some(false)
    } else {
        None
    }
}

fn json_str_field(json: &str, key: &str) -> Option<String> {
    let needle = format!("\"{key}\"");
    let start = json.find(&needle)? + needle.len();
    let rest = json[start..].trim_start().strip_prefix(':')?.trim_start();
    let rest = rest.strip_prefix('"')?;
    let mut out = String::new();
    let mut chars = rest.chars();
    while let Some(c) = chars.next() {
        match c {
            '"' => return Some(out),
            '\\' => match chars.next()? {
                '"' => out.push('"'),
                '\\' => out.push('\\'),
                'n' => out.push('\n'),
                'r' => out.push('\r'),
                't' => out.push('\t'),
                'u' => {
                    let mut hex = String::with_capacity(4);
                    for _ in 0..4 {
                        hex.push(chars.next()?);
                    }
                    if let Ok(code) = u32::from_str_radix(&hex, 16) {
                        if let Some(ch) = char::from_u32(code) {
                            out.push(ch);
                        }
                    }
                }
                other => out.push(other),
            },
            other => out.push(other),
        }
    }
    None
}

#[cfg(windows)]
mod win_worker {
    use super::*;
    use std::io::{BufRead, BufReader, Write};
    use std::os::windows::process::CommandExt;
    use std::path::PathBuf;
    use std::process::{Child, ChildStdin, ChildStdout, Command, Stdio};

    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    const KEYEVENTF_KEYUP: u32 = 0x0002;
    const VK_MEDIA_NEXT_TRACK: u8 = 0xB0;
    const VK_MEDIA_PREV_TRACK: u8 = 0xB1;
    const VK_MEDIA_PLAY_PAUSE: u8 = 0xB3;

    #[link(name = "user32")]
    extern "system" {
        fn keybd_event(b_vk: u8, b_scan: u8, dw_flags: u32, dw_extra_info: usize);
    }

    fn tap_vk(vk: u8, count: usize) {
        unsafe {
            for _ in 0..count {
                keybd_event(vk, 0, 0, 0);
                keybd_event(vk, 0, KEYEVENTF_KEYUP, 0);
            }
        }
    }

    const PERSISTENT_SMTC_PS1: &str = concat!(
        r#"
$volumeSource = @'
"#,
        include_str!("SessionVolume.cs"),
        r#"
'@

$ErrorActionPreference = 'SilentlyContinue'
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
})[0]
function Await-WinRT($WinRtTask, $ResultType) {
    $asTask = $asTaskGeneric.MakeGenericMethod($ResultType)
    $netTask = $asTask.Invoke($null, @($WinRtTask))
    $netTask.Wait(1500) | Out-Null
    return $netTask.Result
}
[Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager, Windows.Media.Control, ContentType = WindowsRuntime] | Out-Null
[Windows.Media.Control.GlobalSystemMediaTransportControlsSessionMediaProperties, Windows.Media.Control, ContentType = WindowsRuntime] | Out-Null
$mgr = Await-WinRT ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager]::RequestAsync()) ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager])
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

while ($null -ne ($cmd = [Console]::In.ReadLine())) {
    $cmd = $cmd.Trim()
    if ($cmd -eq 'quit') { break }
    $session = if ($null -ne $mgr) { $mgr.GetCurrentSession() } else { $null }
    if ($cmd -eq 'louder' -or $cmd -eq 'quieter') {
        $level = -1
        if ($null -ne $session) {
            try {
                if (-not ('SessionVolume' -as [type])) { Add-Type -TypeDefinition $volumeSource -ErrorAction Stop }
                $step = if ($cmd -eq 'louder') { 5 } else { -5 }
                $level = [SessionVolume]::Adjust($session.SourceAppUserModelId, $step)
            } catch { $level = -1 }
        }
        [Console]::Out.WriteLine([string]$level)
        [Console]::Out.Flush()
        continue
    }
    if ($null -eq $session) {
        [Console]::Out.WriteLine('{"ok":false,"acted":false}')
        [Console]::Out.Flush()
        continue
    }
    $acted = $false
    if ($cmd -eq 'toggle') {
        $acted = [bool](Await-WinRT ($session.TryTogglePlayPauseAsync()) ([bool]))
        Start-Sleep -Milliseconds 110
    } elseif ($cmd -eq 'next') {
        $acted = [bool](Await-WinRT ($session.TrySkipNextAsync()) ([bool]))
        Start-Sleep -Milliseconds 140
    } elseif ($cmd -eq 'prev') {
        $acted = [bool](Await-WinRT ($session.TrySkipPreviousAsync()) ([bool]))
        Start-Sleep -Milliseconds 140
    }
    $session = $mgr.GetCurrentSession()
    if ($null -eq $session) {
        [Console]::Out.WriteLine('{"ok":false,"acted":false}')
        [Console]::Out.Flush()
        continue
    }
    $props = Await-WinRT ($session.TryGetMediaPropertiesAsync()) ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionMediaProperties])
    $pb = $session.GetPlaybackInfo()
    $st = if ($null -ne $pb) { $pb.PlaybackStatus.ToString() } else { 'Unknown' }
    $out = [ordered]@{
        ok = $true
        acted = $acted
        status = [string]$st
        title = if ($null -ne $props) { [string]$props.Title } else { '' }
        artist = if ($null -ne $props) { [string]$props.Artist } else { '' }
        app = [string]$session.SourceAppUserModelId
    }
    [Console]::Out.WriteLine(($out | ConvertTo-Json -Compress))
    [Console]::Out.Flush()
}
"#
    );

    struct SmtcBridge {
        _child: Child,
        stdin: ChildStdin,
        stdout: BufReader<ChildStdout>,
    }

    impl SmtcBridge {
        fn spawn() -> Option<Self> {
            let mut child = Command::new("powershell")
                .args([
                    "-Mta",
                    "-NoProfile",
                    "-NonInteractive",
                    "-ExecutionPolicy",
                    "Bypass",
                    "-Command",
                    PERSISTENT_SMTC_PS1,
                ])
                .stdin(Stdio::piped())
                .stdout(Stdio::piped())
                .stderr(Stdio::null())
                .creation_flags(CREATE_NO_WINDOW)
                .spawn()
                .ok()?;
            crate::supervisor::bind_child_to_host_lifetime(&child);
            let stdin = child.stdin.take()?;
            let stdout = BufReader::new(child.stdout.take()?);
            Some(Self {
                _child: child,
                stdin,
                stdout,
            })
        }

        fn request(&mut self, action: &str) -> Option<String> {
            writeln!(self.stdin, "{action}").ok()?;
            self.stdin.flush().ok()?;
            let mut line = String::new();
            let n = self.stdout.read_line(&mut line).ok()?;
            if n == 0 {
                return None;
            }
            Some(line)
        }
    }

    fn apply_line(line: &str, action: &str) {
        let Some((ok, playing, title, artist, app, acted)) = parse_smtc_json(line) else {
            return;
        };
        if !acted {
            match action {
                "toggle" => tap_vk(VK_MEDIA_PLAY_PAUSE, 1),
                "next" => tap_vk(VK_MEDIA_NEXT_TRACK, 1),
                "prev" => tap_vk(VK_MEDIA_PREV_TRACK, 1),
                _ => {}
            }
        }
        if let Ok(mut guard) = state_lock().lock() {
            guard.has_session = ok;
            guard.playing = playing;
            guard.title = title;
            guard.artist = artist;
            guard.source_app = app;
        }
    }

    pub fn start(data_dir: PathBuf) {
        let _ = state_lock();
        let (tx, rx) = mpsc::sync_channel::<MediaCmd>(32);
        if CMD_TX.set(tx).is_err() {
            return;
        }
        shoulders::start(data_dir.clone());
        std::thread::spawn(move || {
            let mut bridge = SmtcBridge::spawn();
            if bridge.is_some() {
                crate::log::log_line(&data_dir, "[MEDIA] persistent WinRT SMTC bridge ready");
            } else {
                crate::log::log_line(
                    &data_dir,
                    "[MEDIA] WinRT SMTC bridge unavailable; using Win32 media keys fallback",
                );
            }

            if let Some(ref mut b) = bridge {
                if let Some(line) = b.request("status") {
                    apply_line(&line, "status");
                }
            }

            loop {
                match rx.recv_timeout(Duration::from_millis(900)) {
                    Ok(cmd) => match cmd {
                        MediaCmd::VolUp | MediaCmd::VolDown => {
                            let action = if cmd == MediaCmd::VolUp {
                                "louder"
                            } else {
                                "quieter"
                            };
                            let reply = bridge.as_mut().and_then(|b| b.request(action));
                            if reply.is_none() {
                                bridge = SmtcBridge::spawn();
                            }
                            let level = reply
                                .and_then(|s| s.trim().parse::<u8>().ok())
                                .filter(|v| *v <= 100);
                            let msg = level.map_or_else(
                                || "App volume unavailable".to_owned(),
                                |v| format!("App volume {v}%"),
                            );
                            crate::log::log_line(&data_dir, &format!("[MEDIA] {action}: {msg}"));
                            if let Ok(mut state) = state_lock().lock() {
                                state.flash_msg =
                                    Some((msg, Instant::now() + Duration::from_millis(1500)));
                            }
                        }
                        MediaCmd::TogglePlayPause | MediaCmd::Next | MediaCmd::Prev => {
                            let act = match cmd {
                                MediaCmd::TogglePlayPause => "toggle",
                                MediaCmd::Next => "next",
                                MediaCmd::Prev => "prev",
                                _ => "status",
                            };
                            let mut handled = false;
                            if let Some(ref mut b) = bridge {
                                if let Some(line) = b.request(act) {
                                    apply_line(&line, act);
                                    handled = true;
                                } else {
                                    bridge = SmtcBridge::spawn();
                                }
                            }
                            if !handled {
                                match cmd {
                                    MediaCmd::TogglePlayPause => tap_vk(VK_MEDIA_PLAY_PAUSE, 1),
                                    MediaCmd::Next => tap_vk(VK_MEDIA_NEXT_TRACK, 1),
                                    MediaCmd::Prev => tap_vk(VK_MEDIA_PREV_TRACK, 1),
                                    _ => {}
                                }
                            }
                        }
                    },
                    Err(mpsc::RecvTimeoutError::Timeout) => {
                        if let Some(ref mut b) = bridge {
                            if let Some(line) = b.request("status") {
                                apply_line(&line, "status");
                            } else {
                                bridge = SmtcBridge::spawn();
                            }
                        }
                    }
                    Err(mpsc::RecvTimeoutError::Disconnected) => break,
                }
            }
        });
    }
}

/// Starts the built-in background media controller thread.
pub fn start(data_dir: std::path::PathBuf) {
    #[cfg(windows)]
    win_worker::start(data_dir);
    #[cfg(not(windows))]
    let _ = data_dir;
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_tidal_smtc_json_and_maps_friendly_name() {
        let raw = r#"{"ok":true,"acted":true,"status":"Playing","title":"Lonely","artist":"Dear Sunday","app":"WiMPMusic.27241E05630EA_kn85bz84x7te4!TIDAL"}"#;
        let (ok, playing, title, artist, app, acted) = parse_smtc_json(raw).unwrap();
        assert!(ok);
        assert!(acted);
        assert!(playing);
        assert_eq!(title, "Lonely");
        assert_eq!(artist, "Dear Sunday");
        assert_eq!(friendly_app_name(&app), "TIDAL");

        let state = RawMediaState {
            has_session: ok,
            playing,
            title,
            artist,
            source_app: app,
            flash_msg: None,
        };
        let disp = state.to_display();
        assert_eq!(disp.header, "NOW PLAYING  -  TIDAL");
        assert_eq!(disp.title, "> Dear Sunday - Lonely");
        assert_eq!(disp.subtitle, "Playing  -  Dear Sunday");
        assert_eq!(disp.play_glyph, "||");
    }

    #[test]
    fn formats_paused_state_with_play_button_glyph() {
        let state = RawMediaState {
            has_session: true,
            playing: false,
            title: "Never Again".into(),
            artist: "Dear Sunday".into(),
            source_app: "Spotify.exe".into(),
            flash_msg: None,
        };
        let disp = state.to_display();
        assert_eq!(disp.header, "NOW PLAYING  -  SPOTIFY");
        assert_eq!(disp.title, "|| Dear Sunday - Never Again");
        assert_eq!(disp.subtitle, "Paused  -  Dear Sunday");
        assert_eq!(disp.play_glyph, ">");
    }
}
