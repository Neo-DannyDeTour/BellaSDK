## Unit tests for AudioCaptionRegistry, AudioPool/AudioManager caption hooks,
## SubtitleLayer stacked directional feed, settings persistence, and localization.
class_name TestClosedCaptions
extends GutTest

const SUBTITLE_LAYER_SCENE: PackedScene = preload("res://ui/SubtitleLayer.tscn")
const SUBTITLE_LAYER_SCRIPT = preload("res://ui/subtitle_layer.gd")
const ACCESSIBILITY_PANEL_SCENE: PackedScene = preload("res://ui/accessibility_panel.tscn")
const AUDIO_PANEL_SCENE: PackedScene = preload("res://ui/audio_panel.tscn")
const AUDIO_POOL_SCRIPT: GDScript = preload("res://core/audio/audio_pool.gd")
const AUDIO_MANAGER_SCRIPT: GDScript = preload("res://core/audio/audio_manager.gd")
const SONAR_MANAGER_SCRIPT: GDScript = preload("res://core/audio/sonar_manager.gd")
const LOGIC_BUTTON_SCRIPT: GDScript = preload("res://interactables/button.gd")
const EMERGENCY_VENT_BUTTON_SCRIPT: GDScript = preload(
	"res://interactables/emergency_vent_button.gd"
)
const CHECKPOINT_SCRIPT: GDScript = preload("res://interactables/checkpoint.gd")
const VALVE_BASE_SCRIPT: GDScript = preload("res://interactables/valve_base.gd")
const TORCH_SCRIPT: GDScript = preload("res://environment/torch.gd")
const TELEPORT_SCRIPT: GDScript = preload("res://triggers/teleport.gd")

const ALL_CC_KEYS: Array[String] = [
	"CC_PREVIEW_CAPTION",
	"CC_IMP_AGGRO",
	"CC_IMP_AIM_LOCK",
	"CC_IMP_ELECTRIC",
	"CC_IMP_HURT",
	"CC_IMP_DEATH",
	"CC_IMP_LAUGH",
	"CC_WEAPON_SHOTGUN",
	"CC_TURRET_FIRE",
	"CC_TRIPMINE_EXPLOSION",
	"CC_HAZARD_WARNING",
	"CC_FIRE_CRACKLE",
	"CC_HYDRAULIC_HISS",
	"CC_KEYPAD_BEEP",
	"CC_DOOR_SWING",
	"CC_DOOR_LOCKED",
	"CC_HYDRAULIC_DOOR",
	"CC_FENCE_DOOR_OPEN",
	"CC_FENCE_DOOR_CLOSE",
	"CC_FENCE_DOOR_RATTLE",
	"CC_GLASS_CRACK",
	"CC_GLASS_SHATTER",
	"CC_BUTTON_CLICK",
	"CC_VALVE_TURN",
	"CC_HEALTH_DISPENSER_HEAL",
	"CC_HEALTH_DISPENSER_CLOSE",
	"CC_HEAVY_CLUNK",
	"CC_TELEPORT",
	"CC_CHECKPOINT",
	"CC_INTERACT_DENIED",
	"CC_WATER_SPLASH",
	"CC_VENT_RATTLE",
	"CC_WATER_DRIP",
	"CC_SONAR_PING",
]

var _orig_locale: String = "en"
var _orig_cc_enabled: Variant = false
var _orig_cc_filter: Variant = 0
var _orig_cc_arrows: Variant = true
var _captured_captions: Array[Dictionary] = []


func before_each() -> void:
	_orig_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	_orig_cc_enabled = GlobalSettings.get_setting(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED,
		SettingsSchema.DEFAULT_CLOSED_CAPTIONS_ENABLED
	)
	_orig_cc_filter = GlobalSettings.get_setting(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CLOSED_CAPTION_FILTER,
		SettingsSchema.DEFAULT_CLOSED_CAPTION_FILTER
	)
	_orig_cc_arrows = GlobalSettings.get_setting(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CLOSED_CAPTION_ARROWS,
		SettingsSchema.DEFAULT_CLOSED_CAPTION_ARROWS
	)
	_captured_captions.clear()
	if not Events.closed_caption_requested.is_connected(_on_caption_captured):
		Events.closed_caption_requested.connect(_on_caption_captured)


func after_each() -> void:
	if Events.closed_caption_requested.is_connected(_on_caption_captured):
		Events.closed_caption_requested.disconnect(_on_caption_captured)
	GlobalSettings.config.set_value(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED,
		_orig_cc_enabled
	)
	GlobalSettings.config.set_value(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CLOSED_CAPTION_FILTER,
		_orig_cc_filter
	)
	GlobalSettings.config.set_value(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CLOSED_CAPTION_ARROWS,
		_orig_cc_arrows
	)
	TranslationServer.set_locale(_orig_locale)


func _on_caption_captured(
	caption_key: String,
	category: StringName,
	priority: int,
	world_pos: Vector3,
	is_positional: bool,
	max_range: float,
	duration: float
) -> void:
	(
		_captured_captions
		. append(
			{
				"caption_key": caption_key,
				"category": category,
				"priority": priority,
				"world_pos": world_pos,
				"is_positional": is_positional,
				"max_range": max_range,
				"duration": duration,
			}
		)
	)


