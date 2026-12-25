## Provides an in-game developer terminal with autocomplete and execution.
#class_name InGameConsole
extends CanvasLayer

## Action name for toggling the developer console.
const ACTION_CONSOLE: StringName = &"console"

## Action name for toggling the developer console via F3/debug menu.
const ACTION_DEBUG_MENU: StringName = &"debug_menu"

## Maximum allowed recursion depth for nested alias expansion and exec calls.
const MAX_RECURSION_DEPTH: int = 8

## Maximum height in pixels for the bounded autocomplete suggestion scroll container.
const MAX_SUGGESTION_HEIGHT: float = 160.0

## Startup configuration script path executed once when console access is enabled.
const AUTOEXEC_PATH: String = "user://cfg/autoexec.cfg"

## Allowed sandboxed configuration directory prefixes for exec.
const ALLOWED_CFG_PREFIXES: Array[String] = ["user://cfg/", "res://cfg/"]

## Central registry storing and routing [ConsoleCommand] instances.
var registry: ConsoleCommandRegistry = ConsoleCommandRegistry.new()

## Manages [ConsoleHistory] command submission and navigation.
var history: ConsoleHistory = ConsoleHistory.new(100)

## Holds the list of autocomplete string matches for current input.
var current_matches: Array[String] = []

## Tracks currently selected index within autocomplete matches.
var match_index: int = -1

## Prevents text change events from triggering during match navigation.
var is_navigating_matches: bool = false

## Indicates whether console UI nodes have been fully initialized.
var is_ui_ready: bool = false

## Stores queued messages to display when UI initializes.
var message_history: Array[Dictionary] = []

## Tracks active state of boolean commands to allow single-word toggling.
var toggle_states: Dictionary = {
	"aimassist": false,
	"audio_spatial": true,
	"collision": false,
	"fly": false,
	"fullbright": false,
	"god": false,
	"hidehud": false,
	"highcontrast": false,
	"infinite_ammo": false,
	"mono_audio": false,
	"noclip": false,
	"noshake": false,
	"photosensitivity": false,
	"shadows": true,
	"showcolliders": false,
	"showfps": false,
	"showtrigger": false,
	"showtriggers": false,
	"subtitles": false,
	"togglecrouch": false,
	"togglesprint": false,
	"visionassist": false,
	"wireframe": false,
	"wireframeoverlay": false,
	"wolfvision": false,
	"wolfmode": false,
}

## Bridge context providing output and state access to command modules.
var context: ConsoleContext = null

## Core application and terminal lifecycle command registrar.
var system_commands: ConsoleSystemCommands = null

## Gameplay cheats and entity spawning command registrar.
var cheat_commands: ConsoleCheatCommands = null

## Accessibility, audio, video, and render debug command registrar.
var settings_commands: ConsoleSettingsCommands = null

## Dictionary of user-bound physical keys mapped to console command strings.
var custom_keybinds: Dictionary[String, String] = {}

## Dictionary of user-defined command macros keyed by lowercase alias name.
var aliases: Dictionary[String, String] = {}

## Optional debug-build override for unit tests (null falls back to OS.is_debug_build()).
var debug_build_override: Variant = null

## Optional command-line arguments override for unit tests (null uses OS.get_cmdline_args()).
var cmdline_args_override: Variant = null

## Tracks whether the Tilde/console key is currently held down.
var _tilde_held: bool = false

## Tracks whether a GestureInputManager chord was triggered while Tilde was held.
var _tilde_chord_used: bool = false

## Captured SceneTree pause state prior to opening the console.
var _previous_paused_state: bool = false

## Captured Input.mouse_mode prior to opening the console.
var _previous_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE

## Tracks whether open state has been captured for restoration on close.
var _has_captured_open_state: bool = false

## Tracks current exec nesting depth for recursion guardrails.
var _current_exec_depth: int = 0

## Ensures startup autoexec.cfg executes at most once.
var _autoexec_loaded: bool = false

# --------------------------------------
# NODE REFERENCES
# --------------------------------------
## Reference to [RichTextLabel] output log display.
@onready var output_log: RichTextLabel = $BackgroundPanel/LayoutContainer/OutputLog

