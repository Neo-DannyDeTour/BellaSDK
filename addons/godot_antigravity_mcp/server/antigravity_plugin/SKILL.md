---
name: godot-workflow
description: End-to-end Godot 4.x & Android development workflow via Godot Antigravity MCP (v3.2): real-time WebSocket JSON-RPC 2.0, instant push events, smart whole-project diagnostics & error-to-memory recall, atomic batch UndoRedo, live desktop runtime playtesting, direct Android ADB device/emulator deployment & crash debugging, and cross-project local memory.
---

# Godot 4 & Godot Antigravity MCP Workflow (v3.2)

Follow this closed-loop workflow for Godot 4 desktop and Android game development.

## 1. Pre-Task Memory Recall & Project X-Ray

Before creating files or editing scenes:
1. Call `godot_memory_recall` with keywords/tags relevant to the task (`include_critical: true`).
2. Call `godot_project_profile` (`action: "list"` or `"get"`) to check project architecture and cross-project lessons.
3. Call `godot_project_diagnose` on unfamiliar or broken projects for an instant 0–100 health X-ray (checks `project.godot`, autoloads, broken `res://` refs, Godot 3 legacy API leaks, Android presets, and matching known fixes).
4. Call `godot_template_manage` (`action: "list"`) if starting a reusable system (controller, state machine, shader, UI).

## 2. Check Live WebSocket Bridge & Events

1. Call `godot_status` to check Godot binaries, live WebSocket status (`ws://127.0.0.1:6572`), RTT latency, Android SDK readiness, live Editor state cache, and memory stats.
2. Call `godot_editor_events` (`action: "live_state"` or `"list"`) to read instant pushed events (scene switches, selection, saves, debugger breaks, or notes pushed straight from Godot's toolbar) without polling.
3. If the Editor is closed during an active Godot editing task, install/update via `godot_install_editor_addon` and open via `godot_launch_editor`.

## 3. Live Editor Authoring (WebSocket JSON-RPC 2.0)

- **Inspect First:** `godot_editor_get_scene_tree` (with `max_depth`/`max_nodes`), `godot_editor_find_nodes`, `godot_editor_inspect_node`, `godot_editor_selection`, `godot_editor_inspect_class` (live `ClassDB`), and `godot_editor_script` (`action: "outline"` for compact symbol & `preload` maps).
- **Atomic Batch Edits:** Prefer `godot_editor_batch` to group multi-node/signal edits into ONE WebSocket frame and ONE `Ctrl+Z` UndoRedo step.
- **Scene, Node & Signal Control:** `godot_editor_scene_action`, `godot_editor_add_node`, `godot_editor_instantiate_scene`, `godot_editor_update_node`, `godot_editor_delete_node`, `godot_editor_duplicate_node`, `godot_editor_reorder_node`, `godot_editor_signals`.
- **2D/3D/Shader/Script/Config:** `godot_editor_tilemap` (`TileMapLayer`/`GridMap`), `godot_editor_animation` (`AnimationPlayer`), `godot_editor_script` (open/save/reload/breakpoints/outline), `godot_editor_resource` (`.tres`/`.res`/`ResourceUID`/`ShaderMaterial` uniforms), `godot_editor_project_config` (`settings`, `autoload`, `input_map`, `audio_buses`, `layers`, `plugins`), `godot_editor_custom_tool`, `godot_editor_eval`.

## 4. Desktop Runtime Playtesting & Visual Verification

1. **Validate Scripts:** Run `godot_validate_script` after editing `.gd` files (also check auto-attached `suggested_known_fixes` on any errors) and trigger `godot_editor_play_control` (`action: "rescan"`).
2. **Editor Screenshot:** Call `godot_editor_screenshot` (`target: "2d" | "3d" | "editor"`, `return_image: true`).
3. **Live Desktop Playtest:**
   - Start with `godot_editor_play_control` (`action: "main" | "current"`).
   - Await `runtime.ready` with `godot_editor_events` (`action: "wait_for"`, `filter: "runtime.ready"`).
   - Inspect live state with `godot_runtime_tree`, `godot_runtime_inspect`, `godot_runtime_performance` (`include_logs: true`).
   - Drive gameplay via `godot_runtime_input` / `godot_runtime_mutate` and capture frames with `godot_editor_screenshot` (`target: "runtime"`, `return_image: true`).
   - Stop with `godot_editor_play_control` (`action: "stop"`).

## 5. Direct Android Device & Emulator Debugging (ADB)

Test Godot games directly on USB/Wi-Fi Android phones (with USB Debugging enabled) or Android Studio AVD emulators:
1. **Discover Devices & Presets:** Call `godot_android_devices` to verify connected devices/emulators, Android SDK/ADB status, unauthorized USB prompts, and Android presets in `export_presets.cfg`.
2. **Clean Export, Install & Launch:** Call `godot_android_deploy` (`action: "export_and_run"`, `clean_export: true`). This safely strips editor-bridge autoloads during export (restoring `project.godot` in a `finally` block), stops lingering Windows Gradle daemons after export, installs the APK with `adb install -r -t`, clears stale logcat, optionally reverses debug ports, and launches the app.
3. **Live Crash & Error Triage:** Call `godot_android_logcat` (`action: "read"` or `"crashes"`) to extract structured Godot `ERROR:` / `SCRIPT ERROR:`, Java `FATAL EXCEPTION` stack traces, native SIGSEGV tombstones, ANRs, and matching `suggested_known_fixes` scoped to your package PID.
4. **Live Visual, FPS & Memory Inspection:** Call `godot_android_inspect` (`action: "screenshot"` with `return_image: true` to see the live phone screen; `"performance"` for live `dumpsys meminfo` PSS + `dumpsys gfxinfo` frame/jank metrics; `"app_state"` for activity/orientation; `"files"` to inspect debuggable app data).
5. **Autonomous Android Input & Sensor Testing:** Call `godot_android_input` (`tap`, `long_press`, `swipe`, `keyevent`, `text`, `rotate`, or emulator `sensor` acceleration for tilt games).

## 6. Post-Task Learning

Record confirmed bug fixes, Godot 4 quirks, Android findings, and reusable architecture patterns via `godot_memory_record`, `godot_project_profile`, and `godot_template_manage`.
