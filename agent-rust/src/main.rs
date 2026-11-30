// aiprite-agent - AIprite session driver (Rust)
// Talks to NVIDIA NIM (OpenAI-compatible) and drives the AIprite Aseprite
// extension through the JSON file bridge (commands/ + results/).
// Single static binary; no Python required.

// GUI subsystem: no console window pops up when the plugin launches us.
// Terminal runs still get output via AttachConsole (see main).
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use serde_json::{json, Map, Value};
use std::fs;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};

use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

// ---------------------------------------------------------------- paths ----

fn data_dir() -> PathBuf {
    let appdata = std::env::var("APPDATA").unwrap_or_else(|_| home_dir());
    Path::new(&appdata).join("Aseprite").join("AIprite")
}
fn home_dir() -> String {
    std::env::var("USERPROFILE").unwrap_or_else(|_| ".".into())
}
fn bridge_dir() -> PathBuf { data_dir().join("bridge") }
fn config_path() -> PathBuf { data_dir().join("config.json") }
fn ext_dir() -> PathBuf {
    // exe lives in <extension>/agent/aiprite-agent.exe
    std::env::current_exe()
        .ok()
        .and_then(|p| p.parent().map(|d| d.to_path_buf()))
        .and_then(|d| d.parent().map(|p| p.to_path_buf()))
        .unwrap_or_else(|| PathBuf::from("."))
}
fn tools_schema_path() -> PathBuf { ext_dir().join("tools_schema.json") }
fn styles_path() -> PathBuf { ext_dir().join("styles.json") }

fn log(msg: &str) {
    println!("[AIprite] {}", msg);
    // also append to %APPDATA%\Aseprite\AIprite\agent.log so runs launched by
    // the plugin (no console window) are still debuggable
    let dir = data_dir();
    let _ = fs::create_dir_all(&dir);
    let path = dir.join("agent.log");
    if let Ok(mut f) = fs::OpenOptions::new().create(true).append(true).open(&path) {
        use std::io::Write;
        let stamp = now_secs();
        let _ = writeln!(f, "[{}] {}", stamp, msg);
    }
}

fn now_secs() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0)
}

fn atomic_write(path: &Path, data: &str) -> std::io::Result<()> {
    let tmp = path.with_extension("tmp");
    fs::write(&tmp, data)?;
    fs::rename(&tmp, path)?;
    Ok(())
}

/// append one JSON line to the session's conversation log (log.jsonl),
/// which the Aseprite panel reads to show what the AI says/does
fn append_log(session_dir: &Path, entry: &Value) {
    if let Ok(mut f) = fs::OpenOptions::new().create(true).append(true)
        .open(session_dir.join("log.jsonl"))
    {
        use std::io::Write;
        let _ = writeln!(f, "{}", entry);
    }
}

fn take_chars(s: &str, n: usize) -> String {
    s.chars().take(n).collect()
}

// --------------------------------------------------------- web search ------

/// tools the driver executes itself (no Aseprite round-trip)
fn is_driver_tool(name: &str) -> bool {
    name == "web_search" || name == "image_search"
}

/// schema definitions for the driver-side tools, appended to tools_schema.json
fn driver_tool_defs() -> Vec<Value> {
    vec![
        json!({
            "type": "function",
            "function": {
                "name": "web_search",
                "description": "Search the web (no login needed): facts, palettes, sprite conventions, mod documentation. Returns numbered titles, URLs and snippets.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "query": { "type": "string", "description": "search keywords" },
                        "max_results": { "type": "integer", "minimum": 1, "maximum": 8, "description": "default 5" }
                    },
                    "required": ["query"]
                }
            }
        }),
        json!({
            "type": "function",
            "function": {
                "name": "image_search",
                "description": "Find reference IMAGES on the web (CC-licensed). Top matches are downloaded and attached to your next message as images, and saved to the session folder. Use before drawing something the user references by name.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "query": { "type": "string", "description": "what the reference should show" },
                        "count": { "type": "integer", "minimum": 1, "maximum": 3, "description": "default 2" }
                    },
                    "required": ["query"]
                }
            }
        }),
    ]
}

fn http_get_text(url: &str) -> Result<String, String> {
    let agent = ureq::AgentBuilder::new()
        .timeout_connect(Duration::from_secs(15))
        .timeout_read(Duration::from_secs(30))
        .build();
    let resp = agent.get(url)
        .set("User-Agent", "Mozilla/5.0 (AIprite agent)")
        .call()
        .map_err(|e| format!("http: {}", e))?;
    let mut body = String::new();
    let _ = resp.into_reader().take(4 * 1024 * 1024).read_to_string(&mut body);
    Ok(body)
}

fn http_post_form(url: &str, form: &str) -> Result<String, String> {
    let agent = ureq::AgentBuilder::new()
        .timeout_connect(Duration::from_secs(15))
        .timeout_read(Duration::from_secs(30))
        .build();
    let resp = agent.post(url)
        .set("User-Agent", "Mozilla/5.0 (AIprite agent)")
        .set("Content-Type", "application/x-www-form-urlencoded")
        .send_string(form)
        .map_err(|e| format!("http: {}", e))?;
    let mut body = String::new();
    let _ = resp.into_reader().take(4 * 1024 * 1024).read_to_string(&mut body);
    Ok(body)
}

fn url_decode(s: &str) -> String {
    let bytes = s.as_bytes();
    let mut out: Vec<u8> = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        match bytes[i] {
            b'%' if i + 2 < bytes.len() => {
                let hex = std::str::from_utf8(&bytes[i + 1..i + 3]).unwrap_or("");
                if let Ok(v) = u8::from_str_radix(hex, 16) {
                    out.push(v);
                    i += 3;
                    continue;
                }
                out.push(b'%');
                i += 1;
            }
            b'+' => { out.push(b' '); i += 1; }
            c => { out.push(c); i += 1; }
        }
    }
    String::from_utf8_lossy(&out).to_string()
}

fn strip_tags(s: &str) -> String {
    let mut out = String::new();
    let mut depth: u32 = 0;
    for c in s.chars() {
        match c {
            '<' => depth += 1,
            '>' => depth = depth.saturating_sub(1),
            c if depth == 0 => out.push(c),
            _ => {}
        }
    }
    out.replace("&amp;", "&").replace("&quot;", "\"")
       .replace("&#x27;", "'").replace("&lt;", "<").replace("&gt;", ">")
       .replace("&nbsp;", " ")
}