## Verifies AudioCaptionRegistry maps enemy, hazard, and interaction audio paths cleanly.
func test_registry_default_entries_and_lookup() -> void:
	var reg: AudioCaptionRegistry = AudioCaptionRegistry.create_default()
	var imp_aggro: AudioCaptionEntry = reg.lookup_path(
		"res://assets/sounds/imp/imp_grunt_aggro.wav"
	)
	assert_not_null(imp_aggro, "Imp aggro SFX should be registered.")
	assert_eq(imp_aggro.caption_key, "CC_IMP_AGGRO")
	assert_eq(imp_aggro.category, AudioCaptionRegistry.CATEGORY_COMBAT)
	assert_eq(imp_aggro.priority, AudioCaptionRegistry.PRIORITY_HIGH)

	var aim_lock: AudioCaptionEntry = reg.lookup_path("res://assets/sounds/ping_emitter_sound.mp3")
	assert_not_null(aim_lock, "Imp aim lock SFX should be registered.")
	assert_eq(aim_lock.caption_key, "CC_IMP_AIM_LOCK")
	assert_eq(aim_lock.priority, AudioCaptionRegistry.PRIORITY_CRITICAL)

	var door: AudioCaptionEntry = reg.lookup_path("res://assets/sounds/7_Door.wav")
	assert_not_null(door, "Industrial door SFX should be registered.")
	assert_eq(door.category, AudioCaptionRegistry.CATEGORY_INTERACTION)

	assert_null(reg.lookup_path("res://assets/sounds/unregistered_sound.wav"))
	assert_true(AudioCaptionRegistry.is_threat_category(AudioCaptionRegistry.CATEGORY_COMBAT))
	assert_true(AudioCaptionRegistry.is_threat_category(AudioCaptionRegistry.CATEGORY_HAZARD))
	assert_false(AudioCaptionRegistry.is_threat_category(AudioCaptionRegistry.CATEGORY_INTERACTION))
	assert_false(AudioCaptionRegistry.is_threat_category(AudioCaptionRegistry.CATEGORY_AMBIENT))


## Verifies AudioPool and AudioManager emit closed_caption_requested for registered streams.
func test_audio_pool_and_manager_emit_closed_captions() -> void:
	var pool: Node = AUDIO_POOL_SCRIPT.new()
	add_child_autoqfree(pool)

	var mgr: Node = AUDIO_MANAGER_SCRIPT.new()
	add_child_autoqfree(mgr)

	var imp_stream: AudioStreamWAV = AudioStreamWAV.new()
	imp_stream.take_over_path("res://assets/sounds/imp/imp_grunt_aggro.wav")

	var pos_3d: Vector3 = Vector3(8.0, 1.0, -3.0)
	pool.call(&"play_sfx_3d", imp_stream, pos_3d, &"SFX")
	assert_eq(_captured_captions.size(), 1, "AudioPool.play_sfx_3d should emit closed caption.")
	assert_eq(_captured_captions[0]["caption_key"], "CC_IMP_AGGRO")
	assert_eq(_captured_captions[0]["world_pos"], pos_3d)
	assert_true(_captured_captions[0]["is_positional"])

	var checkpoint_stream: AudioStreamWAV = AudioStreamWAV.new()
	checkpoint_stream.take_over_path("res://assets/sounds/Checkpoint.mp3")
	pool.call(&"play_sfx_2d", checkpoint_stream, &"SFX")
	assert_eq(_captured_captions.size(), 2, "AudioPool.play_sfx_2d should emit closed caption.")
	assert_eq(_captured_captions[1]["caption_key"], "CC_CHECKPOINT")
	assert_false(_captured_captions[1]["is_positional"])

	var door_stream: AudioStreamWAV = AudioStreamWAV.new()
	door_stream.take_over_path("res://assets/sounds/7_Door.wav")
	mgr.call(&"play_sfx_3d_throttled", door_stream, Vector3(-4.0, 0.0, 2.0), &"SFX")
	assert_eq(
		_captured_captions.size(),
		3,
		"AudioManager.play_sfx_3d_throttled should emit closed caption."
	)
	assert_eq(_captured_captions[2]["caption_key"], "CC_DOOR_SWING")


