#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
AIprite agent driver.

Talks to NVIDIA NIM (OpenAI-compatible, free tier, e.g. z-ai/glm-5.3-flash)
and drives Aseprite through the AIprite extension bridge.

Transports (auto-selected):
  - WebSocket: this script starts a tiny stdlib WS server on 127.0.0.1:<port>;
    the Aseprite plugin connects as a client. Live, non-blocking.
  - Files: JSON command/result files inside the session folder. Always works.

Usage:
  aiprite_agent.py                run the latest/current session
  aiprite_agent.py --setup        interactive first-run configuration
  aiprite_agent.py --status       show config summary and exit
Only Python 3.8+ standard library is required.
"""

import argparse
import base64
import hashlib
import json
import os
import re
import socket
import struct
import sys
import threading
import time
import urllib.error
import urllib.request

APPDATA = os.getenv("APPDATA") or os.path.expanduser("~")
DATA_DIR = os.path.join(APPDATA, "Aseprite", "AIprite")
BRIDGE_DIR = os.path.join(DATA_DIR, "bridge")
CONFIG_PATH = os.path.join(DATA_DIR, "config.json")
EXT_DIR = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
TOOLS_SCHEMA_PATH = os.path.join(EXT_DIR, "tools_schema.json")

DEFAULTS = {
    "base_url": "https://integrate.api.nvidia.com/v1",
    "model": "z-ai/glm-5.3-flash",
    "vision_model": "",
    "api_key": "",
    "key_file": "D:\\key.jsonl",
    "key_field": "NVIDIA_API_KEY",
    "temperature": 0.8,
    "max_tokens": 8192,
    "reasoning_effort": "low",
    "max_iterations": 40,
    "screenshot_max_side": 512,
    "vision": True,
    "ws_enabled": False,
    "ws_port": 18777,
    "language": "zh",
}

IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".webp"}
TEXT_EXTS = {".txt", ".md", ".json", ".lua", ".py", ".csv", ".ini", ".log", ".yml", ".yaml", ".xml", ".html", ".js", ".ts", ".c", ".cpp", ".h", ".aseprite-keys"}

SYSTEM_PROMPT = {
    "zh": """你是 AIprite——在 Aseprite 里画像素画的自主 AI 画师。用户给一段提示词，你通过工具直接操作 Aseprite 完成作品。

工作方式：
1. 先 get_canvas_info 了解画布；画布不合适就 new_sprite / resize_canvas / set_color_mode 建好舞台。
2. 用 draw_pixels / draw_line / draw_rect / draw_ellipse / flood_fill 等工具作画。坐标从 (0,0) 左上角开始。颜色用 '#rrggbb' 或 '#rrggbbaa'；indexed 模式也会自动映射到最近调色板色。
3. 图层：add_layer 分层绘制（线稿/底色/阴影/高光各一层更好管理）；动画用 add_frame + set_frame_duration + add_tag。
4. 每画一批就调用 save_version 保存一个版本快照（每个世代必须保存一次！），然后看返回的最新截图自查。
5. 自查循环：对照用户提示词检查——造型对不对？比例协不协调？颜色好不好看？轮廓清不清楚？小问题就继续修；大问题就 clear_layer 或开新图层重画（新世代）。
6. 达到要求后调用 finish 结束。若因能力限制无法更好，也调用 finish 并说明。

风格要求：像素画讲究明确的轮廓和克制的颜色。善用颜色对比，不要在低分辨率上堆太多细节。
规则：一次响应可以带多个工具调用（批量执行更高效）；参数必须合法；不要臆测工具返回，一切以工具结果和截图为准。""",

    "en": """You are AIprite, an autonomous pixel-art painter working INSIDE Aseprite. The user gives a prompt; you operate Aseprite directly through tools.

