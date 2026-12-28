## Behavioral unit tests for [SpookEncounter] trigger entry, spawns, gaze vanish, and guards.
class_name TestSpookEncounter
extends GutTest

## SpookEncounter instance under test.
var spook: SpookEncounter = null

## Test player body entering/exiting the trigger volume.
var player_body: CharacterBody3D = null

## Active Camera3D representing the player's viewpoint.
var camera: Camera3D = null


## Builds a 16x16 white ImageTexture for silhouette rendering without external assets.
func _make_dummy_texture() -> ImageTexture:
	var img: Image = Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	return ImageTexture.create_from_image(img)


## Prepares a SpookEncounter, player body, and active Camera3D before each test.
func before_each() -> void:
	player_body = CharacterBody3D.new()
	player_body.name = "SpookTestPlayer"
	player_body.add_to_group(&"player")
	add_child_autofree(player_body)
	player_body.global_position = Vector3.ZERO

	camera = Camera3D.new()
	camera.name = "SpookTestCamera"
	player_body.add_child(camera)
	camera.position = Vector3(0.0, 1.6, 0.0)
	camera.rotation = Vector3.ZERO
	camera.current = true

	spook = SpookEncounter.new()
	spook.spook_texture = _make_dummy_texture()
	spook.spawn_delay = 0.2
	spook.spawn_chance = 1.0
	spook.spawn_behind_distance = 3.0
	spook.one_shot = false
	add_child_autofree(spook)
	spook.global_position = Vector3.ZERO


## Verifies trigger entry arms spawn timer and emits spook_spawned behind player after delay.
func test_trigger_entry_spawns_silhouette_behind_player() -> void:
	watch_signals(spook)
	assert_false(spook.is_processing(), "SpookEncounter should start with _process disabled.")

	spook.call(&"_on_body_entered", player_body)
	assert_true(spook.is_processing(), "Entering trigger must enable _process countdown.")
	assert_false(bool(spook.get(&"_is_active")), "Spook must wait for spawn_delay before spawning.")

	spook.call(&"_process", 0.25)

	assert_true(bool(spook.get(&"_is_active")), "Spook should become active after spawn_delay.")
	assert_signal_emitted(spook, &"spook_spawned")

	var sprite: Sprite3D = spook.get(&"_spook_sprite") as Sprite3D
	assert_not_null(sprite)
	assert_true(sprite.visible, "Silhouette Sprite3D must be visible when active.")
	assert_gt(
		sprite.global_position.z,
		player_body.global_position.z + 1.0,
		"Camera faces -Z, so rear silhouette must spawn behind player on +Z."
	)


## Verifies grace period prevents premature vanish and turning toward spook triggers vanish.
func test_turn_around_vanish_respects_grace_period() -> void:
	watch_signals(spook)
	spook.one_shot = false
	spook.call(&"_on_body_entered", player_body)
	spook.call(&"_process", 0.25)
	assert_true(bool(spook.get(&"_is_active")), "Spook must be active before gaze test.")

	# Rotate camera 180 degrees to face +Z (directly at the spawned silhouette)
	camera.rotation = Vector3(0.0, PI, 0.0)

	# Inside 0.35s grace period -> must NOT vanish yet
	spook.call(&"_process", 0.2)
	assert_true(bool(spook.get(&"_is_active")), "Spook must stay active during 0.35s grace period.")
	assert_signal_not_emitted(spook, &"spook_vanished")

	# Past 0.35s grace period while looking directly at spook -> must vanish immediately
	spook.call(&"_process", 0.2)
	assert_false(bool(spook.get(&"_is_active")), "Spook must vanish once player looks past grace.")
	assert_false(spook.is_processing(), "Despawn must disable _process.")
	assert_signal_emitted(spook, &"spook_vanished")

	var sprite: Sprite3D = spook.get(&"_spook_sprite") as Sprite3D
	assert_false(sprite.visible, "Silhouette sprite must hide on vanish.")


## Verifies one_shot guard blocks re-triggering and queues node free on vanish.
func test_one_shot_guard_prevents_retrigger_and_frees_on_despawn() -> void:
	spook.one_shot = true
	watch_signals(spook)

	spook.call(&"_on_body_entered", player_body)
	spook.call(&"_process", 0.25)
	assert_true(bool(spook.get(&"_has_triggered")), "Spook must mark _has_triggered on spawn.")

	# Turn around past grace period to trigger despawn
	camera.rotation = Vector3(0.0, PI, 0.0)
	spook.call(&"_process", 0.4)
	assert_signal_emitted(spook, &"spook_vanished")
	assert_true(spook.is_queued_for_deletion(), "one_shot encounter must queue_free on vanish.")

	# Re-entering after one_shot trigger must be ignored
	spook.call(&"_on_body_entered", player_body)
	assert_false(spook.is_processing(), "one_shot encounter must reject subsequent entries.")


## Verifies repeatable encounter (one_shot = false) can re-trigger after vanishing.
func test_repeatable_encounter_can_retrigger_after_vanish() -> void:
	spook.one_shot = false
	watch_signals(spook)

	spook.call(&"_on_body_entered", player_body)
	spook.call(&"_process", 0.25)
	assert_eq(get_signal_emit_count(spook, &"spook_spawned"), 1)

	spook.call(&"_on_body_exited", player_body)
	assert_eq(get_signal_emit_count(spook, &"spook_vanished"), 1)
	assert_false(spook.is_queued_for_deletion(), "Repeatable encounter must not free itself.")

	# Re-enter and trigger a second spawn
	spook.call(&"_on_body_entered", player_body)
	spook.call(&"_process", 0.25)
	assert_eq(
		get_signal_emit_count(spook, &"spook_spawned"),
		2,
		"Repeatable encounter must emit spook_spawned again on re-entry."
	)


## Verifies body_exited before spawn_delay cancels pending spawn and spawn_chance=0 skips spawn.
func test_exit_cancels_pending_spawn_and_zero_chance_skips() -> void:
	watch_signals(spook)

	spook.call(&"_on_body_entered", player_body)
	assert_true(spook.is_processing())
	spook.call(&"_on_body_exited", player_body)
	assert_false(spook.is_processing(), "Exiting before spawn_delay must cancel processing.")
	assert_signal_not_emitted(spook, &"spook_spawned")

	spook.spawn_chance = 0.0
	spook.call(&"_on_body_entered", player_body)
	spook.call(&"_process", 0.25)
	assert_false(bool(spook.get(&"_is_active")), "Zero spawn_chance must not activate spook.")
	assert_false(spook.is_processing(), "Missed spawn roll must stop processing.")
	assert_signal_not_emitted(spook, &"spook_spawned")
