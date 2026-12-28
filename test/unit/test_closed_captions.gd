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
