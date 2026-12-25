## Registers and executes core application, scene navigation, and save system commands.
class_name ConsoleSystemCommands
extends RefCounted

## Context reference providing output logging and scene tree access.
var context: ConsoleContext = null

## Weak reference to the command registry avoiding a RefCounted cycle on help.
var _registry_ref: WeakRef = null


## Constructs a new [ConsoleSystemCommands] module with the given [param p_context].
func _init(p_context: ConsoleContext) -> void:
	context = p_context


## Registers system commands into the provided [param registry].
func register_commands(registry: ConsoleCommandRegistry) -> void:
	print("ConsoleSystemCommands: Registering system commands.")
	_registry_ref = weakref(registry)
	registry.register_command(
		ConsoleCommand.new(
			"help",
			"Lists available commands or shows details for a specific command.",
			_cmd_help_handler,
			_get_command_name_options,
			false
		)
	)
	registry.register_command(
		ConsoleCommand.new(
			"find",
			"Searches command names and descriptions by substring.",
			_cmd_find,
			Callable(),
			false
		)
	)
	registry.register_command(
		ConsoleCommand.new("echo", "Prints text to the console output log.", _cmd_echo)
	)
	registry.register_command(
		ConsoleCommand.new("alias", "Defines, inspects, or lists command macros.", _cmd_alias)
	)
	registry.register_command(
		ConsoleCommand.new(
			"exec", "Executes a .cfg script from user://cfg/ or res://cfg/.", _cmd_exec
		)
	)
	registry.register_command(ConsoleCommand.new("clear", "Clears the output log.", _cmd_clear))
	registry.register_command(
		ConsoleCommand.new("quit", "Exits the application immediately.", _cmd_quit)
	)
	registry.register_command(
		ConsoleCommand.new("exit", "Exits the application immediately.", _cmd_quit)
	)
	registry.register_command(
		ConsoleCommand.new("restart", "Reloads the active scene.", _cmd_restart, Callable(), true)
	)
	registry.register_command(
		ConsoleCommand.new(
			"gamespeed", "Sets engine time scale factor.", _cmd_gamespeed, Callable(), true
		)
	)
	registry.register_command(
		ConsoleCommand.new(
			"timescale", "Sets engine time scale factor (alias).", _cmd_gamespeed, Callable(), true
		)
	)
	registry.register_command(
		ConsoleCommand.new(
			"pause", "Toggles game engine pause state.", _cmd_pause, Callable(), false
		)
	)
	registry.register_command(
		ConsoleCommand.new("uiscale", "Scales the user interface.", _cmd_uiscale)
	)
	registry.register_command(
		ConsoleCommand.new(
			"map", "Loads a level scene from res://levels/.", _cmd_map, _get_level_options, true
		)
	)
	registry.register_command(
		ConsoleCommand.new(
			"checkpoint",
			"Teleports player to the last activated checkpoint.",
			_cmd_checkpoint,
			Callable(),
			true
		)
	)
	registry.register_command(
		ConsoleCommand.new("save", "Creates a new game save file.", _cmd_save, Callable(), false)
	)
	registry.register_command(
		ConsoleCommand.new(
			"quicksave",
			"Saves state directly to quicksave slot.",
			_cmd_quicksave,
			Callable(),
			false
		)
	)
	registry.register_command(
		ConsoleCommand.new(
			"load",
			"Loads an existing save file or lists available saves.",
			_cmd_load,
			_get_load_options,
			false
		)
	)
	registry.register_command(
		ConsoleCommand.new(
			"quickload",
			"Loads state directly from quicksave slot.",
			_cmd_quickload,
			Callable(),
			false
		)
	)
	registry.register_command(
		ConsoleCommand.new(
			"chapter",
			"Broadcasts narrative chapter title card.",
			_cmd_chapter,
			func() -> Array[String]: return ["1", "2", "3", "4", "5"],
			true
		)
	)
	registry.register_command(
		ConsoleCommand.new(
			"bind", "Binds a key to a console command string.", _cmd_bind, Callable(), false
		)
	)
	registry.register_command(
		ConsoleCommand.new("unbind", "Removes a custom keybinding.", _cmd_unbind, Callable(), false)
	)
	registry.register_command(
		ConsoleCommand.new(
			"unbindall", "Removes all custom keybindings.", _cmd_unbindall, Callable(), false
		)
	)
	registry.register_command(
		ConsoleCommand.new(
			"bindlist", "Lists all custom keybindings.", _cmd_bindlist, Callable(), false
		)
	)