## Reference to bounded [ScrollContainer] wrapping autocomplete suggestions.
@onready var suggestion_scroll: ScrollContainer = $BackgroundPanel/LayoutContainer/SuggestionScroll

## Reference to [RichTextLabel] suggestion display.
@onready var suggestion_label: RichTextLabel = (
	get_node("BackgroundPanel/LayoutContainer/SuggestionScroll/SuggestionLog") as RichTextLabel
)

## Reference to [LineEdit] text input bar.
@onready var command_input: LineEdit = $BackgroundPanel/LayoutContainer/CommandInput


# --------------------------------------
# LIFECYCLE METHODS
# --------------------------------------
## Lifecycle constructor initializing context and registering command modules.
func _init() -> void:
	print("InGameConsole: _init() registering default commands.")
	context = ConsoleContext.new(self, toggle_states)
	system_commands = ConsoleSystemCommands.new(context)
	cheat_commands = ConsoleCheatCommands.new(context)
	settings_commands = ConsoleSettingsCommands.new(context)
	_register_all_commands()


## Lifecycle initialization binding UI events and signal handlers.
func _ready() -> void:
	print("InGameConsole: _ready() binding UI signals.")
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 128
	visible = false
	get_tree().paused = false

	command_input.placeholder_text = tr("Type a command...")
	command_input.gui_input.connect(_on_line_edit_gui_input)
	command_input.text_changed.connect(_on_text_changed)

	output_log.scroll_following = true
	output_log.selection_enabled = true
	output_log.bbcode_enabled = true

	suggestion_scroll.visible = false
	suggestion_scroll.custom_minimum_size = Vector2(0.0, 0.0)
	suggestion_label.bbcode_enabled = true
	suggestion_label.fit_content = true
	suggestion_label.scroll_active = false
	suggestion_label.visible = false

	is_ui_ready = true

	for msg: Dictionary in message_history:
		var raw_color: Variant = msg.get("color", Color.WHITE)
		var text_color: Color = Color.WHITE
		if raw_color is Color:
			text_color = raw_color
		elif raw_color is String:
			var color_str: String = raw_color
			text_color = Color(color_str)
		elif raw_color is int:
			var color_int: int = raw_color
			text_color = Color(color_int)

		var raw_text: Variant = msg.get("text", "")
		var text_content: String = str(raw_text)

		output_log.push_color(text_color)
		output_log.add_text(text_content)
		output_log.pop()
		output_log.newline()

	_connect_event_bus()
	_load_custom_keybinds()
	_run_autoexec()


## Cleanly disconnects global event bus subscriptions when exiting scene tree.
func _exit_tree() -> void:
	if (
		Events.has_signal(&"console_toggle_requested")
		and Events.console_toggle_requested.is_connected(_on_console_toggle_requested)
	):
		Events.console_toggle_requested.disconnect(_on_console_toggle_requested)
	if (
		Events.has_signal(&"noclip_toggled")
		and Events.noclip_toggled.is_connected(_on_external_noclip_toggled)
	):
		Events.noclip_toggled.disconnect(_on_external_noclip_toggled)
	if (
		Events.has_signal(&"infinite_ammo_toggled")
		and Events.infinite_ammo_toggled.is_connected(_on_external_infinite_ammo_toggled)
	):
		Events.infinite_ammo_toggled.disconnect(_on_external_infinite_ammo_toggled)
	if (
		is_instance_valid(GestureInputManager)
		and GestureInputManager.action_triggered.is_connected(_on_gesture_action_triggered)
	):
		GestureInputManager.action_triggered.disconnect(_on_gesture_action_triggered)

	if registry != null:
		registry.clear()
	if context != null:
		context.host = null
	system_commands = null
	cheat_commands = null
	settings_commands = null
	context = null
	registry = null


