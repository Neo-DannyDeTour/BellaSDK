#!/usr/bin/env node
/**
 * Godot Antigravity MCP Server v3.2.0 (Zero external dependencies, Node.js 18+)
 * - Persistent bidirectional WebSocket JSON-RPC 2.0 client (with automatic hardened HTTP fallback)
 * - Real-time Editor & Runtime push event cache + race-free wait_for subscriptions
 * - Smart MCP Brain: Whole-project health X-ray (godot_project_diagnose), GDScript symbol outline,
 *   and automatic Error-to-Memory fix recall from local Knowledge Base
 * - Direct Android ADB Debugger & Live Mobile Testing (USB phones + Android Studio AVD emulators)
 * - Clean Android/Desktop exports (auto-strips editor bridge autoloads & cleans Windows Gradle daemon)
 * - 49 MCP Tools, 5 MCP Resources, 4 MCP Prompts, and native inline MCP image blocks
 * - Cross-platform Windows / macOS / Linux Godot & Android SDK auto-detection
 */

import fs from "node:fs";
import path from "node:path";
import os from "node:os";
import http from "node:http";
import net from "node:net";
import crypto from "node:crypto";
import readline from "node:readline";
import { spawn } from "node:child_process";
import { fileURLToPath } from "node:url";

const SERVER_VERSION = "3.2.1";
const SERVER_NAME = process.env.GODOT_MCP_SERVER_NAME || "godot-antigravity-mcp";
const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const PLUGIN_ROOT = path.resolve(__dirname, "..");

function resolveBundledAddonDir() {
  const candidates = [
    PLUGIN_ROOT, // when running from addons/godot_antigravity_mcp/server/godot-antigravity-mcp.mjs
    path.join(PLUGIN_ROOT, "godot_addon", "godot_antigravity_mcp"),
    path.join(PLUGIN_ROOT, "addons", "godot_antigravity_mcp"),
    path.join(PLUGIN_ROOT, "addons", "godot_live_mcp"),
  ];
  return candidates.find((p) => fs.existsSync(path.join(p, "plugin.cfg"))) || candidates[0];
}

const BUNDLED_ADDON_DIR = resolveBundledAddonDir();
const DEFAULT_ADDON_FOLDER_NAME = path.basename(BUNDLED_ADDON_DIR);

const BRIDGE_HOST = process.env.GODOT_BRIDGE_HOST || "127.0.0.1";
const BRIDGE_WS_PORT = Number.parseInt(process.env.GODOT_BRIDGE_WS_PORT || "6572", 10) || 6572;
const BRIDGE_HTTP_PORT = Number.parseInt(process.env.GODOT_BRIDGE_PORT || "6571", 10) || 6571;
const BRIDGE_TOKEN = (process.env.GODOT_BRIDGE_TOKEN || "").trim();
const BRIDGE_TIMEOUT_MS = Number.parseInt(process.env.GODOT_BRIDGE_TIMEOUT_MS || "12000", 10) || 12000;

function getDefaultMemoryDir() {
  if (process.env.GODOT_MEMORY_DIR) return process.env.GODOT_MEMORY_DIR;
  let baseDir;
  if (process.platform === "win32") {
    baseDir = process.env.LOCALAPPDATA || path.join(os.homedir(), "AppData", "Local");
  } else if (process.platform === "darwin") {
    baseDir = path.join(os.homedir(), "Library", "Application Support");
  } else {
    baseDir = process.env.XDG_DATA_HOME || path.join(os.homedir(), ".local", "share");
  }
  const preferred = path.join(baseDir, "godot-antigravity-mcp");
  const legacy = path.join(baseDir, "godot-live-mcp");
  if (!fs.existsSync(path.join(preferred, "knowledge_base.json")) && fs.existsSync(path.join(legacy, "knowledge_base.json"))) {
    return legacy;
  }
  return preferred;
}

const DEFAULT_MEMORY_DIR = getDefaultMemoryDir();

// ============================================================================
// Minimal RFC 6455 WebSocket Client (Node 18/20 fallback; Node 22+ uses global)
// ============================================================================

class MinimalWebSocketClient {
  constructor(url) {
    this.url = new URL(url);
    this.readyState = 0;
    this.onopen = null;
    this.onmessage = null;
    this.onclose = null;
    this.onerror = null;
    this._buffer = Buffer.alloc(0);
    this._handshakeDone = false;
    this._fragBuffers = [];
    this._socket = net.createConnection({
      host: this.url.hostname,
      port: Number(this.url.port) || 80,
    });
    this._socket.setNoDelay(true);
    this._key = crypto.randomBytes(16).toString("base64");

    this._socket.on("connect", () => {
      const reqPath = `${this.url.pathname || "/"}${this.url.search || ""}`;
      this._socket.write([
        `GET ${reqPath} HTTP/1.1`,
        `Host: ${this.url.host}`,
        "Upgrade: websocket",
        "Connection: Upgrade",
        `Sec-WebSocket-Key: ${this._key}`,
        "Sec-WebSocket-Version: 13",
        "",
        "",
      ].join("\r\n"));
    });
    this._socket.on("data", (chunk) => this._onData(chunk));
    this._socket.on("error", (err) => { if (this.onerror) this.onerror(err); });
    this._socket.on("close", () => {
      if (this.readyState !== 3) {
        this.readyState = 3;
        if (this.onclose) this.onclose({ code: 1006, reason: "" });
      }
    });
  }

  _onData(chunk) {
    this._buffer = Buffer.concat([this._buffer, chunk]);
    if (!this._handshakeDone) {
      const sep = this._buffer.indexOf("\r\n\r\n");
      if (sep === -1) return;
      const head = this._buffer.subarray(0, sep).toString("utf8");
      this._buffer = this._buffer.subarray(sep + 4);
      if (!head.startsWith("HTTP/1.1 101")) { this.close(); return; }
      this._handshakeDone = true;
      this.readyState = 1;
      if (this.onopen) this.onopen({});
    }
    this._drainFrames();
  }

  _drainFrames() {
    while (this._buffer.length >= 2) {
      const b0 = this._buffer[0];
      const b1 = this._buffer[1];
      const fin = (b0 & 0x80) !== 0;
      const opcode = b0 & 0x0f;
      const masked = (b1 & 0x80) !== 0;
      let len = b1 & 0x7f;
      let offset = 2;

      if (len === 126) {
        if (this._buffer.length < 4) return;
        len = this._buffer.readUInt16BE(2);
        offset = 4;
      } else if (len === 127) {
        if (this._buffer.length < 10) return;
        len = Number(this._buffer.readBigUInt64BE(2));
        offset = 10;
      }
      const maskLen = masked ? 4 : 0;
      if (this._buffer.length < offset + maskLen + len) return;

      let payload = this._buffer.subarray(offset + maskLen, offset + maskLen + len);
      if (masked) {
        const mask = this._buffer.subarray(offset, offset + 4);
        payload = Buffer.from(payload);
        for (let i = 0; i < payload.length; i++) payload[i] ^= mask[i & 3];
      }
      this._buffer = this._buffer.subarray(offset + maskLen + len);

      if (opcode === 0x8) { this.close(); return; }
      if (opcode === 0x9) { this._writeFrame(0xA, payload); continue; }
      if (opcode === 0x1 || opcode === 0x2 || opcode === 0x0) {
        this._fragBuffers.push(payload);
        if (fin) {
          const full = Buffer.concat(this._fragBuffers);
          this._fragBuffers = [];
          if (this.onmessage) this.onmessage({ data: full.toString("utf8") });
        }
      }
    }
  }

  _writeFrame(opcode, payloadBuf) {
    if (this.readyState !== 1) return;
    const len = payloadBuf.length;
    const mask = crypto.randomBytes(4);
    let header;
    if (len < 126) {
      header = Buffer.alloc(6);
      header[0] = 0x80 | opcode;
      header[1] = 0x80 | len;
      mask.copy(header, 2);
    } else if (len < 65536) {
      header = Buffer.alloc(8);
      header[0] = 0x80 | opcode;
      header[1] = 0x80 | 126;
      header.writeUInt16BE(len, 2);
      mask.copy(header, 4);
    } else {
      header = Buffer.alloc(14);
      header[0] = 0x80 | opcode;
      header[1] = 0x80 | 127;
      header.writeBigUInt64BE(BigInt(len), 2);
      mask.copy(header, 10);
    }
    const masked = Buffer.allocUnsafe(len);
    for (let i = 0; i < len; i++) masked[i] = payloadBuf[i] ^ mask[i & 3];
    this._socket.write(Buffer.concat([header, masked]));
  }

  send(text) { this._writeFrame(0x1, Buffer.from(String(text), "utf8")); }
  close() {
    if (this.readyState === 3) return;
    this.readyState = 3;
    try { this._socket.destroy(); } catch {}
    if (this.onclose) this.onclose({ code: 1000, reason: "" });
  }
}

function createWebSocket(url) {
  return typeof globalThis.WebSocket === "function"
    ? new globalThis.WebSocket(url)
    : new MinimalWebSocketClient(url);
}

// ============================================================================
// Persistent Bidirectional WebSocket Bridge Client + Live State Cache
// ============================================================================

class GodotBridgeClient {
  constructor() {
    this.ws = null;
    this.connected = false;
    this.connecting = false;
    this.stopped = false;
    this.reconnectDelayMs = 350;
    this.reconnectTimer = null;
    this.pingTimer = null;
    this.nextRpcId = 1;
    this.pending = new Map();
    this.connectWaiters = [];
    this.lastRttMs = 0;
    this.bridgeVersion = null;
    this.liveState = {
      connected_ws: false,
      last_event_seq: 0,
      health: null,
      selected_nodes: [],
      current_scene: "",
      open_scenes: [],
      is_playing: false,
      runtime_active: false,
      custom_tools: [],
      last_user_note: null,
      updated_at: null,
    };
    this.eventBuffer = [];
    this.maxEvents = 250;
    this.eventWaiters = [];
    this.onNotification = null;
  }

  start() { this.stopped = false; this._connect(); }

  stop() {
    this.stopped = true;
    if (this.reconnectTimer) { clearTimeout(this.reconnectTimer); this.reconnectTimer = null; }
    if (this.pingTimer) { clearInterval(this.pingTimer); this.pingTimer = null; }
    if (this.ws) { try { this.ws.close(); } catch {} this.ws = null; }
    this.connected = false;
  }

  _scheduleReconnect() {
    if (this.stopped || this.reconnectTimer) return;
    const delay = this.reconnectDelayMs;
    this.reconnectDelayMs = Math.min(1500, Math.round(this.reconnectDelayMs * 1.4));
    this.reconnectTimer = setTimeout(() => { this.reconnectTimer = null; this._connect(); }, delay);
    if (typeof this.reconnectTimer.unref === "function") this.reconnectTimer.unref();
  }

  _resolveConnectWaiters(ok) {
    while (this.connectWaiters.length > 0) {
      const w = this.connectWaiters.shift();
      clearTimeout(w.timer);
      w.resolve(ok);
    }
  }

  _connect() {
    if (this.stopped || this.connected || this.connecting) return;
    this.connecting = true;
    const tokQuery = BRIDGE_TOKEN ? `?token=${encodeURIComponent(BRIDGE_TOKEN)}` : "";
    const url = `ws://${BRIDGE_HOST}:${BRIDGE_WS_PORT}/${tokQuery}`;

    let ws;
    try { ws = createWebSocket(url); } catch { this.connecting = false; this._scheduleReconnect(); return; }
    this.ws = ws;

    ws.onopen = () => {
      this.connecting = false;
      this.connected = true;
      this.reconnectDelayMs = 350;
      this.liveState.connected_ws = true;
      this.liveState.updated_at = new Date().toISOString();
      this._resolveConnectWaiters(true);

      this.rpc("bridge.hello", {
        client: SERVER_NAME,
        pid: process.pid,
        version: SERVER_VERSION,
        token: BRIDGE_TOKEN,
      }, 4000).then((res) => {
        if (res?.reachable && res.data?.ok) this._applyHealthSnapshot(res.data);
      }).catch(() => {});

      if (this.pingTimer) clearInterval(this.pingTimer);
      this.pingTimer = setInterval(() => this._sendPing(), 5000);
      if (typeof this.pingTimer.unref === "function") this.pingTimer.unref();
    };

    ws.onmessage = (ev) => this._handleIncoming(typeof ev.data === "string" ? ev.data : String(ev.data || ""));
    ws.onerror = () => {};
    ws.onclose = () => {
      this.connecting = false;
      this.connected = false;
      this.liveState.connected_ws = false;
      if (this.pingTimer) { clearInterval(this.pingTimer); this.pingTimer = null; }
      for (const [, p] of this.pending) {
        clearTimeout(p.timer);
        p.resolve({ reachable: false, error: "WebSocket disconnected" });
      }
      this.pending.clear();
      this._scheduleReconnect();
    };
  }

  _sendPing() {
    if (!this.connected) return;
    const t0 = performance.now();
    this.rpc("bridge.ping", { client_ts_ms: t0, last_rtt_ms: this.lastRttMs }, 3000)
      .then((res) => {
        if (res?.reachable && res.data?.pong) {
          this.lastRttMs = Math.round((performance.now() - t0) * 100) / 100;
        }
      }).catch(() => {});
  }

  _applyHealthSnapshot(h) {
    if (!h || typeof h !== "object") return;
    this.bridgeVersion = h.bridge_version || this.bridgeVersion;
    this.liveState.health = h;
    if (typeof h.current_scene === "string") this.liveState.current_scene = h.current_scene;
    if (Array.isArray(h.open_scenes)) this.liveState.open_scenes = h.open_scenes;
    if (Array.isArray(h.selected_nodes)) this.liveState.selected_nodes = h.selected_nodes;
    if (typeof h.is_playing === "boolean") this.liveState.is_playing = h.is_playing;
    if (typeof h.runtime_active === "boolean") this.liveState.runtime_active = h.runtime_active;
    if (Array.isArray(h.custom_tools)) this.liveState.custom_tools = h.custom_tools;
    this.liveState.updated_at = new Date().toISOString();
  }

  _handleIncoming(text) {
    let msg;
    try { msg = JSON.parse(text); } catch { return; }

    if (msg.id !== undefined && msg.id !== null && this.pending.has(msg.id)) {
      const p = this.pending.get(msg.id);
      this.pending.delete(msg.id);
      clearTimeout(p.timer);
      if (msg.error) {
        p.resolve({
          reachable: true,
          transport: "ws",
          statusCode: 400,
          data: msg.error.data || { ok: false, error: msg.error.message || "RPC error" },
        });
      } else {
        p.resolve({ reachable: true, transport: "ws", statusCode: 200, data: msg.result });
      }
      return;
    }

    if (typeof msg.method === "string" && msg.method.startsWith("event.")) {
      this._recordPushEvent(msg.method.slice(6), msg.params || {});
    }
  }

  _recordPushEvent(evName, record) {
    const seq = typeof record.seq === "number" ? record.seq : this.liveState.last_event_seq + 1;
    this.liveState.last_event_seq = Math.max(this.liveState.last_event_seq, seq);
    this.liveState.updated_at = new Date().toISOString();

    const data = record.data || record;
    if (evName === "bridge.welcome" && data.health) this._applyHealthSnapshot(data.health);
    else if (evName === "editor.scene_changed") {
      this.liveState.current_scene = data.scene_path || "";
      if (Array.isArray(data.open_scenes)) this.liveState.open_scenes = data.open_scenes;
      if (Array.isArray(data.selected_nodes)) this.liveState.selected_nodes = data.selected_nodes;
    } else if (evName === "editor.selection_changed") {
      if (Array.isArray(data.selected_nodes)) this.liveState.selected_nodes = data.selected_nodes;
    } else if (evName === "editor.play_state_changed") {
      this.liveState.is_playing = Boolean(data.is_playing);
    } else if (evName === "debugger.session_started" || evName === "runtime.ready") {
      this.liveState.runtime_active = true;
    } else if (evName === "debugger.session_stopped") {
      this.liveState.runtime_active = false;
    } else if (evName === "bridge.custom_tools_changed" && Array.isArray(data.tools)) {
      this.liveState.custom_tools = data.tools;
    } else if (evName === "user.context_push") {
      this.liveState.last_user_note = {
        note: data.note || "",
        received_at: new Date().toISOString(),
        selected_nodes: data.selected_nodes || [],
      };
      if (data.health) this._applyHealthSnapshot(data.health);
    }

    const entry = { seq, event: evName, received_at: new Date().toISOString(), received_ms: Date.now(), data };
    this.eventBuffer.push(entry);
    while (this.eventBuffer.length > this.maxEvents) this.eventBuffer.shift();

    for (let i = this.eventWaiters.length - 1; i >= 0; i--) {
      const w = this.eventWaiters[i];
      if (!w.pattern || evName === w.pattern || evName.includes(w.pattern)) {
        clearTimeout(w.timer);
        this.eventWaiters.splice(i, 1);
        w.resolve({ matched: true, event: entry });
      }
    }
    if (this.onNotification) this.onNotification(evName, entry);
  }

  /**
   * Race-free event waiter: returns immediately if a matching event arrived within
   * `recentMs` (or after `sinceSeq`), or if awaiting `runtime.ready` while runtime is already active.
   */
  waitForEvent(pattern = "", timeoutMs = 15000, sinceSeq = 0, recentMs = 3000) {
    const now = Date.now();
    if (pattern && (pattern === "runtime.ready" || pattern.includes("runtime.ready")) && this.liveState.runtime_active) {
      const lastReady = [...this.eventBuffer].reverse().find((e) => e.event === "runtime.ready" || e.event === "debugger.session_started");
      return Promise.resolve({
        matched: true,
        already_active: true,
        event: lastReady || { seq: this.liveState.last_event_seq, event: "runtime.ready", data: { runtime_active: true } },
      });
    }

    const recentMatch = [...this.eventBuffer].reverse().find((e) => {
      const seqOk = sinceSeq > 0 ? e.seq > sinceSeq : (now - (e.received_ms || 0)) <= recentMs;
      if (!seqOk) return false;
      return !pattern || e.event === pattern || e.event.includes(pattern);
    });
    if (recentMatch) {
      return Promise.resolve({ matched: true, from_recent_buffer: true, event: recentMatch });
    }

    return new Promise((resolve) => {
      const timer = setTimeout(() => {
        const idx = this.eventWaiters.findIndex((w) => w.timer === timer);
        if (idx !== -1) this.eventWaiters.splice(idx, 1);
        resolve({ matched: false, timed_out: true, pattern });
      }, Math.max(200, Math.min(60000, timeoutMs)));
      this.eventWaiters.push({ pattern, resolve, timer });
    });
  }

  getEvents(sinceSeq = 0, filter = "", limit = 50) {
    let list = this.eventBuffer.filter((e) => e.seq > sinceSeq);
    if (filter) list = list.filter((e) => e.event.includes(filter));
    return list.slice(-Math.max(1, Math.min(200, limit)));
  }