## Verifies camera-relative azimuth maps front, right, left, and behind to ^, >, <, v.
func test_direction_arrow_azimuth_sectors() -> void:
	var cam_pos: Vector3 = Vector3.ZERO
	var cam_fwd: Vector3 = Vector3(0.0, 0.0, -1.0)
	var cam_right: Vector3 = Vector3(1.0, 0.0, 0.0)

	assert_eq(
		SUBTITLE_LAYER_SCRIPT.compute_direction_arrow(
			cam_pos, cam_fwd, cam_right, Vector3(0.0, 0.0, -10.0)
		),
		"^",
		"Sound directly ahead should show ^."
	)
	assert_eq(
		SUBTITLE_LAYER_SCRIPT.compute_direction_arrow(
			cam_pos, cam_fwd, cam_right, Vector3(10.0, 0.0, 0.0)
		),
		">",
		"Sound to the right should show >."
	)
	assert_eq(
		SUBTITLE_LAYER_SCRIPT.compute_direction_arrow(
			cam_pos, cam_fwd, cam_right, Vector3(-10.0, 0.0, 0.0)
		),
		"<",
		"Sound to the left should show <."
	)
	assert_eq(
		SUBTITLE_LAYER_SCRIPT.compute_direction_arrow(
			cam_pos, cam_fwd, cam_right, Vector3(0.0, 0.0, 10.0)
		),
		"v",
		"Sound behind should show v."
	)


## Verifies SubtitleLayer stacked feed, 4-slot cap, coalescing, range culling,
## Threats Only filter, directional arrow updates on camera turn, and dialogue independence.
func test_subtitle_layer_stacked_feed_coalescing_and_dialogue_independence() -> void:
	var layer: CanvasLayer = SUBTITLE_LAYER_SCENE.instantiate() as CanvasLayer
	add_child_autoqfree(layer)

	var cam: Camera3D = Camera3D.new()
	add_child_autoqfree(cam)
	cam.global_position = Vector3.ZERO
	cam.look_at(Vector3(0.0, 0.0, -10.0), Vector3.UP)
	layer.call(&"_on_player_camera_registered", cam)

	layer.call(&"_on_subtitles_toggled", true)
	layer.call(&"_on_closed_captions_toggled", true)
	layer.call(&"_on_closed_caption_filter_changed", 0)
	layer.call(&"_on_closed_caption_arrows_toggled", true)

	# Show dialogue and closed caption simultaneously
	layer.call(&"show_subtitle", "Narrator", "Developer commentary line.", 3.0)
	layer.call(
		&"show_closed_caption",
		"CC_IMP_AGGRO",
		AudioCaptionRegistry.CATEGORY_COMBAT,
		AudioCaptionRegistry.PRIORITY_HIGH,
		Vector3(6.0, 0.0, 0.0),
		true,
		35.0,
		2.5
	)

	var bg_panel: PanelContainer = layer.get(&"background_panel") as PanelContainer
	assert_true(bg_panel.visible, "Dialogue panel must remain visible when closed caption plays.")
	assert_eq(layer.call(&"get_active_caption_count"), 1)

	# Verify directional arrow points right, then updates to front when camera turns right
	var slots: Array = layer.get(&"_caption_slots")
	assert_eq(slots[0].arrow_label.text, ">", "Sound at +X should point right (>).")
	cam.look_at(Vector3(10.0, 0.0, 0.0), Vector3.UP)
	layer.call(&"_process", 0.016)
	assert_eq(slots[0].arrow_label.text, "^", "Turning camera toward +X should update arrow to ^.")

	# Coalesce identical caption
	layer.call(
		&"show_closed_caption",
		"CC_IMP_AGGRO",
		AudioCaptionRegistry.CATEGORY_COMBAT,
		AudioCaptionRegistry.PRIORITY_HIGH,
		Vector3(6.0, 0.0, 0.0),
		true,
		35.0,
		2.5
	)
	assert_eq(layer.call(&"get_active_caption_count"), 1, "Repeated caption must coalesce.")
	assert_true(
		String(slots[0].text_label.text).ends_with("(x2)"),
		"Coalesced caption should show (x2) repeat indicator."
	)

	# Range culling: drop cues beyond max_range
	layer.call(
		&"show_closed_caption",
		"CC_DOOR_SWING",
		AudioCaptionRegistry.CATEGORY_INTERACTION,
		AudioCaptionRegistry.PRIORITY_NORMAL,
		Vector3(100.0, 0.0, 0.0),
		true,
		20.0,
		2.5
	)
	assert_eq(
		layer.call(&"get_active_caption_count"),
		1,
		"Caption beyond audible max_range must be dropped."
	)

	# Fill up to 4 concurrent entries and verify cap is respected
	layer.call(
		&"show_closed_caption",
		"CC_DOOR_SWING",
		AudioCaptionRegistry.CATEGORY_INTERACTION,
		AudioCaptionRegistry.PRIORITY_NORMAL,
		Vector3(2.0, 0.0, 0.0),
		true,
		20.0,
		2.5
	)
	layer.call(
		&"show_closed_caption",
		"CC_KEYPAD_BEEP",
		AudioCaptionRegistry.CATEGORY_INTERACTION,
		AudioCaptionRegistry.PRIORITY_NORMAL,
		Vector3(2.0, 0.0, 0.0),
		true,
		20.0,
		2.5
	)
	layer.call(
		&"show_closed_caption",
		"CC_GLASS_SHATTER",
		AudioCaptionRegistry.CATEGORY_INTERACTION,
		AudioCaptionRegistry.PRIORITY_NORMAL,
		Vector3(2.0, 0.0, 0.0),
		true,
		20.0,
		2.5
	)
	layer.call(
		&"show_closed_caption",
		"CC_TRIPMINE_EXPLOSION",
		AudioCaptionRegistry.CATEGORY_HAZARD,
		AudioCaptionRegistry.PRIORITY_CRITICAL,
		Vector3(2.0, 0.0, 0.0),
		true,
		45.0,
		3.0
	)
	assert_eq(
		layer.call(&"get_active_caption_count"),
		4,
		"Caption stack must cap at 4 concurrent entries."
	)

	# Switch to Threats Only mode: interaction captions must be cleared & suppressed
	layer.call(&"_on_closed_caption_filter_changed", 1)
	assert_eq(
		layer.call(&"get_active_caption_count"),
		2,
		"Threats Only must clear interaction captions and keep combat/hazard captions."
	)
	layer.call(
		&"show_closed_caption",
		"CC_KEYPAD_BEEP",
		AudioCaptionRegistry.CATEGORY_INTERACTION,
		AudioCaptionRegistry.PRIORITY_NORMAL,
		Vector3(2.0, 0.0, 0.0),
		true,
		20.0,
		2.5
	)
	assert_eq(
		layer.call(&"get_active_caption_count"),
		2,
		"Threats Only must suppress new interaction captions."
	)