/// Bing web search (reachable without a VPN on CN networks, unlike DDG).
/// Returns "1. title\n   url" lines.
fn web_search(query: &str, max_results: usize) -> String {
    let url = format!("https://www.bing.com/search?q={}", urlencoding_encode(query));
    let html = match http_get_text(&url) {
        Ok(h) => h,
        Err(e) => return format!("ERROR: search failed ({})", e),
    };
    let mut out = Vec::new();
    let mut pos = 0;
    let marker = "<li class=\"b_algo\"".to_string();
    while out.len() < max_results {
        let rel = match html[pos..].find(&marker) { Some(i) => pos + i, None => break };
        let rest = &html[rel + marker.len()..];
        // first anchor inside this result block
        let a = match rest.find("<a ") { Some(i) => i, None => { pos = rel + marker.len(); continue } };
        let a_rest = &rest[a..];
        let href = match a_rest.find("href=\"") {
            Some(i) => {
                let s = &a_rest[i + 6..];
                match s.find('"') { Some(j) => s[..j].to_string(), None => { pos = rel + marker.len(); continue } }
            }
            None => { pos = rel + marker.len(); continue }
        };
        let gt = match a_rest.find(">") { Some(i) => i + 1, None => { pos = rel + marker.len(); continue } };
        let title_end = match a_rest[gt..].find("</a>") { Some(i) => gt + i, None => { pos = rel + marker.len(); continue } };
        let title = strip_tags(&a_rest[gt..title_end]);
        if !title.trim().is_empty() && !href.is_empty() {
            out.push(format!("{}. {}\n   {}", out.len() + 1, title.trim(), href));
        }
        pos = rel + marker.len();
    }
    if out.is_empty() {
        "no results (or the search engine blocked the request)".into()
    } else {
        out.join("\n")
    }
}

fn urlencoding_encode(s: &str) -> String {
    let mut out = String::new();
    for b in s.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => out.push(b as char),
            b' ' => out.push('+'),
            _ => out.push_str(&format!("%{:02X}", b)),
        }
    }
    out
}

/// Bing image search: scrape the murl (media URL) list, download the first
/// `count` images that succeed. Files also land in the session folder.
fn image_search(query: &str, count: usize, session_dir: &Path) -> Result<Vec<(String, Vec<u8>)>, String> {
    let url = format!("https://www.bing.com/images/search?q={}&form=HDRSC2", urlencoding_encode(query));
    let html = http_get_text(&url)?;
    let marker = "&quot;murl&quot;:&quot;";
    let mut urls: Vec<String> = Vec::new();
    let mut pos = 0;
    while urls.len() < count + 3 {
        if pos >= html.len() { break; }
        let rel = match html[pos..].find(marker) { Some(i) => i, None => break };
        let start = pos + rel + marker.len();
        if start >= html.len() { break; }
        let end = match html[start..].find("&quot;") { Some(i) => i, None => break };
        let url_str = match html.get(start..start + end) { Some(s) => s, None => break };
        let mut u = url_str.replace("\\u0026", "&");
        if u.starts_with("http") { urls.push(u); }
        pos = start + end;
    }
    let agent = ureq::AgentBuilder::new()
        .timeout_connect(Duration::from_secs(15))
        .timeout_read(Duration::from_secs(30))
        .build();
    let mut out = Vec::new();
    for u in urls {
        if out.len() >= count { break; }
        let resp = match agent.get(&u).set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AIprite agent").call() {
            Ok(r) => r,
            Err(_) => continue,
        };
        let mut data = Vec::new();
        let _ = resp.into_reader().take(4 * 1024 * 1024).read_to_end(&mut data);
        if data.len() < 1024 { continue; } // too small = failed/blocked/hotlink stub
        let n = out.len() + 1;
        let _ = fs::write(session_dir.join(format!("search_img_{}.png", n)), &data);
        out.push((format!("search_img_{}.png", n), data));
    }
    if out.is_empty() {
        return Err("no images found (or downloads blocked)".into());
    }
    Ok(out)
}

// --------------------------------------------------------------- config ----

fn defaults() -> Vec<(&'static str, Value)> {
    vec![
        ("base_url", json!("https://integrate.api.nvidia.com/v1")),
        ("model", json!("z-ai/glm-5.3-flash")),
        ("vision_model", json!("")),
        ("api_key", json!("")),
        ("key_file", json!("D:\\key.jsonl")),
        ("key_field", json!("NVIDIA_API_KEY")),
        ("temperature", json!(0.8)),
        ("max_tokens", json!(8192)),
        ("reasoning_effort", json!("low")),
        ("max_iterations", json!(40)),
        ("screenshot_max_side", json!(512)),
        ("vision", json!(true)),
        ("ws_enabled", json!(false)),
        ("ws_port", json!(18777)),
        ("language", json!("zh")),
    ]
}

fn load_config() -> Value {
    let mut cfg = Map::new();
    for (k, v) in defaults() { cfg.insert(k.to_string(), v); }
    if let Ok(text) = fs::read_to_string(config_path()) {
        let text = text.trim_start_matches('\u{feff}');
        if let Ok(user) = serde_json::from_str::<Value>(text) {
            if let Some(obj) = user.as_object() {
                for (k, v) in obj { cfg.insert(k.clone(), v.clone()); }
            }
        }
    }
    Value::Object(cfg)
}

fn cfg_str<'a>(cfg: &'a Value, key: &str) -> &'a str {
    cfg.get(key).and_then(|v| v.as_str()).unwrap_or("")
}
fn cfg_i64(cfg: &Value, key: &str, dflt: i64) -> i64 {
    cfg.get(key).and_then(|v| v.as_i64()).unwrap_or(dflt)
}
fn cfg_bool(cfg: &Value, key: &str, dflt: bool) -> bool {
    cfg.get(key).and_then(|v| v.as_bool()).unwrap_or(dflt)
}

fn resolve_key(cfg: &Value) -> String {
    let inline = cfg_str(cfg, "api_key");
    if !inline.trim().is_empty() { return inline.trim().to_string(); }
    let field = {
        let f = cfg_str(cfg, "key_field");
        if f.is_empty() { "NVIDIA_API_KEY".to_string() } else { f.to_string() }
    };
    let key_file = cfg_str(cfg, "key_file").to_string();
    let home = home_dir();
    let candidates = [
        key_file.clone(),
        Path::new(&home).join("key.jsonl").to_string_lossy().to_string(),
        "D:\\keys.json".to_string(),
        "D:\\key.json".to_string(),
    ];
    for path in candidates.iter() {
        if path.is_empty() { continue; }
        if let Ok(text) = fs::read_to_string(path) {
            if let Some(k) = extract_key(&text, &field) { return k; }
        }
    }
    String::new()
}

/// find "FIELD" : "value" or FIELD=VALUE / FIELD: VALUE in a text file
fn extract_key(text: &str, field: &str) -> Option<String> {
    // quoted JSON style: "FIELD" : "value"
    if let Some(pos) = text.find(&format!("\"{}\"", field)) {
        let rest = &text[pos + field.len() + 2..];
        if let Some(colon) = rest.find(':') {
            let after = rest[colon + 1..].trim_start();
            if let Some(stripped) = after.strip_prefix('"') {
                if let Some(end) = stripped.find('"') {
                    let v = &stripped[..end];
                    if !v.is_empty() { return Some(v.to_string()); }
                }
            }
        }
    }
    // plain style: FIELD=VALUE or FIELD: VALUE
    for line in text.lines() {
        let line = line.trim();
        for sep in ['=', ':'] {
            if let Some(eq) = line.find(&format!("{}{}", field, sep)) {
                let after = line[eq + field.len() + 1..].trim();
                let after = after.trim_matches('"').trim_matches('\'');
                let after = after.split_whitespace().next().unwrap_or("");
                let after = after.trim_end_matches(',').trim_matches('"');
                if !after.is_empty() { return Some(after.to_string()); }
            }
        }
    }
    None
}