  ensureConnected(waitMs = 450) {
    if (this.connected) return Promise.resolve(true);
    // Cancel pending backoff sleep when a tool explicitly needs the bridge right now
    if (this.reconnectTimer) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = null;
    }
    this._connect();
    return new Promise((resolve) => {
      if (this.connected) { resolve(true); return; }
      const waiter = { resolve, timer: null };
      waiter.timer = setTimeout(() => {
        const idx = this.connectWaiters.indexOf(waiter);
        if (idx !== -1) this.connectWaiters.splice(idx, 1);
        resolve(this.connected);
      }, waitMs);
      this.connectWaiters.push(waiter);
    });
  }

  rpc(method, params = {}, timeoutMs = BRIDGE_TIMEOUT_MS) {
    return new Promise((resolve) => {
      if (!this.connected || !this.ws || this.ws.readyState !== 1) {
        resolve({ reachable: false, error: "WebSocket not connected" });
        return;
      }
      const id = this.nextRpcId++;
      const timer = setTimeout(() => {
        this.pending.delete(id);
        resolve({ reachable: false, error: `WebSocket RPC timeout after ${timeoutMs}ms for ${method}` });
      }, timeoutMs);
      this.pending.set(id, { resolve, timer });
      try {
        this.ws.send(JSON.stringify({ jsonrpc: "2.0", id, method, params }));
      } catch (err) {
        clearTimeout(timer);
        this.pending.delete(id);
        resolve({ reachable: false, error: err.message });
      }
    });
  }
}

const bridgeClient = new GodotBridgeClient();

function httpFallbackRequest(httpMethod, route, body = null, timeoutMs = BRIDGE_TIMEOUT_MS) {
  return new Promise((resolve) => {
    const payload = body === null ? null : Buffer.from(JSON.stringify(body), "utf8");
    const headers = { "X-MCP-Client": SERVER_NAME, "X-MCP-Pid": String(process.pid) };
    if (BRIDGE_TOKEN) headers["X-Bridge-Token"] = BRIDGE_TOKEN;
    if (payload) {
      headers["Content-Type"] = "application/json";
      headers["Content-Length"] = payload.length;
    }
    const req = http.request(
      { hostname: BRIDGE_HOST, port: BRIDGE_HTTP_PORT, path: route, method: httpMethod, timeout: timeoutMs, headers },
      (res) => {
        const chunks = [];
        res.on("data", (c) => chunks.push(c));
        res.on("end", () => {
          const text = Buffer.concat(chunks).toString("utf8");
          let parsed;
          try { parsed = JSON.parse(text); } catch { parsed = { raw: text }; }
          resolve({ reachable: true, transport: "http-fallback", statusCode: res.statusCode || 200, data: parsed });
        });
      }
    );
    req.on("timeout", () => req.destroy(new Error(`HTTP timeout after ${timeoutMs}ms`)));
    req.on("error", (err) => {
      resolve({
        reachable: false,
        error: err.message,
        hint: `Godot Editor bridge is not reachable on ws://${BRIDGE_HOST}:${BRIDGE_WS_PORT}. Open your Godot 4 project and enable Godot Antigravity MCP in Project Settings -> Plugins.`,
      });
    });
    if (payload) req.write(payload);
    req.end();
  });
}

async function bridgeCall(rpcMethod, params = {}, legacyHttp = null, timeoutMs = BRIDGE_TIMEOUT_MS) {
  const wsReady = await bridgeClient.ensureConnected(400);
  if (wsReady) {
    const res = await bridgeClient.rpc(rpcMethod, params, timeoutMs);
    if (res.reachable) return res;
  }
  if (legacyHttp) {
    const [httpMethod, route] = legacyHttp;
    return await httpFallbackRequest(httpMethod, route, httpMethod === "GET" ? null : params, timeoutMs);
  }
  return {
    reachable: false,
    error: `WebSocket bridge not connected at ws://${BRIDGE_HOST}:${BRIDGE_WS_PORT}`,
    hint: "Open Godot 4 Editor with Godot Antigravity MCP v3.2 enabled.",
  };
}

// ============================================================================
// Process Execution, Cross-Platform Godot & Android ADB Discovery
// ============================================================================

function execAsync(command, args, timeoutMs = 15000, cwd = undefined) {
  return new Promise((resolve) => {
    let stdout = "";
    let stderr = "";
    let timedOut = false;
    let settled = false;
    let child;
    try {
      child = spawn(command, args, { windowsHide: true, cwd });
    } catch (err) {
      resolve({ status: -1, signal: null, timedOut: false, stdout: "", stderr: err.message });
      return;
    }
    const timer = setTimeout(() => {
      timedOut = true;
      try { child.kill("SIGKILL"); } catch {}
    }, timeoutMs);
    child.stdout?.on("data", (d) => { stdout += d.toString("utf8"); });
    child.stderr?.on("data", (d) => { stderr += d.toString("utf8"); });
    child.on("error", (err) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      resolve({ status: -1, signal: null, timedOut, stdout, stderr: stderr || err.message });
    });
    child.on("close", (code, signal) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      resolve({ status: code, signal, timedOut, stdout, stderr });
    });
  });
}

function execBinaryAsync(command, args, timeoutMs = 15000) {
  return new Promise((resolve) => {
    const chunks = [];
    let stderr = "";
    let timedOut = false;
    let settled = false;
    let child;
    try {
      child = spawn(command, args, { windowsHide: true });
    } catch (err) {
      resolve({ status: -1, timedOut: false, buffer: Buffer.alloc(0), stderr: err.message });
      return;
    }
    const timer = setTimeout(() => {
      timedOut = true;
      try { child.kill("SIGKILL"); } catch {}
    }, timeoutMs);
    child.stdout?.on("data", (d) => chunks.push(d));
    child.stderr?.on("data", (d) => { stderr += d.toString("utf8"); });
    child.on("error", (err) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      resolve({ status: -1, timedOut, buffer: Buffer.alloc(0), stderr: stderr || err.message });
    });
    child.on("close", (code) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      resolve({ status: code, timedOut, buffer: Buffer.concat(chunks), stderr });
    });
  });
}

function getGodotUserDataRoot() {
  if (process.platform === "win32") {
    const appData = process.env.APPDATA || path.join(os.homedir(), "AppData", "Roaming");
    return path.join(appData, "Godot");
  }
  if (process.platform === "darwin") {
    return path.join(os.homedir(), "Library", "Application Support", "Godot");
  }
  const xdg = process.env.XDG_DATA_HOME || path.join(os.homedir(), ".local", "share");
  return path.join(xdg, "godot");
}

function scanDirectoryForGodot(dirPath) {
  if (!dirPath || !fs.existsSync(dirPath)) return [];
  const found = [];
  try {
    for (const entry of fs.readdirSync(dirPath, { withFileTypes: true })) {
      const full = path.join(dirPath, entry.name);
      if (entry.isFile() && /^godot.*\.(exe|appimage|bin)$/i.test(entry.name)) found.push(full);
      else if (entry.isDirectory() && /godot/i.test(entry.name)) {
        for (const sub of fs.readdirSync(full, { withFileTypes: true })) {
          if (sub.isFile() && /^godot.*\.exe$/i.test(sub.name)) found.push(path.join(full, sub.name));
        }
      }
    }
  } catch {}
  return found;
}

async function resolveGodotExecutables() {
  let consoleBin = process.env.GODOT_PATH && fs.existsSync(process.env.GODOT_PATH) ? process.env.GODOT_PATH : null;
  let guiBin = process.env.GODOT_GUI_PATH && fs.existsSync(process.env.GODOT_GUI_PATH) ? process.env.GODOT_GUI_PATH : null;

  if (!consoleBin || !guiBin) {
    for (const cmd of ["godot4", "godot", "godot-mono"]) {
      const res = await execAsync(cmd, ["--version"], 3000);
      if (res.status === 0) {
        if (!consoleBin) consoleBin = cmd;
        if (!guiBin) guiBin = cmd;
        break;
      }
    }
  }

  if (!consoleBin || !guiBin) {
    const candidates = [];
    if (process.platform === "win32") {
      candidates.push(
        ...scanDirectoryForGodot(path.join(os.homedir(), "Desktop")),
        ...scanDirectoryForGodot("C:\\Godot"),
        ...scanDirectoryForGodot("C:\\Program Files\\Godot"),
        ...scanDirectoryForGodot(path.join(os.homedir(), "scoop", "shims"))
      );
    } else if (process.platform === "darwin") {
      for (const p of [
        "/Applications/Godot.app/Contents/MacOS/Godot",
        "/Applications/Godot_mono.app/Contents/MacOS/Godot",
        path.join(os.homedir(), "Applications", "Godot.app", "Contents", "MacOS", "Godot"),
        "/opt/homebrew/bin/godot",
      ]) if (fs.existsSync(p)) candidates.push(p);
    } else {
      for (const p of ["/usr/bin/godot4", "/usr/bin/godot", "/usr/local/bin/godot", path.join(os.homedir(), ".local", "bin", "godot")]) {
        if (fs.existsSync(p)) candidates.push(p);
      }
    }
    if (!consoleBin) consoleBin = candidates.find((p) => /_console\.exe$/i.test(p)) || candidates[0] || null;
    if (!guiBin) guiBin = candidates.find((p) => !/_console\.exe$/i.test(p)) || consoleBin;
  }

  if (!guiBin && consoleBin) {
    const derived = consoleBin.replace(/_console\.exe$/i, ".exe");
    guiBin = fs.existsSync(derived) ? derived : consoleBin;
  }
  return { consoleBin, guiBin };
}

async function resolveAndroidTools() {
  let sdkDir = process.env.ANDROID_HOME || process.env.ANDROID_SDK_ROOT || "";
  let editorInfo = null;
  if (bridgeClient.connected) {
    const res = await bridgeCall("android.editor_info", {}, ["GET", "/android/info"], 3000);
    if (res?.reachable && res.data?.ok) {
      editorInfo = res.data;
      if (!sdkDir && res.data.android_sdk_path) sdkDir = res.data.android_sdk_path;
    }
  }

  const isWin = process.platform === "win32";
  const adbExe = isWin ? "adb.exe" : "adb";
  const emuExe = isWin ? "emulator.exe" : "emulator";
  const sdkCandidates = [sdkDir].filter(Boolean);

  if (isWin) {
    const localApp = process.env.LOCALAPPDATA || path.join(os.homedir(), "AppData", "Local");
    sdkCandidates.push(path.join(localApp, "Android", "Sdk"));
  } else if (process.platform === "darwin") {
    sdkCandidates.push(path.join(os.homedir(), "Library", "Android", "sdk"));
  } else {
    sdkCandidates.push(path.join(os.homedir(), "Android", "Sdk"));
  }

  let adbBin = process.env.ADB_PATH && fs.existsSync(process.env.ADB_PATH) ? process.env.ADB_PATH : null;
  let emulatorBin = null;
  let resolvedSdk = null;

  for (const dir of sdkCandidates) {
    const candAdb = path.join(dir, "platform-tools", adbExe);
    const candEmu = path.join(dir, "emulator", emuExe);
    if (!adbBin && fs.existsSync(candAdb)) { adbBin = candAdb; resolvedSdk = dir; }
    if (!emulatorBin && fs.existsSync(candEmu)) emulatorBin = candEmu;
  }

  if (!adbBin) {
    const r = await execAsync("adb", ["version"], 3000);
    if (r.status === 0) adbBin = "adb";
  }
  if (!emulatorBin) {
    const r = await execAsync("emulator", ["-version"], 3000);
    if (r.status === 0) emulatorBin = "emulator";
  }

  return { adbBin, emulatorBin, sdkDir: resolvedSdk || sdkDir || null, editorInfo };
}

function parseAndroidPresetsFromDisk(projectPath) {
  if (!projectPath) return [];
  const cfgPath = path.join(projectPath, "export_presets.cfg");
  if (!fs.existsSync(cfgPath)) return [];
  const text = fs.readFileSync(cfgPath, "utf8");
  const presets = [];
  let cur = null;
  let inOptions = false;

  for (const rawLine of text.split(/\r?\n/)) {
    const line = rawLine.trim();
    const secPreset = line.match(/^\[preset\.(\d+)\]$/);
    if (secPreset) {
      cur = { index: Number(secPreset[1]), platform: "", name: "", export_path: "", package_name: "", use_gradle_build: false, export_format: "apk" };
      presets.push(cur);
      inOptions = false;
      continue;
    }
    const secOpt = line.match(/^\[preset\.(\d+)\.options\]$/);
    if (secOpt) {
      cur = presets.find((p) => p.index === Number(secOpt[1])) || null;
      inOptions = Boolean(cur);
      continue;
    }
    if (!cur) continue;
    const kv = line.match(/^([a-zA-Z0-9_/]+)=(.+)$/);
    if (!kv) continue;
    const key = kv[1];
    const val = kv[2].replace(/^"|"$/g, "");
    if (!inOptions) {
      if (key === "name" || key === "platform" || key === "export_path") cur[key] = val;
    } else {
      if (key === "package/unique_name") cur.package_name = val;
      if (key === "gradle_build/use_gradle_build") cur.use_gradle_build = val === "true";
      if (key === "gradle_build/export_format") cur.export_format = val === "1" ? "aab" : "apk";
    }
  }
  return presets.filter((p) => p.platform.toLowerCase() === "android");
}

function resolveProjectPath(args = {}) {
  if (args.project_path) return path.resolve(String(args.project_path));
  const livePath = bridgeClient.liveState?.health?.project_path;
  if (livePath) return path.resolve(String(livePath));
  return null;
}

function normalizeProjectKey(p) {
  const resolved = path.resolve(String(p || ""));
  return process.platform === "win32" ? resolved.toLowerCase() : resolved;
}

async function listAdbDevices(adbBin) {
  const res = await execAsync(adbBin, ["devices", "-l"], 8000);
  if (res.status !== 0) throw new Error(res.stderr || "adb devices failed");
  const devices = [];
  for (const rawLine of res.stdout.split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line || line.startsWith("List of devices") || line.startsWith("*")) continue;
    const parts = line.split(/\s+/);
    if (parts.length < 2) continue;
    const serial = parts[0];
    const state = parts[1];
    const meta = {};
    for (const tok of parts.slice(2)) {
      const idx = tok.indexOf(":");
      if (idx > 0) meta[tok.slice(0, idx)] = tok.slice(idx + 1);
    }
    const dev = {
      serial,
      state,
      is_emulator: serial.startsWith("emulator-"),
      transport: serial.includes(":") && !serial.startsWith("emulator-") ? "wifi" : (serial.startsWith("emulator-") ? "emulator" : "usb"),
      model: meta.model || "",
      device: meta.device || "",
      product: meta.product || "",
    };
    if (state === "device") {
      const [propsRes, wmRes, batRes] = await Promise.all([
        execAsync(adbBin, ["-s", serial, "shell", "getprop ro.product.manufacturer; getprop ro.product.model; getprop ro.build.version.release; getprop ro.build.version.sdk; getprop ro.product.cpu.abi"], 5000),
        execAsync(adbBin, ["-s", serial, "shell", "wm size"], 4000),
        execAsync(adbBin, ["-s", serial, "shell", "dumpsys battery"], 4000),
      ]);
      const propLines = propsRes.stdout.split(/\r?\n/).map((s) => s.trim());
      if (propLines[0]) dev.manufacturer = propLines[0];
      if (propLines[1]) dev.model = propLines[1];
      if (propLines[2]) dev.android_version = propLines[2];
      if (propLines[3]) dev.api_level = Number(propLines[3]) || propLines[3];
      if (propLines[4]) dev.abi = propLines[4];
      const wmMatch = wmRes.stdout.match(/Physical size:\s*([^\r\n]+)/i);
      if (wmMatch) dev.screen_size = wmMatch[1].trim();
      const lvlMatch = batRes.stdout.match(/level:\s*(\d+)/i);
      const tempMatch = batRes.stdout.match(/temperature:\s*(\d+)/i);
      if (lvlMatch) dev.battery_pct = Number(lvlMatch[1]);
      if (tempMatch) dev.battery_temp_c = Math.round(Number(tempMatch[1])) / 10;
    } else if (state === "unauthorized") {
      dev.hint = "Device is unauthorized. Unlock the phone and tap 'Allow USB debugging' on the RSA prompt.";
    } else if (state === "offline") {
      dev.hint = "Device is offline. Unplug/replug USB or run 'adb reconnect'.";
    }
    devices.push(dev);
  }
  return devices;
}

async function resolveTargetSerial(adbBin, requestedSerial) {
  if (requestedSerial) return String(requestedSerial).trim();
  const devices = await listAdbDevices(adbBin);
  const ready = devices.filter((d) => d.state === "device");
  if (ready.length === 1) return ready[0].serial;
  if (ready.length === 0) {
    const unauth = devices.find((d) => d.state === "unauthorized");
    if (unauth) throw new Error(`Device ${unauth.serial} is unauthorized. Unlock phone and accept the USB debugging RSA dialog.`);
    throw new Error("No online Android devices or emulators found. Connect a USB-debugging phone or launch an Android Studio AVD.");
  }
  throw new Error(`Multiple Android devices connected (${ready.map((d) => `${d.serial} [${d.model}]`).join(", ")}). Pass 'serial' explicitly.`);
}

function parseAndroidLogcat(rawText) {
  const lines = rawText.split(/\r?\n/);
  const godotErrors = [];
  const godotWarnings = [];
  const javaExceptions = [];
  const nativeCrashes = [];
  const anrs = [];

  let curJavaBlock = [];
  let curNativeBlock = [];
  const flushJava = () => { if (curJavaBlock.length) { javaExceptions.push(curJavaBlock.join("\n")); curJavaBlock = []; } };
  const flushNative = () => { if (curNativeBlock.length) { nativeCrashes.push(curNativeBlock.join("\n")); curNativeBlock = []; } };

  for (const raw of lines) {
    const line = raw.trimEnd();
    if (!line) { flushJava(); flushNative(); continue; }

    if (/AndroidRuntime\s*:|FATAL EXCEPTION/i.test(line)) {
      curJavaBlock.push(line);
      if (curJavaBlock.length >= 25) flushJava();
      continue;
    } else {
      flushJava();
    }

    if (/\bF\s+DEBUG\s*:|\*\*\* \*\*\* \*\*\*|SIGSEGV|SIGABRT|backtrace:|#\d\d pc /i.test(line)) {
      curNativeBlock.push(line);
      if (curNativeBlock.length >= 30) flushNative();
      continue;
    } else {
      flushNative();
    }

    if (/\bANR in\b/i.test(line)) anrs.push(line);
    if (/\bgodot\b/i.test(line) && /(SCRIPT ERROR:|USER ERROR:|ERROR:|Parse Error:|Failed to|Vulkan.*error|Shader.*error)/i.test(line)) {
      godotErrors.push(line);
    } else if (/\bgodot\b/i.test(line) && /WARNING:/i.test(line)) {
      godotWarnings.push(line);
    }
  }
  flushJava();
  flushNative();

  return {
    total_lines: lines.length,
    godot_errors: godotErrors.slice(-60),
    godot_warnings: godotWarnings.slice(-40),
    java_exceptions: javaExceptions.slice(-10),
    native_crashes: nativeCrashes.slice(-6),
    anrs: anrs.slice(-5),
  };
}

/**
 * Clean Godot export wrapper: when `cleanExport` is true, temporarily strips editor-only
 * bridge autoloads (`GodotLiveMCPRuntime`) and `[editor_plugins]` bridge entries from
 * `project.godot` so exported APK/AAB/desktop builds contain zero bridge references,
 * ALWAYS restoring `project.godot` verbatim in `finally`. Also stops lingering Windows
 * Gradle daemons after Gradle builds.
 */
