## Unit tests for gating PsychicBackBufferCopy on active downstream screen effects.
extends GutTest

## Preloaded UI scene containing ScreenEffectsManager and PsychicBackBufferCopy.
const UI_SCENE: PackedScene = preload("res://ui/ui.tscn")

## Cached UI node instance created per test.
var _ui_instance: Node


## Cleans up instantiated nodes after each test.
func after_each() -> void:
	if is_instance_valid(_ui_instance):
		_ui_instance.queue_free()
		_ui_instance = null


## Instantiates ui.tscn and returns the ScreenEffectsManager node.
func _instantiate_effects_manager() -> ScreenEffectsManager:
	_ui_instance = UI_SCENE.instantiate()
	add_child_autofree(_ui_instance)
	return (
		_ui_instance.get_node_or_null("GameplayHUDRoot/ScreenEffectsManager")
		as ScreenEffectsManager
	)


## Verifies PsychicBackBufferCopy starts hidden and disabled after initialization.
func test_psychic_back_buffer_copy_starts_disabled() -> void:
	var effects_mgr: ScreenEffectsManager = _instantiate_effects_manager()
	assert_not_null(effects_mgr, "ScreenEffectsManager must exist in ui.tscn.")

	var back_buffer: BackBufferCopy = effects_mgr.psychic_back_buffer_copy
	assert_not_null(back_buffer, "PsychicBackBufferCopy must exist under ScreenEffectsManager.")
	assert_false(back_buffer.visible, "PsychicBackBufferCopy must start hidden.")
	assert_eq(
		back_buffer.copy_mode,
		BackBufferCopy.COPY_MODE_DISABLED,
		"PsychicBackBufferCopy must start with COPY_MODE_DISABLED."
	)


## Verifies HarshContrastOverlay, RoarOverlay, and FadeOverlay each gate PsychicBackBufferCopy.
func test_downstream_overlays_enable_and_disable_back_buffer_copy() -> void:
	var effects_mgr: ScreenEffectsManager = _instantiate_effects_manager()
	var back_buffer: BackBufferCopy = effects_mgr.psychic_back_buffer_copy
	assert_not_null(back_buffer, "PsychicBackBufferCopy must be present.")

	# HarshContrastOverlay via Events signal
	Events.harsh_contrast_intensity_requested.emit(0.75, 0.45, 0.04)
	assert_true(effects_mgr.harsh_contrast_overlay.visible, "HarshContrastOverlay must be visible.")
	assert_true(back_buffer.visible, "PsychicBackBufferCopy must enable for HarshContrastOverlay.")
	assert_eq(back_buffer.copy_mode, BackBufferCopy.COPY_MODE_VIEWPORT)

	Events.harsh_contrast_intensity_requested.emit(0.0, 0.45, 0.04)
	assert_false(effects_mgr.harsh_contrast_overlay.visible, "HarshContrastOverlay must hide.")
	assert_false(back_buffer.visible, "PsychicBackBufferCopy must hide when idle.")
	assert_eq(back_buffer.copy_mode, BackBufferCopy.COPY_MODE_DISABLED)

	# RoarOverlay via Events signal
	Events.monster_roared.emit(0.2)
	assert_true(effects_mgr.roar_overlay.visible, "RoarOverlay must be visible.")
	assert_true(back_buffer.visible, "PsychicBackBufferCopy must enable for RoarOverlay.")
	assert_eq(back_buffer.copy_mode, BackBufferCopy.COPY_MODE_VIEWPORT)

	effects_mgr.roar_overlay.hide()
	assert_false(back_buffer.visible, "PsychicBackBufferCopy must hide after RoarOverlay hides.")
	assert_eq(back_buffer.copy_mode, BackBufferCopy.COPY_MODE_DISABLED)

	# FadeOverlay via ScreenEffectsManager API
	effects_mgr.set_screen_black_instant(true)
	assert_true(effects_mgr.fade_overlay.visible, "FadeOverlay must be visible.")
	assert_true(back_buffer.visible, "PsychicBackBufferCopy must enable for FadeOverlay.")
	assert_eq(back_buffer.copy_mode, BackBufferCopy.COPY_MODE_VIEWPORT)

	effects_mgr.set_screen_black_instant(false)
	assert_false(effects_mgr.fade_overlay.visible, "FadeOverlay must hide.")
	assert_false(back_buffer.visible, "PsychicBackBufferCopy must hide after FadeOverlay hides.")
	assert_eq(back_buffer.copy_mode, BackBufferCopy.COPY_MODE_DISABLED)