## Resolves the weak [ConsoleCommandRegistry] reference and prints help.
func _cmd_help_handler(args: PackedStringArray) -> void:
	var reg: ConsoleCommandRegistry = _get_registry()
	if reg != null:
		_cmd_help(reg, args)


## Displays all valid registered console commands or details for a specific command.
func _cmd_help(
	registry: ConsoleCommandRegistry, args: PackedStringArray = PackedStringArray()
) -> void:
	print("ConsoleSystemCommands: _cmd_help called.")
	if args.is_empty():
		var valid: String = ", ".join(registry.get_valid_commands())
		context.write("Available commands: " + valid, "green")
		return

	var target_name: String = args[0].strip_edges().to_lower()
	var cmd: ConsoleCommand = registry.get_command(target_name)
	if cmd == null:
		context.write("Unknown command: '" + target_name + "'.", "red")
		return

	var desc: String = (
		cmd.description if not cmd.description.strip_edges().is_empty() else "(No description)"
	)
	var cheat_note: String = " [Requires sv_cheats 1]" if cmd.is_debug else " [Safe]"
	context.write(cmd.name + " - " + desc + cheat_note, "cyan")


## Searches registered command names and descriptions case-insensitively.
func _cmd_find(args: PackedStringArray) -> void:
	print("ConsoleSystemCommands: _cmd_find called with args: ", args)
	if args.is_empty():
		context.write("Usage: find <substring>", "yellow")
		return

	var reg: ConsoleCommandRegistry = _get_registry()
	if reg == null:
		return

	var query: String = " ".join(args).strip_edges()
	if query.is_empty():
		context.write("Usage: find <substring>", "yellow")
		return

	var matches: Array[ConsoleCommand] = reg.search_commands(query)
	if matches.is_empty():
		context.write("No commands matching '" + query + "'.", "yellow")
		return

	context.write("Found %d command(s) matching '%s':" % [matches.size(), query], "cyan")
	for cmd: ConsoleCommand in matches:
		var desc: String = (
			cmd.description if not cmd.description.strip_edges().is_empty() else "(No description)"
		)
		var cheat_note: String = " [Requires sv_cheats 1]" if cmd.is_debug else ""
		context.write("  " + cmd.name + " - " + desc + cheat_note, "white")


## Prints arbitrary text to the console output log.
func _cmd_echo(args: PackedStringArray) -> void:
	context.write(" ".join(args), "white")


## Defines, inspects, removes, or lists command aliases.
func _cmd_alias(args: PackedStringArray) -> void:
	print("ConsoleSystemCommands: _cmd_alias called with args: ", args)
	if not is_instance_valid(context.host):
		return

	if args.is_empty():
		if not context.host.has_method(&"get_aliases"):
			context.write("No aliases defined.", "yellow")
			return
		var raw_aliases: Variant = context.host.call(&"get_aliases")
		if not (raw_aliases is Dictionary):
			context.write("No aliases defined.", "yellow")
			return
		var alias_dict: Dictionary = raw_aliases
		if alias_dict.is_empty():
			context.write("No aliases defined.", "yellow")
			return
		var keys: Array[String] = []
		for k: Variant in alias_dict.keys():
			keys.append(str(k))
		keys.sort()
		context.write("Defined aliases (%d):" % keys.size(), "cyan")
		for alias_name: String in keys:
			context.write('  %s = "%s"' % [alias_name, str(alias_dict[alias_name])], "white")
		return

	var target_name: String = args[0].to_lower().strip_edges()
	if target_name.is_empty():
		context.write("Usage: alias <name> [command]", "yellow")
		return

	if args.size() == 1:
		if context.host.has_method(&"get_aliases"):
			var raw_map: Variant = context.host.call(&"get_aliases")
			if raw_map is Dictionary:
				var alias_map: Dictionary = raw_map
				if alias_map.has(target_name):
					context.write(
						'alias %s = "%s"' % [target_name, str(alias_map[target_name])], "cyan"
					)
					return
		context.write("Alias '" + target_name + "' is not defined.", "yellow")
		return

	var expansion: String = " ".join(args.slice(1)).strip_edges()
	if expansion.is_empty():
		if context.host.has_method(&"remove_alias"):
			context.host.call(&"remove_alias", target_name)
			context.write("Removed alias '" + target_name + "'.", "yellow")
		return

	if context.host.has_method(&"set_alias"):
		context.host.call(&"set_alias", target_name, expansion)
		context.write('Alias "%s" -> "%s"' % [target_name, expansion], "green")


