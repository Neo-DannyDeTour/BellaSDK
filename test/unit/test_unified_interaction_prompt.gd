## Unit tests for the unified HUD interaction prompt, crosshair focus cue, and focus lifecycle.
class_name TestUnifiedInteractionPrompt
extends GutTest

const UI_SCENE: PackedScene = preload("res://ui/ui.tscn")
const SDK_STARTER_SCENE: PackedScene = preload("res://levels/sdk_starter.tscn")

@warning_ignore("inferred_declaration")
const TTS_MANAGER_SCRIPT := preload("res://core/audio/tts_manager.gd")

## Saved locale restored after each test.
var _saved_locale: String = "en"

## Saved interact InputMap events restored after each test.
var _saved_interact_events: Array[InputEvent] = []

## Saved show_item_prompts setting restored after each test.
var _saved_show_prompts: bool = true

## Saved active input device restored after each test.
var _saved_device: int = 0


## Mock interactable exposing a custom get_interaction_prompt() hook.
class MockHookInteractable:
	extends Node3D

	## Display name property that should be superseded by get_interaction_prompt().
	var display_name: String = "Ignored Property Name"

	## Returns localized prompt text for unit testing hook priority.
	func get_interaction_prompt() -> String:
		return tr("Open Door")


## Mock interactable exposing only a display_name property.
class MockPropertyInteractable:
	extends Node3D

	## Localized display title.
	var display_name: String = "Climbable Rope"


## Spy TTS backend capturing spoken utterances to verify single-speech behavior.
class SpyTTSBackend:
	extends TTS_MANAGER_SCRIPT.TTSBackendAdapter

	## Spoken utterances recorded in order.
	var spoken_texts: Array[String] = []

	## Returns backend identifier.
	func get_backend_name() -> String:
		return "spy_unified_prompt_tts"

	## Always reports available.
	func is_available() -> bool:
		return true

	## Records spoken text.
	func speak(text: String, _interrupt: bool = true) -> bool:
		spoken_texts.append(text)
		return true


## Captures global state before each test.
func before_each() -> void:
	_saved_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	if InputMap.has_action(&"interact"):
		_saved_interact_events = InputMap.action_get_events(&"interact").duplicate()
	if is_instance_valid(GlobalSettings):
		_saved_show_prompts = (
			GlobalSettings
			. get_setting_bool(
				SettingsSchema.SECTION_GAMEPLAY,
				SettingsSchema.KEY_SHOW_ITEM_PROMPTS,
				SettingsSchema.DEFAULT_SHOW_ITEM_PROMPTS,
			)
		)
	if is_instance_valid(InputHelper):
		_saved_device = int(InputHelper.get_active_device())
		InputHelper.set_active_device(InputHelper.InputDeviceType.KEYBOARD_MOUSE, 0)


## Restores global locale, InputMap, device, and settings after each test.
func after_each() -> void:
	TranslationServer.set_locale(_saved_locale)
	if InputMap.has_action(&"interact") and not _saved_interact_events.is_empty():
		InputMap.action_erase_events(&"interact")
		for ev: InputEvent in _saved_interact_events:
			InputMap.action_add_event(&"interact", ev)
	if is_instance_valid(Events):
		Events.object_unfocused.emit(null)
		Events.item_prompts_toggled.emit(_saved_show_prompts)
		Events.terminal_mode_toggled.emit(false)
		Events.player_zoomed.emit(false)
	if is_instance_valid(InputHelper):
		InputHelper.set_active_device(_saved_device as InputHelper.InputDeviceType, 0)


## Verifies InteractionScanner emits focus and unfocus signals on both local and Events buses.
func test_scanner_focus_and_unfocus_signal_lifecycle() -> void:
	var scanner: InteractionScanner = InteractionScanner.new()
	add_child_autofree(scanner)

	var door: IndustrialDoor = IndustrialDoor.new()
	door.name = "IndustrialDoor_Internal42"
	var comp: InteractComponent = InteractComponent.new()
	comp.name = "InteractComponent"
	door.add_child(comp)
	add_child_autofree(door)

	var focused_events: Array[Dictionary] = []
	var unfocused_events: Array[Node] = []
	var on_focused: Callable = func(text: String, caller: Node) -> void:
		focused_events.append({"text": text, "caller": caller})
	var on_unfocused: Callable = func(caller: Node) -> void: unfocused_events.append(caller)

	Events.object_focused.connect(on_focused)
	Events.object_unfocused.connect(on_unfocused)
	watch_signals(scanner)

	scanner.current_interactable = comp
	scanner._update_focus_announcements()

	assert_eq(focused_events.size(), 1, "Events.object_focused should emit once on focus gain.")
	assert_eq(focused_events[0]["text"], "Open Door")
	assert_eq(focused_events[0]["caller"], door)
	assert_signal_emitted_with_parameters(scanner, "object_hover_focused", ["Open Door", door])

	# Calling again with the same interactable must not emit duplicate focus events.
	scanner._update_focus_announcements()
	assert_eq(focused_events.size(), 1, "Repeated scan of same target must not re-emit focus.")

	# Clearing current_interactable must emit unfocus on both scanner and Events.
	scanner.current_interactable = null
	scanner._update_focus_announcements()

	assert_eq(unfocused_events.size(), 1, "Events.object_unfocused should emit once on focus loss.")
	assert_eq(unfocused_events[0], door)
	assert_signal_emitted_with_parameters(scanner, "object_hover_unfocused", [door])

	Events.object_focused.disconnect(on_focused)
	Events.object_unfocused.disconnect(on_unfocused)