How to work:
1. Start with get_canvas_info; if the canvas is not suitable, build the stage with new_sprite / resize_canvas / set_color_mode.
2. Paint with draw_pixels / draw_line / draw_rect / draw_ellipse / flood_fill. Origin (0,0) is top-left. Colors are '#rrggbb' or '#rrggbbaa'; in indexed mode hex colors map to the nearest palette entry automatically.
3. Layers: use add_layer to separate sketch / flats / shading / highlights; for animation use add_frame + set_frame_duration + add_tag.
4. Call save_version once per generation (mandatory), then LOOK at the latest screenshot and self-critique.
5. Critique loop: check against the prompt - shape correct? proportions? colors? clear silhouette? Small issues: keep fixing. Big issues: clear_layer or start a fresh layer (new generation).
6. When satisfied (or stuck), call finish.

Style: pixel art needs clean silhouettes and restrained palettes. Don't cram detail into low resolutions.
Rules: batch multiple tool calls per response; keep arguments valid; never assume tool results - trust only tool output and screenshots.""",
}

REVIEW_PROMPT = {
    "zh": "请审查当前画布上的作品（见截图和画布信息）。列出：1) 与提示词不符之处；2) 造型/比例/颜色问题；3) 3-5 条具体的改进建议（给出坐标/颜色）。不要修改任何东西。",
    "en": "Review the artwork on the canvas (see screenshot and canvas info). List: 1) mismatches vs the prompt; 2) shape/proportion/color issues; 3) 3-5 concrete improvement suggestions (with coordinates/colors). Do NOT modify anything.",
}


def log(msg):
    print("[AIprite] %s" % msg, flush=True)


# ---------------------------------------------------------------- config ----

def load_config():
    cfg = dict(DEFAULTS)
    try:
        with open(CONFIG_PATH, "r", encoding="utf-8-sig") as f:  # tolerate BOM
            user = json.load(f)
        if isinstance(user, dict):
            cfg.update(user)
    except FileNotFoundError:
        pass
    except Exception as e:
        log("config parse failed (%s), using defaults" % e)
    return cfg


def save_config(cfg):
    os.makedirs(DATA_DIR, exist_ok=True)
    with open(CONFIG_PATH, "w", encoding="utf-8") as f:
        json.dump(cfg, f, indent=2, ensure_ascii=False)


def resolve_key(cfg):
    if cfg.get("api_key"):
        return cfg["api_key"].strip()
    kf = cfg.get("key_file") or ""
    field = cfg.get("key_field") or "NVIDIA_API_KEY"
    candidates = [kf, os.path.join(APPDATA, "key.jsonl"), os.path.expanduser("~/key.jsonl"), "D:\\keys.json", "D:\\key.json"]
    for path in candidates:
        if not path or not os.path.isfile(path):
            continue
        try:
            text = open(path, "r", encoding="utf-8", errors="replace").read()
        except OSError:
            continue
        m = re.search(r'"%s"\s*:\s*"([^"]+)"' % re.escape(field), text)
        if m:
            return m.group(1).strip()
        m = re.search(r"%s\s*[=:]\s*(\S+)" % re.escape(field), text)
        if m:
            return m.group(1).strip()
    return ""


# ------------------------------------------------------------ ws server ------

class WSServer(threading.Thread):
    """Minimal RFC6455 server (text frames only). stdlib only."""

    GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

    def __init__(self, port, on_message):
        super().__init__(daemon=True)
        self.port = port
        self.on_message = on_message
        self.client = None
        self.connected = threading.Event()
        self._send_lock = threading.Lock()
        self._stop = False

    def run(self):
        srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        srv.settimeout(0.5)
        try:
            srv.bind(("127.0.0.1", self.port))
            srv.listen(1)
        except OSError as e:
            log("ws bind failed on port %d: %s" % (self.port, e))
            return
        while not self._stop:
            try:
                conn, addr = srv.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            if self._handshake(conn):
                self.client = conn
                self.connected.set()
                log("plugin connected via websocket")
                self._serve(conn)
            else:
                try:
                    conn.close()
                except OSError:
                    pass
        try:
            srv.close()
        except OSError:
            pass

    def _handshake(self, conn):
        try:
            conn.settimeout(5)
            data = b""
            while b"\r\n\r\n" not in data:
                chunk = conn.recv(4096)
                if not chunk:
                    return False
                data += chunk
                if len(data) > 65536:
                    return False
            text = data.decode("utf-8", "replace")
            m = re.search(r"Sec-WebSocket-Key:\s*(\S+)", text, re.I)
            if not m:
                return False
            accept = base64.b64encode(
                hashlib.sha1((m.group(1) + self.GUID).encode()).digest()
            ).decode()
            resp = (
                "HTTP/1.1 101 Switching Protocols\r\n"
                "Upgrade: websocket\r\n"
                "Connection: Upgrade\r\n"
                "Sec-WebSocket-Accept: %s\r\n\r\n" % accept
            )
            conn.sendall(resp.encode())
            return True
        except OSError:
            return False

    def _recv_exact(self, n):
        buf = b""
        while len(buf) < n:
            chunk = self.client.recv(n - len(buf))
            if not chunk:
                raise ConnectionError("closed")
            buf += chunk
        return buf

    def _serve(self, conn):
        self.client = conn
        frag = b""
        try:
            while not self._stop:
                hdr = self._recv_exact(2)
                b1, b2 = hdr[0], hdr[1]
                opcode = b1 & 0x0F
                masked = b2 & 0x80
                ln = b2 & 0x7F
                if ln == 126:
                    ln = struct.unpack(">H", self._recv_exact(2))[0]
                elif ln == 127:
                    ln = struct.unpack(">Q", self._recv_exact(8))[0]
                mask = self._recv_exact(4) if masked else None
                payload = self._recv_exact(ln) if ln else b""
                if mask:
                    payload = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
                if opcode == 8:  # close
                    break
                if opcode == 9:  # ping -> pong
                    self._send_frame(0x8A, b"")
                    continue
                if opcode in (1, 2):
                    frag += payload
                elif opcode == 0:
                    frag += payload
                if (b1 & 0x80) and opcode in (1, 2, 0):  # FIN
                    if opcode == 1 or frag:
                        try:
                            msg = frag.decode("utf-8")
                            self.on_message(msg)
                        except Exception as e:
                            log("ws message error: %s" % e)
                    frag = b""
        except (ConnectionError, OSError, struct.error):
            pass
        self.connected.clear()
        self.client = None
        log("plugin websocket disconnected")

    def _send_frame(self, header_and_len, payload):
        with self._send_lock:
            if not self.client:
                raise ConnectionError("no client")
            self.client.sendall(header_and_len + payload)

    def _frame(self, text):
        payload = text.encode("utf-8")
        n = len(payload)
        header = bytearray([0x81])
        if n < 126:
            header.append(n)
        elif n < 65536:
            header.append(126)
            header += struct.pack(">H", n)
        else:
            header.append(127)
            header += struct.pack(">Q", n)
        return bytes(header), payload

    def send_json(self, obj):
        header, payload = self._frame(json.dumps(obj, ensure_ascii=False))
        self._send_frame(header, payload)

    def close(self):
        self._stop = True


# --------------------------------------------------------------- bridge ------

class Bridge:
    """Sends commands to the Aseprite plugin (ws preferred, files fallback)."""

    def __init__(self, session_dir, vision, cfg):
        self.session_dir = session_dir
        self.vision = bool(vision)
        self.cfg = cfg
        self.ws = None
        self.mode = None
        self.seq = 0
        self._replies = {}
        self._events = {}
        self._lock = threading.Lock()

    def _on_message(self, text):
        try:
            msg = json.loads(text)
        except ValueError:
            return
        t = msg.get("type")
        if t == "hello":
            return
        if t == "result" and "id" in msg:
            with self._lock:
                self._replies[msg["id"]] = msg
                ev = self._events.get(msg["id"])
            if ev:
                ev.set()

    def connect(self, timeout=8.0):
        os.makedirs(self.session_dir, exist_ok=True)
        if self.cfg.get("ws_enabled"):
            ws = WSServer(int(self.cfg.get("ws_port") or 18777), self._on_message)
            ws.start()
            log("waiting for Aseprite plugin on ws://127.0.0.1:%d ..." % ws.port)
            t0 = time.time()
            while time.time() - t0 < timeout:
                if ws.connected.is_set():
                    self.ws = ws
                    self.mode = "ws"
                    log("transport: websocket")
                    return
                time.sleep(0.1)
            ws.close()
        self.mode = "file"
        log("transport: file queue")

    # ---- command execution ----
    def command(self, actions, timeout=300.0):
        if not actions:
            return {"results": [], "screenshot": self._file_screenshot() if self.mode == "file" else None}
        if self.mode == "ws":
            return self._command_ws(actions, timeout)
        return self._command_files(actions, timeout)

    def _command_ws(self, actions, timeout):
        self.seq += 1
        cid = self.seq
        ev = threading.Event()
        with self._lock:
            self._events[cid] = ev
        self.ws.send_json({"type": "command", "id": cid, "actions": actions, "session": self.session_dir})
        if not ev.wait(timeout):
            with self._lock:
                self._events.pop(cid, None)
                self._replies.pop(cid, None)
            return {"results": ["ERROR: plugin timed out after %.0fs" % timeout]}
        with self._lock:
            reply = self._replies.pop(cid, None)
            self._events.pop(cid, None)
        return reply or {"results": ["ERROR: empty reply"]}

    def _command_files(self, actions, timeout):
        self.seq += 1
        cid = self.seq
        cmds_dir = os.path.join(self.session_dir, "commands")
        res_dir = os.path.join(self.session_dir, "results")
        os.makedirs(cmds_dir, exist_ok=True)
        os.makedirs(res_dir, exist_ok=True)
        cmd_path = os.path.join(cmds_dir, "cmd_%05d.json" % cid)
        tmp = cmd_path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump({"id": cid, "actions": actions, "session": self.session_dir}, f, ensure_ascii=False)
        os.replace(tmp, cmd_path)
        res_path = os.path.join(res_dir, "res_%05d.json" % cid)
        t0 = time.time()
        while time.time() - t0 < timeout:
            if self.stop_requested():
                return {"results": ["ERROR: stopped by user"]}
            if os.path.isfile(res_path):
                try:
                    with open(res_path, "r", encoding="utf-8") as f:
                        return json.load(f)
                except Exception as e:
                    time.sleep(0.2)  # possibly still being written
            time.sleep(0.25)
        return {"results": ["ERROR: plugin timed out after %.0fs" % timeout]}

    def _file_screenshot(self):
        path = os.path.join(self.session_dir, "shot.png")
        if os.path.isfile(path):
            with open(path, "rb") as f:
                return {"path": path, "b64": base64.b64encode(f.read()).decode()}
        return None

    def screenshot_b64(self):
        """Get current canvas as base64 png (ws: request via command; file: read shot.png)."""
        res = self.command([{"tool": "screenshot", "args": {}}], timeout=120.0)
        shot = res.get("screenshot") if isinstance(res, dict) else None
        if shot and shot.get("b64"):
            return shot
        return self._file_screenshot()

    def stop_requested(self):
        return os.path.isfile(os.path.join(self.session_dir, "stop"))


# ------------------------------------------------------------------ NIM ------

class ContentScreeningError(RuntimeError):
    pass


def sanitize_messages(messages):
    """Drop all image attachments from history (keep text). Used to get past
    NIM's content-safety false positives."""
    out = []
    for m in messages:
        c = m.get("content")
        if isinstance(c, list):
            parts = [p for p in c if isinstance(p, dict) and p.get("type") != "image_url"]
            if not parts:
                continue
            out.append(dict(m, content=parts))
        else:
            out.append(m)
    return out