async function runGodotExport({ consoleBin, projectPath, flag, preset, outputPath, cleanExport = false }) {
  const projectFile = path.join(projectPath, "project.godot");
  let originalProjectGodot = null;

  try {
    if (cleanExport && fs.existsSync(projectFile)) {
      originalProjectGodot = fs.readFileSync(projectFile, "utf8");
      const cleanedLines = originalProjectGodot.split(/\r?\n/).filter((line) => {
        if (/^\s*(GodotAntigravityRuntime|GodotLiveMCPRuntime)\s*=/.test(line)) return false;
        return true;
      }).map((line) => {
        if (/^\s*enabled\s*=\s*PackedStringArray\(/.test(line)) {
          const cleaned = line
            .replace(/"res:\/\/addons\/(godot_antigravity_mcp|godot_live_mcp)\/plugin\.cfg"\s*,?\s*/g, "")
            .replace(/,\s*\)/g, ")");
          return cleaned;
        }
        return line;
      });
      fs.writeFileSync(projectFile, cleanedLines.join("\n"), "utf8");
    }

    const absOut = path.isAbsolute(outputPath) ? outputPath : path.resolve(projectPath, outputPath);
    fs.mkdirSync(path.dirname(absOut), { recursive: true });
    const res = await execAsync(consoleBin, ["--headless", "--path", projectPath, flag, preset, absOut], 240000);

    // Prevent Windows GradleDaemon / KotlinCompileDaemon from lingering after Android Gradle builds
    const gradlewBat = path.join(projectPath, "android", "build", "gradlew.bat");
    if (process.platform === "win32" && fs.existsSync(gradlewBat)) {
      await execAsync(gradlewBat, ["--stop"], 15000, path.dirname(gradlewBat));
    }

    const diagnostics = parseGodotDiagnostics(res.stdout, res.stderr);
    return {
      ok: res.status === 0 && fs.existsSync(absOut),
      exit_code: res.status,
      timed_out: res.timedOut,
      clean_export: cleanExport,
      output_path: absOut,
      file_size_bytes: fs.existsSync(absOut) ? fs.statSync(absOut).size : 0,
      errors: diagnostics.errors,
      warnings: diagnostics.warnings,
      stdout: res.stdout,
      stderr: res.stderr,
    };
  } finally {
    if (originalProjectGodot !== null) {
      fs.writeFileSync(projectFile, originalProjectGodot, "utf8");
    }
  }
}

// ============================================================================
// Project Registry, Knowledge Base & File Helpers
// ============================================================================

function getKnownGodotProjects() {
  const cfgPath = path.join(getGodotUserDataRoot(), "projects.cfg");
  if (!fs.existsSync(cfgPath)) return [];
  const text = fs.readFileSync(cfgPath, "utf8");
  const projects = [];
  for (const line of text.split(/\r?\n/)) {
    const match = line.trim().match(/^\[(.+)\]$/);
    if (match) {
      const projPath = match[1];
      projects.push({
        path: projPath,
        exists: fs.existsSync(projPath),
        has_project_godot: fs.existsSync(path.join(projPath, "project.godot")),
        has_bridge_addon:
          fs.existsSync(path.join(projPath, "addons", "godot_antigravity_mcp", "plugin.cfg")) ||
          fs.existsSync(path.join(projPath, "addons", "godot_live_mcp", "plugin.cfg")),
      });
    }
  }
  return projects;
}

function parseGodotDiagnostics(stdout, stderr) {
  const combined = `${stdout || ""}\n${stderr || ""}`;
  const errors = [];
  const warnings = [];
  for (const rawLine of combined.split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line) continue;
    if (/^(ERROR:|SCRIPT ERROR:|Parse Error:|Failed to )/i.test(line) || /\bERROR:\b/.test(line)) errors.push(line);
    else if (/^WARNING:/i.test(line) || /\bWARNING:\b/.test(line)) warnings.push(line);
  }
  return { errors, warnings };
}

function parseProjectNameFromGodotFile(projectPath) {
  const pFile = path.join(projectPath, "project.godot");
  if (!fs.existsSync(pFile)) return null;
  const m = fs.readFileSync(pFile, "utf8").match(/config\/name="([^"]+)"/);
  return m ? m[1] : null;
}

function getMemoryPaths() {
  const root = path.resolve(DEFAULT_MEMORY_DIR);
  return {
    root,
    templatesDir: path.join(root, "templates"),
    screenshotsDir: path.join(root, "screenshots"),
    kbJsonPath: path.join(root, "knowledge_base.json"),
    kbMdPath: path.join(root, "KNOWLEDGE_BASE.md"),
    registryPath: path.join(root, "project_registry.json"),
  };
}

function ensureMemoryDirs() {
  const p = getMemoryPaths();
  fs.mkdirSync(p.root, { recursive: true });
  fs.mkdirSync(p.templatesDir, { recursive: true });
  fs.mkdirSync(p.screenshotsDir, { recursive: true });
  return p;
}

function readJsonFile(filePath, fallback) {
  if (!fs.existsSync(filePath)) return fallback;
  try { return JSON.parse(fs.readFileSync(filePath, "utf8")); } catch { return fallback; }
}

function writeJsonFile(filePath, data) {
  fs.mkdirSync(path.dirname(filePath), { recursive: true });
  fs.writeFileSync(filePath, JSON.stringify(data, null, 2), "utf8");
}

function renderKnowledgeBaseMarkdown(entries) {
  const labels = {
    mistake: "Mistakes to Avoid",
    godot_quirk: "Godot 4.x Quirks & Engine Notes",
    pattern: "Reusable Patterns & Solutions",
    preference: "User Preferences",
    project_insight: "Cross-Project Insights",
  };
  const lines = ["# Godot Antigravity MCP Personal Knowledge Base", "", `> Automatically maintained locally. Total entries: **${entries.length}**`, ""];
  const grouped = new Map();
  for (const e of entries) {
    const cat = e.category || "pattern";
    if (!grouped.has(cat)) grouped.set(cat, []);
    grouped.get(cat).push(e);
  }
  for (const [cat, label] of Object.entries(labels)) {
    const list = grouped.get(cat) || [];
    if (!list.length) continue;
    lines.push(`## ${label}`, "");
    for (const e of list) {
      const tags = Array.isArray(e.tags) && e.tags.length ? ` \`[${e.tags.join(", ")}]\`` : "";
      const proj = e.project ? ` *(Project: ${e.project})*` : "";
      const sev = e.severity ? ` **[${String(e.severity).toUpperCase()}]**` : "";
      lines.push(`### ${e.title}${sev}${tags}${proj}`);
      lines.push(`- **ID:** \`${e.id}\` | **Recalls:** ${e.recall_count || 0} | **Updated:** ${e.updated_at}`);
      if (e.context) lines.push(`- **Context:** ${e.context}`);
      if (e.rule_or_solution) lines.push(`- **Rule / Solution:** ${e.rule_or_solution}`);
      if (e.code_example) lines.push("", "```gdscript", e.code_example.trim(), "```");
      lines.push("");
    }
  }
  return lines.join("\n");
}

function loadKnowledgeBase() {
  const { kbJsonPath } = ensureMemoryDirs();
  const data = readJsonFile(kbJsonPath, { version: 1, entries: [] });
  if (!Array.isArray(data.entries)) data.entries = [];
  return data;
}

function saveKnowledgeBase(data) {
  const { kbJsonPath, kbMdPath } = ensureMemoryDirs();
  writeJsonFile(kbJsonPath, data);
  fs.writeFileSync(kbMdPath, renderKnowledgeBaseMarkdown(data.entries), "utf8");
}

// ============================================================================
// Self-Compacting Memory Brain Engine (Anti-Bloat + Fuzzy Deduplication)
// ============================================================================

const VALID_KB_CATEGORIES = new Set(["mistake", "godot_quirk", "pattern", "preference", "project_insight"]);
const SEVERITY_RANK = { critical: 4, high: 3, medium: 2, info: 1 };
const KB_LIMITS = {
  maxEntries: 60,
  maxTitle: 120,
  maxContext: 220,
  maxSolution: 420,
  maxCode: 550,
  maxTags: 6,
};

function normalizeCategory(cat) {
  const c = String(cat || "").trim().toLowerCase();
  if (VALID_KB_CATEGORIES.has(c)) return c;
  if (c === "bug_fix" || c === "bug" || c === "error" || c === "gotcha") return "mistake";
  if (c === "solution" || c === "recipe" || c === "workflow") return "pattern";
  return "pattern";
}

function trimCap(str, maxLen) {
  const s = String(str || "").replace(/\r\n/g, "\n").replace(/[ \t]+/g, " ").trim();
  if (s.length <= maxLen) return s;
  return `${s.slice(0, Math.max(20, maxLen - 1)).trimEnd()}…`;
}

const KB_FILLER_WORDS = new Set(["godot", "and", "for", "the", "with", "from", "when", "that", "this", "into", "only", "use", "using", "requires", "fix", "true", "false"]);

function kbTokenSet(text) {
  return new Set(
    String(text || "")
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, " ")
      .split(/\s+/)
      .map((w) => (w.length > 4 && w.endsWith("s") ? w.slice(0, -1) : w))
      .filter((w) => w.length >= 3 && !KB_FILLER_WORDS.has(w))
  );
}

function tokenOverlapMetrics(setA, setB) {
  if (!setA.size || !setB.size) return { inter: 0, jaccard: 0, overlap: 0 };
  let inter = 0;
  for (const w of setA) if (setB.has(w)) inter++;
  return {
    inter,
    jaccard: inter / (setA.size + setB.size - inter),
    overlap: inter / Math.min(setA.size, setB.size),
  };
}

function compactKnowledgeBase(kb, opts = {}) {
  const maxEntries = Number(opts.maxEntries || KB_LIMITS.maxEntries);
  const beforeCount = Array.isArray(kb.entries) ? kb.entries.length : 0;
  let removedCorrupt = 0;
  let mergedDuplicates = 0;
  let prunedOverflow = 0;

  // 1. Clean & normalize all entries; drop corrupt "undefined"/empty entries
  const cleaned = [];
  for (const raw of kb.entries || []) {
    if (!raw || typeof raw !== "object") { removedCorrupt++; continue; }
    const title = trimCap(raw.title, KB_LIMITS.maxTitle);
    const solution = trimCap(raw.rule_or_solution, KB_LIMITS.maxSolution);
    if (!title || title.toLowerCase() === "undefined" || !solution || solution.toLowerCase() === "undefined") {
      removedCorrupt++;
      continue;
    }
    const tags = [...new Set(
      (Array.isArray(raw.tags) ? raw.tags : [])
        .map((t) => String(t || "").trim().toLowerCase())
        .filter((t) => t && t !== "undefined")
    )].slice(0, KB_LIMITS.maxTags);

    cleaned.push({
      id: String(raw.id || `entry-${crypto.randomBytes(3).toString("hex")}`),
      category: normalizeCategory(raw.category),
      title,
      context: trimCap(raw.context, KB_LIMITS.maxContext),
      rule_or_solution: solution,
      code_example: trimCap(raw.code_example, KB_LIMITS.maxCode),
      tags,
      project: trimCap(raw.project, 60),
      severity: SEVERITY_RANK[raw.severity] ? raw.severity : "info",
      recall_count: Math.max(0, Number(raw.recall_count || 0)),
      created_at: raw.created_at || new Date().toISOString(),
      updated_at: raw.updated_at || new Date().toISOString(),
    });
  }

  // 2. Fuzzy deduplication within same category (Jaccard >= 0.50 or Overlap >= 0.65 with >= 4 shared tokens)
  const merged = [];
  const tokenCache = [];
  for (const entry of cleaned) {
    const eTokens = kbTokenSet(`${entry.title} ${entry.tags.join(" ")}`);
    let dupIdx = -1;
    for (let i = 0; i < merged.length; i++) {
      if (merged[i].category !== entry.category) continue;
      if (merged[i].title.toLowerCase() === entry.title.toLowerCase()) { dupIdx = i; break; }
      const m = tokenOverlapMetrics(eTokens, tokenCache[i]);
      if (m.jaccard >= 0.50 || (m.inter >= 4 && m.overlap >= 0.65)) { dupIdx = i; break; }
    }
    if (dupIdx === -1) {
      merged.push(entry);
      tokenCache.push(eTokens);
    } else {
      mergedDuplicates++;
      const prev = merged[dupIdx];
      const keepNewer = String(entry.updated_at) >= String(prev.updated_at);
      const bestSev = (SEVERITY_RANK[entry.severity] || 1) >= (SEVERITY_RANK[prev.severity] || 1) ? entry.severity : prev.severity;
      const unionTags = [...new Set([...prev.tags, ...entry.tags])].slice(0, KB_LIMITS.maxTags);
      merged[dupIdx] = {
        ...prev,
        title: (keepNewer && entry.title.length >= prev.title.length * 0.7) ? entry.title : prev.title,
        context: (entry.context.length > prev.context.length ? entry.context : prev.context),
        rule_or_solution: (keepNewer ? entry.rule_or_solution : prev.rule_or_solution) || prev.rule_or_solution,
        code_example: entry.code_example || prev.code_example,
        tags: unionTags,
        severity: bestSev,
        recall_count: (prev.recall_count || 0) + (entry.recall_count || 0),
        updated_at: keepNewer ? entry.updated_at : prev.updated_at,
      };
      tokenCache[dupIdx] = kbTokenSet(`${merged[dupIdx].title} ${merged[dupIdx].tags.join(" ")}`);
    }
  }

  // 3. Enforce soft cap (never prune critical/high/preference entries)
  if (merged.length > maxEntries) {
    const protectedEntries = merged.filter((e) => e.severity === "critical" || e.severity === "high" || e.category === "preference");
    const prunable = merged.filter((e) => !(e.severity === "critical" || e.severity === "high" || e.category === "preference"));
    prunable.sort((a, b) => (b.recall_count - a.recall_count) || String(b.updated_at).localeCompare(String(a.updated_at)));
    const allowedPrunable = Math.max(0, maxEntries - protectedEntries.length);
    prunedOverflow = Math.max(0, prunable.length - allowedPrunable);
    kb.entries = [...protectedEntries, ...prunable.slice(0, allowedPrunable)];
  } else {
    kb.entries = merged;
  }

  // Sort cleanly: critical/high first, then recall_count desc, then updated_at desc
  kb.entries.sort((a, b) =>
    ((SEVERITY_RANK[b.severity] || 1) - (SEVERITY_RANK[a.severity] || 1)) ||
    ((b.recall_count || 0) - (a.recall_count || 0)) ||
    String(b.updated_at).localeCompare(String(a.updated_at))
  );

  return {
    before_entries: beforeCount,
    after_entries: kb.entries.length,
    removed_corrupt: removedCorrupt,
    merged_duplicates: mergedDuplicates,
    pruned_overflow: prunedOverflow,
  };
}

function compactProjectProfile(profile) {
  const dedup = (arr, cap, maxItemLen = 140) =>
    [...new Set((Array.isArray(arr) ? arr : []).map((x) => trimCap(x, maxItemLen)).filter(Boolean))].slice(0, cap);
  return {
    ...profile,
    architecture_notes: trimCap(profile.architecture_notes, 650),
    systems: dedup(profile.systems, 15, 80),
    key_files: dedup(profile.key_files, 15, 120),
    lessons: dedup(profile.lessons, 12, 220),
  };
}

function loadProjectRegistry() {
  const { registryPath } = ensureMemoryDirs();
  const data = readJsonFile(registryPath, { version: 1, projects: {} });
  if (!data.projects || typeof data.projects !== "object") data.projects = {};
  // Normalize Windows case-insensitive duplicates cleanly
  const normalized = {};
  let changed = false;
  for (const [k, v] of Object.entries(data.projects)) {
    const nk = normalizeProjectKey(k);
    if (nk !== k) changed = true;
    if (!normalized[nk] || String(v.updated_at || "") >= String(normalized[nk].updated_at || "")) {
      normalized[nk] = { ...v, project_path: path.resolve(v.project_path || k) };
    } else {
      changed = true;
    }
  }
  data.projects = normalized;
  if (changed) saveProjectRegistry(data);
  return data;
}

function saveProjectRegistry(data) {
  const { registryPath } = ensureMemoryDirs();
  writeJsonFile(registryPath, data);
}

function enableAddonInProjectGodot(projectPath, folderName = DEFAULT_ADDON_FOLDER_NAME) {
  const projectFile = path.join(projectPath, "project.godot");
  if (!fs.existsSync(projectFile)) throw new Error(`project.godot not found in ${projectPath}`);
  const cfgResPath = `res://addons/${folderName}/plugin.cfg`;
  const pluginEntry = `"${cfgResPath}"`;
  const raw = fs.readFileSync(projectFile, "utf8");
  const lines = raw.split(/\r?\n/);

  const sectionIdx = lines.findIndex((l) => l.trim() === "[editor_plugins]");
  if (sectionIdx === -1) {
    fs.writeFileSync(projectFile, `${raw.trimEnd()}\n\n[editor_plugins]\n\nenabled=PackedStringArray(${pluginEntry})\n`, "utf8");
    return;
  }
  let nextSectionIdx = lines.length;
  for (let i = sectionIdx + 1; i < lines.length; i++) {
    if (/^\[.+\]$/.test(lines[i].trim())) { nextSectionIdx = i; break; }
  }
  let enabledLineIdx = -1;
  for (let i = sectionIdx + 1; i < nextSectionIdx; i++) {
    if (lines[i].trim().startsWith("enabled=")) { enabledLineIdx = i; break; }
  }
  if (enabledLineIdx === -1) {
    lines.splice(sectionIdx + 1, 0, `enabled=PackedStringArray(${pluginEntry})`);
  } else {
    // Clean legacy bridge plugin entries if upgrading to godot_antigravity_mcp
    if (folderName === "godot_antigravity_mcp") {
      lines[enabledLineIdx] = lines[enabledLineIdx]
        .replace(/"res:\/\/addons\/(godot_live_mcp)\/plugin\.cfg"\s*,?\s*/g, "")
        .replace(/,\s*\)/g, ")");
    }
    if (!lines[enabledLineIdx].includes(cfgResPath)) {
      const m = lines[enabledLineIdx].match(/^enabled=PackedStringArray\((.*)\)$/);
      if (m) {
        const inner = m[1].trim();
        lines[enabledLineIdx] = inner ? `enabled=PackedStringArray(${inner}, ${pluginEntry})` : `enabled=PackedStringArray(${pluginEntry})`;
      } else {
        lines[enabledLineIdx] = `enabled=PackedStringArray(${pluginEntry})`;
      }
    }
  }
  fs.writeFileSync(projectFile, lines.join("\n"), "utf8");
}

function copyDirRecursive(src, dest) {
  fs.mkdirSync(dest, { recursive: true });
  for (const entry of fs.readdirSync(src, { withFileTypes: true })) {
    if (entry.name.endsWith(".uid") || entry.name.endsWith(".import")) continue;
    const srcPath = path.join(src, entry.name);
    const destPath = path.join(dest, entry.name);
    if (entry.isDirectory()) copyDirRecursive(srcPath, destPath);
    else fs.copyFileSync(srcPath, destPath);
  }
}

