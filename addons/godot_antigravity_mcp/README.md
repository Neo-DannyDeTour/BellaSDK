# Godot Antigravity MCP v3.2.1

Real-time bidirectional **WebSocket JSON-RPC 2.0** bridge, **Google Material 3 Control Center**, **Smart Project Brain**, **Live Runtime Playtest Debugger**, and **Direct Android ADB Device/Emulator Testing** for **Godot 4.3+** — built exclusively for **Antigravity** with **zero external dependencies**.

## Quick Start (30 Seconds)

1. Enable **Godot Antigravity MCP** in **Project → Project Settings → Plugins**.
2. Click the animated **Antigravity** pill in the top-right Godot Editor toolbar.
3. Click **1-Click Setup Plugin** (installs the bundled zero-dependency MCP server, scoped Godot rules, and workflow skill into `~/.gemini/config/plugins/godot-antigravity-mcp/`).
4. Click **Launch Antigravity** (when installed & offline) to open your Godot project straight in Antigravity and start building!

## Highlights

- **49 MCP Tools · 5 Resources · 4 Prompts:** Scene tree, atomic `Ctrl+Z` batch UndoRedo, `TileMapLayer`/`GridMap`, `AnimationPlayer`, `ShaderMaterial`, `ScriptEditor` + breakpoints + symbol `outline`, `ClassDB`, `godot_project_diagnose` whole-project X-ray, desktop runtime playtest, and 5 direct Android ADB tools.
- **Smart Error-to-Memory Brain:** Automatically matches script/log/Android errors against your local `KNOWLEDGE_BASE.md` and returns `suggested_known_fixes`.
- **Dedicated Folders Hub:** Open the Addon, MCP Server, Antigravity Plugin, Config, Knowledge & Memory, Project Root, Godot Logs, or Android SDK directory in one click right inside Godot.
- **Zero External Dependencies:** Native Godot 4 `WebSocketPeer` + pure Node.js 18+ ESM server (`server/godot-antigravity-mcp.mjs`).

**Repository:** https://github.com/kmaksuut/godot-antigravity-mcp
**License:** MIT