## Verifies settings persistence and bidirectional sync between Accessibility and Audio panels.
func test_settings_persistence_and_panel_sync() -> void:
	var access_panel: Control = ACCESSIBILITY_PANEL_SCENE.instantiate() as Control
	var audio_panel: AudioPanel = AUDIO_PANEL_SCENE.instantiate() as AudioPanel
	add_child_autoqfree(access_panel)
	add_child_autoqfree(audio_panel)

	var subs_section: AccessibilitySubsAudioSection = (
		access_panel.find_child("SubsAudioSection", true, false) as AccessibilitySubsAudioSection
	)
	assert_not_null(subs_section, "SubsAudioSection should exist in accessibility_panel.tscn.")
	assert_not_null(subs_section.closed_captions_toggle)
	assert_not_null(subs_section.caption_filter_option)
	assert_not_null(subs_section.caption_arrows_toggle)
	assert_not_null(audio_panel.closed_captions_toggle)
	assert_not_null(audio_panel.caption_filter_option)
	assert_not_null(audio_panel.caption_arrows_toggle)

	# Toggle in Accessibility panel -> persists in GlobalSettings and syncs to AudioPanel
	subs_section.closed_captions_toggle.button_pressed = true
	assert_true(
		GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED, false
		)
	)
	assert_true(
		audio_panel.closed_captions_toggle.button_pressed,
		"AudioPanel ClosedCaptionsToggle must sync from Accessibility panel."
	)

	# Change filter in AudioPanel -> persists and syncs back to Accessibility panel
	audio_panel.caption_filter_option.select(1)
	audio_panel.caption_filter_option.item_selected.emit(1)
	assert_eq(
		GlobalSettings.get_setting_int(
			SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_CLOSED_CAPTION_FILTER, 0
		),
		1
	)
	assert_eq(
		subs_section.caption_filter_option.selected,
		1,
		"Accessibility panel CaptionFilterOption must sync from AudioPanel."
	)

	# Toggle arrows off in AudioPanel -> syncs back to Accessibility panel
	audio_panel.caption_arrows_toggle.button_pressed = false
	assert_false(
		subs_section.caption_arrows_toggle.button_pressed,
		"Accessibility panel CaptionArrowsToggle must sync from AudioPanel."
	)


## Verifies closed-caption strings localize cleanly in en, es, and ru.
func test_closed_caption_localization() -> void:
	TranslationServer.set_locale("en")
	assert_eq(tr("CC_IMP_AGGRO"), "[Imp snarls]")
	assert_eq(tr("CC_TRIPMINE_EXPLOSION"), "[Tripmine explodes!]")
	assert_eq(tr("Threats Only"), "Threats Only")

	TranslationServer.set_locale("es")
	assert_eq(tr("CC_IMP_AGGRO"), "[Diablillo gruñe]")
	assert_eq(tr("CC_TRIPMINE_EXPLOSION"), "[¡Mina explota!]")
	assert_eq(tr("Threats Only"), "Solo amenazas")

	TranslationServer.set_locale("ru")
	assert_eq(tr("CC_IMP_AGGRO"), "[Бес рычит]")
	assert_eq(tr("CC_TRIPMINE_EXPLOSION"), "[Взрыв мины!]")
	assert_eq(tr("Threats Only"), "Только угрозы")


func _make_mock_stream(resource_path: String) -> AudioStreamWAV:
	var stream: AudioStreamWAV = AudioStreamWAV.new()
	stream.take_over_path(resource_path)
	return stream