function listProjectFilesRecursive(rootDir, currentDir = rootDir, results = [], allowedSet = null) {
  const defaultExts = new Set([
    ".tscn", ".scn", ".gd", ".tres", ".res", ".gdshader", ".cfg", ".json",
    ".godot", ".png", ".svg", ".webp", ".wav", ".ogg", ".mp3", ".glb", ".gltf", ".ttf", ".otf",
  ]);
  const exts = allowedSet || defaultExts;
  for (const entry of fs.readdirSync(currentDir, { withFileTypes: true })) {
    if (entry.name === ".godot" || entry.name === ".git" || entry.name === "node_modules") continue;
    const fullPath = path.join(currentDir, entry.name);
    if (entry.isDirectory()) listProjectFilesRecursive(rootDir, fullPath, results, exts);
    else {
      const ext = path.extname(entry.name).toLowerCase();
      if (exts.has(ext) || (!allowedSet && entry.name === "project.godot")) {
        results.push(`res://${path.relative(rootDir, fullPath).replace(/\\/g, "/")}`);
      }
    }
  }
  return results;
}

// ============================================================================
// MCP Brain: Error-to-Memory Matcher, GDScript Outline & Project X-Ray
// ============================================================================

const MATCH_STOPWORDS = new Set([
  "error", "warning", "script", "line", "file", "godot", "node", "failed", "cannot", "invalid",
  "null", "value", "type", "from", "with", "that", "this", "have", "been", "when", "does", "exist",
  "found", "expected", "unexpected", "return", "function", "method", "property", "resource", "scene",
  "path", "true", "false", "string", "object", "array", "dictionary", "int", "float", "void",
]);

function matchKnownSolutions(errorTexts, maxResults = 3) {
  const raw = Array.isArray(errorTexts) ? errorTexts.filter(Boolean).join(" ") : String(errorTexts || "");
  if (!raw.trim()) return [];
  const kb = loadKnowledgeBase();
  if (!kb.entries.length) return [];

  const tokens = [...new Set(
    raw.toLowerCase().match(/[a-z][a-z0-9_]{2,}/g) || []
  )].filter((t) => !MATCH_STOPWORDS.has(t));
  if (!tokens.length) return [];

  const scored = [];
  for (const entry of kb.entries) {
    const titleHay = String(entry.title || "").toLowerCase();
    const tagHay = (entry.tags || []).join(" ").toLowerCase();
    const bodyHay = `${entry.context || ""} ${entry.rule_or_solution || ""} ${entry.code_example || ""}`.toLowerCase();
    let score = 0;
    const matchedTokens = [];
    for (const tok of tokens) {
      let hit = false;
      if (titleHay.includes(tok)) { score += 4; hit = true; }
      if (tagHay.includes(tok)) { score += 3; hit = true; }
      if (bodyHay.includes(tok)) { score += 1; hit = true; }
      if (hit) matchedTokens.push(tok);
    }
    if (score >= 4) {
      if (entry.severity === "critical") score += 2;
      else if (entry.severity === "high") score += 1;
      scored.push({
        id: entry.id,
        title: entry.title,
        category: entry.category,
        severity: entry.severity || "info",
        rule_or_solution: entry.rule_or_solution,
        matched_keywords: matchedTokens.slice(0, 6),
        score,
      });
    }
  }
  scored.sort((a, b) => b.score - a.score);
  return scored.slice(0, maxResults);
}