// --------------------------------------------------------------- base64 ----

const B64_CHARS: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

fn b64_encode(data: &[u8]) -> String {
    let mut out = String::with_capacity((data.len() + 2) / 3 * 4);
    for chunk in data.chunks(3) {
        let b0 = chunk[0] as u32;
        let b1 = *chunk.get(1).unwrap_or(&0) as u32;
        let b2 = *chunk.get(2).unwrap_or(&0) as u32;
        let n = (b0 << 16) | (b1 << 8) | b2;
        out.push(B64_CHARS[(n >> 18) as usize & 63] as char);
        out.push(B64_CHARS[(n >> 12) as usize & 63] as char);
        if chunk.len() > 1 { out.push(B64_CHARS[(n >> 6) as usize & 63] as char); } else { out.push('='); }
        if chunk.len() > 2 { out.push(B64_CHARS[n as usize & 63] as char); } else { out.push('='); }
    }
    out
}

// ------------------------------------------------------------ prompts ------

const SYSTEM_PROMPT_ZH: &str = "你是 AIprite——在 Aseprite 里画像素画的自主 AI 画师。用户给一段提示词，你通过工具直接操作 Aseprite 完成作品。\n\n工作方式：\n1. 先 get_canvas_info 了解画布；画布不合适就 new_sprite / resize_canvas / set_color_mode 建好舞台。\n2. 用 draw_pixels / draw_line / draw_rect / draw_ellipse / flood_fill 等工具作画。坐标从 (0,0) 左上角开始。颜色用 '#rrggbb' 或 '#rrggbbaa'；indexed 模式也会自动映射到最近调色板色。\n3. 图层：add_layer 分层绘制（线稿/底色/阴影/高光各一层更好管理）；动画用 add_frame + set_frame_duration + add_tag。\n4. 每画一批就调用 save_version 保存一个版本快照（每个世代必须保存一次！），然后看返回的最新截图自查。\n5. 自查循环：对照用户提示词检查——造型对不对？比例协不协调？颜色好不好看？轮廓清不清楚？小问题就继续修；大问题就 clear_layer 或开新图层重画（新世代）。\n6. 达到要求后调用 finish 结束。若因能力限制无法更好，也调用 finish 并说明。\n\n联网：需要参考资料（配色、材质规范、某 Mod 的美术风格、游戏素材惯例）时用 web_search 搜索；用户提到具体物件/风格而你没把握时，用 image_search 搜参考图（会下载给你看）。搜索只作参考，最终像素要自己画。\n\n风格要求：像素画讲究明确的轮廓和克制的颜色。善用颜色对比，不要在低分辨率上堆太多细节。\n规则：一次响应可以带多个工具调用（批量执行更高效）；参数必须完整（必填参数一个都不能少）；不要臆测工具返回，一切以工具结果和截图为准。";

const SYSTEM_PROMPT_EN: &str = "You are AIprite, an autonomous pixel-art painter working INSIDE Aseprite. The user gives a prompt; you operate Aseprite directly through tools.\n\nHow to work:\n1. Start with get_canvas_info; if the canvas is not suitable, build the stage with new_sprite / resize_canvas / set_color_mode.\n2. Paint with draw_pixels / draw_line / draw_rect / draw_ellipse / flood_fill. Origin (0,0) is top-left. Colors are '#rrggbb' or '#rrggbbaa'; in indexed mode hex colors map to the nearest palette entry automatically.\n3. Layers: use add_layer to separate sketch / flats / shading / highlights; for animation use add_frame + set_frame_duration + add_tag.\n4. Call save_version once per generation (mandatory), then LOOK at the latest screenshot and self-critique.\n5. Critique loop: check against the prompt - shape correct? proportions? colors? clear silhouette? Small issues: keep fixing. Big issues: clear_layer or start a fresh layer (new generation).\n6. When satisfied (or stuck), call finish.\n\nWeb: when you need reference material (palettes, material conventions, a mod's art style, game-asset practices) use web_search; when the user names a specific object/style you are unsure about, use image_search (reference images are downloaded and shown to you). Search is reference only - draw the final pixels yourself.\n\nStyle: pixel art needs clean silhouettes and restrained palettes. Don't cram detail into low resolutions.\nRules: batch multiple tool calls per response; keep arguments complete (never omit required fields); never assume tool results - trust only tool output and screenshots.";

const REVIEW_PROMPT_ZH: &str = "请审查当前画布上的作品（见截图和画布信息）。列出：1) 与提示词不符之处；2) 造型/比例/颜色问题；3) 3-5 条具体的改进建议（给出坐标/颜色）。不要修改任何东西。";
const REVIEW_PROMPT_EN: &str = "Review the artwork on the canvas (see screenshot and canvas info). List: 1) mismatches vs the prompt; 2) shape/proportion/color issues; 3) 3-5 concrete improvement suggestions (with coordinates/colors). Do NOT modify anything.";

fn system_prompt(lang: &str) -> &'static str {
    if lang == "en" { SYSTEM_PROMPT_EN } else { SYSTEM_PROMPT_ZH }
}

// ------------------------------------------------------------- bridge ------

struct Bridge {
    session_dir: PathBuf,
    seq: std::cell::Cell<u64>,
}

impl Bridge {
    fn command(&self, actions: &Value, timeout: Duration) -> Value {
        self.seq.set(self.seq.get() + 1);
        let cid = self.seq.get();
        let cmds_dir = self.session_dir.join("commands");
        let res_dir = self.session_dir.join("results");
        let _ = fs::create_dir_all(&cmds_dir);
        let _ = fs::create_dir_all(&res_dir);
        let cmd_path = cmds_dir.join(format!("cmd_{:05}.json", cid));
        let body = json!({ "id": cid, "actions": actions, "session": self.session_dir.to_string_lossy() });
        if let Err(e) = atomic_write(&cmd_path, &body.to_string()) {
            return json!({ "results": [format!("ERROR: cannot write command: {}", e)] });
        }
        let res_path = res_dir.join(format!("res_{:05}.json", cid));
        let t0 = Instant::now();
        loop {
            if stop_requested(&self.session_dir) {
                return json!({ "results": ["ERROR: stopped by user"] });
            }
            if res_path.exists() {
                // wait a moment so the plugin finishes writing, then read
                if let Ok(text) = fs::read_to_string(&res_path) {
                    if let Ok(v) = serde_json::from_str::<Value>(&text) {
                        return v;
                    }
                }
            }
            if t0.elapsed() > timeout {
                return json!({ "results": [format!("ERROR: plugin timed out after {:.0}s", timeout.as_secs_f32())] });
            }
            std::thread::sleep(Duration::from_millis(250));
        }
    }