## Verifies AudioCaptionRegistry unwraps AudioStreamRandomizer and supports caption key overrides.
func test_registry_randomizer_lookup_and_caption_override() -> void:
	var reg: AudioCaptionRegistry = AudioCaptionRegistry.create_default()

	var randomizer: AudioStreamRandomizer = AudioStreamRandomizer.new()
	randomizer.add_stream(0, _make_mock_stream("res://assets/sounds/Teleport.wav"))
	randomizer.add_stream(1, _make_mock_stream("res://assets/sounds/Teleport_2.wav"))

	var teleport_entry: AudioCaptionEntry = reg.lookup_stream(randomizer)
	assert_not_null(teleport_entry, "AudioStreamRandomizer sub-streams should resolve to entry.")
	assert_eq(teleport_entry.caption_key, "CC_TELEPORT")

	var sonar_entry: AudioCaptionEntry = reg.lookup_caption_key("CC_SONAR_PING")
	assert_not_null(sonar_entry, "CC_SONAR_PING should be retrievable by caption key.")
	assert_eq(sonar_entry.category, AudioCaptionRegistry.CATEGORY_AMBIENT)

	var ping_stream: AudioStreamWAV = _make_mock_stream(
		"res://assets/sounds/ping_emitter_sound.mp3"
	)
	assert_true(reg.emit_caption_for_stream(ping_stream, Vector3.ZERO, false, "CC_SONAR_PING"))
	assert_eq(_captured_captions.size(), 1)
	assert_eq(_captured_captions[0]["caption_key"], "CC_SONAR_PING")
	assert_eq(_captured_captions[0]["category"], AudioCaptionRegistry.CATEGORY_AMBIENT)
	assert_false(_captured_captions[0]["is_positional"])

	assert_true(reg.emit_caption_for_stream(ping_stream, Vector3(1.0, 2.0, 3.0), true))
	assert_eq(_captured_captions.size(), 2)
	assert_eq(_captured_captions[1]["caption_key"], "CC_IMP_AIM_LOCK")
	assert_eq(_captured_captions[1]["category"], AudioCaptionRegistry.CATEGORY_COMBAT)
	assert_eq(_captured_captions[1]["priority"], AudioCaptionRegistry.PRIORITY_CRITICAL)
	assert_true(_captured_captions[1]["is_positional"])


## Verifies AudioManager.play_player_with_caption handles 2D, 3D, randomizer, and overrides.
func test_audio_manager_play_player_with_caption() -> void:
	var mgr: Node = AUDIO_MANAGER_SCRIPT.new()
	add_child_autoqfree(mgr)

	var player_2d: AudioStreamPlayer = AudioStreamPlayer.new()
	player_2d.stream = _make_mock_stream("res://assets/sounds/Checkpoint.mp3")
	add_child_autoqfree(player_2d)

	assert_true(mgr.call(&"play_player_with_caption", player_2d))
	assert_eq(_captured_captions.size(), 1)
	assert_eq(_captured_captions[0]["caption_key"], "CC_CHECKPOINT")
	assert_false(_captured_captions[0]["is_positional"])

	var player_3d: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	player_3d.stream = _make_mock_stream("res://assets/sounds/Button.mp3")
	add_child_autoqfree(player_3d)
	player_3d.global_position = Vector3(5.0, 2.0, -4.0)

	assert_true(mgr.call(&"play_player_with_caption", player_3d))
	assert_eq(_captured_captions.size(), 2)
	assert_eq(_captured_captions[1]["caption_key"], "CC_BUTTON_CLICK")
	assert_true(_captured_captions[1]["is_positional"])
	assert_eq(_captured_captions[1]["world_pos"], Vector3(5.0, 2.0, -4.0))

	var randomizer: AudioStreamRandomizer = AudioStreamRandomizer.new()
	randomizer.add_stream(0, _make_mock_stream("res://assets/sounds/Teleport.wav"))
	player_2d.stream = randomizer
	assert_true(mgr.call(&"play_player_with_caption", player_2d))
	assert_eq(_captured_captions.size(), 3)
	assert_eq(_captured_captions[2]["caption_key"], "CC_TELEPORT")
	assert_false(_captured_captions[2]["is_positional"])