def nim_chat(cfg, messages, tools=None, max_retries=5):
    key = resolve_key(cfg)
    if not key:
        raise RuntimeError(
            "No API key found. Put your NVIDIA NIM key in %s (field %s) or set api_key in %s"
            % (cfg.get("key_file"), cfg.get("key_field"), CONFIG_PATH)
        )
    url = cfg["base_url"].rstrip("/") + "/chat/completions"
    body = {
        "model": cfg.get("model") or DEFAULTS["model"],
        "messages": messages,
        "temperature": min(float(cfg.get("temperature") or 0.8), 1.0),
        "max_tokens": int(cfg.get("max_tokens") or 8192),
    }
    if tools:
        body["tools"] = tools
        body["tool_choice"] = "auto"
    effort = cfg.get("reasoning_effort")
    if effort:
        body["reasoning_effort"] = effort

    delay = 2.0
    last_err = None
    for attempt in range(1, max_retries + 1):
        data = json.dumps(body, ensure_ascii=False).encode("utf-8")
        req = urllib.request.Request(url, data=data, method="POST")
        req.add_header("Authorization", "Bearer " + key)
        req.add_header("Content-Type", "application/json")
        req.add_header("Accept", "application/json")
        try:
            with urllib.request.urlopen(req, timeout=300) as resp:
                payload = json.loads(resp.read().decode("utf-8"))
            choice = payload.get("choices", [{}])[0]
            msg = choice.get("message", {})
            usage = payload.get("usage", {})
            log("nim ok (iter tokens: in=%s out=%s)" % (usage.get("prompt_tokens"), usage.get("completion_tokens")))
            return msg
        except urllib.error.HTTPError as e:
            err_body = ""
            try:
                err_body = e.read().decode("utf-8", "replace")[:500]
            except Exception:
                pass
            if e.code == 402:
                raise RuntimeError("NIM free credits exhausted (HTTP 402). " + err_body)
            if e.code == 401:
                raise RuntimeError("API key rejected (HTTP 401). " + err_body)
            if e.code == 422 and "content safety" in err_body.lower():
                raise ContentScreeningError("input rejected by content safety screening")
            if e.code == 422 and "reasoning_effort" in body:
                log("reasoning_effort rejected, retrying without it")
                body.pop("reasoning_effort", None)
                continue
            if e.code == 429:
                log("rate limited (429), backing off %.0fs (attempt %d/%d)" % (delay, attempt, max_retries))
                time.sleep(delay)
                delay = min(delay * 2, 60)
                continue
            last_err = "HTTP %d: %s" % (e.code, err_body)
            log(last_err)
            time.sleep(delay)
            delay = min(delay * 2, 60)
        except urllib.error.URLError as e:
            last_err = "network: %s" % e
            log(last_err)
            time.sleep(delay)
            delay = min(delay * 2, 60)
    raise RuntimeError("NIM request failed after retries: %s" % last_err)