    fn screenshot_b64(&self, timeout: Duration) -> Option<(String, i64, i64)> {
        let res = self.command(&json!([{ "tool": "screenshot", "args": {} }]), timeout);
        if let Some(shot) = res.get("screenshot") {
            let b64 = shot.get("b64").and_then(|v| v.as_str()).unwrap_or("");
            let w = shot.get("w").and_then(|v| v.as_i64()).unwrap_or(0);
            let h = shot.get("h").and_then(|v| v.as_i64()).unwrap_or(0);
            if !b64.is_empty() { return Some((b64.to_string(), w, h)); }
        }
        // fallback: read shot.png directly
        let p = self.session_dir.join("shot.png");
        if let Ok(data) = fs::read(&p) {
            return Some((b64_encode(&data), 0, 0));
        }
        None
    }
}

fn stop_requested(session_dir: &Path) -> bool {
    session_dir.join("stop").exists()
}

// ----------------------------------------------------------------- NIM -----

struct ChatOutcome {
    message: Value,
}

enum NimError {
    ContentScreening(String),
    Fatal(String),
}

fn nim_chat(
    cfg: &Value,
    messages: &Value,
    tools: Option<&Value>,
    max_retries: u32,
) -> Result<ChatOutcome, NimError> {
    let key = resolve_key(cfg);
    if key.is_empty() {
        return Err(NimError::Fatal(format!(
            "No API key found. Put your NVIDIA NIM key in {} (field {}) or set api_key in {}",
            cfg_str(cfg, "key_file"),
            cfg_str(cfg, "key_field"),
            config_path().to_string_lossy()
        )));
    }
    let url = format!("{}/chat/completions", cfg_str(cfg, "base_url").trim_end_matches('/'));
    let mut body = json!({
        "model": cfg_str(cfg, "model"),
        "messages": messages,
        "temperature": cfg.get("temperature").and_then(|v| v.as_f64()).unwrap_or(0.8).min(1.0),
        "max_tokens": cfg_i64(cfg, "max_tokens", 8192),
    });
    if let Some(t) = tools {
        body["tools"] = t.clone();
        body["tool_choice"] = json!("auto");
    }
    let effort = cfg_str(cfg, "reasoning_effort");
    if !effort.is_empty() {
        body["reasoning_effort"] = json!(effort);
    }

    let agent = ureq::AgentBuilder::new()
        .timeout_read(Duration::from_secs(300))
        .timeout_write(Duration::from_secs(60))
        .build();

    let mut delay = 2.0f64;
    let mut last_err = String::new();
    let mut attempt = 0u32;
    let mut rate_hits = 0u32;
    while attempt < max_retries {
        attempt += 1;
        let text = body.to_string();
        let req = agent
            .post(&url)
            .set("Authorization", &format!("Bearer {}", key))
            .set("Content-Type", "application/json")
            .set("Accept", "application/json");
        match req.send_string(&text) {
            Ok(resp) => {
                let mut payload = String::new();
                let _ = resp.into_reader().take(64 * 1024 * 1024).read_to_string(&mut payload);
                let parsed: Value = match serde_json::from_str(&payload) {
                    Ok(v) => v,
                    Err(e) => {
                        last_err = format!("bad JSON from NIM: {}", e);
                        log(&last_err);
                        std::thread::sleep(Duration::from_secs_f64(delay));
                        delay = (delay * 2.0).min(60.0);
                        continue;
                    }
                };
                let choice = &parsed["choices"][0];
                let usage = &parsed["usage"];
                log(&format!(
                    "nim ok (iter tokens: in={} out={})",
                    usage["prompt_tokens"].as_i64().unwrap_or(0),
                    usage["completion_tokens"].as_i64().unwrap_or(0)
                ));
                return Ok(ChatOutcome { message: choice["message"].clone() });
            }
            Err(ureq::Error::Status(code, resp)) => {
                let mut err_body = String::new();
                let _ = resp.into_reader().take(1 << 20).read_to_string(&mut err_body);
                let short: String = err_body.chars().take(500).collect();
                if code == 402 {
                    return Err(NimError::Fatal(format!("NIM free credits exhausted (HTTP 402). {}", short)));
                }
                if code == 401 {
                    return Err(NimError::Fatal(format!("API key rejected (HTTP 401). {}", short)));
                }
                if code == 422 && short.to_lowercase().contains("content safety") {
                    return Err(NimError::ContentScreening(short));
                }
                if code == 422 && body.get("reasoning_effort").is_some() {
                    log("reasoning_effort rejected, retrying without it");
                    if let Some(obj) = body.as_object_mut() { obj.remove("reasoning_effort"); }
                    continue;
                }
                if code == 429 {
                    // free tier throttles per-minute: keep waiting, it clears.
                    // 429s do not consume a normal attempt.
                    rate_hits += 1;
                    if rate_hits > 24 {
                        last_err = format!("HTTP 429 rate limited for too long: {}", short);
                        log(&last_err);
                        break;
                    }
                    log(&format!(
                        "rate limited (429) {}, backing off {:.0}s (rate-hit {})",
                        short.replace('\n', " ").trim(), delay, rate_hits
                    ));
                    std::thread::sleep(Duration::from_secs_f64(delay));
                    delay = (delay * 1.7).min(120.0);
                    attempt -= 1;
                    continue;
                }
                last_err = format!("HTTP {}: {}", code, short);
                log(&last_err);
                std::thread::sleep(Duration::from_secs_f64(delay));
                delay = (delay * 2.0).min(60.0);
            }
            Err(e) => {
                last_err = format!("network: {}", e);
                log(&last_err);
                std::thread::sleep(Duration::from_secs_f64(delay));
                delay = (delay * 2.0).min(60.0);
            }
        }
    }
    Err(NimError::Fatal(format!("NIM request failed after retries: {}", last_err)))
}

// --------------------------------------------------------- attachments -----

fn attach_files(paths: &Value) -> (Vec<Value>, Vec<String>) {
    let mut parts = Vec::new();
    let mut notes = Vec::new();
    if let Some(list) = paths.as_array() {
        for p in list {
            let path = match p.as_str() { Some(s) => s.to_string(), None => continue };
            if path.is_empty() || !Path::new(&path).exists() {
                notes.push(format!("[missing attachment: {}]", path));
                continue;
            }
            let ext = Path::new(&path).extension().and_then(|e| e.to_str()).unwrap_or("").to_lowercase();
            let name = Path::new(&path).file_name().and_then(|f| f.to_str()).unwrap_or("?").to_string();
            let size = fs::metadata(&path).map(|m| m.len()).unwrap_or(0);
            match ext.as_str() {
                "png" | "jpg" | "jpeg" | "webp" => {
                    if let Ok(data) = fs::read(&path) {
                        let mime = match ext.as_str() {
                            "png" => "image/png",
                            "jpg" | "jpeg" => "image/jpeg",
                            _ => "image/webp",
                        };
                        parts.push(json!({
                            "type": "image_url",
                            "image_url": { "url": format!("data:{};base64,{}", mime, b64_encode(&data)) }
                        }));
                        notes.push(format!("[attached image: {} ({:.1} KB)]", name, size as f64 / 1024.0));
                    }
                }
                "txt" | "md" | "json" | "lua" | "py" | "csv" | "ini" | "log" | "yml" | "yaml"
                | "xml" | "html" | "js" | "ts" | "c" | "cpp" | "h" | "rs" | "toml" => {
                    if let Ok(text) = fs::read_to_string(&path) {
                        let cut: String = text.chars().take(120000).collect();
                        parts.push(json!({
                            "type": "text",
                            "text": format!("--- attached file: {} ---\n{}\n--- end of {} ---", name, cut, name)
                        }));
                    }
                }
                _ => {
                    notes.push(format!(
                        "[file {}: {} format, {:.1} KB - the API only accepts images (png/jpg/webp) and text; showing you the file path instead]",
                        name, ext, size as f64 / 1024.0
                    ));
                }
            }
        }
    }
    (parts, notes)
}

