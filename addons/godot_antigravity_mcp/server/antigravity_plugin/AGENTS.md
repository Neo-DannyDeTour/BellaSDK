# Godot 4 & Godot Antigravity MCP Rules (Antigravity)

> **Scope:** Apply these rules **ONLY** when working in a Godot 4 workspace (containing `project.godot`, `.gd`, `.tscn`, `.tres`, or `.gdshader` files) or when the user explicitly asks about Godot. Ignore completely in non-Godot projects.

- **Godot 4.x / GDScript 2.0 Only:** Use `@export`, `@onready`, `super()`, `Signal.connect()`, `instantiate()`, `CharacterBody2D/3D`, `PackedScene`, and `EditorInterface` directly. Never use Godot 3 APIs (`export var`, `onready var`, `instance()`, `KinematicBody2D`, `get_editor_interface()`).
- **Prefer Godot Antigravity MCP Tools Over Ad-Hoc Shell Commands:** Use `godot_status`, `godot_project_diagnose`, `godot_editor_*`, `godot_editor_batch`, `godot_editor_events`, `godot_runtime_*`, `godot_android_*`, `godot_validate_script`, `godot_read_logs`, and `godot_export_project` when working on Godot projects.
- **Inspect Before Guessing:** When unsure of a Godot 4.x class property, method, signal, or constant, call `godot_editor_inspect_class` (live `ClassDB`) or `godot_editor_inspect_node` before writing code. Use `godot_editor_script` (`action: "outline"`) to map large scripts quickly.
- **Cross-Project Memory & Continuous Learning:** At the start of a Godot task, call `godot_memory_recall` (and `godot_project_profile` or `godot_project_diagnose` when relevant) so past mistakes are never repeated. Pay attention to `suggested_known_fixes` automatically returned on errors, and record new confirmed fixes via `godot_memory_record`.
- **Clean Verification Loop:**
  - Validate modified `.gd` scripts with `godot_validate_script` and call `godot_editor_play_control` (`action: "rescan"`) while the Editor is open.
  - Visually verify 2D/3D/UI edits with `godot_editor_screenshot` (`target: "editor" | "2d" | "3d" | "runtime"`).
  - For Android games, deploy and verify directly on connected Android devices or Android Studio emulators via `godot_android_devices`, `godot_android_deploy` (with `clean_export: true` for clean builds), `godot_android_logcat`, `godot_android_inspect`, and `godot_android_input`.
- **Bridge Recovery:** When an active Godot task needs the live Editor and `editor_bridge.reachable` is `false`, install/upgrade the addon with `godot_install_editor_addon` and launch the Editor with `godot_launch_editor` rather than failing silently.