## Intercepts global console hotkeys, Escape dismissal, and custom keybinds.
func _input(event: InputEvent) -> void:
	if _handle_console_toggle_hotkeys(event):
		return

	if event.is_action_pressed(&"ui_cancel") and visible:
		print("InGameConsole: ui_cancel pressed. Closing console.")
		_on_console_toggle_requested()
		get_viewport().set_input_as_handled()
		return

	if not visible and event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if key_event.is_pressed() and not key_event.is_echo():
			var key_name: String = OS.get_keycode_string(key_event.physical_keycode).to_lower()
			if key_name.is_empty():
				key_name = OS.get_keycode_string(key_event.keycode).to_lower()
			if key_name != "" and custom_keybinds.has(key_name):
				var bound_cmd: String = custom_keybinds[key_name]
				print("InGameConsole: Executing custom keybind: ", key_name, " -> ", bound_cmd)
				execute_command_string(bound_cmd)
				get_viewport().set_input_as_handled()


# --------------------------------------
# PUBLIC METHODS & LOGGING
# --------------------------------------
## Appends a formatted message to console output log.
func write(message: String, color: String = "white") -> void:
	print("Console Output: ", message)
	if not is_ui_ready:
		message_history.append({"text": message, "color": color})
		return

	output_log.push_color(Color(color))
	output_log.add_text(message)
	output_log.pop()
	output_log.newline()


## Appends an informational log message to terminal.
func log_info(msg: String) -> void:
	print("InGameConsole logging info: ", msg)
	write(msg, "lightgray")


## Appends a warning message to terminal.
func log_warn(msg: String) -> void:
	print("InGameConsole logging warning: ", msg)
	write("[WARNING] " + msg, "yellow")


## Appends an error message to terminal.
func log_error(msg: String) -> void:
	print("InGameConsole logging error: ", msg)
	write("[ERROR] " + msg, "red")


## Binds a physical key name to a console command and persists in settings.
func bind_key(key_name: String, command_line: String) -> void:
	var clean_key: String = key_name.to_lower().strip_edges()
	var clean_cmd: String = command_line.strip_edges()
	if clean_key.is_empty() or clean_cmd.is_empty():
		return
	custom_keybinds[clean_key] = clean_cmd
	if is_instance_valid(GlobalSettings):
		GlobalSettings.save_setting("Keybinds", clean_key, clean_cmd)
	print("InGameConsole: Bound key '", clean_key, "' to '", clean_cmd, "'")


## Removes binding for a specified physical key.
func unbind_key(key_name: String) -> void:
	var clean_key: String = key_name.to_lower().strip_edges()
	if custom_keybinds.has(clean_key):
		custom_keybinds.erase(clean_key)
	if is_instance_valid(GlobalSettings):
		if GlobalSettings.config.has_section_key("Keybinds", clean_key):
			GlobalSettings.config.erase_section_key("Keybinds", clean_key)
			GlobalSettings.flush_to_disk()
	print("InGameConsole: Unbound key '", clean_key, "'")


## Clears all custom key bindings from memory and persistent settings.
func unbind_all_keys() -> void:
	custom_keybinds.clear()
	if is_instance_valid(GlobalSettings) and GlobalSettings.config.has_section("Keybinds"):
		GlobalSettings.config.erase_section("Keybinds")
		GlobalSettings.flush_to_disk()
	print("InGameConsole: Cleared all custom keybindings.")


## Returns a read-only copy of active custom keybindings.
func get_keybinds() -> Dictionary[String, String]:
	return custom_keybinds.duplicate()


## Executes an arbitrary console command string directly.
func execute_command_string(text: String) -> void:
	_on_command_submitted(text)


## Returns whether developer console access is enabled via debug build, -console, or settings.
func is_console_access_enabled() -> bool:
	if _is_debug_build():
		return true
	if _has_console_cmdline_flag():
		return true
	if is_instance_valid(GlobalSettings):
		return GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_GAMEPLAY,
			SettingsSchema.KEY_DEVELOPER_CONSOLE,
			SettingsSchema.DEFAULT_DEVELOPER_CONSOLE
		)
	return false


## Defines or updates a command macro alias.
func set_alias(alias_name: String, command_line: String) -> void:
	var clean_name: String = alias_name.to_lower().strip_edges()
	var clean_cmd: String = command_line.strip_edges()
	if clean_name.is_empty():
		return
	if clean_cmd.is_empty():
		aliases.erase(clean_name)
		return
	aliases[clean_name] = clean_cmd