## Executes a sandboxed .cfg script from user://cfg/ or res://cfg/.
func _cmd_exec(args: PackedStringArray) -> void:
	print("ConsoleSystemCommands: _cmd_exec called with args: ", args)
	if args.is_empty():
		context.write("Usage: exec <filename.cfg>", "yellow")
		return
	if is_instance_valid(context.host) and context.host.has_method(&"exec_config_file"):
		context.host.call(&"exec_config_file", args[0])


## Returns the resolved [ConsoleCommandRegistry] if still alive.
func _get_registry() -> ConsoleCommandRegistry:
	var raw_reg: Variant = _registry_ref.get_ref() if is_instance_valid(_registry_ref) else null
	return raw_reg as ConsoleCommandRegistry if raw_reg is ConsoleCommandRegistry else null


## Returns autocomplete candidates for command names.
func _get_command_name_options() -> Array[String]:
	var reg: ConsoleCommandRegistry = _get_registry()
	if reg == null:
		return []
	return reg.get_valid_commands()


## Clears terminal output log and message history buffer.
func _cmd_clear(_args: PackedStringArray) -> void:
	print("ConsoleSystemCommands: _cmd_clear called.")
	if is_instance_valid(context.host):
		var log_node: Node = context.host.get_node_or_null(
			"BackgroundPanel/LayoutContainer/OutputLog"
		)
		if log_node is RichTextLabel:
			(log_node as RichTextLabel).clear()
		var msg_hist: Variant = context.host.get("message_history")
		if msg_hist is Array:
			var hist_arr: Array = msg_hist
			hist_arr.clear()
	context.write("Console cleared.", "cyan")


## Terminates the game application immediately.
func _cmd_quit(_args: PackedStringArray) -> void:
	print("ConsoleSystemCommands: Action Quitting Game")
	context.write("Exiting game...", "red")
	var tree: SceneTree = context.get_tree()
	if is_instance_valid(tree):
		tree.quit()


## Reloads the active scene tree.
func _cmd_restart(_args: PackedStringArray) -> void:
	print("ConsoleSystemCommands: Action Reloading Current Scene")
	context.write("Restarting scene...", "yellow")
	var tree: SceneTree = context.get_tree()
	if is_instance_valid(tree):
		if (
			is_instance_valid(context.host)
			and context.host.has_method(&"_on_console_toggle_requested")
		):
			context.host.call(&"_on_console_toggle_requested")
		tree.paused = false
		tree.reload_current_scene()


## Sets the engine time scale factor.
func _cmd_gamespeed(args: PackedStringArray) -> void:
	print("ConsoleSystemCommands: Action Set Gamespeed")
	if not args.is_empty():
		var new_speed: float = args[0].to_float()
		Engine.time_scale = clampf(new_speed, 0.1, 10.0)
		context.write("Time scale set to: " + str(Engine.time_scale), "green")
	else:
		context.write("Usage: gamespeed <value>", "yellow")


