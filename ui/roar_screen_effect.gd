## Controls the full-screen radial shockwave and blur shader during monster roars.
## Triggered via [signal Events.monster_roared].
# class_name RoarScreenEffect
extends ScreenEffectOverlay

## Attack ramp-up duration in seconds.
const ATTACK_DURATION: float = 0.1

## Decay fade-out duration in seconds.
const DECAY_DURATION: float = 0.3


## Validates [ShaderMaterial] assignment, disables per-frame ticks, and connects [Events].
func _ready() -> void:
	_init_overlay(null, false, "RoarScreenEffect")
	_connect_event(&"monster_roared", _on_monster_roared)


## Triggers the roar envelope: attack -> sustain -> decay.
func _on_monster_roared(duration: float) -> void:
	var sustain_time: float = maxf(0.0, duration)
	print("RoarScreenEffect: triggered (sustain=%.2fs)" % sustain_time)

	if not is_instance_valid(_reset_tween()):
		return

	var strobe_allowed: bool = _is_strobe_allowed()
	var peak_intensity: float = _get_screen_effect_scale()
	var attack_time: float = ATTACK_DURATION if strobe_allowed else maxf(ATTACK_DURATION, 0.25)

	visible = true
	(
		_tween
		. tween_method(_set_intensity, 0.0, peak_intensity, attack_time)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_OUT)
	)
	if sustain_time > 0.0:
		_tween.tween_interval(sustain_time)
	(
		_tween
		. tween_method(_set_intensity, peak_intensity, 0.0, DECAY_DURATION)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_IN)
	)
	_tween.tween_callback(_on_roar_finished)


## Hides the [ColorRect] once the decay tween completes to eliminate idle fill-rate cost.
func _on_roar_finished() -> void:
	visible = false
	print("RoarScreenEffect: finished")