# ---------------------------------------------------------- attachments ------

def attach_files(paths):
    """Turn file paths into message content parts / text additions."""
    parts = []
    notes = []
    for p in paths or []:
        if not p or not os.path.isfile(p):
            notes.append("[missing attachment: %s]" % p)
            continue
        ext = os.path.splitext(p)[1].lower()
        size = os.path.getsize(p)
        name = os.path.basename(p)
        if ext in IMAGE_EXTS:
            b64 = base64.b64encode(open(p, "rb").read()).decode()
            mime = "image/png" if ext == ".png" else ("image/jpeg" if ext in (".jpg", ".jpeg") else "image/webp")
            parts.append({"type": "image_url", "image_url": {"url": "data:%s;base64,%s" % (mime, b64)}})
            notes.append("[attached image: %s (%.1f KB)]" % (name, size / 1024))
        elif ext in TEXT_EXTS:
            try:
                text = open(p, "r", encoding="utf-8", errors="replace").read()
            except OSError:
                text = ""
            parts.append({"type": "text", "text": "--- attached file: %s ---\n%s\n--- end of %s ---" % (name, text[:120000], name)})
        else:
            notes.append("[file %s: %s format, %.1f KB - the API only accepts images (png/jpg/webp) and text; showing you the file path instead]" % (name, ext or "binary", size / 1024))
    return parts, notes