## Verifies prompt text resolution priority: hook > property > metadata > localized fallback.
func test_prompt_text_resolution_priority_and_core_interactables() -> void:
	var hook_node: MockHookInteractable = MockHookInteractable.new()
	hook_node.name = "RawHookNode_99"
	add_child_autofree(hook_node)
	assert_eq(
		InteractionScanner.resolve_target_prompt_text(hook_node),
		"Open Door",
		"get_interaction_prompt() should take precedence over display_name property.",
	)

	var prop_node: MockPropertyInteractable = MockPropertyInteractable.new()
	prop_node.name = "RawPropNode_88"
	add_child_autofree(prop_node)
	assert_eq(
		InteractionScanner.resolve_target_prompt_text(prop_node),
		"Climbable Rope",
		"display_name property should resolve cleanly when no hook is present.",
	)

	var meta_node: Node3D = Node3D.new()
	meta_node.name = "RawMetaNode_77"
	meta_node.set_meta(&"display_name", "Crane Jib Bar")
	add_child_autofree(meta_node)
	assert_eq(
		InteractionScanner.resolve_target_prompt_text(meta_node),
		"Crane Jib Bar",
		"display_name metadata should resolve cleanly.",
	)

	var plain_node: Node3D = Node3D.new()
	plain_node.name = "StaticBody3D_Internal123"
	add_child_autofree(plain_node)
	assert_eq(
		InteractionScanner.resolve_target_prompt_text(plain_node),
		"Interact",
		"Plain nodes must fall back to localized Interact instead of raw node.name.",
	)

	# Verify core interactable prompt hooks directly.
	var door_interact: DoorInteract = DoorInteract.new()
	autofree(door_interact)
	assert_eq(InteractionScanner.resolve_target_prompt_text(door_interact), "Open Door")
	door_interact.open = true
	assert_eq(InteractionScanner.resolve_target_prompt_text(door_interact), "Close Door")
	door_interact.is_powered_door = true
	assert_eq(InteractionScanner.resolve_target_prompt_text(door_interact), "Locked")

	var keypad: DoorKeypad = DoorKeypad.new()
	autofree(keypad)
	assert_eq(InteractionScanner.resolve_target_prompt_text(keypad), "Use Keypad")

	var combo_lock: CombinationLock = CombinationLock.new()
	add_child_autofree(combo_lock)
	assert_eq(InteractionScanner.resolve_target_prompt_text(combo_lock), "Use Combination Lock")

	var note: NoteItem = NoteItem.new()
	add_child_autofree(note)
	assert_eq(InteractionScanner.resolve_target_prompt_text(note), "Read Note")