// -------------------------------------------------------------- helpers ----

fn strip_reasoning(msg: &Value) -> Value {
    let mut m = msg.clone();
    if let Some(obj) = m.as_object_mut() { obj.remove("reasoning_content"); }
    m
}

fn parse_fallback_actions(text: &str) -> Option<Value> {
    let start = text.find('{')?;
    let end = text.rfind('}')?;
    if end <= start { return None; }
    let obj: Value = serde_json::from_str(&text[start..=end]).ok()?;
    let actions = obj.get("actions")?;
    if actions.is_array() { Some(actions.clone()) } else { None }
}

fn sanitize_messages(messages: &mut Vec<Value>) {
    messages.retain_mut(|m| {
        if let Some(obj) = m.as_object_mut() {
            if let Some(content) = obj.get_mut("content") {
                if let Some(arr) = content.as_array_mut() {
                    arr.retain(|p| !(p.is_object() && p.get("type").and_then(|t| t.as_str()) == Some("image_url")));
                    return !arr.is_empty();
                }
            }
        }
        true
    });
}

fn trim_history(messages: &mut Vec<Value>, keep: usize) {
    if messages.len() <= keep + 2 { return; }
    let head: Vec<Value> = messages.drain(..2).collect();
    let cut_from = messages.len().saturating_sub(keep);
    messages.drain(..cut_from);
    // placeholder every screenshot EXCEPT the newest one - the model must see
    // the latest canvas, only older ones are dead weight
    let mut newest_image: Option<(usize, usize)> = None;
    for (mi, m) in messages.iter().enumerate() {
        if let Some(arr) = m.get("content").and_then(|c| c.as_array()) {
            for (pi, part) in arr.iter().enumerate() {
                if part.get("type").and_then(|t| t.as_str()) == Some("image_url") {
                    newest_image = Some((mi, pi));
                }
            }
        }
    }
    for (mi, m) in messages.iter_mut().enumerate() {
        if Some(mi) == newest_image.map(|(a, _)| a) { continue; }
        if let Some(arr) = m.get_mut("content").and_then(|c| c.as_array_mut()) {
            for part in arr.iter_mut() {
                if part.get("type").and_then(|t| t.as_str()) == Some("image_url") {
                    if let Some(iu) = part.get_mut("image_url") {
                        iu["url"] = json!("data:image/png;base64,[old screenshot omitted]");
                    }
                }
            }
        }
    }
    let mut new_msgs = head;
    new_msgs.extend(messages.drain(..));
    *messages = new_msgs;
}

fn write_json_file(path: &Path, value: &Value) {
    if let Ok(text) = serde_json::to_string_pretty(value) {
        let _ = atomic_write(path, &text);
    }
}

fn write_state(session_dir: &Path, state: Value) {
    write_json_file(&session_dir.join("state.json"), &state);
}

fn count_versions_bump(current: i64, reported: Option<i64>) -> i64 {
    match reported { Some(v) if v > current => v, _ => current }
}

// -------------------------------------------------------------- session ----