# ------------------------------------------------------------- session -------

def write_state(session_dir, **kw):
    try:
        with open(os.path.join(session_dir, "state.json"), "w", encoding="utf-8") as f:
            json.dump(kw, f, ensure_ascii=False)
    except OSError:
        pass


def count_versions(session_dir):
    return 0  # versions live next to the sprite; the plugin reports them


def trim_history(messages, keep=16):
    """Keep system + first user + last `keep` messages; drop old screenshots."""
    if len(messages) <= keep + 2:
        return messages
    head = messages[:2]
    tail = messages[-keep:]
    for m in tail:
        c = m.get("content")
        if isinstance(c, list):
            for part in c:
                if isinstance(part, dict) and part.get("type") == "image_url":
                    part["image_url"]["url"] = "data:image/png;base64,[old screenshot omitted]"
    return head + tail


def strip_reasoning(msg):
    m = dict(msg)
    m.pop("reasoning_content", None)
    return m


def parse_fallback_actions(text):
    """If the model replied with JSON actions in content instead of tool_calls."""
    if not text:
        return None
    m = re.search(r"\{[\s\S]*\}", text)
    if not m:
        return None
    try:
        obj = json.loads(m.group(0))
    except ValueError:
        return None
    if isinstance(obj, dict) and isinstance(obj.get("actions"), list):
        return obj["actions"]
    return None