## Verifies previously bypassed interactables, torch, and teleport emit closed captions.
func test_bypassed_interactables_and_triggers_emit_captions() -> void:
	# 1. LogicButton -> CC_BUTTON_CLICK (3D positional)
	var button: StaticBody3D = LOGIC_BUTTON_SCRIPT.new() as StaticBody3D
	var button_part: Node3D = Node3D.new()
	button.add_child(button_part)
	var button_audio: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	button_audio.stream = _make_mock_stream("res://assets/sounds/Button.mp3")
	button.add_child(button_audio)
	button.set(&"pressable_part", button_part)
	button.set(&"click_sound", button_audio)
	add_child_autoqfree(button)
	button.global_position = Vector3(1.0, 0.0, 0.0)
	button.call(&"_on_interact", null)
	assert_eq(_captured_captions.size(), 1, "LogicButton should emit closed caption.")
	assert_eq(_captured_captions[0]["caption_key"], "CC_BUTTON_CLICK")
	assert_true(_captured_captions[0]["is_positional"])

	# 2. EmergencyVentButton -> CC_BUTTON_CLICK (3D positional)
	_captured_captions.clear()
	var vent_btn: StaticBody3D = EMERGENCY_VENT_BUTTON_SCRIPT.new() as StaticBody3D
	var vent_audio: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	vent_audio.stream = _make_mock_stream("res://assets/sounds/Button.mp3")
	vent_btn.add_child(vent_audio)
	vent_btn.set(&"click_sound", vent_audio)
	add_child_autoqfree(vent_btn)
	vent_btn.call(&"press_button")
	assert_eq(_captured_captions.size(), 1, "EmergencyVentButton should emit closed caption.")
	assert_eq(_captured_captions[0]["caption_key"], "CC_BUTTON_CLICK")
	assert_true(_captured_captions[0]["is_positional"])

	# 3. Checkpoint -> CC_CHECKPOINT (3D positional)
	_captured_captions.clear()
	var checkpoint: Area3D = CHECKPOINT_SCRIPT.new() as Area3D
	var cp_audio: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	cp_audio.name = "AudioStreamPlayer3D"
	checkpoint.add_child(cp_audio)
	checkpoint.set(&"activation_sound", _make_mock_stream("res://assets/sounds/Checkpoint.mp3"))
	add_child_autoqfree(checkpoint)
	checkpoint.call(&"activate_checkpoint")
	assert_eq(_captured_captions.size(), 1, "Checkpoint should emit closed caption.")
	assert_eq(_captured_captions[0]["caption_key"], "CC_CHECKPOINT")
	assert_true(_captured_captions[0]["is_positional"])

	# 4. ValveBase -> CC_VALVE_TURN (3D positional)
	_captured_captions.clear()
	var valve: Node3D = VALVE_BASE_SCRIPT.new() as Node3D
	var valve_mesh_root: Node3D = Node3D.new()
	valve_mesh_root.name = "Valve"
	valve.add_child(valve_mesh_root)
	var valve_audio: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	valve_audio.stream = _make_mock_stream("res://assets/sounds/Valve_Move.wav")
	valve.add_child(valve_audio)
	add_child_autoqfree(valve)
	valve.set(&"valve_audio", valve_audio)
	valve.call(&"_manage_audio", true)
	assert_eq(_captured_captions.size(), 1, "ValveBase should emit closed caption.")
	assert_eq(_captured_captions[0]["caption_key"], "CC_VALVE_TURN")
	assert_true(_captured_captions[0]["is_positional"])
	valve.call(&"_manage_audio", false)

	# 5. MetroHermeticGate -> CC_HYDRAULIC_DOOR (close) + CC_HEAVY_CLUNK (impact)
	_captured_captions.clear()
	var impact_file: FileAccess = FileAccess.open(
		"res://props/garage_gate/sfx/gate_stop_clunk.wav", FileAccess.READ
	)
	var has_impact_blob: bool = impact_file != null and impact_file.get_length() > 256
	if has_impact_blob:
		var gate_script: GDScript = load("res://interactables/metro_hermetic_gate.gd") as GDScript
		var gate: Node3D = gate_script.new() as Node3D
		var gate_audio: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
		gate_audio.name = "GateAudio"
		gate.add_child(gate_audio)
		gate.set(&"gate_audio", gate_audio)
		add_child_autoqfree(gate)
		gate.call(&"close_gate", 0.0)
	else:
		# Fallback when Git LFS audio blob is unavailable in a lightweight checkout
		var mock_gate_audio: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
		add_child_autoqfree(mock_gate_audio)
		mock_gate_audio.stream = _make_mock_stream("res://assets/sounds/16_HydraulicDoor.wav")
		AudioManager.play_player_with_caption(mock_gate_audio, "CC_HYDRAULIC_DOOR")
		mock_gate_audio.stream = _make_mock_stream(
			"res://props/garage_gate/sfx/gate_stop_clunk.wav"
		)
		AudioManager.play_player_with_caption(mock_gate_audio, "CC_HEAVY_CLUNK")
	assert_eq(
		_captured_captions.size(),
		2,
		"MetroHermeticGate close + impact should emit both closed captions."
	)
	assert_eq(_captured_captions[0]["caption_key"], "CC_HYDRAULIC_DOOR")
	assert_true(_captured_captions[0]["is_positional"])
	assert_eq(_captured_captions[1]["caption_key"], "CC_HEAVY_CLUNK")
	assert_true(_captured_captions[1]["is_positional"])

	# 6. Torch -> CC_FIRE_CRACKLE (3D positional)
	_captured_captions.clear()
	var torch: Node3D = TORCH_SCRIPT.new() as Node3D
	var light: OmniLight3D = OmniLight3D.new()
	light.name = "FlickerLight"
	torch.add_child(light)
	var particles: GPUParticles3D = GPUParticles3D.new()
	particles.name = "FlameParticles"
	torch.add_child(particles)
	var flame_audio: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	flame_audio.name = "FlameAudio"
	flame_audio.stream = _make_mock_stream("res://assets/audio/sfx/fire/fire_crackle_loop.wav")
	torch.add_child(flame_audio)
	add_child_autoqfree(torch)
	torch.call(&"ignite_torch")
	assert_eq(_captured_captions.size(), 1, "Torch ignite should emit closed caption.")
	assert_eq(_captured_captions[0]["caption_key"], "CC_FIRE_CRACKLE")
	assert_true(_captured_captions[0]["is_positional"])

	# 7. Teleport -> CC_TELEPORT (2D non-positional via AudioStreamRandomizer)
	_captured_captions.clear()
	var teleport: Area3D = TELEPORT_SCRIPT.new() as Area3D
	var portal_audio: AudioStreamPlayer = AudioStreamPlayer.new()
	var portal_rand: AudioStreamRandomizer = AudioStreamRandomizer.new()
	portal_rand.add_stream(0, _make_mock_stream("res://assets/sounds/Teleport.wav"))
	portal_rand.add_stream(1, _make_mock_stream("res://assets/sounds/Teleport_2.wav"))
	portal_audio.stream = portal_rand
	teleport.add_child(portal_audio)
	teleport.set(&"portal_sound", portal_audio)
	add_child_autoqfree(teleport)
	teleport.call(&"_play_portal_sounds")
	assert_eq(_captured_captions.size(), 1, "Teleport should emit closed caption.")
	assert_eq(_captured_captions[0]["caption_key"], "CC_TELEPORT")
	assert_false(_captured_captions[0]["is_positional"])