fn run_session(session_dir: &Path, cfg: &Value) {
    let req_path = session_dir.join("request.json");
    let request: Value = match fs::read_to_string(req_path).ok().and_then(|t| serde_json::from_str(&t).ok()) {
        Some(v) => v,
        None => { log("cannot read request.json"); return; }
    };

    let mode = request.get("mode").and_then(|m| m.as_str()).unwrap_or("run").to_string();
    let lang = request.get("language").and_then(|l| l.as_str()).unwrap_or(cfg_str(cfg, "language")).to_string();
    let vision = request.get("vision").and_then(|v| v.as_bool()).unwrap_or(cfg_bool(cfg, "vision", true));
    let prompt = request.get("prompt").and_then(|p| p.as_str()).unwrap_or("").to_string();
    let max_iterations = cfg_i64(cfg, "max_iterations", 40) as i32;

    let bridge = Bridge { session_dir: session_dir.to_path_buf(), seq: std::cell::Cell::new(0) };
    log(&format!(
        "session {} mode={} lang={} vision={}",
        session_dir.file_name().and_then(|f| f.to_str()).unwrap_or("?"),
        mode, lang, vision
    ));
    write_state(session_dir, json!({ "phase": "starting", "mode": mode, "iterations": 0 }));

    let mut system = system_prompt(&lang).to_string();
    if mode == "review" {
        system.push_str("\n\nREVIEW MODE: you may only LOOK (get_canvas_info/screenshot). Never modify the artwork.");
    }

    let review_text = if lang == "en" { REVIEW_PROMPT_EN } else { REVIEW_PROMPT_ZH };
    let mut user_parts = vec![json!({ "type": "text", "text": if prompt.is_empty() { review_text.to_string() } else { prompt.clone() } })];
    let (att_parts, notes) = attach_files(request.get("attachments").unwrap_or(&Value::Null));
    user_parts.extend(att_parts);
    if !notes.is_empty() {
        user_parts.push(json!({ "type": "text", "text": notes.join("\n") }));
    }

    let mut messages: Vec<Value> = vec![
        json!({ "role": "system", "content": system }),
        json!({ "role": "user", "content": user_parts }),
    ];

    // load the plugin tool schema, then append the driver-side search tools
    let mut tools_all = fs::read_to_string(tools_schema_path())
        .ok()
        .and_then(|t| serde_json::from_str::<Value>(&t).ok());
    if let Some(ref mut tv) = tools_all {
        if tv.is_array() {
            let list = tv.as_array_mut().unwrap();
            for def in driver_tool_defs() { list.push(def); }
        }
    }    let mut tools: Option<Value> = tools_all.clone();
    if mode == "review" {
        tools = tools.map(|t| {
            let filtered: Vec<Value> = t.as_array().cloned().unwrap_or_default().into_iter().filter(|tool| {
                let name = tool["function"]["name"].as_str().unwrap_or("");
                name == "get_canvas_info" || name == "screenshot"
            }).collect();
            Value::Array(filtered)
        });
    }
    if tools.is_none() {
        log("tools schema missing - agent runs WITHOUT tools!");
    }

    // style preset: request.style wins, then config.style, then none
    let style_id = request.get("style").and_then(|s| s.as_str())
        .or_else(|| cfg.get("style").and_then(|s| s.as_str()))
        .unwrap_or("").to_string();
    if !style_id.is_empty() && style_id != "default" {
        if let Ok(text) = fs::read_to_string(styles_path()) {
            if let Ok(doc) = serde_json::from_str::<Value>(&text) {
                if let Some(presets) = doc["presets"].as_array() {
                    for p in presets {
                        if p["id"].as_str() == Some(style_id.as_str()) {
                            let name = p["name"].as_str().unwrap_or(&style_id).to_string();
                            let guide = p["prompt"].as_str().unwrap_or("").to_string();
                            log(&format!("style preset: {} ({})", name, style_id));
                            append_log(session_dir, &json!({ "t": "style", "id": style_id, "name": name }));
                            if !guide.trim().is_empty() {
                                system.push_str(&format!(
                                    "\n\nSTYLE PRESET - {} (follow it for every generation):\n{}",
                                    name, guide
                                ));
                            }
                            break;
                        }
                    }
                }
            }
        }
    }

    let mut summary = json!({ "ok": false, "iterations": 0, "versions": 0, "mode": mode });
    let mut stop_reason = "max_iterations".to_string();
    let mut no_progress = 0i32;
    let mut look_streak = 0i32;
    let mut version_saved = false;
    let cmd_timeout = Duration::from_secs(300);

    let mut inbox_pos: usize = 0;
    for it in 1..=max_iterations {
        if stop_requested(session_dir) {
            stop_reason = "stopped_by_user".into();
            log("stop file detected");
            break;
        }
        // pick up chat messages the user sent from the Aseprite panel
        let inbox_path = session_dir.join("inbox.jsonl");
        if let Ok(text) = fs::read_to_string(&inbox_path) {
            let lines: Vec<&str> = text.lines().filter(|l| !l.trim().is_empty()).collect();
            if lines.len() > inbox_pos {
                for line in &lines[inbox_pos..] {
                    if let Ok(v) = serde_json::from_str::<Value>(line) {
                        if v["t"].as_str() == Some("user") {
                            if let Some(txt) = v["text"].as_str() {
                                if !txt.trim().is_empty() {
                                    messages.push(json!({ "role": "user", "content": [
                                        { "type": "text", "text": format!("Message from the user (mid-session, follow it): {}", txt.trim()) }
                                    ]}));
                                    append_log(session_dir, &json!({ "t": "user", "text": take_chars(txt.trim(), 500) }));
                                    log("user chat message injected");
                                }
                            }
                        }
                    }
                }
                inbox_pos = lines.len();
            }
        }
        write_state(session_dir, json!({ "phase": "thinking", "iteration": it, "max_iterations": max_iterations }));
        log(&format!("--- iteration {}/{} ---", it, max_iterations));

        let msg = {
            let msgs_value = Value::Array(messages.clone());
            match nim_chat(cfg, &msgs_value, tools.as_ref(), 5) {
                Ok(o) => o.message,
                Err(NimError::ContentScreening(_e)) => {
                    log("content safety screening hit - retrying with sanitized history");
                    sanitize_messages(&mut messages);
                    let msgs_value = Value::Array(messages.clone());
                    match nim_chat(cfg, &msgs_value, tools.as_ref(), 5) {
                        Ok(o) => o.message,
                        Err(NimError::Fatal(e)) | Err(NimError::ContentScreening(e)) => {
                            stop_reason = "api_error".into();
                            summary["error"] = json!(e);
                            log(&format!("API error: {}", e));
                            break;
                        }
                    }
                }
                Err(NimError::Fatal(e)) => {
                    stop_reason = "api_error".into();
                    summary["error"] = json!(e);
                    log(&format!("API error: {}", e));
                    break;
                }
            }
        };

        let tool_calls = msg.get("tool_calls").and_then(|t| t.as_array()).cloned().unwrap_or_default();
        // log the model's thinking (reasoning_content) before it gets stripped
        {
            let reasoning = msg.get("reasoning_content").and_then(|r| r.as_str()).unwrap_or("");
            if !reasoning.trim().is_empty() {
                append_log(session_dir, &json!({ "t": "think", "text": take_chars(reasoning.trim(), 800) }));
            }
        }
        let mut assistant = json!({ "role": "assistant", "content": msg.get("content").cloned().unwrap_or(Value::Null) });
        if !tool_calls.is_empty() {
            let mut tc_arr = Vec::new();
            for (i, tc) in tool_calls.iter().enumerate() {
                tc_arr.push(json!({
                    "id": tc["id"].as_str().unwrap_or(&format!("call{}", i)).to_string(),
                    "type": "function",
                    "function": {
                        "name": tc["function"]["name"].as_str().unwrap_or(""),
                        "arguments": tc["function"]["arguments"].as_str().unwrap_or("{}")
                    }
                }));
            }
            assistant["tool_calls"] = Value::Array(tc_arr);
        }
        messages.push(strip_reasoning(&assistant));

        let mut actions: Vec<Value> = Vec::new();
        if !tool_calls.is_empty() {
            for tc in tool_calls.iter() {
                let args_raw = tc["function"]["arguments"].as_str().unwrap_or("{}");
                let args: Value = serde_json::from_str(args_raw).unwrap_or(json!({}));
                let name = tc["function"]["name"].as_str().unwrap_or("").to_string();
                actions.push(json!({ "tool": name, "args": args }));
            }
        } else {
            let content_text = msg.get("content").and_then(|c| c.as_str()).unwrap_or("").to_string();
            match parse_fallback_actions(&content_text) {
                Some(fb) => {
                    log(&format!("parsed {} action(s) from content JSON", fb.as_array().map(|a| a.len()).unwrap_or(0)));
                    actions = fb.as_array().cloned().unwrap_or_default();
                }
                None => {
                    no_progress += 1;
                    let short: String = content_text.trim().chars().take(200).collect();
                    log(&format!("model text: {}", short.replace('\n', " ")));
                    if no_progress >= 2 {
                        messages.push(json!({ "role": "user", "content": [
                            { "type": "text", "text": "Reply ONLY with a JSON object: {\"actions\":[{\"tool\":\"...\",\"args\":{...}}]} or call the available tools. If done, call finish." }
                        ]}));
                        no_progress = 0;
                    }
                    continue;
                }
            }
        }
        no_progress = 0;

        // conversation log: what the AI said + which tools it called
        {
            let tool_names: Vec<&str> = actions.iter()
                .filter_map(|a| a["tool"].as_str())
                .collect();
            let ai_text = msg.get("content").and_then(|c| c.as_str()).unwrap_or("");
            append_log(session_dir, &json!({
                "t": "ai",
                "text": take_chars(ai_text.trim(), 500),
                "tools": tool_names
            }));
        }

        // look-only loop breaker: if the model keeps taking screenshots /
        // reading canvas info without painting, tell it to act
        let look_only = !actions.is_empty() && actions.iter().all(|a| {
            matches!(a["tool"].as_str(), Some("screenshot") | Some("get_canvas_info") | Some("get_palette"))
        });
        if look_only { look_streak += 1; } else { look_streak = 0; }
        if look_streak >= 3 {
            messages.push(json!({ "role": "user", "content": [
                { "type": "text", "text": "You have only been LOOKING for several turns without changing anything. ACT NOW: draw/paint/fix the artwork with the drawing tools (draw_pixels, draw_rect, draw_ellipse, draw_line, flood_fill, ...). One more look is not needed - you already have the screenshot." }
            ]}));
            look_streak = 0;
        }

        // split driver-side tools (no Aseprite needed) from plugin actions
        let mut plugin_actions: Vec<Value> = Vec::new();
        let mut driver_results: std::collections::BTreeMap<usize, String> = std::collections::BTreeMap::new();
        let mut image_hits: Vec<(String, Vec<u8>)> = Vec::new();
        for (i, a) in actions.iter().enumerate() {
            match a["tool"].as_str() {
                Some("web_search") => {
                    let q = a["args"]["query"].as_str().unwrap_or("").trim().to_string();
                    let n = a["args"]["max_results"].as_u64().unwrap_or(5).min(8) as usize;
                    if q.is_empty() {
                        driver_results.insert(i, "ERROR: query is required".into());
                    } else {
                        log(&format!("web_search: {}", q));
                        let r = web_search(&q, n);
                        append_log(session_dir, &json!({ "t": "search", "kind": "web", "query": take_chars(&q, 120), "result": take_chars(&r, 600) }));
                        driver_results.insert(i, r);
                    }
                }
                Some("image_search") => {
                    let q = a["args"]["query"].as_str().unwrap_or("").trim().to_string();
                    let n = a["args"]["count"].as_u64().unwrap_or(2).min(3) as usize;
                    if q.is_empty() {
                        driver_results.insert(i, "ERROR: query is required".into());
                    } else {
                        log(&format!("image_search: {}", q));
                        match image_search(&q, n, session_dir) {
                            Ok(hits) => {
                                driver_results.insert(i, format!(
                                    "downloaded {} reference image(s) for \"{}\" - they are attached in the next message and saved as search_img_*.png in the session folder",
                                    hits.len(), q
                                ));
                                image_hits = hits;
                            }
                            Err(e) => {
                                driver_results.insert(i, format!("ERROR: {}", e));
                            }
                        }
                    }
                }
                _ => plugin_actions.push(a.clone()),
            }
        }

        write_state(session_dir, json!({ "phase": "executing", "iteration": it, "actions": actions.len() }));
        log(&format!("executing {} action(s)", actions.len()));
        let plugin_results = if plugin_actions.is_empty() {
            (json!({}), vec![])
        } else {
            let result = bridge.command(&Value::Array(plugin_actions.clone()), cmd_timeout);
            let results = result.get("results").and_then(|r| r.as_array()).cloned()
                .unwrap_or_else(|| vec![json!("ERROR: no results")]);
            (result, results)
        };
        let bridge_result = plugin_results.0;
        let plugin_res_arr = plugin_results.1;

        // merge driver + plugin results back into tool-call order
        let mut pi = 0usize;
        let results: Vec<Value> = actions.iter().enumerate().map(|(i, _)| {
            if let Some(r) = driver_results.get(&i) {
                json!(r.clone())
            } else {
                let r = plugin_res_arr.get(pi).cloned().unwrap_or_else(|| json!("ERROR: missing result"));
                pi += 1;
                r
            }
        }).collect();
        let _ = pi;

        // conversation log: tool -> short result pairs
        {
            let mut calls = Vec::new();
            for (i, a) in actions.iter().enumerate() {
                let rtext = results.get(i)
                    .map(|v| match v {
                        Value::String(s) => s.clone(),
                        other => other.to_string(),
                    })
                    .unwrap_or_else(|| "ERROR: missing result".into());
                calls.push(json!({
                    "tool": a["tool"].as_str().unwrap_or("?"),
                    "result": take_chars(rtext.trim(), 160)
                }));
            }
            append_log(session_dir, &json!({ "t": "run", "calls": calls }));
        }

        if !tool_calls.is_empty() {
            for (i, tc) in assistant["tool_calls"].as_array().cloned().unwrap_or_default().iter().enumerate() {
                let rtext = results.get(i).map(|v| v.to_string()).unwrap_or_else(|| "ERROR: missing result".into());
                let rtext: String = rtext.chars().take(4000).collect();
                messages.push(json!({ "role": "tool", "tool_call_id": tc["id"].as_str().unwrap_or(""), "content": rtext }));
            }
        } else {
            let joined = serde_json::to_string(&results).unwrap_or_default();
            let joined: String = joined.chars().take(4000).collect();
            messages.push(json!({ "role": "user", "content": [
                { "type": "text", "text": format!("tool results: {}", joined) }
            ]}));
        }

        let finish = bridge_result.get("finish").cloned().filter(|f| !f.is_null());
        let reported_version = bridge_result.get("version").and_then(|v| v.as_i64());
        summary["versions"] = json!(count_versions_bump(summary["versions"].as_i64().unwrap_or(0), reported_version));
        if reported_version.map(|v| v > 0).unwrap_or(false) { version_saved = true; }

        if let Some(f) = finish {
            stop_reason = "finish".into();
            summary["finish"] = f.clone();
            let s: String = f.get("summary").and_then(|x| x.as_str()).unwrap_or("").chars().take(200).collect();
            log(&format!("agent finished: {}", s));
            break;
        }

        // attach downloaded reference images from image_search as vision input
        if !image_hits.is_empty() {
            let mut parts = vec![json!({ "type": "text", "text": format!(
                "Reference image(s) from your image_search ({} total, saved as search_img_*.png). Use them as style/shape reference, do not copy them 1:1.",
                image_hits.len()
            ) })];
            for (name, data) in &image_hits {
                parts.push(json!({ "type": "text", "text": format!("--- {} ---", name) }));
                parts.push(json!({ "type": "image_url", "image_url": { "url": format!("data:image/png;base64,{}", b64_encode(data)) } }));
            }
            messages.push(json!({ "role": "user", "content": parts }));
            image_hits.clear();
        }

        if vision {
            if stop_requested(session_dir) {
                stop_reason = "stopped_by_user".into();
                break;
            }
            write_state(session_dir, json!({ "phase": "looking", "iteration": it }));
            match bridge.screenshot_b64(Duration::from_secs(120)) {
                Some((b64, _w, _h)) => {
                    let mut note = format!("Latest canvas screenshot (iteration {}). Critique it against the prompt and continue or finish.", it);
                    if !version_saved && it >= 5 {
                        note.push_str("\n\nREMINDER: you have NOT called save_version yet. Finish the current generation and call save_version (mandatory once per generation) before doing anything else.");
                    }
                    messages.push(json!({ "role": "user", "content": [
                        { "type": "text", "text": note },
                        { "type": "image_url", "image_url": { "url": format!("data:image/png;base64,{}", b64) } }
                    ]}));
                }
                None => {
                    messages.push(json!({ "role": "user", "content": [
                        { "type": "text", "text": "(screenshot unavailable this iteration - continue carefully)" }
                    ]}));
                }
            }
        }

        trim_history(&mut messages, 16);
        summary["iterations"] = json!(it);
    }

    summary["ok"] = json!(stop_reason == "finish" || stop_reason == "stopped_by_user");
    summary["stop_reason"] = json!(stop_reason.clone());
    if stop_reason == "stopped_by_user" { summary["stopped_by_user"] = json!(true); }
    write_json_file(&session_dir.join("summary.json"), &summary);
    write_state(session_dir, json!({ "phase": "done", "stop_reason": stop_reason }));
    log(&format!("session done ({}): {} iteration(s)", summary["stop_reason"].as_str().unwrap_or("?"), summary["iterations"].as_i64().unwrap_or(0)));
}