## Removes a previously defined command alias.
func remove_alias(alias_name: String) -> void:
	aliases.erase(alias_name.to_lower().strip_edges())


## Returns a read-only copy of all defined command aliases.
func get_aliases() -> Dictionary[String, String]:
	return aliases.duplicate()


## Resolves and validates a sandboxed .cfg path under user://cfg/ or res://cfg/.
## Returns an empty string if the path is invalid or violates sandbox guardrails.
func resolve_exec_path(raw_name: String) -> String:
	var cleaned: String = raw_name.strip_edges()
	if cleaned.is_empty():
		return ""
	if cleaned.contains("..") or cleaned.contains("\\"):
		return ""
	if cleaned.begins_with("/") or cleaned.begins_with("~"):
		return ""

	var has_explicit_prefix: bool = false
	var target_prefix: String = ""
	var rel_path: String = cleaned

	if cleaned.contains("://"):
		for prefix: String in ALLOWED_CFG_PREFIXES:
			if cleaned.begins_with(prefix):
				has_explicit_prefix = true
				target_prefix = prefix
				rel_path = cleaned.substr(prefix.length())
				break
		if not has_explicit_prefix:
			return ""
	elif cleaned.contains(":"):
		return ""

	if rel_path.is_empty() or rel_path.begins_with("/") or rel_path.contains(":"):
		return ""

	var ext: String = rel_path.get_extension().to_lower()
	if ext.is_empty():
		rel_path += ".cfg"
	elif ext != "cfg":
		return ""

	if has_explicit_prefix:
		return target_prefix + rel_path

	var user_candidate: String = "user://cfg/" + rel_path
	if FileAccess.file_exists(user_candidate):
		return user_candidate
	var res_candidate: String = "res://cfg/" + rel_path
	if FileAccess.file_exists(res_candidate):
		return res_candidate
	return user_candidate


## Executes commands from a sandboxed .cfg script inside user://cfg/ or res://cfg/.
func exec_config_file(raw_name: String) -> bool:
	if _current_exec_depth >= MAX_RECURSION_DEPTH:
		log_error("Exec recursion limit (%d) exceeded for '%s'." % [MAX_RECURSION_DEPTH, raw_name])
		return false

	var resolved_path: String = resolve_exec_path(raw_name)
	if resolved_path.is_empty():
		log_error(
			(
				"Invalid config path '%s'. Only .cfg files in user://cfg/ or res://cfg/ are allowed."
				% raw_name
			)
		)
		return false

	if not FileAccess.file_exists(resolved_path):
		log_error("Config file not found: '" + resolved_path + "'.")
		return false

	var file: FileAccess = FileAccess.open(resolved_path, FileAccess.READ)
	if file == null:
		log_error("Failed to open config file: '" + resolved_path + "'.")
		return false

	var content: String = file.get_as_text()
	file.close()

	write("Executing config: " + resolved_path, "cyan")
	_current_exec_depth += 1
	_execute_parsed_input(content, 0)
	_current_exec_depth -= 1
	return true


# --------------------------------------
# PRIVATE METHODS
# --------------------------------------
## Registers command modules into the central registry.
func _register_all_commands() -> void:
	print("InGameConsole: Registering default commands.")
	system_commands.register_commands(registry)
	settings_commands.register_commands(registry)
	cheat_commands.register_commands(registry)


## Connects console to relevant global event bus signals.
func _connect_event_bus() -> void:
	print("InGameConsole: Connecting event bus signals.")
	if Events.has_signal(&"console_toggle_requested"):
		Events.console_toggle_requested.connect(_on_console_toggle_requested)
	if Events.has_signal(&"noclip_toggled"):
		Events.noclip_toggled.connect(_on_external_noclip_toggled)
	if Events.has_signal(&"infinite_ammo_toggled"):
		Events.infinite_ammo_toggled.connect(_on_external_infinite_ammo_toggled)
	if (
		is_instance_valid(GestureInputManager)
		and not GestureInputManager.action_triggered.is_connected(_on_gesture_action_triggered)
	):
		GestureInputManager.action_triggered.connect(_on_gesture_action_triggered)


