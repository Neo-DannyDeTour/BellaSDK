## Plays staggered downward dust puffs and 3D vent crawl sounds when triggered.
class_name VentScareFx
extends Node3D

## Emitted once all staggered vent crawl puffs have fired.
signal scare_finished

## Staggered trigger timestamps in seconds matching each dust emitter along the duct.
const PUFF_DELAYS: Array[float] = [0.0, 0.35, 0.75, 1.20]

## Preloaded dry mono metallic vent thump sound effect.
const SFX_THUMP: AudioStream = preload("res://assets/audio/sfx/vent_crawl_thump_01.wav")
## Preloaded dry mono metallic claw scrape sound effect.
const SFX_SCRAPE: AudioStream = preload("res://assets/audio/sfx/vent_crawl_scrape_01.wav")
## Preloaded dry mono sheet-metal baffle rattle sound effect.
const SFX_RATTLE: AudioStream = preload("res://assets/audio/sfx/vent_crawl_rattle_01.wav")

## Sequence of SFX played at each staggered puff offset.
const PUFF_SFX: Array[AudioStream] = [SFX_THUMP, SFX_SCRAPE, SFX_RATTLE, SFX_THUMP]

## Restricts [method add_power] to a single activation per level session.
@export var trigger_once: bool = true

## Tracks whether the scare sequence has already fired.
var _has_triggered: bool = false

## Active [Tween] scheduling staggered particle bursts and 3D SFX.
var _sequence_tween: Tween = null

## Cached dust [GPUParticles3D] emitters ordered along the vent run.
var _emitters: Array[GPUParticles3D] = []


## Caches dust burst emitters and disables per-frame processing.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	for idx: int in range(PUFF_DELAYS.size()):
		var puff: GPUParticles3D = get_node_or_null("DustPuff" + str(idx)) as GPUParticles3D
		assert(is_instance_valid(puff), "VentScareFx requires DustPuff" + str(idx))
		puff.one_shot = true
		puff.emitting = false
		_emitters.append(puff)


## Kills active stagger tweens when exiting the scene tree.
func _exit_tree() -> void:
	Utilities.safe_kill_tween(_sequence_tween)
	_sequence_tween = null


## Activates the staggered vent dust puffs and spatialized crawl SFX (called by [TriggerLook]).
func add_power() -> void:
	if trigger_once and _has_triggered:
		return
	if not is_inside_tree():
		return
	_has_triggered = true
	print("VentScareFx: Triggering vent crawl scare on ", name)

	_sequence_tween = Utilities.reset_tween(self, _sequence_tween)
	if not is_instance_valid(_sequence_tween):
		return

	var prev_delay: float = 0.0
	for i: int in range(_emitters.size()):
		var delay_sec: float = PUFF_DELAYS[i]
		var step_wait: float = delay_sec - prev_delay
		prev_delay = delay_sec
		if step_wait > 0.0:
			_sequence_tween.tween_interval(step_wait)
		_sequence_tween.tween_callback(_trigger_puff_step.bind(i))
	_sequence_tween.tween_callback(func() -> void: scare_finished.emit())


## Triggers one-shot dust burst and plays spatialized vent crawl SFX at emitter position.
func _trigger_puff_step(index: int) -> void:
	if index < 0 or index >= _emitters.size():
		return
	var emitter: GPUParticles3D = _emitters[index]
	if not is_instance_valid(emitter):
		return
	emitter.restart()
	emitter.emitting = true
	var stream: AudioStream = PUFF_SFX[index % PUFF_SFX.size()]
	if is_instance_valid(AudioPool) and stream != null:
		AudioPool.play_sfx_3d(stream, emitter.global_position)