def load_tools_schema():
    try:
        with open(TOOLS_SCHEMA_PATH, "r", encoding="utf-8") as f:
            return json.load(f)
    except Exception as e:
        log("tools schema missing (%s) - agent runs WITHOUT tools!" % e)
        return []


def run_session(session_dir, cfg):
    os.makedirs(session_dir, exist_ok=True)
    req_path = os.path.join(session_dir, "request.json")
    try:
        with open(req_path, "r", encoding="utf-8") as f:
            request = json.load(f)
    except Exception as e:
        log("cannot read request.json: %s" % e)
        return

    mode = request.get("mode", "run")
    lang = request.get("language") or cfg.get("language") or "zh"
    vision = bool(request.get("vision", cfg.get("vision", True)))
    prompt = request.get("prompt", "")
    max_iterations = int(cfg.get("max_iterations") or 40)

    bridge = Bridge(session_dir, vision, cfg)
    bridge.connect()

    log("session %s mode=%s lang=%s vision=%s" % (os.path.basename(session_dir), mode, lang, vision))
    write_state(session_dir, phase="starting", mode=mode, iterations=0)

    system = SYSTEM_PROMPT.get(lang) or SYSTEM_PROMPT["zh"]
    if mode == "review":
        system = SYSTEM_PROMPT.get(lang) or SYSTEM_PROMPT["zh"]
        system += "\n\nREVIEW MODE: you may only LOOK (get_canvas_info/screenshot). Never modify the artwork."

    content = [{"type": "text", "text": prompt or REVIEW_PROMPT.get(lang, REVIEW_PROMPT["zh"])}]
    att_parts, notes = attach_files(request.get("attachments"))
    content.extend(att_parts)
    if notes:
        content.append({"type": "text", "text": "\n".join(notes)})

    messages = [{"role": "system", "content": system}, {"role": "user", "content": content}]

    tools = load_tools_schema()
    if mode == "review":
        tools = [t for t in tools if t.get("function", {}).get("name") in ("get_canvas_info", "screenshot")]

    summary = {"ok": False, "iterations": 0, "versions": 0, "mode": mode}
    stop_reason = "max_iterations"
    no_progress = 0
    version_saved = False

    try:
        for it in range(1, max_iterations + 1):
            if bridge.stop_requested():
                stop_reason = "stopped_by_user"
                log("stop file detected")
                break
            write_state(session_dir, phase="thinking", iteration=it, max_iterations=max_iterations)
            log("--- iteration %d/%d ---" % (it, max_iterations))
            try:
                msg = nim_chat(cfg, messages, tools=tools)
            except ContentScreeningError:
                log("content safety screening hit - retrying with sanitized history")
                messages = sanitize_messages(messages)
                try:
                    msg = nim_chat(cfg, messages, tools=tools)
                except (RuntimeError, ContentScreeningError) as e:
                    stop_reason = "api_error"
                    summary["error"] = str(e)
                    log("API error: %s" % e)
                    break
            except RuntimeError as e:
                stop_reason = "api_error"
                summary["error"] = str(e)
                log("API error: %s" % e)
                break

            tool_calls = msg.get("tool_calls") or []
            assistant = {"role": "assistant", "content": msg.get("content")}
            if tool_calls:
                assistant["tool_calls"] = [
                    {"id": tc.get("id") or "call%d" % i, "type": "function",
                     "function": {"name": tc["function"]["name"], "arguments": tc["function"].get("arguments") or "{}"}}
                    for i, tc in enumerate(tool_calls)
                ]
            messages.append(strip_reasoning(assistant))

            actions = []
            if tool_calls:
                for tc in tool_calls:
                    try:
                        args = json.loads(tc["function"].get("arguments") or "{}")
                    except ValueError:
                        args = {}
                    actions.append({"tool": tc["function"]["name"], "args": args})
            else:
                fb = parse_fallback_actions(msg.get("content") or "")
                if fb:
                    actions = fb
                    log("parsed %d action(s) from content JSON" % len(actions))
                else:
                    no_progress += 1
                    text = (msg.get("content") or "").strip()
                    log("model text: %s" % text[:200].replace("\n", " "))
                    if no_progress >= 2:
                        messages.append({"role": "user", "content": [
                            {"type": "text", "text": "Reply ONLY with a JSON object: {\"actions\":[{\"tool\":\"...\",\"args\":{...}}]} or call the available tools. If done, call finish."}
                        ]})
                        no_progress = 0
                    continue

            no_progress = 0
            write_state(session_dir, phase="executing", iteration=it, actions=len(actions))
            log("executing %d action(s)" % len(actions))
            result = bridge.command(actions)

            results = result.get("results", ["ERROR: no results"]) if isinstance(result, dict) else ["ERROR: bad result"]
            if tool_calls:
                for i, tc in enumerate(assistant["tool_calls"]):
                    rtext = results[i] if i < len(results) else "ERROR: missing result"
                    messages.append({"role": "tool", "tool_call_id": tc["id"], "content": str(rtext)[:4000]})
            else:
                messages.append({"role": "user", "content": [{"type": "text", "text": "tool results: " + json.dumps(results, ensure_ascii=False)[:4000]}]})

            finish = result.get("finish") if isinstance(result, dict) else None
            if isinstance(result, dict) and result.get("version"):
                version_saved = True
                summary["versions"] = max(summary["versions"], int(result.get("version") or 0))

            if finish:
                stop_reason = "finish"
                summary["finish"] = finish
                log("agent finished: %s" % (finish.get("summary") or "")[:200])
                break

            if vision and stop_reason != "stopped_by_user":
                if bridge.stop_requested():
                    stop_reason = "stopped_by_user"
                    break
                write_state(session_dir, phase="looking", iteration=it)
                shot = bridge.screenshot_b64()
                if shot and shot.get("b64"):
                    note = "Latest canvas screenshot (iteration %d). Critique it against the prompt and continue or finish." % it
                    if not version_saved and it >= 5:
                        note += "\n\nREMINDER: you have NOT called save_version yet. Finish the current generation and call save_version (mandatory once per generation) before doing anything else."
                    messages.append({"role": "user", "content": [
                        {"type": "text", "text": note},
                        {"type": "image_url", "image_url": {"url": "data:image/png;base64," + shot["b64"]}},
                    ]})
                else:
                    messages.append({"role": "user", "content": [
                        {"type": "text", "text": "(screenshot unavailable this iteration - continue carefully)"}]})

            messages = trim_history(messages)
            summary["iterations"] = it
    finally:
        summary["ok"] = stop_reason in ("finish", "stopped_by_user")
        summary["stop_reason"] = stop_reason
        if stop_reason == "stopped_by_user":
            summary["stopped_by_user"] = True
        with open(os.path.join(session_dir, "summary.json"), "w", encoding="utf-8") as f:
            json.dump(summary, f, ensure_ascii=False, indent=2)
        write_state(session_dir, phase="done", stop_reason=stop_reason)
        log("session done (%s): %d iteration(s)" % (stop_reason, summary["iterations"]))