## Sets the UI display scale factor with bounds validation and optional non-persistent mode.
func _cmd_uiscale(args: PackedStringArray) -> void:
	print("ConsoleSystemCommands: _cmd_uiscale called with args: ", args)
	if args.is_empty():
		context.write("Usage: uiscale <float> [nosave] (0.5 - 2.5, Default: 1.0)", "yellow")
		return

	var raw_scale: String = args[0].strip_edges()
	if not raw_scale.is_valid_float():
		context.write("Invalid UI scale value: " + raw_scale + " (expected 0.5 - 2.5)", "red")
		return

	var requested: float = raw_scale.to_float()
	if is_nan(requested) or is_inf(requested):
		context.write("Invalid UI scale value: " + raw_scale, "red")
		return

	var sc: float = clampf(requested, 0.5, 2.5)
	var bypass_save: bool = false
	for idx: int in range(1, args.size()):
		var flag: String = args[idx].strip_edges().to_lower()
		if flag in ["nosave", "--no-save", "temp", "preview"]:
			bypass_save = true

	var tree: SceneTree = context.get_tree()
	if is_instance_valid(tree) and is_instance_valid(tree.root):
		tree.root.content_scale_factor = sc

	if bypass_save:
		GraphicsManager.active_config["ui_scale"] = sc
		GraphicsManager.settings_changed.emit(GraphicsManager.active_config)
		context.write("UI Scale preview set to: " + str(sc) + " (not saved to disk)", "yellow")
	else:
		GraphicsManager.set_setting("ui_scale", sc)
		GlobalSettings.flush_to_disk()
		context.write("UI Scale set to: " + str(sc), "green")


## Loads a level scene by shorthand name or explicit resource path.
func _cmd_map(args: PackedStringArray) -> void:
	print("ConsoleSystemCommands: _cmd_map called with args: ", args)
	if args.is_empty():
		context.write("Usage: map <level_name>", "yellow")
		return

	var input_name: String = args[0].strip_edges()
	var target_path: String = ""

	if input_name.begins_with("res://"):
		target_path = input_name
	else:
		var scn_path: String = "res://levels/" + input_name + ".scn"
		var tscn_path: String = "res://levels/" + input_name + ".tscn"
		var raw_path: String = "res://levels/" + input_name
		if ResourceLoader.exists(scn_path):
			target_path = scn_path
		elif ResourceLoader.exists(tscn_path):
			target_path = tscn_path
		elif ResourceLoader.exists(raw_path):
			target_path = raw_path

	if target_path.is_empty() or not ResourceLoader.exists(target_path):
		context.write("Error: Map '" + input_name + "' not found.", "red")
		return

	context.write("Loading map: " + target_path + "...", "green")
	var tree: SceneTree = context.get_tree()
	if is_instance_valid(context.host) and context.host.has_method(&"_on_console_toggle_requested"):
		context.host.call(&"_on_console_toggle_requested")
	if is_instance_valid(tree):
		tree.paused = false

	var transition_node: Node = (
		tree.root.get_node_or_null("SceneTransition")
		if is_instance_valid(tree) and is_instance_valid(tree.root)
		else null
	)
	if is_instance_valid(transition_node) and transition_node.has_method(&"change_scene_to_file"):
		transition_node.call(&"change_scene_to_file", target_path)
	elif is_instance_valid(tree):
		tree.change_scene_to_file(target_path)


## Teleports the active player to the most recent checkpoint.
func _cmd_checkpoint(_args: PackedStringArray) -> void:
	print("ConsoleSystemCommands: _cmd_checkpoint called.")
	if SaveManager.last_checkpoint_pos == Vector3.ZERO:
		context.write("No active checkpoint set.", "yellow")
		return

	var player: Node3D = context.get_player()
	if not is_instance_valid(player):
		context.write("Player node not found in scene tree.", "red")
		return

	var target_pos: Vector3 = SaveManager.last_checkpoint_pos + Vector3(0.0, 0.5, 0.0)
	Events.teleport_requested.emit(target_pos)
	context.write("Teleported to checkpoint at " + str(target_pos), "green")


## Captures current gameplay state and creates a persistent save file.
func _cmd_save(args: PackedStringArray) -> void:
	print("ConsoleSystemCommands: _cmd_save called with args: ", args)
	var custom_name: String = ""
	if not args.is_empty():
		custom_name = " ".join(args).strip_edges()

	SaveManager.create_save(custom_name)
	var label: String = custom_name if not custom_name.is_empty() else "Auto-timestamp"
	context.write("Game saved successfully (" + label + ").", "green")