## Verifies CrosshairHUD unified prompt, focus cue, mouse_filter, settings, input, and locale.
func test_crosshair_hud_unified_prompt_and_focus_cue() -> void:
	var ui_root: Node = UI_SCENE.instantiate()
	add_child_autofree(ui_root)
	var crosshair: CrosshairHUD = ui_root.get_node("GameplayHUDRoot/CrosshairHUD") as CrosshairHUD
	assert_not_null(crosshair, "UI scene must contain CrosshairHUD.")
	assert_not_null(
		crosshair.interaction_prompt_container,
		"CrosshairHUD must expose InteractionPromptContainer.",
	)

	# Guardrail: new HUD prompt must not block pointer events.
	assert_eq(
		crosshair.interaction_prompt_container.mouse_filter,
		Control.MOUSE_FILTER_IGNORE,
		"InteractionPromptContainer must use mouse_filter = IGNORE (2).",
	)
	assert_eq(
		crosshair.prompt_action_label.mouse_filter,
		Control.MOUSE_FILTER_IGNORE,
		"PromptActionLabel must use mouse_filter = IGNORE (2).",
	)

	assert_false(crosshair.is_interactable_focused(), "Should start unfocused.")
	assert_false(crosshair.is_interaction_prompt_visible(), "Prompt should start hidden.")

	var note: NoteItem = NoteItem.new()
	add_child_autofree(note)

	# Focus gain shows unified prompt and activates focus cue.
	Events.object_focused.emit(note.get_interaction_prompt(), note)
	assert_true(crosshair.is_interactable_focused(), "Focus cue should activate on object_focused.")
	assert_true(crosshair.is_interaction_prompt_visible(), "Unified prompt should show on focus.")
	assert_eq(crosshair.prompt_action_label.text, "Read Note")

	# Toggling show_item_prompts off hides prompt text while keeping crosshair focus cue active.
	Events.item_prompts_toggled.emit(false)
	assert_false(
		crosshair.is_interaction_prompt_visible(),
		"Prompt text must hide when show_item_prompts is disabled.",
	)
	assert_true(
		crosshair.is_interactable_focused(),
		"Crosshair focus cue must remain active when show_item_prompts is disabled.",
	)
	Events.item_prompts_toggled.emit(true)
	assert_true(
		crosshair.is_interaction_prompt_visible(),
		"Prompt text must reappear when show_item_prompts is re-enabled.",
	)

	# Terminal mode and zoom must hide the prompt cleanly.
	Events.terminal_mode_toggled.emit(true)
	assert_false(
		crosshair.is_interaction_prompt_visible(),
		"Prompt must hide during terminal mode.",
	)
	Events.terminal_mode_toggled.emit(false)
	assert_true(
		crosshair.is_interaction_prompt_visible(),
		"Prompt must restore after exiting terminal mode while focused.",
	)

	Events.player_zoomed.emit(true)
	assert_false(crosshair.is_interaction_prompt_visible(), "Prompt must hide while zoomed.")
	Events.player_zoomed.emit(false)
	assert_true(
		crosshair.is_interaction_prompt_visible(),
		"Prompt must restore after exiting zoom while focused.",
	)

	# Remapping interact action updates displayed key label live.
	var remap_ev: InputEventKey = InputEventKey.new()
	remap_ev.physical_keycode = KEY_G
	remap_ev.keycode = KEY_G
	InputMap.action_erase_events(&"interact")
	InputMap.action_add_event(&"interact", remap_ev)
	GlobalSettings.setting_changed.emit(SettingsSchema.SECTION_CONTROLS, "interact", [remap_ev])
	assert_eq(
		crosshair.prompt_key_label.text,
		"G",
		"Remapping interact key must update the displayed key label live.",
	)

	# Switching to gamepad updates prompt to display a gamepad icon texture.
	var joy_ev: InputEventJoypadButton = InputEventJoypadButton.new()
	joy_ev.button_index = JOY_BUTTON_X
	InputMap.action_add_event(&"interact", joy_ev)
	InputHelper.set_active_device(InputHelper.InputDeviceType.GAMEPAD, 0)
	assert_true(
		crosshair.prompt_key_icon.visible and crosshair.prompt_key_icon.texture != null,
		"Switching to gamepad must display a gamepad button icon.",
	)
	InputHelper.set_active_device(InputHelper.InputDeviceType.KEYBOARD_MOUSE, 0)

	# Locale change updates prompt action text live.
	TranslationServer.set_locale("es")
	crosshair.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(
		crosshair.prompt_action_label.text,
		"Leer nota",
		"Switching locale to Spanish must update prompt label immediately.",
	)

	TranslationServer.set_locale("ru")
	crosshair.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(
		crosshair.prompt_action_label.text,
		"Прочитать записку",
		"Switching locale to Russian must update prompt label immediately.",
	)

	# Focus loss clears both prompt and crosshair focus cue.
	Events.object_unfocused.emit(note)
	assert_false(crosshair.is_interactable_focused(), "Focus cue must clear on object_unfocused.")
	assert_false(
		crosshair.is_interaction_prompt_visible(), "Prompt must clear on object_unfocused."
	)