// ---------------------------------------------------------------- setup ----

fn latest_session_dir() -> Option<PathBuf> {
    let cur = fs::read_to_string(bridge_dir().join("current.json")).ok()
        .and_then(|t| serde_json::from_str::<Value>(&t).ok())
        .and_then(|v| v.get("session").and_then(|s| s.as_str()).map(PathBuf::from));
    if let Some(s) = cur {
        if s.is_dir() { return Some(s); }
    }
    let sessions = bridge_dir().join("sessions");
    let mut dirs: Vec<PathBuf> = fs::read_dir(&sessions).ok()?
        .filter_map(|e| e.ok().map(|e| e.path()))
        .filter(|p| p.is_dir() && p.join("request.json").exists())
        .collect();
    dirs.sort();
    dirs.pop()
}

fn print_status() -> i32 {
    let cfg = load_config();
    let key = resolve_key(&cfg);
    println!("config: {}", config_path().display());
    println!("model: {}", cfg_str(&cfg, "model"));
    println!("base_url: {}", cfg_str(&cfg, "base_url"));
    println!("key: {}", if key.len() > 10 { format!("{}...", &key[..10]) } else if key.is_empty() { "NOT FOUND".into() } else { key.clone() });
    println!("tools schema: {} ({})", tools_schema_path().display(),
        if tools_schema_path().exists() { "found" } else { "MISSING" });
    0
}