## Loads a saved game state or lists available save files.
func _cmd_load(args: PackedStringArray) -> void:
	print("ConsoleSystemCommands: _cmd_load called with args: ", args)
	var saves: Array[Dictionary] = SaveManager.get_all_saves()

	if args.is_empty():
		if saves.is_empty():
			context.write("No saved games found.", "yellow")
			return
		context.write("Available saves (" + str(saves.size()) + "):", "cyan")
		for save_entry: Dictionary in saves:
			var sid: String = str(save_entry.get("id", ""))
			var sname: String = str(save_entry.get("name", ""))
			var stime: String = str(save_entry.get("timestamp", ""))
			context.write("  - [" + sid + "] " + sname + " (" + stime + ")", "white")
		return

	var query: String = args[0].strip_edges()
	var target_base: String = ""

	for save_entry: Dictionary in saves:
		var sid: String = str(save_entry.get("id", ""))
		var sname: String = str(save_entry.get("name", ""))
		var base: String = str(save_entry.get("base_path", ""))
		if query == sid or query == sname or query == base or ("save_" + query) == sid:
			target_base = base
			break

	if target_base.is_empty():
		if FileAccess.file_exists(query + ".dat"):
			target_base = query
		elif FileAccess.file_exists(SaveManager.SAVES_DIR + query + ".dat"):
			target_base = SaveManager.SAVES_DIR + query
		elif FileAccess.file_exists(SaveManager.SAVES_DIR + "save_" + query + ".dat"):
			target_base = SaveManager.SAVES_DIR + "save_" + query

	if target_base.is_empty():
		context.write("Save '" + query + "' not found.", "red")
		return

	context.write("Loading save: " + target_base + "...", "green")
	if is_instance_valid(context.host) and context.host.has_method(&"_on_console_toggle_requested"):
		context.host.call(&"_on_console_toggle_requested")

	SaveManager.load_save_game(target_base)


## Returns autocomplete candidates for available level scene files.
func _get_level_options() -> Array[String]:
	var options: Array[String] = []
	var dir: DirAccess = DirAccess.open("res://levels")
	if dir:
		dir.list_dir_begin()
		var file_name: String = dir.get_next()
		while file_name != "":
			if not dir.current_is_dir():
				if file_name.ends_with(".tscn") or file_name.ends_with(".scn"):
					options.append(file_name.get_basename())
			file_name = dir.get_next()
	options.sort()
	return options


## Returns autocomplete candidates for available save file IDs.
func _get_load_options() -> Array[String]:
	var options: Array[String] = []
	var saves: Array[Dictionary] = SaveManager.get_all_saves()
	for save_entry: Dictionary in saves:
		var sid: String = str(save_entry.get("id", ""))
		if not sid.is_empty():
			options.append(sid)
	return options


## Broadcasts narrative chapter title card event.
func _cmd_chapter(args: PackedStringArray) -> void:
	print("ConsoleSystemCommands: _cmd_chapter called with args: ", args)
	var ch_num: String = args[0].strip_edges() if not args.is_empty() else "1"
	var ch_name: String = "Chapter " + ch_num
	Events.chapter_triggered.emit(ch_name, Events.ChapterAnimStyle.SIMPLE, 4.0, Color.WHITE)
	context.write("Chapter sequence triggered: " + ch_name, "green")


## Toggles the engine scene tree pause state.
func _cmd_pause(_args: PackedStringArray) -> void:
	print("ConsoleSystemCommands: _cmd_pause called.")
	var tree: SceneTree = context.get_tree()
	if not is_instance_valid(tree):
		return
	tree.paused = not tree.paused
	var state_msg: String = "PAUSED" if tree.paused else "UNPAUSED"
	context.write("Engine execution state: " + state_msg, "yellow" if tree.paused else "green")