function parseGdscriptOutline(content, resPath = "") {
  const lines = String(content || "").split(/\r?\n/);
  const outline = {
    path: resPath,
    line_count: lines.length,
    is_tool: false,
    class_name: null,
    extends: null,
    signals: [],
    enums: [],
    consts: [],
    exports: [],
    onreadys: [],
    functions: [],
    dependencies: [],
  };
  const depSet = new Set();

  for (let i = 0; i < lines.length; i++) {
    const lineNo = i + 1;
    const trimmed = lines[i].trim();
    if (!trimmed || trimmed.startsWith("#")) continue;

    if (trimmed === "@tool") { outline.is_tool = true; continue; }
    let m;
    if ((m = trimmed.match(/^class_name\s+([A-Za-z_][A-Za-z0-9_]*)/))) { outline.class_name = m[1]; continue; }
    if ((m = trimmed.match(/^extends\s+([^\s#]+)/))) { outline.extends = m[1]; continue; }
    if ((m = trimmed.match(/^signal\s+([A-Za-z_][A-Za-z0-9_]*)(\([^)]*\))?/))) {
      outline.signals.push({ name: m[1], params: m[2] || "()", line: lineNo });
      continue;
    }
    if ((m = trimmed.match(/^enum\s+([A-Za-z_][A-Za-z0-9_]*)?/))) {
      outline.enums.push({ name: m[1] || "(anonymous)", line: lineNo });
      continue;
    }
    if ((m = trimmed.match(/^const\s+([A-Za-z_][A-Za-z0-9_]*)/))) {
      outline.consts.push({ name: m[1], line: lineNo });
    }
    if (trimmed.startsWith("@export")) {
      const vm = trimmed.match(/\bvar\s+([A-Za-z_][A-Za-z0-9_]*)(?:\s*:\s*([^=#\s]+))?/);
      if (vm) outline.exports.push({ name: vm[1], type: vm[2] || "Variant", line: lineNo });
    }
    if (trimmed.startsWith("@onready")) {
      const vm = trimmed.match(/\bvar\s+([A-Za-z_][A-Za-z0-9_]*)(?:\s*:\s*([^=#\s]+))?/);
      if (vm) outline.onreadys.push({ name: vm[1], type: vm[2] || "Variant", line: lineNo });
    }
    if ((m = trimmed.match(/^(static\s+)?func\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(([^)]*)\)(?:\s*->\s*([^:\s#]+))?/))) {
      outline.functions.push({
        name: m[2],
        static: Boolean(m[1]),
        args: m[3].trim(),
        return_type: m[4] || "Variant",
        line: lineNo,
      });
    }
    const depMatches = trimmed.matchAll(/\b(?:preload|load)\s*\(\s*["'](res:\/\/[^"']+)["']\s*\)/g);
    for (const dm of depMatches) depSet.add(dm[1]);
  }
  outline.dependencies = [...depSet];
  return outline;
}

async function diagnoseGodotProject(projectPath) {
  const projFile = path.join(projectPath, "project.godot");
  if (!fs.existsSync(projFile)) throw new Error(`project.godot not found in ${projectPath}`);

  const rawProj = fs.readFileSync(projFile, "utf8");
  const lines = rawProj.split(/\r?\n/);
  let section = "";
  let projectName = "";
  let mainScene = "";
  let features = "";
  const autoloads = [];
  const enabledPlugins = [];
  const issues = [];

  for (let i = 0; i < lines.length; i++) {
    const t = lines[i].trim();
    if (!t || t.startsWith(";")) continue;
    const sec = t.match(/^\[(.+)\]$/);
    if (sec) { section = sec[1]; continue; }
    if (section === "application") {
      const nm = t.match(/^config\/name="([^"]+)"/);
      if (nm) projectName = nm[1];
      const ms = t.match(/^run\/main_scene="([^"]+)"/);
      if (ms) mainScene = ms[1];
      const ft = t.match(/^config\/features=(.+)$/);
      if (ft) features = ft[1];
    } else if (section === "autoload") {
      const am = t.match(/^([A-Za-z0-9_]+)="\*?([^"]+)"/);
      if (am) {
        autoloads.push({ name: am[1], path: am[2] });
        if (am[1] === "GodotLiveMCPRuntime") {
          issues.push({ severity: "warning", category: "legacy_bridge", file: "project.godot", line: i + 1, message: "Legacy GodotLiveMCPRuntime autoload found; upgrade addon to Godot Antigravity MCP." });
        }
        if (am[2].startsWith("res://")) {
          const absTarget = path.join(projectPath, am[2].slice(6));
          if (!fs.existsSync(absTarget)) {
            issues.push({ severity: "error", category: "broken_reference", file: "project.godot", line: i + 1, message: `Autoload '${am[1]}' points to missing file: ${am[2]}` });
          }
        }
      }
    } else if (section === "editor_plugins") {
      const pm = t.match(/^enabled=PackedStringArray\((.*)\)$/);
      if (pm) {
        for (const m of pm[1].matchAll(/"([^"]+)"/g)) {
          enabledPlugins.push(m[1]);
          if (m[1].startsWith("res://")) {
            const absP = path.join(projectPath, m[1].slice(6));
            if (!fs.existsSync(absP)) {
              issues.push({ severity: "error", category: "broken_reference", file: "project.godot", line: i + 1, message: `Enabled plugin missing on disk: ${m[1]}` });
            }
          }
          if (m[1].includes("godot_live_mcp")) {
            issues.push({ severity: "info", category: "legacy_bridge", file: "project.godot", line: i + 1, message: `Legacy bridge plugin path enabled (${m[1]}). Upgrade to addons/godot_antigravity_mcp.` });
          }
        }
      }
    }
  }

  if (mainScene && mainScene.startsWith("res://") && !fs.existsSync(path.join(projectPath, mainScene.slice(6)))) {
    issues.push({ severity: "error", category: "broken_reference", file: "project.godot", line: 1, message: `Main scene missing on disk: ${mainScene}` });
  }

  // Scan GDScript files (excluding our own addon folder) for Godot 3 APIs & broken preload/load res:// paths
  const allFiles = listProjectFilesRecursive(projectPath);
  const gdFiles = allFiles.filter((f) => f.endsWith(".gd") && !f.startsWith("res://addons/godot_antigravity_mcp/")).slice(0, 350);
  const tscnFiles = allFiles.filter((f) => f.endsWith(".tscn"));

  const godot3Checks = [
    { re: /^\s*export\s+var\b/, msg: "Godot 3 syntax 'export var' — use '@export var' in Godot 4." },
    { re: /^\s*onready\s+var\b/, msg: "Godot 3 syntax 'onready var' — use '@onready var' in Godot 4." },
    { re: /\bKinematicBody(2D|3D)\b/, msg: "Godot 3 class 'KinematicBody' — use 'CharacterBody2D/3D' in Godot 4." },
    { re: /\bextends\s+Spatial\b/, msg: "Godot 3 class 'Spatial' — use 'Node3D' in Godot 4." },
    { re: /\bget_editor_interface\s*\(/, msg: "Godot 3 API 'get_editor_interface()' — use 'EditorInterface' singleton in Godot 4." },
    { re: /\.instance\s*\(\s*\)/, msg: "Godot 3 method '.instance()' — use '.instantiate()' in Godot 4." },
    { re: /\byield\s*\(/, msg: "Godot 3 keyword 'yield()' — use 'await' in Godot 4." },
  ];

  for (const resPath of gdFiles) {
    const abs = path.join(projectPath, resPath.slice(6));
    let txt = "";
    try { txt = fs.readFileSync(abs, "utf8"); } catch { continue; }
    const gLines = txt.split(/\r?\n/);
    for (let i = 0; i < gLines.length; i++) {
      const l = gLines[i];
      const trimmed = l.trim();
      if (!trimmed || trimmed.startsWith("#")) continue;
      for (const chk of godot3Checks) {
        if (chk.re.test(l)) {
          issues.push({ severity: "error", category: "godot3_api", file: resPath, line: i + 1, message: chk.msg });
        }
      }
      for (const dm of trimmed.matchAll(/\b(?:preload|load)\s*\(\s*["'](res:\/\/[^"']+)["']\s*\)/g)) {
        const depRes = dm[1];
        if (!fs.existsSync(path.join(projectPath, depRes.slice(6)))) {
          issues.push({ severity: "error", category: "broken_reference", file: resPath, line: i + 1, message: `Missing referenced resource: ${depRes}` });
        }
      }
    }
  }

  const androidTools = await resolveAndroidTools();
  const androidPresets = parseAndroidPresetsFromDisk(projectPath);
  const errorCount = issues.filter((x) => x.severity === "error").length;
  const warnCount = issues.filter((x) => x.severity === "warning").length;
  const healthScore = Math.max(0, 100 - errorCount * 15 - warnCount * 5);

  const issueSummaryText = issues.map((x) => `${x.category} ${x.message}`).join(" ");
  const suggestedFixes = matchKnownSolutions(issueSummaryText, 4);

  return {
    ok: true,
    project_name: projectName || path.basename(projectPath),
    project_path: projectPath,
    health_score: healthScore,
    summary: {
      total_files: allFiles.length,
      scripts_scanned: gdFiles.length,
      scenes_count: tscnFiles.length,
      autoloads_count: autoloads.length,
      enabled_plugins: enabledPlugins,
      main_scene: mainScene || "(not set)",
      features,
      errors: errorCount,
      warnings: warnCount,
      bridge_connected: bridgeClient.connected,
      live_bridge_errors: bridgeClient.liveState?.health?.error_count ?? 0,
    },
    autoloads,
    android: {
      adb_ready: Boolean(androidTools.adbBin),
      presets_count: androidPresets.length,
      presets: androidPresets,
    },
    issues: issues.slice(0, 80),
    suggested_known_fixes: suggestedFixes,
  };
}

// ============================================================================
// MCP Tool Definitions (49 Tools)
// ============================================================================

const TOOLS = [
  // --- Core, Diagnostics & CLI (10) ---
  {
    name: "godot_status",
    description: "Check Godot 4 binaries, live WebSocket bridge status & latency, Android SDK/ADB availability, cached live Editor state, known projects, and personal memory stats.",
    inputSchema: { type: "object", properties: {}, additionalProperties: false },
  },
  {
    name: "godot_project_diagnose",
    description: "Run an instant whole-project architectural X-ray & health check: audits project.godot, autoloads, plugins, broken res:// references, Godot 3 legacy API leaks, Android export readiness, and automatically suggests matching fixes from local memory.",
    inputSchema: {
      type: "object",
      properties: {
        project_path: { type: "string", description: "Optional Godot project path (auto-uses the open Editor project if omitted)." },
      },
      additionalProperties: false,
    },
  },
  {
    name: "godot_create_project",
    description: "Create a new Godot 4 project with project.godot, optional main.tscn, and optional v3.2 Godot Antigravity MCP addon.",
    inputSchema: {
      type: "object",
      properties: {
        project_path: { type: "string" },
        project_name: { type: "string" },
        create_main_scene: { type: "boolean" },
        root_type: { type: "string" },
        install_addon: { type: "boolean" },
      },
      required: ["project_path", "project_name"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_install_editor_addon",
    description: "Install or upgrade the bundled v3.2 Godot Antigravity MCP EditorPlugin into a Godot 4 project, migrating legacy bridge entries cleanly in project.godot.",
    inputSchema: {
      type: "object",
      properties: { project_path: { type: "string" } },
      required: ["project_path"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_list_project_files",
    description: "Recursively list project files as res:// paths with optional subdir or extension filters (auto-uses open Editor project if project_path is omitted).",
    inputSchema: {
      type: "object",
      properties: {
        project_path: { type: "string" },
        subdir: { type: "string" },
        extensions: { type: "array", items: { type: "string" } },
      },
      additionalProperties: false,
    },
  },
  {
    name: "godot_launch_editor",
    description: "Launch the Godot 4 GUI Editor detached for a project.",
    inputSchema: {
      type: "object",
      properties: { project_path: { type: "string" } },
      required: ["project_path"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_run_project",
    description: "Run a Godot 4 project or scene asynchronously via CLI and return stdout, stderr, exit code, and parsed errors/warnings.",
    inputSchema: {
      type: "object",
      properties: {
        project_path: { type: "string" },
        scene: { type: "string" },
        headless: { type: "boolean" },
        timeout_seconds: { type: "number" },
      },
      additionalProperties: false,
    },
  },
  {
    name: "godot_validate_script",
    description: "Validate a GDScript file asynchronously via Godot --headless --check-only --script and return parsed errors/warnings.",
    inputSchema: {
      type: "object",
      properties: {
        project_path: { type: "string" },
        script_path: { type: "string" },
      },
      required: ["script_path"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_read_logs",
    description: "Read the latest godot.log from Godot's user data directory (auto-uses the open Editor project when project_path/project_name are omitted).",
    inputSchema: {
      type: "object",
      properties: {
        project_path: { type: "string" },
        project_name: { type: "string" },
        tail_lines: { type: "number" },
      },
      additionalProperties: false,
    },
  },
  {
    name: "godot_export_project",
    description: "List export presets or run Godot --headless --export-debug / --export-release asynchronously. Supports clean_export to safely strip editor-bridge autoloads during build and stops lingering Windows Gradle daemons.",
    inputSchema: {
      type: "object",
      properties: {
        project_path: { type: "string" },
        action: { type: "string", enum: ["list_presets", "export_debug", "export_release"] },
        preset: { type: "string" },
        output_path: { type: "string" },
        clean_export: { type: "boolean", description: "Temporarily strip GodotLiveMCPRuntime & editor bridge plugin entries from project.godot during export, restoring automatically in finally (default: true for release)." },
      },
      required: ["action"],
      additionalProperties: false,
    },
  },

  // --- Real-Time Push Events & Live Editor Bridge (24) ---
  {
    name: "godot_editor_events",
    description: "Access instant real-time WebSocket push events & cached Editor state, or await a live event with race-free wait_for.",
    inputSchema: {
      type: "object",
      properties: {
        action: { type: "string", enum: ["list", "live_state", "wait_for"] },
        since_seq: { type: "number" },
        filter: { type: "string" },
        limit: { type: "number" },
        timeout_ms: { type: "number" },
        recent_ms: { type: "number", description: "Match events already received within this recent window (default 3000ms) to prevent race timeouts." },
      },
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_get_scene_tree",
    description: "Get the live scene tree from Godot Editor with optional root_path, max_depth, and max_nodes limits.",
    inputSchema: {
      type: "object",
      properties: {
        root_path: { type: "string" },
        max_depth: { type: "number" },
        max_nodes: { type: "number" },
        include_connections: { type: "boolean" },
        include_properties: { type: "boolean" },
      },
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_inspect_node",
    description: "Inspect all editor/script properties (including Node3D position/rotation/scale), groups, outgoing signals, available signals, and script on a node.",
    inputSchema: {
      type: "object",
      properties: { node_path: { type: "string" } },
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_find_nodes",
    description: "Search the open scene for nodes matching name substring, class type, group, or script path.",
    inputSchema: {
      type: "object",
      properties: {
        name_contains: { type: "string" },
        type: { type: "string" },
        group: { type: "string" },
        script_contains: { type: "string" },
        limit: { type: "number" },
      },
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_inspect_class",
    description: "Inspect any Godot class via live ClassDB (parent class, properties, methods, signals, constants).",
    inputSchema: {
      type: "object",
      properties: {
        class_name: { type: "string" },
        include_inherited: { type: "boolean" },
      },
      required: ["class_name"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_selection",
    description: "Get or set the currently selected nodes in the running Godot Editor.",
    inputSchema: {
      type: "object",
      properties: {
        action: { type: "string", enum: ["get", "set"] },
        paths: { type: "array", items: { type: "string" } },
      },
      required: ["action"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_scene_action",
    description: "Open, create, save (single/all/save_as), close, or reload scenes in the running Godot Editor.",
    inputSchema: {
      type: "object",
      properties: {
        action: { type: "string", enum: ["open", "create", "save", "close", "reload"] },
        path: { type: "string" },
        save_as: { type: "string" },
        root_type: { type: "string" },
        root_name: { type: "string" },
        all: { type: "boolean" },
      },
      required: ["action"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_add_node",
    description: "Add a node with Undo/Redo. Supports full Variant types & inline SubResources.",
    inputSchema: {
      type: "object",
      properties: {
        parent_path: { type: "string" },
        type: { type: "string" },
        name: { type: "string" },
        script_path: { type: "string" },
        groups: { type: "array", items: { type: "string" } },
        properties: { type: "object" },
      },
      required: ["type"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_instantiate_scene",
    description: "Instantiate a PackedScene (.tscn) as a child node in the open scene (with Undo/Redo).",
    inputSchema: {
      type: "object",
      properties: {
        scene_path: { type: "string" },
        parent_path: { type: "string" },
        name: { type: "string" },
        groups: { type: "array", items: { type: "string" } },
        properties: { type: "object" },
      },
      required: ["scene_path"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_update_node",
    description: "Update properties (including SubResources & new script @exports), name, script, groups, or parent (reparent) with Undo/Redo.",
    inputSchema: {
      type: "object",
      properties: {
        node_path: { type: "string" },
        new_name: { type: "string" },
        new_parent_path: { type: "string" },
        script_path: { type: "string" },
        groups_add: { type: "array", items: { type: "string" } },
        groups_remove: { type: "array", items: { type: "string" } },
        properties: { type: "object" },
      },
      required: ["node_path"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_delete_node",
    description: "Delete a node from the open scene with descendant-preserving Undo/Redo.",
    inputSchema: {
      type: "object",
      properties: { node_path: { type: "string" } },
      required: ["node_path"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_duplicate_node",
    description: "Duplicate an existing node (and its children) in the open scene with Undo/Redo.",
    inputSchema: {
      type: "object",
      properties: {
        node_path: { type: "string" },
        parent_path: { type: "string" },
        new_name: { type: "string" },
      },
      required: ["node_path"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_reorder_node",
    description: "Change a child node's sibling index with Undo/Redo.",
    inputSchema: {
      type: "object",
      properties: {
        node_path: { type: "string" },
        index: { type: "number" },
      },
      required: ["node_path", "index"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_batch",
    description: "Execute multiple node/signal operations atomically in ONE WebSocket frame and ONE Undo/Redo transaction.",
    inputSchema: {
      type: "object",
      properties: {
        label: { type: "string" },
        operations: { type: "array", items: { type: "object" } },
      },
      required: ["operations"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_signals",
    description: "Connect or disconnect persistent signals between nodes in the open scene (with Undo/Redo).",
    inputSchema: {
      type: "object",
      properties: {
        action: { type: "string", enum: ["connect", "disconnect"] },
        source_path: { type: "string" },
        signal_name: { type: "string" },
        target_path: { type: "string" },
        method_name: { type: "string" },
      },
      required: ["action", "source_path", "signal_name", "target_path", "method_name"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_script",
    description: "Control Godot's ScriptEditor or analyze GDScript structure: open script at line/column, list open/unsaved scripts, save all, reload open files, manage breakpoints, or extract a compact symbol/dependency outline (action: 'outline').",
    inputSchema: {
      type: "object",
      properties: {
        action: { type: "string", enum: ["open", "list_open", "save_all", "reload_open", "breakpoints", "outline"] },
        path: { type: "string" },
        project_path: { type: "string", description: "Optional project path for action='outline' when Editor is not open." },
        line: { type: "number" },
        column: { type: "number" },
        breakpoint_action: { type: "string", enum: ["list", "add", "remove"] },
      },
      required: ["action"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_resource",
    description: "Inspect/create/update .tres/.res resources, resolve ResourceUIDs, trigger reimport, or read/write live ShaderMaterial uniforms.",
    inputSchema: {
      type: "object",
      properties: {
        action: { type: "string", enum: ["inspect", "create", "update", "reimport", "uid", "shader_get", "shader_set"] },
        path: { type: "string" },
        uid: { type: "string" },
        type: { type: "string" },
        properties: { type: "object" },
        files: { type: "array", items: { type: "string" } },
        node_path: { type: "string" },
        material_path: { type: "string" },
        surface_index: { type: "number" },
        uniforms: { type: "object" },
      },
      required: ["action"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_tilemap",
    description: "Inspect or paint 2D TileMapLayer or 3D GridMap cells (with full Undo/Redo).",
    inputSchema: {
      type: "object",
      properties: {
        kind: { type: "string", enum: ["tilemap", "gridmap"] },
        node_path: { type: "string" },
        action: { type: "string", enum: ["info", "get_cells", "set_cells", "fill_rect", "erase_cells", "clear", "terrain_connect"] },
        cells: { type: "array", items: { type: "object" } },
        x: { type: "number" },
        y: { type: "number" },
        width: { type: "number" },
        height: { type: "number" },
        source_id: { type: "number" },
        atlas_x: { type: "number" },
        atlas_y: { type: "number" },
        alt: { type: "number" },
        terrain_set: { type: "number" },
        terrain: { type: "number" },
        limit: { type: "number" },
      },
      required: ["node_path", "action"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_animation",
    description: "Inspect, create, author tracks/keyframes, and preview/seek clips on an AnimationPlayer.",
    inputSchema: {
      type: "object",
      properties: {
        node_path: { type: "string" },
        action: { type: "string", enum: ["list", "inspect", "create", "add_track", "insert_key", "preview"] },
        animation_name: { type: "string" },
        library: { type: "string" },
        length: { type: "number" },
        step: { type: "number" },
        loop_mode: { type: "string" },
        track_type: { type: "string" },
        track_path: { type: "string" },
        track_index: { type: "number" },
        keys: { type: "array", items: { type: "object" } },
        time: { type: "number" },
        value: { anyOf: [{ type: "string" }, { type: "number" }, { type: "boolean" }, { type: "object" }, { type: "array", items: { type: "number" } }] },
        value_type: { type: "string" },
        transition: { type: "number" },
        mode: { type: "string", enum: ["play", "pause", "stop", "seek"] },
      },
      required: ["node_path", "action"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_project_config",
    description: "Manage ProjectSettings, Autoloads, InputMap (keyboard+modifiers+mouse+gamepad), AudioServer buses, Layer names, and EditorPlugins.",
    inputSchema: {
      type: "object",
      properties: {
        section: { type: "string", enum: ["settings", "autoload", "input_map", "audio_buses", "layers", "plugins"] },
        action: { type: "string" },
        key: { type: "string" },
        value: { anyOf: [{ type: "string" }, { type: "number" }, { type: "boolean" }, { type: "object" }, { type: "array", items: { type: "string" } }] },
        name: { type: "string" },
        path: { type: "string" },
        action_name: { type: "string" },
        keys: { type: "array", items: { type: "string" } },
        deadzone: { type: "number" },
        include_ui: { type: "boolean" },
        index: { type: "number" },
        volume_db: { type: "number" },
        mute: { type: "boolean" },
        solo: { type: "boolean" },
        send: { type: "string" },
        category: { type: "string" },
        layer: { type: "number" },
        plugin: { type: "string" },
        enabled: { type: "boolean" },
      },
      required: ["section", "action"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_play_control",
    description: "Play/stop scenes in the Editor, switch main screen ('2D'|'3D'|'Script'|'AssetLib'), focus a node in inspector, or rescan filesystem.",
    inputSchema: {
      type: "object",
      properties: {
        action: { type: "string", enum: ["main", "current", "custom", "stop", "rescan", "screen"] },
        scene_path: { type: "string" },
        screen: { type: "string" },
        inspect_node: { type: "string" },
      },
      required: ["action"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_screenshot",
    description: "Capture a clean post-draw PNG screenshot of the Editor, 2D/3D viewport, or live desktop running game ('runtime'). Optionally returns an inline MCP image block.",
    inputSchema: {
      type: "object",
      properties: {
        target: { type: "string", enum: ["editor", "2d", "3d", "runtime"] },
        viewport_index: { type: "number" },
        output_path: { type: "string" },
        max_width: { type: "number" },
        return_image: { type: "boolean" },
      },
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_eval",
    description: "Compile and execute GDScript inside the running Godot Editor (guarded by Bridge 'Allow Live GDScript Eval' setting).",
    inputSchema: {
      type: "object",
      properties: {
        code: { type: "string" },
        mark_unsaved: { type: "boolean" },
      },
      required: ["code"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_editor_custom_tool",
    description: "List or invoke project-specific custom MCP tools registered from GDScript via Godot Antigravity MCP's Extension API.",
    inputSchema: {
      type: "object",
      properties: {
        action: { type: "string", enum: ["list", "call"] },
        name: { type: "string" },
        arguments: { type: "object" },
      },
      required: ["action"],
      additionalProperties: false,
    },
  },

  // --- Live Desktop Runtime Playtest & Debugger Bridge (5) ---
  {
    name: "godot_runtime_tree",
    description: "Inspect the LIVE SceneTree of the currently playing desktop game via EngineDebugger.",
    inputSchema: {
      type: "object",
      properties: {
        root_path: { type: "string" },
        max_depth: { type: "number" },
        max_nodes: { type: "number" },
      },
      additionalProperties: false,
    },
  },
  {
    name: "godot_runtime_inspect",
    description: "Inspect live script variables and properties on a node inside the running desktop game.",
    inputSchema: {
      type: "object",
      properties: { node_path: { type: "string" } },
      additionalProperties: false,
    },
  },
  {
    name: "godot_runtime_mutate",
    description: "Set a property, call a method, or evaluate GDScript live inside the running desktop game (both `tree` and `get_tree()` work in eval).",
    inputSchema: {
      type: "object",
      properties: {
        action: { type: "string", enum: ["set_property", "call_method", "eval"] },
        node_path: { type: "string" },
        property: { type: "string" },
        value: { anyOf: [{ type: "string" }, { type: "number" }, { type: "boolean" }, { type: "object" }, { type: "array", items: { type: "string" } }] },
        method: { type: "string" },
        args: { type: "array", items: { anyOf: [{ type: "string" }, { type: "number" }, { type: "boolean" }, { type: "object" }] } },
        code: { type: "string" },
      },
      required: ["action"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_runtime_input",
    description: "Inject synthetic input (InputMap action, keyboard key, or mouse click) into the running desktop game.",
    inputSchema: {
      type: "object",
      properties: {
        kind: { type: "string", enum: ["action", "key", "mouse_click"] },
        action_name: { type: "string" },
        strength: { type: "number" },
        key: { type: "string" },
        x: { type: "number" },
        y: { type: "number" },
        button: { type: "number" },
        duration_ms: { type: "number" },
      },
      required: ["kind"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_runtime_performance",
    description: "Read real-time FPS, frame time, memory, draw calls, active nodes, orphan count, physics bodies, and captured runtime logs.",
    inputSchema: {
      type: "object",
      properties: { include_logs: { type: "boolean" }, log_limit: { type: "number" } },
      additionalProperties: false,
    },
  },

  // --- Direct Android ADB Debugger & Live Mobile Testing (5) ---
  {
    name: "godot_android_devices",
    description: "Discover connected USB/Wi-Fi Android phones & Android Studio AVD emulators (model, API level, ABI, screen size, battery/temp), available AVDs, ADB/SDK status, and Android export presets.",
    inputSchema: {
      type: "object",
      properties: { project_path: { type: "string" } },
      additionalProperties: false,
    },
  },
  {
    name: "godot_android_deploy",
    description: "Export clean APK, install via ADB, reverse remote debug ports, launch/stop/restart/uninstall on a connected Android phone or Android Studio emulator, or boot an AVD emulator.",
    inputSchema: {
      type: "object",
      properties: {
        action: { type: "string", enum: ["export_and_run", "install_and_run", "launch", "stop", "restart", "uninstall", "reverse_ports", "start_emulator"] },
        project_path: { type: "string" },
        serial: { type: "string", description: "Target ADB device serial (auto-selected when exactly 1 device is online)." },
        preset: { type: "string", description: "Android export preset name (auto-detected from export_presets.cfg if omitted)." },
        apk_path: { type: "string", description: "APK path for export_and_run or install_and_run." },
        package_name: { type: "string", description: "Android package unique_name (auto-read from export_presets.cfg if omitted)." },
        activity: { type: "string", description: "Optional explicit activity name (defaults to launcher intent)." },
        clean_export: { type: "boolean", description: "Strip editor bridge autoloads during export & restore project.godot cleanly (default: true)." },
        reverse_ports: { type: "array", items: { type: "number" }, description: "TCP ports to reverse via adb reverse (e.g. [6007] for Godot remote debugger)." },
        avd_name: { type: "string", description: "Android Studio AVD name when action is 'start_emulator'." },
      },
      required: ["action"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_android_logcat",
    description: "Read, filter, or clear Android ADB logcat with structured Godot error/warning parsing, Java FATAL EXCEPTION stack traces, native SIGSEGV/SIGABRT tombstones, and ANR detection.",
    inputSchema: {
      type: "object",
      properties: {
        action: { type: "string", enum: ["read", "crashes", "clear"] },
        serial: { type: "string" },
        project_path: { type: "string" },
        package_name: { type: "string", description: "Scope logcat to this package's running PID when available." },
        godot_only: { type: "boolean", description: "Filter to Godot/Vulkan/AndroidRuntime/Crash tags (default: true)." },
        tail_lines: { type: "number", description: "Max raw tail lines returned (default: 150)." },
      },
      required: ["action"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_android_inspect",
    description: "Live Android device inspection: capture device screenshot (with optional inline MCP vision image), live meminfo PSS + gfxinfo FPS/jank telemetry, focused window/app state, or inspect debuggable app files.",
    inputSchema: {
      type: "object",
      properties: {
        action: { type: "string", enum: ["screenshot", "performance", "app_state", "files"] },
        serial: { type: "string" },
        project_path: { type: "string" },
        package_name: { type: "string" },
        output_path: { type: "string", description: "Optional PNG path for action='screenshot'." },
        return_image: { type: "boolean", description: "Return inline MCP image content block for action='screenshot'." },
        file_subpath: { type: "string", description: "Subpath inside debuggable app files/ directory for action='files' (e.g. '' to list, 'save.json' to read)." },
      },
      required: ["action"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_android_input",
    description: "Send live touch taps, long presses, swipes, keyevents, text, screen rotation, or emulator accelerometer/gyro sensor values directly to an Android device or emulator.",
    inputSchema: {
      type: "object",
      properties: {
        action: { type: "string", enum: ["tap", "long_press", "swipe", "keyevent", "text", "rotate", "sensor"] },
        serial: { type: "string" },
        x: { type: "number" },
        y: { type: "number" },
        x2: { type: "number" },
        y2: { type: "number" },
        duration_ms: { type: "number" },
        key: { type: "string", description: "Android keycode name/number (e.g. BACK, HOME, ENTER, VOLUME_UP, KEYCODE_WAKEUP)." },
        text: { type: "string" },
        orientation: { type: "string", enum: ["portrait", "landscape", "reverse_landscape", "auto"] },
        sensor_name: { type: "string", description: "Emulator sensor name (default: 'acceleration', e.g. 'gyroscope', 'magnetic-field')." },
        sensor_values: { type: "array", items: { type: "number" }, description: "3-axis sensor vector [x, y, z] for Android Studio emulator testing." },
      },
      required: ["action"],
      additionalProperties: false,
    },
  },

  // --- Personal Cross-Project Memory & Templates (5) ---
  {
    name: "godot_memory_recall",
    description: "Recall local personal lessons learned, mistake-prevention rules, Godot 4.x quirks, and user preferences. Returns token-compact entries by default (pass compact: false or include_code: true for full text, or compact_storage: true to compact & deduplicate storage).",
    inputSchema: {
      type: "object",
      properties: {
        query: { type: "string" },
        category: { type: "string", enum: ["mistake", "pattern", "godot_quirk", "preference", "project_insight"] },
        tags: { type: "array", items: { type: "string" } },
        project: { type: "string" },
        include_critical: { type: "boolean" },
        include_code: { type: "boolean", description: "Include code_example snippets in returned entries (default: false for compact token usage)." },
        compact: { type: "boolean", description: "Return compact token-optimized fields (default: true)." },
        compact_storage: { type: "boolean", description: "Run full brain compaction (drop corrupt entries, fuzzy-merge duplicates, enforce optimal size caps) and save." },
        limit: { type: "number" },
      },
      additionalProperties: false,
    },
  },
  {
    name: "godot_memory_record",
    description: "Record or update a concise local cross-project memory entry (auto-validates, enforces concise length caps, fuzzy-merges duplicates, and keeps KNOWLEDGE_BASE.md compact).",
    inputSchema: {
      type: "object",
      properties: {
        id: { type: "string" },
        category: { type: "string", enum: ["mistake", "pattern", "godot_quirk", "preference", "project_insight"] },
        title: { type: "string" },
        context: { type: "string" },
        rule_or_solution: { type: "string" },
        code_example: { type: "string" },
        tags: { type: "array", items: { type: "string" } },
        project: { type: "string" },
        severity: { type: "string", enum: ["info", "medium", "high", "critical"] },
      },
      required: ["category", "title", "rule_or_solution"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_memory_delete",
    description: "Delete an entry from the local personal knowledge base by ID.",
    inputSchema: {
      type: "object",
      properties: { id: { type: "string" } },
      required: ["id"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_project_profile",
    description: "Store and query cross-project architectural profiles (case-normalized on Windows; supports list, get, upsert/set).",
    inputSchema: {
      type: "object",
      properties: {
        action: { type: "string", enum: ["list", "get", "upsert", "set"] },
        project_path: { type: "string" },
        name: { type: "string" },
        genre: { type: "string" },
        godot_version: { type: "string" },
        architecture_notes: { type: "string" },
        systems: { type: "array", items: { type: "string" } },
        key_files: { type: "array", items: { type: "string" } },
        lessons: { type: "array", items: { type: "string" } },
      },
      required: ["action"],
      additionalProperties: false,
    },
  },
  {
    name: "godot_template_manage",
    description: "Save, list, inspect, apply, or delete reusable local GDScript/Shader/Scene templates.",
    inputSchema: {
      type: "object",
      properties: {
        action: { type: "string", enum: ["list", "get", "save", "apply", "delete"] },
        name: { type: "string" },
        category: { type: "string" },
        description: { type: "string" },
        content: { type: "string" },
        target_file_path: { type: "string" },
        overwrite: { type: "boolean" },
      },
      required: ["action"],
      additionalProperties: false,
    },
  },
];

// ============================================================================
// MCP Resources & Prompts
// ============================================================================

const RESOURCES = [
  {
    uri: "godot://editor/state",
    name: "Live Godot Editor State",
    description: "Real-time WebSocket cached Editor state (active scene, selection, play status, RTT, custom tools).",
    mimeType: "application/json",
  },
  {
    uri: "godot://editor/events",
    name: "Real-Time Editor & Runtime Event Stream",
    description: "Latest pushed events from Godot Editor & Debugger (no polling required).",
    mimeType: "application/json",
  },
  {
    uri: "godot://editor/scene_tree",
    name: "Current Scene Tree",
    description: "Live scene tree of the currently open Godot scene.",
    mimeType: "application/json",
  },
  {
    uri: "godot://runtime/performance",
    name: "Running Game Performance Telemetry",
    description: "Live FPS, memory, draw calls, and node counts from the active desktop playtest session.",
    mimeType: "application/json",
  },
  {
    uri: "godot://project/snapshot",
    name: "Unified Project & Knowledge Snapshot",
    description: "Single-read brain digest combining live Editor state, Android SDK readiness, recent events, and critical local Knowledge Base rules.",
    mimeType: "application/json",
  },
];

const PROMPTS = [
  { name: "inspect-current-scene", description: "Inspect the currently open Godot scene, selection, and recent pushed events.", arguments: [] },
  { name: "playtest-and-verify", description: "Start the desktop game, capture a live runtime screenshot, test controls, and report FPS/errors.", arguments: [{ name: "goal", description: "Gameplay behavior to verify", required: false }] },
  { name: "debug-live-errors", description: "Check recent Godot logs, runtime errors, and debugger events to pinpoint root causes.", arguments: [] },
  { name: "android-test-and-debug", description: "Export clean APK, deploy to connected Android phone or emulator, capture live device screenshot, read FPS/meminfo, and inspect logcat for crashes.", arguments: [{ name: "goal", description: "Android feature or crash to verify", required: false }] },
];

async function readResource(uri) {
  if (uri === "godot://editor/state") return { ws_connected: bridgeClient.connected, ws_rtt_ms: bridgeClient.lastRttMs, live_state: bridgeClient.liveState };
  if (uri === "godot://editor/events") return { latest_seq: bridgeClient.liveState.last_event_seq, events: bridgeClient.getEvents(0, "", 60) };
  if (uri === "godot://editor/scene_tree") return await bridgeCall("scene.tree", { max_depth: 8, max_nodes: 400 }, ["GET", "/scene/tree"]);
  if (uri === "godot://runtime/performance") return await bridgeCall("runtime.performance", {});
  if (uri === "godot://project/snapshot") {
    const [androidTools, kb, reg] = await Promise.all([resolveAndroidTools(), Promise.resolve(loadKnowledgeBase()), Promise.resolve(loadProjectRegistry())]);
    const criticalRules = kb.entries
      .filter((e) => e.severity === "critical" || e.severity === "high" || e.category === "preference")
      .slice(0, 12)
      .map((e) => ({ id: e.id, category: e.category, severity: e.severity, title: e.title, rule_or_solution: e.rule_or_solution }));
    const activeProj = resolveProjectPath({});
    const activeProfile = activeProj ? reg.projects[normalizeProjectKey(activeProj)] || null : null;
    return {
      server_version: SERVER_VERSION,
      ws_connected: bridgeClient.connected,
      ws_rtt_ms: bridgeClient.lastRttMs,
      live_state: bridgeClient.liveState,
      recent_events: bridgeClient.getEvents(0, "", 20),
      android_ready: Boolean(androidTools.adbBin),
      active_project_profile: activeProfile,
      critical_knowledge_rules: criticalRules,
    };
  }
  throw new Error(`Unknown resource URI: ${uri}`);
}

// ============================================================================
// Tool Execution
// ============================================================================

async function executeTool(name, args = {}) {
  switch (name) {
    case "godot_status": {
      const [{ consoleBin, guiBin }, androidTools] = await Promise.all([resolveGodotExecutables(), resolveAndroidTools()]);
      let version = null;
      if (consoleBin) {
        const verRes = await execAsync(consoleBin, ["--version"], 4000);
        if (verRes.status === 0) version = verRes.stdout.trim();
      }
      const bridge = await bridgeCall("bridge.health", {}, ["GET", "/health"]);
      const memPaths = ensureMemoryDirs();
      const kb = loadKnowledgeBase();
      const reg = loadProjectRegistry();
      const templateFiles = fs.existsSync(memPaths.templatesDir)
        ? listProjectFilesRecursive(memPaths.templatesDir, memPaths.templatesDir, [], new Set([".gd", ".gdshader", ".tscn", ".tres", ".txt", ".md"]))
        : [];
      return {
        server_version: SERVER_VERSION,
        console_binary: consoleBin,
        gui_binary: guiBin,
        godot_version: version,
        ws_url: `ws://${BRIDGE_HOST}:${BRIDGE_WS_PORT}`,
        http_fallback_url: `http://${BRIDGE_HOST}:${BRIDGE_HTTP_PORT}`,
        ws_connected: bridgeClient.connected,
        ws_rtt_ms: bridgeClient.lastRttMs,
        editor_bridge: bridge,
        android_sdk: {
          adb_found: Boolean(androidTools.adbBin),
          adb_binary: androidTools.adbBin,
          emulator_binary: androidTools.emulatorBin,
          sdk_dir: androidTools.sdkDir,
        },
        live_cache: bridgeClient.liveState,
        known_projects: getKnownGodotProjects(),
        personal_memory: {
          memory_dir: memPaths.root,
          knowledge_base_md: memPaths.kbMdPath,
          knowledge_entries: kb.entries.length,
          project_profiles: Object.keys(reg.projects).length,
          templates: templateFiles.length,
        },
      };
    }

    case "godot_project_diagnose": {
      const projectPath = resolveProjectPath(args);
      if (!projectPath) throw new Error("Provide project_path or open a project in Godot Editor.");
      return await diagnoseGodotProject(projectPath);
    }

    case "godot_create_project": {
      const projectPath = path.resolve(String(args.project_path || ""));
      const projectName = String(args.project_name || "NewGodotProject");
      const createMain = args.create_main_scene !== false;
      const rootType = String(args.root_type || "Node2D");
      const installAddon = args.install_addon !== false;

      fs.mkdirSync(projectPath, { recursive: true });
      const projectGodotPath = path.join(projectPath, "project.godot");
      const mainLine = createMain ? 'run/main_scene="res://main.tscn"\n' : "";
      fs.writeFileSync(projectGodotPath, `; Engine configuration file.\nconfig_version=5\n\n[application]\n\nconfig/name="${projectName.replace(/"/g, '\\"')}"\n${mainLine}config/features=PackedStringArray("4.4", "Forward Plus")\n`, "utf8");

      if (createMain) {
        const mainTscnPath = path.join(projectPath, "main.tscn");
        if (!fs.existsSync(mainTscnPath)) fs.writeFileSync(mainTscnPath, `[gd_scene format=3]\n\n[node name="Main" type="${rootType}"]\n`, "utf8");
      }
      if (installAddon) {
        const targetAddonDir = path.join(projectPath, "addons", DEFAULT_ADDON_FOLDER_NAME);
        copyDirRecursive(BUNDLED_ADDON_DIR, targetAddonDir);
        enableAddonInProjectGodot(projectPath, DEFAULT_ADDON_FOLDER_NAME);
      }
      return { ok: true, project_path: projectPath, project_godot: projectGodotPath, main_scene_created: createMain, addon_installed: installAddon };
    }

    case "godot_install_editor_addon": {
      const projectPath = path.resolve(String(args.project_path || ""));
      if (!fs.existsSync(path.join(projectPath, "project.godot"))) throw new Error(`project.godot not found in ${projectPath}`);
      const targetAddonDir = path.join(projectPath, "addons", DEFAULT_ADDON_FOLDER_NAME);
      copyDirRecursive(BUNDLED_ADDON_DIR, targetAddonDir);
      enableAddonInProjectGodot(projectPath, DEFAULT_ADDON_FOLDER_NAME);
      return { ok: true, bridge_version: SERVER_VERSION, project_path: projectPath, installed_to: targetAddonDir, enabled_in_project_godot: true };
    }

    case "godot_list_project_files": {
      const projectPath = resolveProjectPath(args);
      if (!projectPath) throw new Error("Provide project_path or open a project in Godot Editor.");
      const startDir = args.subdir ? path.resolve(projectPath, String(args.subdir)) : projectPath;
      if (!fs.existsSync(startDir)) throw new Error(`Directory does not exist: ${startDir}`);
      const extSet = Array.isArray(args.extensions) && args.extensions.length > 0
        ? new Set(args.extensions.map((e) => (String(e).startsWith(".") ? String(e).toLowerCase() : `.${String(e).toLowerCase()}`)))
        : null;
      const files = listProjectFilesRecursive(projectPath, startDir, [], extSet);
      return { ok: true, project_path: projectPath, count: files.length, files };
    }

    case "godot_launch_editor": {
      const { guiBin } = await resolveGodotExecutables();
      if (!guiBin) throw new Error("Godot GUI executable not found. Set GODOT_GUI_PATH or add godot to PATH.");
      const projectPath = path.resolve(String(args.project_path || ""));
      if (!fs.existsSync(path.join(projectPath, "project.godot"))) throw new Error(`project.godot not found in ${projectPath}`);
      const child = spawn(guiBin, ["--editor", "--path", projectPath], { detached: true, stdio: "ignore", windowsHide: false });
      child.unref();
      return { ok: true, pid: child.pid, executable: guiBin, project_path: projectPath };
    }

    case "godot_run_project": {
      const { consoleBin } = await resolveGodotExecutables();
      if (!consoleBin) throw new Error("Godot console executable not found.");
      const projectPath = resolveProjectPath(args);
      if (!projectPath || !fs.existsSync(path.join(projectPath, "project.godot"))) throw new Error(`project.godot not found in ${projectPath || "(none)"}`);
      const cliArgs = [];
      if (args.headless) cliArgs.push("--headless");
      cliArgs.push("--path", projectPath);
      if (args.scene) cliArgs.push(String(args.scene));
      const res = await execAsync(consoleBin, cliArgs, Math.max(1000, Number(args.timeout_seconds ?? 15) * 1000));
      const diagnostics = parseGodotDiagnostics(res.stdout, res.stderr);
      const suggestedFixes = diagnostics.errors.length ? matchKnownSolutions(diagnostics.errors, 3) : [];
      return { ok: res.status === 0, exit_code: res.status, signal: res.signal, timed_out: res.timedOut, errors: diagnostics.errors, warnings: diagnostics.warnings, suggested_known_fixes: suggestedFixes, stdout: res.stdout, stderr: res.stderr };
    }

    case "godot_validate_script": {
      const { consoleBin } = await resolveGodotExecutables();
      if (!consoleBin) throw new Error("Godot console executable not found.");
      const projectPath = resolveProjectPath(args);
      if (!projectPath) throw new Error("Provide project_path or open the project in Godot Editor.");
      const res = await execAsync(consoleBin, ["--headless", "--path", projectPath, "--check-only", "--script", String(args.script_path || "")], 20000);
      const diagnostics = parseGodotDiagnostics(res.stdout, res.stderr);
      const suggestedFixes = (diagnostics.errors.length || diagnostics.warnings.length)
        ? matchKnownSolutions([...diagnostics.errors, ...diagnostics.warnings], 3)
        : [];
      return { valid: res.status === 0, exit_code: res.status, errors: diagnostics.errors, warnings: diagnostics.warnings, suggested_known_fixes: suggestedFixes, stdout: res.stdout, stderr: res.stderr };
    }

    case "godot_read_logs": {
      const userDataRoot = path.join(getGodotUserDataRoot(), "app_userdata");
      let projName = args.project_name ? String(args.project_name) : null;
      const projPath = resolveProjectPath(args);
      if (!projName && projPath) projName = parseProjectNameFromGodotFile(projPath);
      if (!projName && bridgeClient.liveState?.health?.project_name) projName = String(bridgeClient.liveState.health.project_name);
      if (!projName) throw new Error("Provide project_path/project_name or open the project in Godot Editor.");
      const logsDir = path.join(userDataRoot, projName, "logs");
      if (!fs.existsSync(logsDir)) return { ok: false, error: `Log directory does not exist yet: ${logsDir}` };
      const logFiles = fs.readdirSync(logsDir).filter((f) => f.endsWith(".log"))
        .map((f) => ({ name: f, full: path.join(logsDir, f), mtime: fs.statSync(path.join(logsDir, f)).mtimeMs }))
        .sort((a, b) => b.mtime - a.mtime);
      if (!logFiles.length) return { ok: false, error: `No .log files found in ${logsDir}` };
      const latest = logFiles[0];
      const allLines = fs.readFileSync(latest.full, "utf8").split(/\r?\n/);
      const tailText = allLines.slice(-Math.max(10, Number(args.tail_lines ?? 120))).join("\n");
      const diagnostics = parseGodotDiagnostics(tailText, "");
      const suggestedFixes = diagnostics.errors.length ? matchKnownSolutions(diagnostics.errors, 3) : [];
      return { ok: true, log_file: latest.full, total_lines: allLines.length, errors: diagnostics.errors, warnings: diagnostics.warnings, suggested_known_fixes: suggestedFixes, content: tailText };
    }

    case "godot_export_project": {
      const projectPath = resolveProjectPath(args);
      if (!projectPath) throw new Error("Provide project_path or open the project in Godot Editor.");
      const presetsPath = path.join(projectPath, "export_presets.cfg");
      const action = String(args.action || "list_presets");
      if (action === "list_presets") {
        if (!fs.existsSync(presetsPath)) return { ok: true, presets: [], note: "export_presets.cfg does not exist yet." };
        const text = fs.readFileSync(presetsPath, "utf8");
        const presets = [];
        let current = null;
        for (const line of text.split(/\r?\n/)) {
          const sec = line.trim().match(/^\[preset\.(\d+)\]$/);
          if (sec) { current = { index: Number(sec[1]) }; presets.push(current); continue; }
          if (current && /^\[/.test(line.trim())) { current = null; continue; }
          if (current) {
            const kv = line.match(/^([a-zA-Z0-9_]+)=(.+)$/);
            if (kv && (kv[1] === "name" || kv[1] === "platform" || kv[1] === "export_path")) current[kv[1]] = kv[2].replace(/^"|"$/g, "");
          }
        }
        return { ok: true, presets };
      }
      const { consoleBin } = await resolveGodotExecutables();
      if (!consoleBin) throw new Error("Godot console executable not found.");
      const preset = String(args.preset || "");
      const outputPath = String(args.output_path || "");
      if (!preset || !outputPath) throw new Error("Both 'preset' and 'output_path' are required for export.");
      const flag = action === "export_debug" ? "--export-debug" : "--export-release";
      const cleanExport = args.clean_export !== undefined ? Boolean(args.clean_export) : (action === "export_release");
      return await runGodotExport({ consoleBin, projectPath, flag, preset, outputPath, cleanExport });
    }

    // --- Real-Time Events & Live Editor Bridge ---
    case "godot_editor_events": {
      const action = String(args.action || "list");
      if (action === "live_state") {
        return { ok: true, ws_connected: bridgeClient.connected, ws_rtt_ms: bridgeClient.lastRttMs, live_state: bridgeClient.liveState };
      }
      if (action === "wait_for") {
        await bridgeClient.ensureConnected(1000);
        const res = await bridgeClient.waitForEvent(
          String(args.filter || ""),
          Number(args.timeout_ms ?? 15000),
          Number(args.since_seq ?? 0),
          Number(args.recent_ms ?? 3000)
        );
        return { ok: Boolean(res.matched), ...res };
      }
      const localEvents = bridgeClient.getEvents(Number(args.since_seq ?? 0), String(args.filter || ""), Number(args.limit ?? 50));
      if (bridgeClient.connected && localEvents.length > 0) {
        return { ok: true, source: "ws_push_cache", latest_seq: bridgeClient.liveState.last_event_seq, events: localEvents };
      }
      const remote = await bridgeCall("events.list", {
        since_seq: Number(args.since_seq ?? 0),
        filter: String(args.filter || ""),
        limit: Number(args.limit ?? 50),
      }, ["POST", "/events"]);
      return { ...remote, local_cached_events: localEvents };
    }

    case "godot_editor_get_scene_tree": return await bridgeCall("scene.tree", args, ["POST", "/scene/tree"]);
    case "godot_editor_inspect_node": return await bridgeCall("node.inspect", { node_path: args.node_path || "." }, ["POST", "/node/inspect"]);
    case "godot_editor_find_nodes": return await bridgeCall("node.find", args, ["POST", "/node/find"]);
    case "godot_editor_inspect_class": return await bridgeCall("classdb.inspect", { class_name: args.class_name, include_inherited: Boolean(args.include_inherited) }, ["POST", "/classdb/inspect"]);
    case "godot_editor_selection":
      return args.action === "set"
        ? await bridgeCall("scene.selection.set", { paths: args.paths || [] }, ["POST", "/editor/selection"])
        : await bridgeCall("scene.selection.get", {}, ["GET", "/editor/selection"]);
    case "godot_editor_scene_action": {
      const action = String(args.action || "");
      if (action === "open") return await bridgeCall("scene.open", { path: args.path }, ["POST", "/scene/open"]);
      if (action === "create") return await bridgeCall("scene.create", { path: args.path, root_type: args.root_type || "Node2D", root_name: args.root_name || "Main" }, ["POST", "/scene/create"]);
      if (action === "save") return await bridgeCall("scene.save", { all: Boolean(args.all), save_as: args.save_as || "" }, ["POST", "/scene/save"]);
      if (action === "close") return await bridgeCall("scene.close", {}, ["POST", "/scene/close"]);
      if (action === "reload") return await bridgeCall("scene.reload", { path: args.path || "" }, ["POST", "/scene/reload"]);
      throw new Error(`Unsupported scene action: ${action}`);
    }
    case "godot_editor_add_node": return await bridgeCall("node.add", args, ["POST", "/node/add"]);
    case "godot_editor_instantiate_scene": return await bridgeCall("node.instantiate", args, ["POST", "/node/instantiate"]);
    case "godot_editor_update_node": return await bridgeCall("node.update", args, ["POST", "/node/update"]);
    case "godot_editor_delete_node": return await bridgeCall("node.delete", args, ["POST", "/node/delete"]);
    case "godot_editor_duplicate_node": return await bridgeCall("node.duplicate", args, ["POST", "/node/duplicate"]);
    case "godot_editor_reorder_node": return await bridgeCall("node.reorder", args, ["POST", "/node/reorder"]);
    case "godot_editor_batch": return await bridgeCall("batch.execute", args, ["POST", "/batch"]);
    case "godot_editor_signals": {
      const disconnect = args.action === "disconnect";
      return await bridgeCall(disconnect ? "signal.disconnect" : "signal.connect", {
        source_path: args.source_path, signal_name: args.signal_name, target_path: args.target_path, method_name: args.method_name,
      }, ["POST", `/signal/${disconnect ? "disconnect" : "connect"}`]);
    }
    case "godot_editor_script": {
      const act = String(args.action || "list_open");
      if (act === "open") return await bridgeCall("script.open", { path: args.path, line: args.line ?? -1, column: args.column ?? 0 }, ["POST", "/script/open"]);
      if (act === "list_open") return await bridgeCall("script.list_open", {}, ["GET", "/script/list"]);
      if (act === "save_all") return await bridgeCall("script.save_all", {}, ["POST", "/script/save_all"]);
      if (act === "reload_open") return await bridgeCall("script.reload_open", {}, ["POST", "/script/reload"]);
      if (act === "breakpoints") return await bridgeCall("script.breakpoints", { action: args.breakpoint_action || "list", path: args.path || "", line: args.line ?? 0 }, ["POST", "/script/breakpoints"]);
      if (act === "outline") {
        let targetPath = String(args.path || "").trim();
        const projPath = resolveProjectPath(args);
        if (!targetPath) {
          const openRes = await bridgeCall("script.list_open", {}, ["GET", "/script/list"]);
          targetPath = String(openRes?.data?.current_script || "");
        }
        if (!targetPath) throw new Error("Provide 'path' (res://... or absolute) or open a script in Godot ScriptEditor.");
        let absPath = targetPath;
        if (targetPath.startsWith("res://")) {
          if (!projPath) throw new Error("Provide project_path or open the project in Godot Editor to resolve res:// path.");
          absPath = path.join(projPath, targetPath.slice(6));
        }
        if (!fs.existsSync(absPath)) throw new Error(`Script file not found: ${absPath}`);
        const content = fs.readFileSync(absPath, "utf8");
        return { ok: true, ...parseGdscriptOutline(content, targetPath) };
      }
      throw new Error(`Unsupported script action: ${act}`);
    }
    case "godot_editor_resource": {
      const act = String(args.action || "inspect");
      if (act === "shader_get") return await bridgeCall("shader.uniforms", { ...args, action: "get" }, ["POST", "/shader/uniforms"]);
      if (act === "shader_set") return await bridgeCall("shader.uniforms", { ...args, action: "set" }, ["POST", "/shader/uniforms"]);
      return await bridgeCall(`resource.${act}`, args, ["POST", `/resource/${act}`]);
    }
    case "godot_editor_tilemap": {
      const isGrid = args.kind === "gridmap";
      return await bridgeCall(isGrid ? "gridmap.action" : "tilemap.action", args, ["POST", isGrid ? "/gridmap" : "/tilemap"]);
    }
    case "godot_editor_animation": return await bridgeCall("animation.action", args, ["POST", "/animation"]);
    case "godot_editor_project_config": return await bridgeCall(`project.${String(args.section || "")}`, args, ["POST", `/project/${String(args.section || "")}`]);
    case "godot_editor_play_control": {
      const action = String(args.action || "");
      if (action === "rescan") return await bridgeCall("editor.rescan", {}, ["POST", "/filesystem/rescan"]);
      if (action === "screen") return await bridgeCall("editor.screen", { screen: args.screen || "", inspect_node: args.inspect_node || "" }, ["POST", "/editor/screen"]);
      return await bridgeCall("editor.play", { mode: action, scene_path: args.scene_path || "" }, ["POST", "/editor/play"]);
    }
    case "godot_editor_screenshot": {
      const { screenshotsDir } = ensureMemoryDirs();
      const target = args.target || "editor";
      const stamp = new Date().toISOString().replace(/[:.]/g, "-");
      const outputPath = args.output_path ? path.resolve(String(args.output_path)) : path.join(screenshotsDir, `viewport_${target}_${stamp}.png`);
      return await bridgeCall("editor.screenshot", {
        target, viewport_index: args.viewport_index ?? 0, output_path: outputPath, max_width: args.max_width ?? 0, return_base64: Boolean(args.return_image), wait_frame: true,
      }, ["POST", "/editor/screenshot"], 15000);
    }
    case "godot_editor_eval": return await bridgeCall("editor.eval", { code: args.code, mark_unsaved: Boolean(args.mark_unsaved) }, ["POST", "/editor/eval"]);
    case "godot_editor_custom_tool":
      return args.action === "list"
        ? await bridgeCall("custom.list", {})
        : await bridgeCall("custom.call", { name: args.name, arguments: args.arguments || {} }, ["POST", "/custom/call"]);

    // --- Live Desktop Runtime Playtest ---
    case "godot_runtime_tree": return await bridgeCall("runtime.tree", args, ["POST", "/runtime"]);
    case "godot_runtime_inspect": return await bridgeCall("runtime.inspect", { node_path: args.node_path || "." }, ["POST", "/runtime"]);
    case "godot_runtime_mutate": return await bridgeCall(`runtime.${String(args.action || "set_property")}`, args, ["POST", "/runtime"]);
    case "godot_runtime_input": return await bridgeCall("runtime.input", args, ["POST", "/runtime"], 15000);
    case "godot_runtime_performance": {
      const perf = await bridgeCall("runtime.performance", {});
      if (args.include_logs) {
        const logs = await bridgeCall("runtime.logs", { limit: args.log_limit ?? 80 });
        return { ...perf, logs: logs?.data?.logs || [] };
      }
      return perf;
    }

    // --- Direct Android ADB Debugger & Live Mobile Testing ---
    case "godot_android_devices": {
      const tools = await resolveAndroidTools();
      const projectPath = resolveProjectPath(args);
      const presets = tools.editorInfo?.android_presets || parseAndroidPresetsFromDisk(projectPath);
      if (!tools.adbBin) {
        return {
          ok: false,
          error: "ADB executable not found. Install Android SDK Platform-Tools or set ANDROID_HOME / Godot Editor Settings -> export/android/android_sdk_path.",
          android_presets: presets,
        };
      }
      const devices = await listAdbDevices(tools.adbBin);
      let avds = [];
      if (tools.emulatorBin) {
        const avdRes = await execAsync(tools.emulatorBin, ["-list-avds"], 5000);
        if (avdRes.status === 0) avds = avdRes.stdout.split(/\r?\n/).map((s) => s.trim()).filter(Boolean);
      }
      return {
        ok: true,
        adb_binary: tools.adbBin,
        emulator_binary: tools.emulatorBin,
        sdk_dir: tools.sdkDir,
        online_count: devices.filter((d) => d.state === "device").length,
        devices,
        available_avds: avds,
        android_presets: presets,
      };
    }

    case "godot_android_deploy": {
      const tools = await resolveAndroidTools();
      const action = String(args.action || "");
      if (action === "start_emulator") {
        if (!tools.emulatorBin) throw new Error("Android Studio emulator binary not found.");
        const avd = String(args.avd_name || "").trim();
        if (!avd) throw new Error("Pass 'avd_name' (see godot_android_devices -> available_avds).");
        const child = spawn(tools.emulatorBin, ["-avd", avd], { detached: true, stdio: "ignore", windowsHide: false });
        child.unref();
        return { ok: true, action: "start_emulator", avd_name: avd, pid: child.pid };
      }

      if (!tools.adbBin) throw new Error("ADB executable not found.");
      const serial = await resolveTargetSerial(tools.adbBin, args.serial);
      const projectPath = resolveProjectPath(args);
      const presets = tools.editorInfo?.android_presets || parseAndroidPresetsFromDisk(projectPath);
      const chosenPreset = args.preset
        ? presets.find((p) => p.name === args.preset)
        : (presets.find((p) => p.export_format === "apk") || presets[0]);

      const pkgName = String(args.package_name || chosenPreset?.package_name || "").trim();

      if (action === "reverse_ports") {
        const ports = Array.isArray(args.reverse_ports) && args.reverse_ports.length ? args.reverse_ports : [6007, BRIDGE_WS_PORT];
        const results = [];
        for (const p of ports) {
          const r = await execAsync(tools.adbBin, ["-s", serial, "reverse", `tcp:${p}`, `tcp:${p}`], 5000);
          results.push({ port: p, ok: r.status === 0, stderr: r.stderr.trim() });
        }
        return { ok: results.every((x) => x.ok), serial, reversed: results };
      }

      if (action === "stop") {
        if (!pkgName) throw new Error("package_name required (or configure package/unique_name in export_presets.cfg).");
        const r = await execAsync(tools.adbBin, ["-s", serial, "shell", "am", "force-stop", pkgName], 8000);
        return { ok: r.status === 0, serial, package_name: pkgName, stopped: true };
      }

      if (action === "uninstall") {
        if (!pkgName) throw new Error("package_name required.");
        const r = await execAsync(tools.adbBin, ["-s", serial, "uninstall", pkgName], 15000);
        return { ok: r.status === 0, serial, package_name: pkgName, stdout: r.stdout.trim(), stderr: r.stderr.trim() };
      }

      let apkPath = args.apk_path ? path.resolve(String(args.apk_path)) : "";
      let exportReport = null;

      if (action === "export_and_run") {
        if (!projectPath) throw new Error("Provide project_path or open the project in Godot Editor.");
        const { consoleBin } = await resolveGodotExecutables();
        if (!consoleBin) throw new Error("Godot console executable not found.");
        const presetName = String(args.preset || chosenPreset?.name || "Android");
        if (!apkPath) {
          const relExport = chosenPreset?.export_path || "builds/android_debug.apk";
          apkPath = path.isAbsolute(relExport) ? relExport : path.resolve(projectPath, relExport);
          if (!apkPath.toLowerCase().endsWith(".apk")) apkPath = path.join(projectPath, "builds", "android_debug.apk");
        }
        exportReport = await runGodotExport({
          consoleBin,
          projectPath,
          flag: "--export-debug",
          preset: presetName,
          outputPath: apkPath,
          cleanExport: args.clean_export !== false,
        });
        if (!exportReport.ok) {
          return { ok: false, stage: "export", serial, export: exportReport };
        }
      }

      if (action === "export_and_run" || action === "install_and_run") {
        if (!apkPath || !fs.existsSync(apkPath)) throw new Error(`APK not found: ${apkPath || "(missing apk_path)"}`);
        const inst = await execAsync(tools.adbBin, ["-s", serial, "install", "-r", "-t", apkPath], 90000);
        if (inst.status !== 0) {
          return { ok: false, stage: "install", serial, apk_path: apkPath, stdout: inst.stdout, stderr: inst.stderr, export: exportReport };
        }
      }

      if (Array.isArray(args.reverse_ports) && args.reverse_ports.length > 0) {
        for (const p of args.reverse_ports) {
          await execAsync(tools.adbBin, ["-s", serial, "reverse", `tcp:${p}`, `tcp:${p}`], 4000);
        }
      }

      if (action === "restart" && pkgName) {
        await execAsync(tools.adbBin, ["-s", serial, "shell", "am", "force-stop", pkgName], 6000);
      }

      if (action === "export_and_run" || action === "install_and_run" || action === "launch" || action === "restart") {
        if (!pkgName) throw new Error("package_name required (not found in export_presets.cfg).");
        await execAsync(tools.adbBin, ["-s", serial, "logcat", "-c"], 4000);
        const launchArgs = args.activity
          ? ["-s", serial, "shell", "am", "start", "-n", `${pkgName}/${args.activity}`]
          : ["-s", serial, "shell", "monkey", "-p", pkgName, "-c", "android.intent.category.LAUNCHER", "1"];
        const launch = await execAsync(tools.adbBin, launchArgs, 12000);
        await new Promise((r) => setTimeout(r, 1500));
        const pidRes = await execAsync(tools.adbBin, ["-s", serial, "shell", "pidof", pkgName], 4000);
        const pid = pidRes.stdout.trim();
        const logRes = await execAsync(tools.adbBin, ["-s", serial, "logcat", "-d", "-v", "time", "-t", "120"], 6000);
        const parsedLog = parseAndroidLogcat(logRes.stdout);
        return {
          ok: launch.status === 0 && Boolean(pid),
          serial,
          package_name: pkgName,
          running_pid: pid || null,
          apk_path: apkPath || null,
          export: exportReport,
          startup_errors: parsedLog.godot_errors,
          startup_crashes: [...parsedLog.java_exceptions, ...parsedLog.native_crashes],
          launch_stdout: launch.stdout.trim(),
          launch_stderr: launch.stderr.trim(),
        };
      }
      throw new Error(`Unsupported android deploy action: ${action}`);
    }

    case "godot_android_logcat": {
      const tools = await resolveAndroidTools();
      if (!tools.adbBin) throw new Error("ADB executable not found.");
      const serial = await resolveTargetSerial(tools.adbBin, args.serial);
      const action = String(args.action || "read");

      if (action === "clear") {
        const r = await execAsync(tools.adbBin, ["-s", serial, "logcat", "-c"], 5000);
        return { ok: r.status === 0, serial, cleared: true };
      }

      const projectPath = resolveProjectPath(args);
      const presets = tools.editorInfo?.android_presets || parseAndroidPresetsFromDisk(projectPath);
      const pkgName = String(args.package_name || presets[0]?.package_name || "").trim();
      let pid = "";
      if (pkgName) {
        const pidRes = await execAsync(tools.adbBin, ["-s", serial, "shell", "pidof", pkgName], 4000);
        pid = pidRes.stdout.trim().split(/\s+/)[0] || "";
      }

      const tailN = Math.max(20, Math.min(2000, Number(args.tail_lines ?? 180)));
      const cliArgs = ["-s", serial, "logcat", "-d", "-v", "time"];
      if (action === "crashes") {
        cliArgs.push("-b", "crash", "-b", "main", "-t", String(Math.max(tailN, 400)));
      } else {
        cliArgs.push("-t", String(tailN));
        if (pid) cliArgs.push(`--pid=${pid}`);
        else if (args.godot_only !== false) {
          cliArgs.push("godot:V", "GodotEngine:V", "AndroidRuntime:E", "DEBUG:F", "ActivityManager:W", "*:S");
        }
      }

      const res = await execAsync(tools.adbBin, cliArgs, 10000);
      const parsed = parseAndroidLogcat(res.stdout);
      const rawLines = res.stdout.split(/\r?\n/).filter(Boolean);
      const crashCorpus = [...parsed.godot_errors, ...parsed.java_exceptions, ...parsed.native_crashes, ...parsed.anrs];
      const suggestedFixes = crashCorpus.length ? matchKnownSolutions(crashCorpus, 3) : [];
      return {
        ok: res.status === 0,
        serial,
        package_name: pkgName || null,
        scoped_pid: pid || null,
        ...parsed,
        suggested_known_fixes: suggestedFixes,
        raw_tail: rawLines.slice(-tailN).join("\n"),
      };
    }

    case "godot_android_inspect": {
      const tools = await resolveAndroidTools();
      if (!tools.adbBin) throw new Error("ADB executable not found.");
      const serial = await resolveTargetSerial(tools.adbBin, args.serial);
      const action = String(args.action || "screenshot");
      const projectPath = resolveProjectPath(args);
      const presets = tools.editorInfo?.android_presets || parseAndroidPresetsFromDisk(projectPath);
      const pkgName = String(args.package_name || presets[0]?.package_name || "").trim();

      if (action === "screenshot") {
        const { screenshotsDir } = ensureMemoryDirs();
        const stamp = new Date().toISOString().replace(/[:.]/g, "-");
        const outPath = args.output_path
          ? path.resolve(String(args.output_path))
          : path.join(screenshotsDir, `android_${serial.replace(/[^a-zA-Z0-9_-]/g, "_")}_${stamp}.png`);
        const cap = await execBinaryAsync(tools.adbBin, ["-s", serial, "exec-out", "screencap", "-p"], 15000);
        if (cap.status !== 0 || cap.buffer.length < 64) {
          return { ok: false, serial, error: cap.stderr || "ADB screencap returned empty PNG" };
        }
        fs.mkdirSync(path.dirname(outPath), { recursive: true });
        fs.writeFileSync(outPath, cap.buffer);
        const out = { ok: true, serial, output_path: outPath, bytes: cap.buffer.length };
        if (args.return_image) {
          out.mime_type = "image/png";
          out.base64 = cap.buffer.toString("base64");
        }
        return out;
      }

      if (action === "performance") {
        if (!pkgName) throw new Error("package_name required for Android performance inspection.");
        const [pidRes, memRes, gfxRes, batRes] = await Promise.all([
          execAsync(tools.adbBin, ["-s", serial, "shell", "pidof", pkgName], 4000),
          execAsync(tools.adbBin, ["-s", serial, "shell", "dumpsys", "meminfo", pkgName], 8000),
          execAsync(tools.adbBin, ["-s", serial, "shell", "dumpsys", "gfxinfo", pkgName], 8000),
          execAsync(tools.adbBin, ["-s", serial, "shell", "dumpsys", "battery"], 4000),
        ]);
        const memOut = memRes.stdout;
        const gfxOut = gfxRes.stdout;
        const pickKb = (re) => { const m = memOut.match(re); return m ? Math.round((Number(m[1]) / 1024) * 10) / 10 : null; };
        const pickStr = (re, src) => { const m = src.match(re); return m ? m[1].trim() : null; };
        return {
          ok: true,
          serial,
          package_name: pkgName,
          running_pid: pidRes.stdout.trim() || null,
          memory_mb: {
            total_pss: pickKb(/TOTAL PSS:\s*(\d+)/i) ?? pickKb(/TOTAL\s+(\d+)/i),
            native_heap: pickKb(/Native Heap\s+(\d+)/i),
            dalvik_heap: pickKb(/Dalvik Heap\s+(\d+)/i),
            graphics: pickKb(/Graphics\s+(\d+)/i),
            gl_mtrack: pickKb(/GL mtrack\s+(\d+)/i),
          },
          frames: {
            total_rendered: pickStr(/Total frames rendered:\s*(\d+)/i, gfxOut),
            janky_frames: pickStr(/Janky frames:\s*([^\r\n]+)/i, gfxOut),
            p50_ms: pickStr(/50th percentile:\s*([^\r\n]+)/i, gfxOut),
            p90_ms: pickStr(/90th percentile:\s*([^\r\n]+)/i, gfxOut),
            p95_ms: pickStr(/95th percentile:\s*([^\r\n]+)/i, gfxOut),
            p99_ms: pickStr(/99th percentile:\s*([^\r\n]+)/i, gfxOut),
          },
          battery_temp_c: (() => { const m = batRes.stdout.match(/temperature:\s*(\d+)/i); return m ? Number(m[1]) / 10 : null; })(),
        };
      }

      if (action === "app_state") {
        const [winRes, wmRes, pkgRes] = await Promise.all([
          execAsync(tools.adbBin, ["-s", serial, "shell", "dumpsys window | grep -E 'mCurrentFocus|mFocusedApp'"], 6000),
          execAsync(tools.adbBin, ["-s", serial, "shell", "wm size; wm density"], 4000),
          pkgName ? execAsync(tools.adbBin, ["-s", serial, "shell", `dumpsys package ${pkgName} | grep -E 'versionCode|versionName'`], 5000) : Promise.resolve({ stdout: "" }),
        ]);
        return {
          ok: true,
          serial,
          package_name: pkgName || null,
          focus: winRes.stdout.trim(),
          display: wmRes.stdout.trim(),
          package_version: pkgRes.stdout.trim(),
        };
      }

      if (action === "files") {
        if (!pkgName) throw new Error("package_name required for action='files'.");
        const sub = String(args.file_subpath || "").replace(/^\/+/, "");
        if (!sub) {
          const r = await execAsync(tools.adbBin, ["-s", serial, "shell", "run-as", pkgName, "ls", "-la", "files"], 6000);
          return { ok: r.status === 0, serial, package_name: pkgName, listing: r.stdout, stderr: r.stderr };
        }
        const r = await execAsync(tools.adbBin, ["-s", serial, "shell", "run-as", pkgName, "cat", `files/${sub}`], 6000);
        return { ok: r.status === 0, serial, package_name: pkgName, file: `files/${sub}`, content: r.stdout, stderr: r.stderr };
      }
      throw new Error(`Unknown android inspect action: ${action}`);
    }

    case "godot_android_input": {
      const tools = await resolveAndroidTools();
      if (!tools.adbBin) throw new Error("ADB executable not found.");
      const serial = await resolveTargetSerial(tools.adbBin, args.serial);
      const action = String(args.action || "tap");
      let res;

      if (action === "tap") {
        res = await execAsync(tools.adbBin, ["-s", serial, "shell", "input", "tap", String(Math.round(Number(args.x ?? 0))), String(Math.round(Number(args.y ?? 0)))], 6000);
      } else if (action === "long_press") {
        const x = String(Math.round(Number(args.x ?? 0)));
        const y = String(Math.round(Number(args.y ?? 0)));
        const dur = String(Math.max(300, Math.round(Number(args.duration_ms ?? 700))));
        res = await execAsync(tools.adbBin, ["-s", serial, "shell", "input", "swipe", x, y, x, y, dur], 8000);
      } else if (action === "swipe") {
        const dur = String(Math.max(50, Math.round(Number(args.duration_ms ?? 250))));
        res = await execAsync(tools.adbBin, [
          "-s", serial, "shell", "input", "swipe",
          String(Math.round(Number(args.x ?? 0))), String(Math.round(Number(args.y ?? 0))),
          String(Math.round(Number(args.x2 ?? 0))), String(Math.round(Number(args.y2 ?? 0))), dur,
        ], 8000);
      } else if (action === "keyevent") {
        let key = String(args.key || "BACK").trim().toUpperCase();
        if (!/^\d+$/.test(key) && !key.startsWith("KEYCODE_")) key = `KEYCODE_${key}`;
        res = await execAsync(tools.adbBin, ["-s", serial, "shell", "input", "keyevent", key], 6000);
      } else if (action === "text") {
        const escaped = String(args.text || "").replace(/ /g, "%s");
        res = await execAsync(tools.adbBin, ["-s", serial, "shell", "input", "text", escaped], 6000);
      } else if (action === "rotate") {
        const ori = String(args.orientation || "landscape");
        if (ori === "auto") {
          res = await execAsync(tools.adbBin, ["-s", serial, "shell", "settings put system accelerometer_rotation 1"], 6000);
        } else {
          const rotVal = ori === "portrait" ? "0" : (ori === "reverse_landscape" ? "3" : "1");
          res = await execAsync(tools.adbBin, ["-s", serial, "shell", `settings put system accelerometer_rotation 0 && settings put system user_rotation ${rotVal}`], 6000);
        }
      } else if (action === "sensor") {
        const sName = String(args.sensor_name || "acceleration").trim();
        const vals = Array.isArray(args.sensor_values) ? args.sensor_values.map(Number) : [0, 9.81, 0];
        res = await execAsync(tools.adbBin, ["-s", serial, "emu", "sensor", "set", sName, vals.join(":")], 6000);
      } else {
        throw new Error(`Unknown android input action: ${action}`);
      }
      return { ok: res.status === 0, serial, action, stdout: res.stdout.trim(), stderr: res.stderr.trim() };
    }

    // --- Personal Cross-Project Memory & Templates (Self-Compacting Brain) ---
    case "godot_memory_recall": {
      const kb = loadKnowledgeBase();
      let compactionReport = null;
      if (args.compact_storage) {
        compactionReport = compactKnowledgeBase(kb);
        saveKnowledgeBase(kb);
        // Also compact project_registry.json when compact_storage is requested
        const reg = loadProjectRegistry();
        for (const k of Object.keys(reg.projects)) {
          reg.projects[k] = compactProjectProfile(reg.projects[k]);
        }
        saveProjectRegistry(reg);
      }

      const q = String(args.query || "").trim().toLowerCase();
      const cat = args.category || null;
      const proj = args.project ? String(args.project).toLowerCase() : null;
      const tagFilter = Array.isArray(args.tags) ? args.tags.map((t) => String(t).toLowerCase()) : [];
      const includeCritical = args.include_critical !== false;
      const compactMode = args.compact !== false;
      const includeCode = Boolean(args.include_code);
      const limit = Math.max(1, Math.min(40, Number(args.limit ?? 12)));

      const matched = [];
      const criticalExtras = [];
      for (const entry of kb.entries) {
        if (!entry.title || String(entry.title).toLowerCase() === "undefined") continue;
        let matches = true;
        if (cat && entry.category !== cat) matches = false;
        if (proj && String(entry.project || "").toLowerCase() !== proj) matches = false;
        if (tagFilter.length > 0) {
          const etags = (entry.tags || []).map((t) => String(t).toLowerCase());
          if (!tagFilter.some((t) => etags.includes(t))) matches = false;
        }
        if (q) {
          const hay = [entry.title, entry.context, entry.rule_or_solution, entry.code_example, ...(entry.tags || [])].filter(Boolean).join(" ").toLowerCase();
          if (!q.split(/\s+/).filter(Boolean).some((tok) => hay.includes(tok))) matches = false;
        }
        if (matches) matched.push(entry);
        else if (includeCritical && !cat && (entry.severity === "critical" || entry.severity === "high" || entry.category === "preference")) criticalExtras.push(entry);
      }
      const combined = [...matched.slice(0, limit)];
      const maxExtras = Math.min(6, limit);
      let extraAdded = 0;
      for (const ex of criticalExtras) {
        if (extraAdded >= maxExtras) break;
        if (!combined.some((m) => m.id === ex.id)) {
          combined.push(ex);
          extraAdded++;
        }
      }
      if (combined.length > 0) {
        const ids = new Set(combined.map((e) => e.id));
        for (const e of kb.entries) if (ids.has(e.id)) e.recall_count = (e.recall_count || 0) + 1;
        saveKnowledgeBase(kb);
      }
      const formatted = combined.map((e) => {
        if (!compactMode) return e;
        const out = {
          id: e.id,
          category: e.category,
          severity: e.severity,
          title: e.title,
          rule_or_solution: e.rule_or_solution,
          tags: e.tags || [],
        };
        if (e.project) out.project = e.project;
        if (includeCode && e.code_example) out.code_example = e.code_example;
        return out;
      });
      return {
        ok: true,
        compact_mode: compactMode,
        total_stored: kb.entries.length,
        returned: formatted.length,
        compaction: compactionReport,
        knowledge_base_md: getMemoryPaths().kbMdPath,
        entries: formatted,
      };
    }

    case "godot_memory_record": {
      const titleStr = trimCap(args.title, KB_LIMITS.maxTitle);
      const solutionStr = trimCap(args.rule_or_solution, KB_LIMITS.maxSolution);
      if (!titleStr || titleStr.toLowerCase() === "undefined") {
        throw new Error("Invalid memory entry: non-empty 'title' is required.");
      }
      if (!solutionStr || solutionStr.toLowerCase() === "undefined") {
        throw new Error("Invalid memory entry: non-empty 'rule_or_solution' is required.");
      }
      const kb = loadKnowledgeBase();
      const now = new Date().toISOString();
      const normCat = normalizeCategory(args.category);
      let existingIdx = args.id ? kb.entries.findIndex((e) => e.id === args.id) : -1;
      if (existingIdx === -1) {
        existingIdx = kb.entries.findIndex((e) => normalizeCategory(e.category) === normCat && String(e.title || "").trim().toLowerCase() === titleStr.toLowerCase());
      }
      const id = existingIdx >= 0
        ? kb.entries[existingIdx].id
        : (args.id || `${normCat}-${titleStr.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "").slice(0, 32)}-${crypto.randomBytes(2).toString("hex")}`);
      const entry = {
        id,
        category: normCat,
        title: titleStr,
        context: trimCap(args.context, KB_LIMITS.maxContext),
        rule_or_solution: solutionStr,
        code_example: trimCap(args.code_example, KB_LIMITS.maxCode),
        tags: [...new Set((Array.isArray(args.tags) ? args.tags : []).map((t) => String(t || "").trim().toLowerCase()).filter(Boolean))].slice(0, KB_LIMITS.maxTags),
        project: trimCap(args.project, 60),
        severity: SEVERITY_RANK[args.severity] ? args.severity : (normCat === "mistake" ? "high" : "info"),
        recall_count: existingIdx >= 0 ? kb.entries[existingIdx].recall_count || 0 : 0,
        created_at: existingIdx >= 0 ? kb.entries[existingIdx].created_at : now,
        updated_at: now,
      };
      if (existingIdx >= 0) kb.entries[existingIdx] = entry;
      else kb.entries.push(entry);
      const compaction = compactKnowledgeBase(kb);
      saveKnowledgeBase(kb);
      return { ok: true, updated: existingIdx >= 0, total_stored: kb.entries.length, compaction, entry, knowledge_base_md: getMemoryPaths().kbMdPath };
    }

    case "godot_memory_delete": {
      const kb = loadKnowledgeBase();
      const before = kb.entries.length;
      kb.entries = kb.entries.filter((e) => e.id !== args.id);
      const removed = kb.entries.length < before;
      if (removed) saveKnowledgeBase(kb);
      return { ok: removed, deleted_id: args.id, total_stored: kb.entries.length };
    }

    case "godot_project_profile": {
      const reg = loadProjectRegistry();
      const action = String(args.action || "list");
      if (action === "list") return { ok: true, count: Object.keys(reg.projects).length, projects: Object.values(reg.projects) };
      const rawPath = args.project_path || resolveProjectPath(args);
      if (!rawPath) throw new Error("project_path is required.");
      const key = normalizeProjectKey(rawPath);
      if (action === "get") return { ok: Boolean(reg.projects[key]), profile: reg.projects[key] || null };
      if (action === "upsert" || action === "set") {
        const prev = reg.projects[key] || {};
        const now = new Date().toISOString();
        const profile = compactProjectProfile({
          project_path: path.resolve(String(rawPath)),
          name: args.name || prev.name || path.basename(rawPath),
          genre: args.genre ?? prev.genre ?? "",
          godot_version: args.godot_version ?? prev.godot_version ?? "4.x",
          architecture_notes: args.architecture_notes ?? prev.architecture_notes ?? "",
          systems: Array.isArray(args.systems) ? args.systems : prev.systems || [],
          key_files: Array.isArray(args.key_files) ? args.key_files : prev.key_files || [],
          lessons: Array.isArray(args.lessons) ? args.lessons : prev.lessons || [],
          created_at: prev.created_at || now,
          updated_at: now,
        });
        reg.projects[key] = profile;
        saveProjectRegistry(reg);
        return { ok: true, profile };
      }
      throw new Error(`Unknown project_profile action: ${action}`);
    }

    case "godot_template_manage": {
      const { templatesDir } = ensureMemoryDirs();
      const action = String(args.action || "list");
      const safeRel = (cat, nm) => {
        const cleanCat = cat ? String(cat).replace(/[^a-zA-Z0-9_-]/g, "") : "";
        const cleanName = path.basename(String(nm || ""));
        if (!cleanName) throw new Error("Template 'name' is required.");
        return cleanCat ? path.join(templatesDir, cleanCat, cleanName) : path.join(templatesDir, cleanName);
      };
      if (action === "list") {
        const meta = readJsonFile(path.join(templatesDir, "index.json"), {});
        const files = [];
        const walk = (dir) => {
          for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
            const fp = path.join(dir, e.name);
            if (e.isDirectory()) walk(fp);
            else if (e.name !== "index.json") {
              const rel = path.relative(templatesDir, fp).replace(/\\/g, "/");
              files.push({ template: rel, description: meta[rel]?.description || "", updated_at: meta[rel]?.updated_at || null });
            }
          }
        };
        walk(templatesDir);
        return { ok: true, templates_dir: templatesDir, templates: files };
      }
      const tplPath = safeRel(args.category, args.name);
      const relKey = path.relative(templatesDir, tplPath).replace(/\\/g, "/");
      const metaPath = path.join(templatesDir, "index.json");
      if (action === "get") {
        if (!fs.existsSync(tplPath)) throw new Error(`Template not found: ${relKey}`);
        const meta = readJsonFile(metaPath, {});
        return { ok: true, template: relKey, description: meta[relKey]?.description || "", content: fs.readFileSync(tplPath, "utf8") };
      }
      if (action === "save") {
        if (typeof args.content !== "string") throw new Error("'content' is required for save.");
        fs.mkdirSync(path.dirname(tplPath), { recursive: true });
        fs.writeFileSync(tplPath, args.content, "utf8");
        const meta = readJsonFile(metaPath, {});
        meta[relKey] = { description: args.description || meta[relKey]?.description || "", updated_at: new Date().toISOString() };
        writeJsonFile(metaPath, meta);
        return { ok: true, saved: tplPath, template: relKey };
      }
      if (action === "apply") {
        if (!fs.existsSync(tplPath)) throw new Error(`Template not found: ${relKey}`);
        if (!args.target_file_path) throw new Error("'target_file_path' is required for apply.");
        const target = path.resolve(String(args.target_file_path));
        if (fs.existsSync(target) && !args.overwrite) throw new Error(`Target exists (pass overwrite: true): ${target}`);
        fs.mkdirSync(path.dirname(target), { recursive: true });
        fs.copyFileSync(tplPath, target);
        return { ok: true, applied: relKey, target_file_path: target };
      }
      if (action === "delete") {
        if (!fs.existsSync(tplPath)) return { ok: false, error: `Template not found: ${relKey}` };
        fs.unlinkSync(tplPath);
        const meta = readJsonFile(metaPath, {});
        delete meta[relKey];
        writeJsonFile(metaPath, meta);
        return { ok: true, deleted: relKey };
      }
      throw new Error(`Unknown template action: ${action}`);
    }

    default:
      throw new Error(`Unknown tool: ${name}`);
  }
}

// ============================================================================
// MCP JSON-RPC stdio Transport
// ============================================================================

const subscribedResources = new Set();

function sendMessage(msg) { process.stdout.write(`${JSON.stringify(msg)}\n`); }
function sendResult(id, result) { sendMessage({ jsonrpc: "2.0", id, result }); }
function sendError(id, code, message) { sendMessage({ jsonrpc: "2.0", id, error: { code, message } }); }

bridgeClient.onNotification = (evName) => {
  if (subscribedResources.has("godot://editor/events")) {
    sendMessage({ jsonrpc: "2.0", method: "notifications/resources/updated", params: { uri: "godot://editor/events" } });
  }
  if (subscribedResources.has("godot://editor/state") && (evName.startsWith("editor.") || evName === "user.context_push" || evName.startsWith("debugger."))) {
    sendMessage({ jsonrpc: "2.0", method: "notifications/resources/updated", params: { uri: "godot://editor/state" } });
  }
};

const rl = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });
let lineQueue = Promise.resolve();
rl.on("close", () => bridgeClient.stop());
rl.on("line", (line) => {
  lineQueue = lineQueue.then(() => handleLine(line)).catch((err) => process.stderr.write(`Unhandled line error: ${err.message}\n`));
});

async function handleLine(line) {
  const trimmed = line.trim();
  if (!trimmed) return;
  let req;
  try { req = JSON.parse(trimmed); } catch (err) { process.stderr.write(`Invalid JSON-RPC input: ${err.message}\n`); return; }
  const { id, method, params } = req;
  if (id === undefined || id === null) return;

  try {
    if (method === "initialize") {
      bridgeClient.start();
      sendResult(id, {
        protocolVersion: params?.protocolVersion || "2024-11-05",
        capabilities: { tools: {}, resources: { subscribe: true, listChanged: false }, prompts: { listChanged: false } },
        serverInfo: { name: SERVER_NAME, version: SERVER_VERSION },
      });
      return;
    }
    if (method === "ping") { sendResult(id, {}); return; }
    if (method === "tools/list") { sendResult(id, { tools: TOOLS }); return; }
    if (method === "resources/list") { sendResult(id, { resources: RESOURCES }); return; }
    if (method === "resources/subscribe") { if (params?.uri) subscribedResources.add(String(params.uri)); sendResult(id, {}); return; }
    if (method === "resources/unsubscribe") { if (params?.uri) subscribedResources.delete(String(params.uri)); sendResult(id, {}); return; }
    if (method === "resources/read") {
      const uri = String(params?.uri || "");
      sendResult(id, { contents: [{ uri, mimeType: "application/json", text: JSON.stringify(await readResource(uri), null, 2) }] });
      return;
    }
    if (method === "prompts/list") { sendResult(id, { prompts: PROMPTS }); return; }
    if (method === "prompts/get") {
      const pname = String(params?.name || "");
      const goal = params?.arguments?.goal ? ` Focus on: ${params.arguments.goal}.` : "";
      if (pname === "inspect-current-scene") {
        sendResult(id, { description: "Inspect active Godot scene", messages: [{ role: "user", content: { type: "text", text: "Check godot_editor_events (live_state) and godot_editor_get_scene_tree, then summarize the current scene architecture and selection." } }] });
        return;
      }
      if (pname === "playtest-and-verify") {
        sendResult(id, { description: "Desktop playtest & verify", messages: [{ role: "user", content: { type: "text", text: `Start the project via godot_editor_play_control (main), wait for runtime.ready via godot_editor_events (wait_for), drive inputs with godot_runtime_input, capture a runtime screenshot with godot_editor_screenshot (target: 'runtime', return_image: true), and report FPS & errors.${goal}` } }] });
        return;
      }
      if (pname === "debug-live-errors") {
        sendResult(id, { description: "Diagnose live Godot errors", messages: [{ role: "user", content: { type: "text", text: "Inspect godot_editor_events, godot_runtime_performance (include_logs: true), and godot_read_logs to diagnose all current errors and propose fixes." } }] });
        return;
      }
      if (pname === "android-test-and-debug") {
        sendResult(id, { description: "Live Android device/emulator test & crash debug", messages: [{ role: "user", content: { type: "text", text: `Call godot_android_devices to verify connected phones/emulators, deploy cleanly with godot_android_deploy (action: 'export_and_run', clean_export: true), capture a live screen with godot_android_inspect (action: 'screenshot', return_image: true), check FPS/PSS with godot_android_inspect (action: 'performance'), and inspect crashes via godot_android_logcat.${goal}` } }] });
        return;
      }
      sendError(id, -32602, `Unknown prompt: ${pname}`);
      return;
    }
    if (method === "tools/call") {
      const toolName = params?.name;
      const toolArgs = params?.arguments || {};
      try {
        const data = await executeTool(toolName, toolArgs);
        const bridgeError = data && data.reachable === false;
        const content = [];

        const b64 = data?.data?.base64 || data?.base64;
        if ((toolName === "godot_editor_screenshot" || toolName === "godot_android_inspect") && typeof b64 === "string" && b64.length > 0) {
          const metaCopy = JSON.parse(JSON.stringify(data));
          if (metaCopy.data?.base64) delete metaCopy.data.base64;
          if (metaCopy.base64) delete metaCopy.base64;
          content.push({ type: "text", text: JSON.stringify(metaCopy, null, 2) });
          content.push({ type: "image", data: b64, mimeType: data?.data?.mime_type || data?.mime_type || "image/png" });
        } else {
          content.push({ type: "text", text: JSON.stringify(data, null, 2) });
        }

        sendResult(id, { content, isError: Boolean(bridgeError || (data && data.ok === false && data.valid !== true)) });
      } catch (err) {
        sendResult(id, { content: [{ type: "text", text: JSON.stringify({ ok: false, error: err.message }, null, 2) }], isError: true });
      }
      return;
    }
    sendError(id, -32601, `Method not found: ${method}`);
  } catch (err) {
    sendError(id, -32603, err.message || "Internal error");
  }
}