## Executes user://cfg/autoexec.cfg once on startup when console access is enabled.
func _run_autoexec() -> void:
	if _autoexec_loaded:
		return
	if not is_console_access_enabled():
		return
	if not FileAccess.file_exists(AUTOEXEC_PATH):
		return
	_autoexec_loaded = true
	exec_config_file(AUTOEXEC_PATH)


## Returns whether debug build access is active (respecting unit test override).
func _is_debug_build() -> bool:
	if debug_build_override is bool:
		return debug_build_override == true
	return OS.is_debug_build()


## Returns whether the -console launch flag is present (respecting unit test override).
func _has_console_cmdline_flag() -> bool:
	var args: PackedStringArray = (
		cmdline_args_override
		if cmdline_args_override is PackedStringArray
		else OS.get_cmdline_args()
	)
	return args.has("-console")


## Handles global Tilde (unchorded release) and F3 console toggle hotkeys.
func _handle_console_toggle_hotkeys(event: InputEvent) -> bool:
	var is_tilde_event: bool = false
	var is_pressed: bool = false
	if event is InputEventKey:
		var key_ev: InputEventKey = event as InputEventKey
		if key_ev.is_echo():
			return false
		if (
			key_ev.physical_keycode in [KEY_QUOTELEFT, KEY_ASCIITILDE]
			or key_ev.keycode in [KEY_QUOTELEFT, KEY_ASCIITILDE]
		):
			is_tilde_event = true
			is_pressed = key_ev.is_pressed()
		elif InputMap.has_action(ACTION_CONSOLE) and event.is_action(ACTION_CONSOLE):
			is_tilde_event = true
			is_pressed = event.is_pressed()

	if is_tilde_event:
		if is_pressed:
			_tilde_held = true
			_tilde_chord_used = false
			if visible:
				get_viewport().set_input_as_handled()
				return true
			return false

		var should_toggle: bool = _tilde_held and not _tilde_chord_used
		_tilde_held = false
		_tilde_chord_used = false
		if should_toggle and (visible or is_console_access_enabled()):
			print("InGameConsole: Unchorded console key released. Toggling console.")
			Events.console_toggle_requested.emit()
			get_viewport().set_input_as_handled()
			return true
		return false

	var is_f3_or_debug_menu: bool = false
	if InputMap.has_action(ACTION_DEBUG_MENU) and event.is_action_pressed(ACTION_DEBUG_MENU):
		is_f3_or_debug_menu = true
	elif event is InputEventKey:
		var k_ev: InputEventKey = event as InputEventKey
		if k_ev.is_pressed() and not k_ev.is_echo() and k_ev.keycode == KEY_F3:
			is_f3_or_debug_menu = true

	if is_f3_or_debug_menu and (visible or is_console_access_enabled()):
		print("InGameConsole: F3/debug_menu key pressed. Toggling console.")
		Events.console_toggle_requested.emit()
		get_viewport().set_input_as_handled()
		return true

	return false


## Marks Tilde chord consumption when GestureInputManager fires a debug chord.
func _on_gesture_action_triggered(action: String, gesture: String) -> void:
	if gesture in ["chord", "ordered_chord"] and _tilde_held:
		_tilde_chord_used = true
	if (
		action
		in [
			"debug_toggle_metrics",
			"debug_toggle_ui",
			"debug_toggle_diagnostics",
			"debug_toggle_4",
			"debug_toggle_5",
			"debug_toggle_6",
			"debug_toggle_7",
			"debug_toggle_8",
			"debug_toggle_9",
		]
	):
		_tilde_chord_used = true


## Loads saved custom keybindings from GlobalSettings.
func _load_custom_keybinds() -> void:
	print("InGameConsole: Loading custom keybindings from GlobalSettings.")
	if not is_instance_valid(GlobalSettings):
		return
	if GlobalSettings.config.has_section("Keybinds"):
		for key_name: String in GlobalSettings.config.get_section_keys("Keybinds"):
			var bound_val: Variant = GlobalSettings.config.get_value("Keybinds", key_name, "")
			var bound_cmd: String = str(bound_val).strip_edges()
			if bound_cmd != "":
				custom_keybinds[key_name.to_lower()] = bound_cmd