## Saves gameplay state directly to quicksave slot without blocking viewport capture.
func _cmd_quicksave(_args: PackedStringArray) -> void:
	print("ConsoleSystemCommands: Executing quicksave.")
	if SaveManager.has_method(&"has_dead_player") and bool(SaveManager.call(&"has_dead_player")):
		SaveManager.quicksave(false)
		context.write("Cannot quicksave while the player is dead.", "red")
		return
	SaveManager.quicksave(false)
	context.write("Game saved successfully (quicksave).", "green")


## Loads gameplay state directly from quicksave slot.
func _cmd_quickload(_args: PackedStringArray) -> void:
	print("ConsoleSystemCommands: Executing quickload.")
	if not SaveManager.has_quicksave():
		context.write("Save 'quicksave' not found.", "red")
		return
	context.write("Loading quicksave...", "green")
	if is_instance_valid(context.host) and context.host.has_method(&"_on_console_toggle_requested"):
		context.host.call(&"_on_console_toggle_requested")
	SaveManager.quickload()


## Binds a physical key name to a console command or prints current binding.
func _cmd_bind(args: PackedStringArray) -> void:
	print("ConsoleSystemCommands: _cmd_bind called with args: ", args)
	if args.is_empty():
		context.write("Usage: bind <key> [command...]", "yellow")
		return

	var key_name: String = args[0].to_lower().strip_edges()
	if args.size() == 1:
		if is_instance_valid(context.host) and context.host.has_method(&"get_keybinds"):
			var raw_binds: Variant = context.host.call(&"get_keybinds")
			if raw_binds is Dictionary:
				var binds_dict: Dictionary = raw_binds
				if binds_dict.has(key_name):
					context.write(
						'"%s" is bound to: %s' % [key_name, str(binds_dict[key_name])], "cyan"
					)
					return
		context.write('"' + key_name + '" is not bound.', "yellow")
		return

	var cmd_slice: PackedStringArray = args.slice(1)
	var cmd_str: String = " ".join(cmd_slice).strip_edges()
	if cmd_str.begins_with('"') and cmd_str.ends_with('"') and cmd_str.length() >= 2:
		cmd_str = cmd_str.substr(1, cmd_str.length() - 2).strip_edges()

	if is_instance_valid(context.host) and context.host.has_method(&"bind_key"):
		context.host.call(&"bind_key", key_name, cmd_str)
		context.write('Bound "%s" -> "%s"' % [key_name, cmd_str], "green")


## Unbinds a custom command keybinding.
func _cmd_unbind(args: PackedStringArray) -> void:
	print("ConsoleSystemCommands: _cmd_unbind called with args: ", args)
	if args.is_empty():
		context.write("Usage: unbind <key>", "yellow")
		return

	var key_name: String = args[0].to_lower().strip_edges()
	if is_instance_valid(context.host) and context.host.has_method(&"unbind_key"):
		context.host.call(&"unbind_key", key_name)
		context.write('Unbound key "' + key_name + '"', "green")


## Removes all custom keybindings.
func _cmd_unbindall(_args: PackedStringArray) -> void:
	print("ConsoleSystemCommands: Executing unbindall.")
	if is_instance_valid(context.host) and context.host.has_method(&"unbind_all_keys"):
		context.host.call(&"unbind_all_keys")
		context.write("All custom keybindings cleared.", "yellow")


## Prints all active custom keybindings to terminal log.
func _cmd_bindlist(_args: PackedStringArray) -> void:
	print("ConsoleSystemCommands: Executing bindlist.")
	if not is_instance_valid(context.host) or not context.host.has_method(&"get_keybinds"):
		context.write("No custom keybindings active.", "yellow")
		return

	var raw_binds: Variant = context.host.call(&"get_keybinds")
	if not (raw_binds is Dictionary):
		context.write("No custom keybindings active.", "yellow")
		return

	var binds_dict: Dictionary = raw_binds
	if binds_dict.is_empty():
		context.write("No custom keybindings currently active.", "yellow")
		return

	context.write("Active keybindings (%d):" % binds_dict.size(), "cyan")
	for k: Variant in binds_dict.keys():
		var key_str: String = str(k)
		context.write("  " + key_str + " : " + str(binds_dict[k]), "white")
