//! First-party, out-of-process renderer. Run exclusively on a worker thread.
use crate::frame::PhoneFrame;
use std::io::{self, BufRead, BufReader, Read, Write};
use std::net::{TcpListener, TcpStream};
use std::os::windows::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::time::{Duration, Instant};

const BYTES: usize = 64 + 512 * 1024 * 4;
const INDEX: &str = include_str!("../../research/design/prototype/index.html");
const CSS: &str = include_str!("../../research/design/prototype/style.css");
const PHONE: &str = include_str!("../../research/design/prototype/phone.js");
const APP: &str = include_str!("../../research/design/prototype/app.js");
const BRIDGE: &str = include_str!("renderer.js");
const WALLS: [&str; 3] = [
    include_str!("../../research/design/concepts/ocean.svg"),
    include_str!("../../research/design/concepts/vice.svg"),
    include_str!("../../research/design/concepts/sunset.svg"),
];

fn document(nonce: &str) -> String {
    let walls = serde_json::to_string(&WALLS)
        .unwrap()
        .replace('<', "\\u003c");
    let body = INDEX
        .split_once("<body>")
        .unwrap()
        .1
        .split_once("</body>")
        .unwrap()
        .0;
    format!(
        r#"<!doctype html><html lang="en"><meta charset="utf-8">
<style>{CSS}
aside {{display:none}}
body {{display:block; padding:0}}
#phone {{width:512px;height:1024px;border-radius:0;box-shadow:none}}
#phone .cover {{width:61cqi;margin-block:3cqi}}
* {{animation:none!important;transition:none!important}}
</style><body>{body}
<script nonce="{nonce}">'use strict';
const embeddedArtwork={walls}.map(svg=>'data:image/svg+xml;base64,'+btoa(String.fromCharCode(...new TextEncoder().encode(svg))));
{PHONE}
{APP}
{BRIDGE}
</script></body></html>"#
    )
}

fn random_id() -> io::Result<String> {
    #[link(name = "bcrypt")]
    extern "system" {
        fn BCryptGenRandom(alg: *mut std::ffi::c_void, buf: *mut u8, len: u32, flags: u32) -> i32;
    }
    let mut bytes = [0u8; 16];
    if unsafe { BCryptGenRandom(std::ptr::null_mut(), bytes.as_mut_ptr(), 16, 2) } != 0 {
        return Err(io::Error::other("Session initialization failed"));
    }
    Ok(format!("{:032x}", u128::from_le_bytes(bytes)))
}

fn browser() -> io::Result<PathBuf> {
    for name in [
        "Microsoft/Edge/Application/msedge.exe",
        "Google/Chrome/Application/chrome.exe",
    ] {
        for root in ["ProgramFiles(x86)", "ProgramFiles"] {
            if let Some(dir) = std::env::var_os(root) {
                let path = PathBuf::from(dir).join(name);
                if path.is_absolute() && path.is_file() {
                    return Ok(path);
                }
            }
        }
    }
    Err(io::Error::new(
        io::ErrorKind::NotFound,
        "No supported system browser",
    ))
}

struct Browser {
    child: Child,
    profile: PathBuf,
}
impl Drop for Browser {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
        // Only the fresh, randomly named profile created for this process.
        for _ in 0..10 {
            if std::fs::remove_dir_all(&self.profile).is_ok() {
                break;
            }
            std::thread::sleep(Duration::from_millis(50));
        }
    }
}

fn start_browser(root: &Path, url: &str) -> io::Result<Browser> {
    let program = browser()?;
    let profile = root
        .canonicalize()?
        .join(format!("browser-{}", random_id()?));
    std::fs::create_dir(&profile)?;
    let result = Command::new(program)
        .args([
            "--headless",
            "--no-first-run",
            "--no-default-browser-check",
            "--disable-background-networking",
            "--disable-extensions",
            "--window-size=512,1024",
        ])
        .arg(format!("--user-data-dir={}", profile.display()))
        .arg(url)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .creation_flags(0x0800_0000)
        .spawn();
    match result {
        Ok(child) => {
            crate::supervisor::bind_child_to_host_lifetime(&child);
            Ok(Browser { child, profile })
        }
        Err(e) => {
            let _ = std::fs::remove_dir(profile);
            Err(e)
        }
    }
}