## Keeps internal noclip toggle state synchronized with external events.
func _on_external_noclip_toggled(is_active: bool) -> void:
	print("InGameConsole: External noclip state updated -> ", is_active)
	toggle_states["noclip"] = is_active


## Keeps internal infinite ammo toggle state synchronized with external events.
func _on_external_infinite_ammo_toggled(is_active: bool) -> void:
	print("InGameConsole: External infinite ammo state updated -> ", is_active)
	toggle_states["infinite_ammo"] = is_active


## Handles keyboard navigation for command history and autocomplete lists.
func _on_line_edit_gui_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.is_pressed()):
		return

	var key_ev: InputEventKey = event as InputEventKey
	if not key_ev:
		return

	if key_ev.keycode == KEY_UP:
		print("InGameConsole: Key UP pressed.")
		command_input.accept_event()
		if current_matches.is_empty():
			_navigate_history(-1)
		else:
			_navigate_suggestions(-1)

	elif key_ev.keycode == KEY_DOWN:
		print("InGameConsole: Key DOWN pressed.")
		command_input.accept_event()
		if current_matches.is_empty():
			_navigate_history(1)
		else:
			_navigate_suggestions(1)

	elif key_ev.keycode == KEY_TAB:
		print("InGameConsole: Key TAB pressed.")
		command_input.accept_event()
		if not current_matches.is_empty():
			print("InGameConsole: Autocomplete selected match via Tab.")
			var match_text: String = current_matches[maxi(0, match_index)]
			command_input.text = match_text + " "
			command_input.caret_column = command_input.text.length()
			_on_text_changed(command_input.text)

	elif key_ev.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		print("InGameConsole: Key ENTER pressed.")
		command_input.accept_event()
		_on_command_submitted(command_input.text)


## Normalizes spaces and refreshes autocomplete suggestions.
func _on_text_changed(new_text: String) -> void:
	if is_navigating_matches:
		return

	if new_text.contains("  "):
		var caret: int = command_input.caret_column
		var collapsed: String = new_text
		while collapsed.contains("  "):
			collapsed = collapsed.replace("  ", " ")
		is_navigating_matches = true
		command_input.text = collapsed
		command_input.caret_column = mini(caret, collapsed.length())
		is_navigating_matches = false
		new_text = collapsed

	var search_text: String = new_text.strip_edges(true, false)
	if search_text.is_empty():
		_reset_suggestions()
		return

	current_matches = registry.get_autocomplete_matches(search_text)
	match_index = -1

	if current_matches.is_empty():
		suggestion_scroll.visible = false
		suggestion_label.visible = false
	else:
		suggestion_scroll.visible = true
		suggestion_label.visible = true
		_update_suggestion_ui()
		print("InGameConsole: Matches found: ", current_matches.size())


## Cycles through autocomplete suggestion candidates.
func _navigate_suggestions(direction: int) -> void:
	print("InGameConsole: Navigating suggestions. Direction: ", direction)
	match_index += direction
	if match_index < 0:
		match_index = current_matches.size() - 1
	elif match_index >= current_matches.size():
		match_index = 0

	is_navigating_matches = true
	command_input.text = current_matches[match_index] + " "
	command_input.caret_column = command_input.text.length()
	is_navigating_matches = false

	_update_suggestion_ui()


## Updates BBCode formatting of autocomplete suggestions panel.
func _update_suggestion_ui() -> void:
	print("InGameConsole: Updating suggestion UI elements.")
	var lines: PackedStringArray = []
	lines.resize(current_matches.size())
	for i: int in range(current_matches.size()):
		if i == match_index:
			lines[i] = "[color=yellow]> " + current_matches[i] + "[/color]"
		else:
			lines[i] = "[color=gray]  " + current_matches[i] + "[/color]"

	suggestion_label.text = "\n".join(lines).strip_edges()
	var target_height: float = (
		clampf(float(current_matches.size()) * 24.0 + 8.0, 28.0, MAX_SUGGESTION_HEIGHT)
		if not current_matches.is_empty()
		else 0.0
	)
	suggestion_scroll.custom_minimum_size = Vector2(0.0, target_height)