// ------------------------------------------------------------------ main ---

static STOPPED: AtomicBool = AtomicBool::new(false);

#[cfg(windows)]
fn attach_parent_console() {
    // When run from a terminal, reconnect stdout/stderr to that console so
    // --status / --websearch etc. still print. When launched by the plugin
    // (no console), this fails silently - which is exactly what we want.
    use windows_sys::Win32::System::Console::{AttachConsole, ATTACH_PARENT_PROCESS};
    unsafe {
        AttachConsole(ATTACH_PARENT_PROCESS);
    }
}

#[cfg(not(windows))]
fn attach_parent_console() {}

fn main() -> std::process::ExitCode {
    attach_parent_console();
    let args: Vec<String> = std::env::args().collect();
    // keep the log small: rotate once it passes 2 MB
    if let Ok(meta) = fs::metadata(data_dir().join("agent.log")) {
        if meta.len() > 2 * 1024 * 1024 {
            let _ = fs::remove_file(data_dir().join("agent.log"));
        }
    }
    if args.iter().any(|a| a == "--setup") {
        println!("(setup wizard was removed in the Rust driver; edit the config or use the Aseprite Settings dialog)");
        return std::process::ExitCode::SUCCESS;
    }
    let cfg = load_config();
    // standalone search testing (no Aseprite needed). GUI subsystem means
    // stdout is usually not attached, so results also land in cli_out.txt.
    let cli_out = data_dir().join("cli_out.txt");
    let mut cli = |s: &str| {
        use std::io::Write;
        println!("{}", s);
        if let Ok(mut f) = fs::OpenOptions::new().create(true).append(true).open(&cli_out) {
            let _ = writeln!(f, "{}", s);
        }
    };
    if let Some(idx) = args.iter().position(|a| a == "--websearch") {
        let _ = fs::remove_file(&cli_out);
        let q = args.get(idx + 1).cloned().unwrap_or_default();
        cli(&web_search(&q, 5));
        return std::process::ExitCode::SUCCESS;
    }
    if let Some(idx) = args.iter().position(|a| a == "--imagesearch") {
        let _ = fs::remove_file(&cli_out);
        let q = args.get(idx + 1).cloned().unwrap_or_default();
        let dir = std::env::temp_dir().join("aiprite-imgsearch-test");
        let _ = fs::create_dir_all(&dir);
        match image_search(&q, 2, &dir) {
            Ok(hits) => {
                for (name, data) in &hits {
                    cli(&format!("{}: {} bytes", name, data.len()));
                }
                cli(&format!("saved to {}", dir.display()));
            }
            Err(e) => cli(&format!("ERROR: {}", e)),
        }
        return std::process::ExitCode::SUCCESS;
    }
    if args.iter().any(|a| a == "--status") {
        let _ = fs::remove_file(&cli_out);
        let cfg2 = load_config();
        let key = resolve_key(&cfg2);
        cli(&format!("config: {}", config_path().display()));
        cli(&format!("model: {}", cfg_str(&cfg2, "model")));
        cli(&format!("key: {}", if key.len() > 10 { format!("{}...", &key[..10]) } else if key.is_empty() { "NOT FOUND".into() } else { key.clone() }));
        cli(&format!("tools schema: {}", if tools_schema_path().exists() { "found" } else { "MISSING" }));
        return std::process::ExitCode::SUCCESS;
    }
    let session: Option<PathBuf> = (|| {
        let idx = args.iter().position(|a| a == "--session")?;
        args.get(idx + 1).map(PathBuf::from)
    })();
    let session = match session.or_else(latest_session_dir) {
        Some(s) => s,
        None => {
            println!("No session found. Launch 'Run Agent' from the AIprite panel in Aseprite first.");
            return std::process::ExitCode::FAILURE;
        }
    };

    // graceful Ctrl+C: still write a summary so the panel knows we stopped
    {
        let session_dir = session.clone();
        std::thread::spawn(move || {
            if ctrlc::set_handler(move || {
                STOPPED.store(true, Ordering::SeqCst);
                let summary = json!({ "ok": true, "stopped_by_user": true, "stop_reason": "ctrl_c" });
                write_json_file(&session_dir.join("summary.json"), &summary);
                log("interrupted by user (Ctrl+C)");
                std::process::exit(130);
            }).is_err() {
                // handler unavailable; default kill behavior applies
            }
        });
    }

    run_session(&session, &cfg);
    if STOPPED.load(Ordering::SeqCst) {
        return std::process::ExitCode::from(130u8);
    }
    std::process::ExitCode::from(0)
}