fn respond(stream: &mut TcpStream, kind: &str, body: &str, nonce: &str) -> io::Result<()> {
    write!(stream,"HTTP/1.1 200 OK\r\nConnection: close\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nContent-Type: {kind}; charset=utf-8\r\nContent-Security-Policy: default-src 'none'; script-src 'nonce-{nonce}'; style-src 'unsafe-inline'; img-src data:; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'\r\nContent-Length: {}\r\n\r\n{body}",body.len())
}

fn invalid() -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, "Invalid renderer message")
}

pub(crate) fn check(root: &Path) -> Result<(), Box<dyn std::error::Error>> {
    let start = Instant::now();
    let mut surface = crate::gpu::SurfaceCheck::new()?;
    let mut previous = Vec::new();
    let mut home = Vec::new();
    let mut count = 0;
    let result = render(root, |frame| {
        let (_, _, pixels) = frame.image().ok_or_else(invalid)?;
        if pixels == previous || pixels.chunks_exact(4).all(|p| p == &pixels[..4]) {
            return Err(io::Error::other(format!(
                "Blank or unchanged frame {}",
                count + 1
            )));
        }
        if count == 0 {
            home.extend_from_slice(pixels);
        }
        if count == 34 {
            // Play/pause can change inside the widget, but the wallpaper and dock
            // must match after leaving Music.
            let top = 512 * 300 * 4;
            let bottom = 512 * 625 * 4;
            if pixels[..top] != home[..top] || pixels[bottom..] != home[bottom..] {
                return Err(io::Error::other("Home screen was not restored"));
            }
        }
        previous.clear();
        previous.extend_from_slice(pixels);
        let accepted = surface
            .submit(pixels)
            .map_err(|e| io::Error::other(e.to_string()))?;
        if !accepted {
            return Err(io::Error::other(
                "GPU upload slots busy during verification",
            ));
        }
        count += 1;
        if count == 1 {
            crate::log::log_line(
                root,
                &format!("First frame in {} ms", start.elapsed().as_millis()),
            );
        }
        Ok(match count {
            1 => Some("Enter"),
            2 => Some("ArrowRight"),
            3 => Some("Enter"),
            4..=33 => Some(if count % 2 == 0 {
                "ArrowLeft"
            } else {
                "ArrowRight"
            }),
            34 => Some("Escape"),
            _ => None,
        })
    });
    let verified = surface.finish()?;
    if result? != 0 {
        return Err(invalid().into());
    }
    if verified != count {
        return Err(format!("GPU verified {verified} of {count} frames").into());
    }
    crate::log::log_line(
        root,
        &format!(
            "D3D12 verified {verified} live frames in {} ms",
            start.elapsed().as_millis()
        ),
    );
    Ok(())
}

#[derive(PartialEq, Debug)]
enum Request {
    Page,
    Frame,
    Handoff,
    Error(usize),
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn renderer_rejects_foreign_or_ambiguous_frames() {
        let host = "127.0.0.1:12345";
        let header = format!("POST /session/frame HTTP/1.1\r\nHost: {host}\r\nOrigin: http://{host}\r\nContent-Length: {BYTES}\r\n\r\n");
        assert_eq!(parse(&header, host, "session"), Some(Request::Frame));
        assert_eq!(parse(&header, host, "old"), None);
        for bad in [
            header.replace("Origin: http://", "Origin: https://"),
            header.replace("Host: 127", "Host: 128"),
            header.replace("Origin:", "Other:"),
            header.replace(&BYTES.to_string(), "99999999"),
            header.replace("Content-Length:", "Content-Length: 1\r\nContent-Length:"),
            header.replace(
                "Content-Length:",
                "Transfer-Encoding: chunked\r\nContent-Length:",
            ),
        ] {
            assert_eq!(parse(&bad, host, "session"), None);
        }
    }

    #[test]
    fn self_contained_page_uses_only_first_party_assets() {
        let page = document("testnonce");
        assert_eq!(page.matches("<script").count(), 1);
        assert!(page.contains("<script nonce=\"testnonce\">"));
        assert!(!page.contains("<script src="));
        assert!(!page.contains("<link rel=\"stylesheet\""));
        assert!(page.contains("sendPhoneFrames()"));
    }
}

