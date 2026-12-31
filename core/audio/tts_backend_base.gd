## Base interface for Text-to-Speech backend adapters used by [TTSManager].
class_name TTSBackendBase
extends RefCounted

## Emitted when runtime synthesis fails so [TTSManager] can fall back safely.
signal synthesis_failed(text: String, exit_code: int, error_output: String)


## Returns the human-readable backend identifier.
func get_backend_name() -> String:
	return "none"


## Returns true if this backend can synthesize speech on the current platform.
func is_available() -> bool:
	return false


## Speaks [param text], optionally interrupting active speech. Returns true on dispatch.
func speak(_text: String, _interrupt: bool = true) -> bool:
	return false


## Immediately stops any active or queued speech playback.
func stop() -> void:
	pass


## Releases any owned resources or child nodes before backend teardown.
func cleanup() -> void:
	pass


## Notifies the backend when the active game locale changes.
func on_locale_changed() -> void:
	pass


## Sets the speaking rate multiplier (typically 0.5 to 2.0).
func set_rate(_rate: float) -> void:
	pass


## Sets the speech output volume percentage (0.0 to 100.0).
func set_volume(_volume_pct: float) -> void:
	pass


## Sets the preferred voice identifier (empty string = auto-match active locale).
func set_voice_id(_voice_id: String) -> void:
	pass


## Returns the currently active voice identifier, or empty string if none.
func get_active_voice_id() -> String:
	return ""


## Returns discovered voices as dictionaries with "id", "label", and "locale" keys.
func get_available_voices() -> Array[Dictionary]:
	return []


## Returns true if the backend has encountered a runtime synthesis failure.
func has_synthesis_failed() -> bool:
	return false