# ---------------------------------------------------------------- modes ------

def latest_session_dir():
    cur_path = os.path.join(BRIDGE_DIR, "current.json")
    if os.path.isfile(cur_path):
        try:
            with open(cur_path, "r", encoding="utf-8") as f:
                cur = json.load(f)
            session = cur.get("session")
            if session and os.path.isdir(session):
                return session
        except Exception:
            pass
    sessions = os.path.join(BRIDGE_DIR, "sessions")
    if os.path.isdir(sessions):
        dirs = sorted((d for d in os.listdir(sessions) if os.path.isdir(os.path.join(sessions, d))))
        for d in reversed(dirs):
            if os.path.isfile(os.path.join(sessions, d, "request.json")):
                return os.path.join(sessions, d)
    return None


def setup_wizard():
    cfg = load_config()
    print("AIprite setup - press Enter to keep current value.")
    for field, label in [
        ("model", "NIM model id"),
        ("base_url", "API base URL"),
        ("key_file", "API key file path"),
        ("key_field", "Key field inside the file"),
        ("api_key", "Inline API key (leave empty to use key file)"),
        ("language", "Agent language (zh/en)"),
    ]:
        val = input("%s [%s]: " % (label, cfg.get(field, ""))).strip()
        if val:
            cfg[field] = val
    cfg["vision"] = input("Enable vision? [Y/n]: ").strip().lower() != "n"
    save_config(cfg)
    key = resolve_key(cfg)
    print("Key resolved: %s" % (key[:10] + "..." if key else "NOT FOUND - check key file/field"))
    print("Saved to %s" % CONFIG_PATH)