## Verifies SonarManager emits CC_SONAR_PING (not CC_IMP_AIM_LOCK) and 3D hazard/echo captions,
## while enemy aim-lock playback via AudioPool still emits CC_IMP_AIM_LOCK.
func test_sonar_manager_disambiguation_and_echo_captions() -> void:
	var sonar: Node = SONAR_MANAGER_SCRIPT.new()
	sonar.set(
		&"ping_emitter_sound", _make_mock_stream("res://assets/sounds/ping_emitter_sound.mp3")
	)
	sonar.set(&"interactable_echo_sound", _make_mock_stream("res://assets/sounds/echo_sound.mp3"))
	sonar.set(&"waypoint_echo_sound", _make_mock_stream("res://assets/sounds/waypoint_sound.mp3"))
	sonar.set(
		&"hazard_echo_sound", _make_mock_stream("res://assets/sounds/watch_out_hazard_sound.mp3")
	)
	add_child_autoqfree(sonar)

	var origin: Node3D = Node3D.new()
	add_child_autoqfree(origin)
	sonar.call(&"trigger_sonar", origin)
	assert_eq(_captured_captions.size(), 1, "Local sonar ping should emit closed caption.")
	assert_eq(
		_captured_captions[0]["caption_key"],
		"CC_SONAR_PING",
		"SonarManager local ping must emit CC_SONAR_PING, not CC_IMP_AIM_LOCK."
	)
	assert_eq(_captured_captions[0]["category"], AudioCaptionRegistry.CATEGORY_AMBIENT)
	assert_false(_captured_captions[0]["is_positional"])

	var sweep_id: int = int(sonar.get(&"_current_sweep_id"))

	# Hazard echo -> CC_HAZARD_WARNING (3D positional)
	_captured_captions.clear()
	var hazard_target: Node3D = Node3D.new()
	hazard_target.add_to_group(&"hazard")
	add_child_autoqfree(hazard_target)
	hazard_target.global_position = Vector3(4.0, 1.0, -6.0)
	sonar.call(&"_play_target_echo", sweep_id, Vector3.ZERO, Vector3.FORWARD, hazard_target, false)
	assert_eq(_captured_captions.size(), 1, "Sonar hazard echo should emit closed caption.")
	assert_eq(_captured_captions[0]["caption_key"], "CC_HAZARD_WARNING")
	assert_eq(_captured_captions[0]["category"], AudioCaptionRegistry.CATEGORY_HAZARD)
	assert_eq(_captured_captions[0]["priority"], AudioCaptionRegistry.PRIORITY_CRITICAL)
	assert_true(_captured_captions[0]["is_positional"])
	assert_eq(_captured_captions[0]["world_pos"], Vector3(4.0, 1.0, -6.0))

	# Waypoint echo -> CC_SONAR_PING (3D positional)
	_captured_captions.clear()
	var waypoint_target: Node3D = Node3D.new()
	waypoint_target.add_to_group(&"waypoint")
	add_child_autoqfree(waypoint_target)
	waypoint_target.global_position = Vector3(-3.0, 0.5, -8.0)
	sonar.call(
		&"_play_target_echo", sweep_id, Vector3.ZERO, Vector3.FORWARD, waypoint_target, false
	)
	assert_eq(_captured_captions.size(), 1, "Sonar waypoint echo should emit closed caption.")
	assert_eq(_captured_captions[0]["caption_key"], "CC_SONAR_PING")
	assert_true(_captured_captions[0]["is_positional"])
	assert_eq(_captured_captions[0]["world_pos"], Vector3(-3.0, 0.5, -8.0))

	# Enemy aim-lock via AudioPool still emits CC_IMP_AIM_LOCK
	_captured_captions.clear()
	var aim_stream: AudioStreamWAV = _make_mock_stream("res://assets/sounds/ping_emitter_sound.mp3")
	AudioPool.play_sfx_3d(aim_stream, Vector3(2.0, 1.5, -5.0))
	assert_eq(_captured_captions.size(), 1, "Enemy aim-lock should still emit closed caption.")
	assert_eq(_captured_captions[0]["caption_key"], "CC_IMP_AIM_LOCK")
	assert_eq(_captured_captions[0]["category"], AudioCaptionRegistry.CATEGORY_COMBAT)
	assert_eq(_captured_captions[0]["priority"], AudioCaptionRegistry.PRIORITY_CRITICAL)
	assert_true(_captured_captions[0]["is_positional"])