fn parse(header: &str, host: &str, session: &str) -> Option<Request> {
    let mut lines = header.split("\r\n");
    let first = lines.next()?;
    let (mut found_host, mut origin, mut size) = (false, false, None);
    for line in lines.take_while(|line| !line.is_empty()) {
        let (key, value) = line.split_once(':')?;
        match key.to_ascii_lowercase().as_str() {
            "host" if !found_host && value.trim() == host => found_host = true,
            "origin" if !origin && value.trim() == format!("http://{host}") => origin = true,
            "content-length" if size.is_none() => size = Some(value.trim().parse::<usize>().ok()?),
            "host" | "origin" | "content-length" | "transfer-encoding" => return None,
            _ => {}
        }
    }
    if !found_host {
        return None;
    }
    if first == format!("GET /{session}/ HTTP/1.1") && size.unwrap_or(0) == 0 {
        return Some(Request::Page);
    }
    if !origin {
        return None;
    }
    match size? {
        BYTES if first == format!("POST /{session}/frame HTTP/1.1") => Some(Request::Frame),
        1 if first == format!("POST /{session}/handoff HTTP/1.1") => Some(Request::Handoff),
        n if n <= 64 && first == format!("POST /{session}/error HTTP/1.1") => {
            Some(Request::Error(n))
        }
        _ => None,
    }
}

// Stop after a bounded idle interval. No data channel on the management IPC port.
pub(crate) fn render(
    root: &Path,
    mut on_frame: impl FnMut(&PhoneFrame) -> io::Result<Option<&'static str>>,
) -> io::Result<u8> {
    let listener = TcpListener::bind("127.0.0.1:0")?;
    listener.set_nonblocking(true)?;
    let host = listener.local_addr()?.to_string();
    let session = random_id()?;
    let nonce = random_id()?;
    let mut browser = start_browser(root, &format!("http://{host}/{session}/"))?;
    let mut frame = PhoneFrame::default();
    let mut data = vec![0; BYTES];
    let mut served = false;
    let mut deadline = Instant::now() + Duration::from_secs(15);
    loop {
        if Instant::now() >= deadline {
            return Err(io::Error::new(
                io::ErrorKind::TimedOut,
                if served {
                    "Frame timeout"
                } else {
                    "Browser startup timeout"
                },
            ));
        }
        if browser.child.try_wait()?.is_some() {
            return Err(io::Error::other("Browser exited"));
        }
        let (mut stream, _) = match listener.accept() {
            Ok(pair) => pair,
            Err(e) if e.kind() == io::ErrorKind::WouldBlock => {
                std::thread::sleep(Duration::from_millis(2));
                continue;
            }
            Err(e) => return Err(e),
        };
        // Windows inherits the listener's nonblocking flag on accepted sockets.
        stream.set_nonblocking(false)?;
        stream.set_read_timeout(Some(Duration::from_secs(2)))?;
        stream.set_write_timeout(Some(Duration::from_secs(2)))?;
        let mut reader = BufReader::new(&stream);
        let mut header = String::new();
        while header.len() < 8192 && !header.ends_with("\r\n\r\n") {
            let left = 8192 - header.len();
            if reader
                .by_ref()
                .take(left as u64)
                .read_line(&mut header)
                .unwrap_or(0)
                == 0
            {
                break;
            }
        }
        if !header.ends_with("\r\n\r\n") {
            continue;
        }
        match parse(&header, &host, &session) {
            Some(Request::Page) if !served => {
                respond(&mut stream, "text/html", &document(&nonce), &nonce)?;
                served = true;
            }
            Some(Request::Frame) if served => {
                reader.read_exact(&mut data)?;
                if frame.update(&data) != Ok(true) || !matches!(frame.image(), Some((512, 1024, _)))
                {
                    return Err(invalid());
                }
                let input = on_frame(&frame)?;
                respond(&mut stream, "text/plain", input.unwrap_or("stop"), &nonce)?;
                if input.is_none() {
                    return Ok(0);
                }
                deadline = Instant::now() + Duration::from_secs(5);
            }
            Some(Request::Handoff) if served => {
                let mut code = [0];
                reader.read_exact(&mut code)?;
                if code[0] > 4 {
                    return Err(invalid());
                }
                respond(&mut stream, "text/plain", "stop", &nonce)?;
                return Ok(code[0]);
            }
            Some(Request::Error(n)) if served => {
                reader.read_exact(&mut data[..n])?;
                let kind = std::str::from_utf8(&data[..n]).map_err(|_| invalid())?;
                if !kind.bytes().all(|b| b.is_ascii_alphabetic()) {
                    return Err(invalid());
                }
                return Err(io::Error::other(format!("Browser render failed: {kind}")));
            }
            _ => {
                let _ = stream.write_all(
                    b"HTTP/1.1 404 Not Found\r\nConnection: close\r\nContent-Length: 0\r\n\r\n",
                );
            }
        }
    }
}