## Resets and clears autocomplete match arrays and labels.
func _reset_suggestions() -> void:
	print("InGameConsole: Resetting suggestion state.")
	current_matches.clear()
	match_index = -1
	suggestion_scroll.visible = false
	suggestion_scroll.custom_minimum_size = Vector2(0.0, 0.0)
	suggestion_label.visible = false
	suggestion_label.text = ""


## Moves backward or forward through past submitted command history.
func _navigate_history(direction: int) -> void:
	if history.is_empty():
		return
	print("InGameConsole: Navigating history offset: ", direction)
	command_input.text = history.navigate(direction)
	command_input.caret_column = command_input.text.length()


## Parses and dispatches user text input upon submission.
func _on_command_submitted(text: String) -> void:
	print("InGameConsole: _on_command_submitted called.")
	command_input.clear()
	_reset_suggestions()

	var clean_text: String = text.strip_edges()
	if clean_text.is_empty():
		return

	history.add(clean_text)
	write("> " + clean_text, "darkgray")

	_execute_parsed_input(clean_text, 0)

	if visible:
		command_input.grab_focus()


## Parses [param raw_input] into chained commands and executes each in order.
func _execute_parsed_input(raw_input: String, alias_depth: int) -> void:
	var parsed_commands: Array[PackedStringArray] = ConsoleCommandParser.parse_line(raw_input)
	for tokens: PackedStringArray in parsed_commands:
		_execute_tokens(tokens, alias_depth)


## Dispatches a single parsed command token list with sv_cheats gating and alias expansion.
func _execute_tokens(tokens: PackedStringArray, alias_depth: int) -> void:
	if tokens.is_empty():
		return

	var command_name: String = tokens[0].to_lower()
	var args: PackedStringArray = tokens.slice(1)

	var cmd: ConsoleCommand = registry.get_command(command_name)
	if cmd != null:
		if not registry.can_execute_command(cmd):
			write("Command '" + command_name + "' requires sv_cheats 1.", "yellow")
			return
		print("InGameConsole: Executing command '", command_name, "'")
		cmd.handler.call(args)
		return

	if aliases.has(command_name):
		if alias_depth >= MAX_RECURSION_DEPTH:
			log_error(
				(
					"Alias recursion limit (%d) exceeded for '%s'."
					% [MAX_RECURSION_DEPTH, command_name]
				)
			)
			return
		var expanded: String = aliases[command_name]
		_execute_parsed_input(expanded, alias_depth + 1)
		return

	var err_msg: String = "Unknown command: '" + command_name + "'. Type 'help' for a list."
	write(err_msg, "red")


## Toggles console visibility while capturing and restoring pause state and mouse mode.
func _on_console_toggle_requested() -> void:
	if not visible and not is_console_access_enabled():
		return
	print("InGameConsole: _on_console_toggle_requested() received.")
	var tree: SceneTree = get_tree()
	visible = not visible

	if visible:
		_previous_paused_state = tree.paused if is_instance_valid(tree) else false
		_previous_mouse_mode = Input.mouse_mode
		_has_captured_open_state = true
		if is_instance_valid(tree):
			tree.paused = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		command_input.clear()
		_reset_suggestions()
		history.reset_index()
		_focus_command_input_if_visible.call_deferred()
		print("InGameConsole: Console UI toggled -> OPENED.")
	else:
		if is_instance_valid(command_input) and command_input.has_focus():
			command_input.release_focus()
		if _has_captured_open_state:
			if is_instance_valid(tree):
				tree.paused = _previous_paused_state
			Input.mouse_mode = _previous_mouse_mode
			_has_captured_open_state = false
		print("InGameConsole: Console UI toggled -> CLOSED.")

	Events.console_toggled.emit(visible)


## Focuses [member command_input] only when the console remains visible on deferred execution.
func _focus_command_input_if_visible() -> void:
	if visible and is_instance_valid(command_input):
		command_input.grab_focus()