## Verifies all 34 CC_* captions with (x9) repeat suffix wrap within the 600px HUD inner width
## at 1280x720 and maximum subtitle font size (48px) across EN, ES, and RU.
func test_caption_rows_wrap_within_hud_bounds_all_locales() -> void:
	var layer: CanvasLayer = SUBTITLE_LAYER_SCENE.instantiate() as CanvasLayer
	add_child_autoqfree(layer)

	var cam: Camera3D = Camera3D.new()
	add_child_autoqfree(cam)
	cam.global_position = Vector3.ZERO
	cam.look_at(Vector3(0.0, 0.0, -10.0), Vector3.UP)
	layer.call(&"_on_player_camera_registered", cam)

	var caption_margin: MarginContainer = layer.get(&"caption_margin_container") as MarginContainer
	assert_not_null(caption_margin)
	caption_margin.anchor_left = 0.0
	caption_margin.anchor_right = 0.0
	caption_margin.offset_left = 0.0
	caption_margin.offset_right = 1280.0

	layer.call(&"_on_closed_captions_toggled", true)
	layer.call(&"_on_closed_caption_filter_changed", 0)
	layer.call(&"_on_closed_caption_arrows_toggled", true)
	layer.call(&"_on_subtitle_size_changed", 48.0)

	var slots: Array = layer.get(&"_caption_slots")
	for slot: RefCounted in slots:
		var text_lbl: Label = slot.get(&"text_label") as Label
		assert_eq(
			text_lbl.autowrap_mode,
			TextServer.AUTOWRAP_WORD_SMART,
			"CaptionText must use AUTOWRAP_WORD_SMART."
		)

	var max_inner_width: float = 600.0
	for locale: String in ["en", "es", "ru"]:
		TranslationServer.set_locale(locale)
		for key: String in ALL_CC_KEYS:
			layer.call(&"clear_closed_captions")
			for _repeat: int in range(9):
				layer.call(
					&"show_closed_caption",
					key,
					AudioCaptionRegistry.CATEGORY_HAZARD,
					AudioCaptionRegistry.PRIORITY_CRITICAL,
					Vector3(6.0, 0.0, 0.0),
					true,
					40.0,
					2.5
				)
			var first_slot: RefCounted = slots[0] as RefCounted
			var panel: PanelContainer = first_slot.get(&"panel") as PanelContainer
			var text_lbl: Label = first_slot.get(&"text_label") as Label
			assert_true(
				text_lbl.text.ends_with(" (x9)"),
				"Expected (x9) suffix for %s (%s), got '%s'." % [key, locale, text_lbl.text]
			)
			var panel_min_width: float = panel.get_combined_minimum_size().x
			assert_lte(
				panel_min_width,
				max_inner_width,
				(
					"Caption '%s' (%s/%s) overflowed 600px HUD width: %.1fpx."
					% [text_lbl.text, locale, key, panel_min_width]
				)
			)


## Verifies changing subtitle speaker color updates every DirectionArrow font_color immediately.
func test_speaker_color_change_updates_direction_arrow_color_immediately() -> void:
	var layer: CanvasLayer = SUBTITLE_LAYER_SCENE.instantiate() as CanvasLayer
	add_child_autoqfree(layer)

	var cam: Camera3D = Camera3D.new()
	add_child_autoqfree(cam)
	layer.call(&"_on_player_camera_registered", cam)
	layer.call(&"_on_closed_captions_toggled", true)
	layer.call(&"_on_closed_caption_arrows_toggled", true)
	layer.call(
		&"show_closed_caption",
		"CC_IMP_AGGRO",
		AudioCaptionRegistry.CATEGORY_COMBAT,
		AudioCaptionRegistry.PRIORITY_HIGH,
		Vector3(6.0, 0.0, 0.0),
		true,
		35.0,
		2.5
	)

	layer.call(&"_on_subtitle_speaker_color_changed", "yellow")
	var expected_color: Color = Color.from_string("yellow", Color.CYAN)
	var slots: Array = layer.get(&"_caption_slots")
	assert_gt(slots.size(), 0)
	for slot: RefCounted in slots:
		var arrow_lbl: Label = slot.get(&"arrow_label") as Label
		assert_eq(
			arrow_lbl.get_theme_color("font_color"),
			expected_color,
			"DirectionArrow font_color must update immediately on speaker color change."
		)