## Verifies AdvisorPsychicOverlay alone leaves PsychicBackBufferCopy disabled,
## and overlapping with HarshContrastOverlay keeps it enabled until HarshContrastOverlay hides.
func test_advisor_psychic_overlay_does_not_enable_back_buffer_copy() -> void:
	var effects_mgr: ScreenEffectsManager = _instantiate_effects_manager()
	var back_buffer: BackBufferCopy = effects_mgr.psychic_back_buffer_copy
	assert_not_null(back_buffer, "PsychicBackBufferCopy must be present.")

	# AdvisorPsychicOverlay alone should not trigger a viewport copy
	Events.advisor_psychic_intensity_requested.emit(0.8)
	assert_true(
		effects_mgr.advisor_psychic_overlay.visible, "AdvisorPsychicOverlay must be visible."
	)
	assert_false(
		back_buffer.visible, "PsychicBackBufferCopy must stay hidden for AdvisorPsychicOverlay."
	)
	assert_eq(back_buffer.copy_mode, BackBufferCopy.COPY_MODE_DISABLED)

	# Overlap with HarshContrastOverlay -> must enable
	Events.harsh_contrast_intensity_requested.emit(0.8, 0.45, 0.04)
	assert_true(effects_mgr.harsh_contrast_overlay.visible, "HarshContrastOverlay must be visible.")
	assert_true(back_buffer.visible, "PsychicBackBufferCopy must enable during overlap.")
	assert_eq(back_buffer.copy_mode, BackBufferCopy.COPY_MODE_VIEWPORT)

	# Hide HarshContrastOverlay while AdvisorPsychicOverlay remains visible -> must disable
	Events.harsh_contrast_intensity_requested.emit(0.0, 0.45, 0.04)
	assert_true(
		effects_mgr.advisor_psychic_overlay.visible, "AdvisorPsychicOverlay must still be visible."
	)
	assert_false(
		back_buffer.visible, "PsychicBackBufferCopy must disable once HarshContrastOverlay hides."
	)
	assert_eq(back_buffer.copy_mode, BackBufferCopy.COPY_MODE_DISABLED)

	# Clean up AdvisorPsychicOverlay
	Events.advisor_psychic_intensity_requested.emit(0.0)
	assert_false(effects_mgr.advisor_psychic_overlay.visible)
	assert_false(back_buffer.visible)
	assert_eq(back_buffer.copy_mode, BackBufferCopy.COPY_MODE_DISABLED)


## Verifies overlapping downstream overlays keep PsychicBackBufferCopy enabled until all hide.
func test_overlapping_downstream_overlays_keep_back_buffer_copy_enabled() -> void:
	var effects_mgr: ScreenEffectsManager = _instantiate_effects_manager()
	var back_buffer: BackBufferCopy = effects_mgr.psychic_back_buffer_copy
	assert_not_null(back_buffer, "PsychicBackBufferCopy must be present.")

	Events.harsh_contrast_intensity_requested.emit(0.6, 0.45, 0.04)
	effects_mgr.set_screen_black_instant(true)
	assert_true(back_buffer.visible)
	assert_eq(back_buffer.copy_mode, BackBufferCopy.COPY_MODE_VIEWPORT)

	# Hiding only HarshContrastOverlay keeps it enabled because FadeOverlay is still visible
	Events.harsh_contrast_intensity_requested.emit(0.0, 0.45, 0.04)
	assert_true(
		back_buffer.visible,
		"PsychicBackBufferCopy must stay enabled while FadeOverlay is still visible."
	)
	assert_eq(back_buffer.copy_mode, BackBufferCopy.COPY_MODE_VIEWPORT)

	# Hiding FadeOverlay returns it to disabled
	effects_mgr.set_screen_black_instant(false)
	assert_false(back_buffer.visible)
	assert_eq(back_buffer.copy_mode, BackBufferCopy.COPY_MODE_DISABLED)