def main():
    ap = argparse.ArgumentParser(description="AIprite agent driver")
    ap.add_argument("--setup", action="store_true", help="interactive configuration")
    ap.add_argument("--status", action="store_true", help="show config and exit")
    ap.add_argument("--session", help="session directory to run")
    args = ap.parse_args()

    if args.setup:
        setup_wizard()
        return 0
    cfg = load_config()
    if args.status:
        key = resolve_key(cfg)
        print("config: %s" % CONFIG_PATH)
        print("model: %s" % cfg.get("model"))
        print("base_url: %s" % cfg.get("base_url"))
        print("key: %s" % (key[:10] + "..." if key else "NOT FOUND"))
        print("tools schema: %s (%s)" % (TOOLS_SCHEMA_PATH, "found" if os.path.isfile(TOOLS_SCHEMA_PATH) else "MISSING"))
        return 0

    session = args.session or latest_session_dir()
    if not session:
        print("No session found. Launch 'Run Agent' from the AIprite panel in Aseprite first.")
        return 1
    try:
        run_session(session, cfg)
    except KeyboardInterrupt:
        log("interrupted by user (Ctrl+C)")
        try:
            with open(os.path.join(session, "summary.json"), "w", encoding="utf-8") as f:
                json.dump({"ok": True, "stopped_by_user": True, "stop_reason": "ctrl_c"}, f)
        except OSError:
            pass
        return 130
    except Exception:
        import traceback
        tb = traceback.format_exc()
        log("FATAL: %s" % tb.splitlines()[-1])
        try:
            with open(os.path.join(session, "summary.json"), "w", encoding="utf-8") as f:
                json.dump({"ok": False, "stop_reason": "crash", "error": tb[-2000:]}, f, ensure_ascii=False)
        except OSError:
            pass
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