## Verifies HealthUpgrade, ClimbRope3D, and TimberJibCrane suppress overlapping Label3D prompts.
func test_legacy_3d_prompts_suppressed_by_default() -> void:
	var upgrade: HealthUpgrade = HealthUpgrade.new()
	var upgrade_label: Label3D = Label3D.new()
	var upgrade_mesh: MeshInstance3D = MeshInstance3D.new()
	upgrade.add_child(upgrade_label)
	upgrade.add_child(upgrade_mesh)
	upgrade.prompt_label = upgrade_label
	upgrade.heart_visual = upgrade_mesh
	add_child_autofree(upgrade)
	upgrade._on_focused()
	assert_false(
		upgrade_label.visible,
		"HealthUpgrade legacy Label3D must stay hidden by default on focus.",
	)
	assert_eq(upgrade.get_interaction_prompt(), "Health Upgrade")

	var rope: ClimbRope3D = ClimbRope3D.new()
	var rope_label: Label3D = Label3D.new()
	rope_label.name = "PromptLabel"
	rope.add_child(rope_label)
	var rope_ic: InteractComponent = InteractComponent.new()
	rope_ic.name = "InteractComponent"
	rope.add_child(rope_ic)
	rope._prompt_label = rope_label
	rope._interact_component = rope_ic
	autofree(rope)
	rope._update_prompt_label()
	assert_false(
		rope_label.visible,
		"ClimbRope3D legacy Label3D must stay hidden by default on focus.",
	)
	assert_eq(rope.get_interaction_prompt(), "Climb")

	var crane: TimberJibCrane = TimberJibCrane.new()
	var crane_label: Label3D = Label3D.new()
	crane_label.name = "JibPromptLabel"
	crane.add_child(crane_label)
	crane._jib_prompt_label = crane_label
	var jib_body: Node3D = Node3D.new()
	jib_body.set_meta(&"display_name", tr("Crane Jib Bar"))
	crane.add_child(jib_body)
	var capstan_body: Node3D = Node3D.new()
	capstan_body.set_meta(&"display_name", tr("Crane Capstan Wheel"))
	crane.add_child(capstan_body)
	autofree(crane)
	crane._on_jib_focused()
	assert_false(
		crane_label.visible,
		"TimberJibCrane legacy Label3D must stay hidden by default on focus.",
	)
	assert_eq(
		InteractionScanner.resolve_target_prompt_text(jib_body),
		"Crane Jib Bar",
	)
	assert_eq(
		InteractionScanner.resolve_target_prompt_text(capstan_body),
		"Crane Capstan Wheel",
	)


## Verifies TTSManager speaks once per focus event with no duplicates on refresh or unfocus.
func test_tts_manager_speaks_once_without_duplicates() -> void:
	var tts: Node = TTS_MANAGER_SCRIPT.new()
	add_child_autofree(tts)
	var spy: SpyTTSBackend = SpyTTSBackend.new()
	tts.call(&"set_backend", spy)
	tts.call(&"set_tts_enabled", true)

	var ui_root: Node = UI_SCENE.instantiate()
	add_child_autofree(ui_root)
	var crosshair: CrosshairHUD = ui_root.get_node("GameplayHUDRoot/CrosshairHUD") as CrosshairHUD

	var scanner: InteractionScanner = InteractionScanner.new()
	add_child_autofree(scanner)

	var note: NoteItem = NoteItem.new()
	var comp: InteractComponent = InteractComponent.new()
	comp.name = "InteractComponent"
	note.add_child(comp)
	add_child_autofree(note)

	scanner.current_interactable = comp
	scanner._update_focus_announcements()
	assert_eq(spy.spoken_texts.size(), 1, "TTSManager should speak exactly once on focus.")
	assert_eq(spy.spoken_texts[0], "Read Note")

	# Device switch, locale refresh, and unfocus must not cause duplicate TTS speech.
	InputHelper.set_active_device(InputHelper.InputDeviceType.GAMEPAD, 0)
	TranslationServer.set_locale("es")
	crosshair.notification(Control.NOTIFICATION_TRANSLATION_CHANGED)
	scanner.current_interactable = null
	scanner._update_focus_announcements()

	assert_eq(
		spy.spoken_texts.size(),
		1,
		"TTSManager must not speak twice across device switch, locale refresh, or unfocus.",
	)


## Verifies sdk_starter.tscn DoorSignage no longer hardcodes [E] or [F] keyboard prompts.
func test_sdk_starter_signage_has_no_hardcoded_keys() -> void:
	var starter: Node = SDK_STARTER_SCENE.instantiate()
	add_child_autofree(starter)
	var sign_node: Label3D = starter.get_node_or_null("DoorSignage") as Label3D
	assert_not_null(sign_node, "DoorSignage should remain present for EventStep_update_sign.")
	assert_false(
		sign_node.text.contains("[E]"),
		"DoorSignage must not hardcode [E] for door interaction.",
	)
	assert_false(
		sign_node.text.contains("[F]"),
		"DoorSignage must not hardcode [F] for flashlight.",
	)
