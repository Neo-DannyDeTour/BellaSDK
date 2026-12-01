@tool
extends Control

signal seek_requested(position: float)
signal view_changed
signal selection_changed
signal context_requested(position: Vector2)

const BIN_COUNT := 4096

class WaveformJob extends RefCounted:
	var thread := Thread.new()
	var mutex := Mutex.new()
	var cancelled := false

	func cancel() -> void:
		mutex.lock()
		cancelled = true
		mutex.unlock()

	func is_cancelled() -> bool:
		mutex.lock()
		var result := cancelled
		mutex.unlock()
		return result

	func build(stream: AudioStream, sample_rate: float) -> Dictionary:
		var playback := stream.instantiate_playback()
		if playback == null:
			return {"error": "Waveform unavailable for this audio stream."}
		var total := maxi(1, ceili(stream.get_length() * sample_rate))
		var bins := PackedVector2Array()
		bins.resize(BIN_COUNT)
		playback.start()
		var offset := 0
		while offset < total:
			if is_cancelled():
				playback.stop()
				return {}
			var frames := playback.mix_audio(1.0, mini(4096, total - offset))
			if frames.is_empty():
				break
			for i in frames.size():
				var bin := mini(BIN_COUNT - 1, int((offset + i) * float(BIN_COUNT) / total))
				var value := bins[bin]
				value.x = minf(value.x, minf(frames[i].x, frames[i].y))
				value.y = maxf(value.y, maxf(frames[i].x, frames[i].y))
				bins[bin] = value
			offset += frames.size()
		playback.stop()
		if offset == 0:
			return {"error": "Waveform could not be decoded."}
		return {"bins": bins}


var job: WaveformJob
var peaks := PackedVector2Array()
var duration := 0.0
var playback_position := 0.0
var zoom := 1.0
var view_start := 0.0
var scrubbing := false
var selecting := false
var moving_selection := false
var move_anchor_x := 0.0
var move_seconds_per_pixel := 0.0
var move_start := 0.0
var move_length := 0.0
var selection_anchor := 0.0
var selection_anchor_x := 0.0
var selection_dragged := false
var selection_start := 0.0
var selection_end := 0.0
var message := ""


static func unlooped_stream(stream: AudioStream) -> AudioStream:
	var copy := stream.duplicate() as AudioStream
	if copy is AudioStreamWAV:
		copy.loop_mode = AudioStreamWAV.LOOP_DISABLED
	elif copy is AudioStreamOggVorbis or copy is AudioStreamMP3:
		copy.loop = false
	return copy


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	tooltip_text = "Left-drag to scrub; right-drag to select; middle-drag to move selection; scroll to zoom"


func set_stream(stream: AudioStream) -> void:
	_cancel_job()
	peaks.clear()
	playback_position = 0.0
	duration = stream.get_length() if stream else 0.0
	zoom = 1.0
	view_start = 0.0
	scrubbing = false
	selecting = false
	moving_selection = false
	selection_start = 0.0
	selection_end = 0.0
	message = ""
	if stream:
		if not (stream is AudioStreamWAV or stream is AudioStreamOggVorbis or stream is AudioStreamMP3) or not is_finite(duration) or duration <= 0.0:
			message = "Waveform unavailable for this audio stream."
		else:
			job = WaveformJob.new()
			var error := job.thread.start(job.build.bind(unlooped_stream(stream), AudioServer.get_mix_rate()))
			if error != OK:
				job = null
				message = "Could not start waveform generation."
			else:
				message = "Generating waveform..."
	queue_redraw()
	view_changed.emit()
	selection_changed.emit()


func _cancel_job() -> void:
	if job:
		job.cancel()
		job.thread.wait_to_finish()
		job = null


func _exit_tree() -> void:
	_cancel_job()


func _process(_delta: float) -> void:
	if job and not job.thread.is_alive():
		var result: Dictionary = job.thread.wait_to_finish()
		job = null
		if result.has("bins"):
			peaks = result["bins"]
			message = ""
		else:
			message = result.get("error", "Waveform generation was cancelled.")
		queue_redraw()


func set_playback_position(seconds: float) -> void:
	var next := clampf(seconds, 0.0, duration)
	if not is_equal_approx(playback_position, next):
		var span := duration / zoom
		if zoom > 1.0 and playback_position >= view_start and playback_position <= view_start + span:
			if next > view_start + span:
				set_view_start(next - span * 0.15)
			elif next < view_start:
				set_view_start(next - span * 0.85)
		playback_position = next
		queue_redraw()


func set_view_start(seconds: float) -> void:
	var next := clampf(seconds, 0.0, maxf(0.0, duration - duration / zoom))
	if not is_equal_approx(view_start, next):
		view_start = next
		queue_redraw()
		view_changed.emit()


func zoom_by(factor: float, anchor: float = 0.5) -> void:
	if duration <= 0.0:
		return
	var next := clampf(zoom * factor, 1.0, 16.0)
	if is_equal_approx(next, zoom):
		return
	anchor = clampf(anchor, 0.0, 1.0)
	var anchored_time := view_start + anchor * duration / zoom
	zoom = next
	view_start = clampf(anchored_time - anchor * duration / zoom, 0.0, duration - duration / zoom)
	queue_redraw()
	view_changed.emit()


func reset_zoom() -> void:
	zoom_by(1.0 / zoom)


func set_selection(first: float, last: float) -> void:
	selection_start = clampf(minf(first, last), 0.0, duration)
	selection_end = clampf(maxf(first, last), 0.0, duration)
	queue_redraw()
	selection_changed.emit()


func _time_at(x: float) -> float:
	return view_start + clampf(x / size.x, 0.0, 1.0) * duration / zoom


func _move_selection_to(x: float) -> void:
	var start := clampf(move_start + (x - move_anchor_x) * move_seconds_per_pixel, 0.0, duration - move_length)
	if not is_equal_approx(selection_start, start):
		set_selection(start, start + move_length)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and duration > 0.0 and size.x > 0.0:
				scrubbing = true
				selecting = false
				moving_selection = false
				seek_requested.emit(_time_at(event.position.x))
			elif not event.pressed:
				scrubbing = false
			accept_event()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed:
				selecting = true
				scrubbing = false
				moving_selection = false
				selection_dragged = false
				selection_anchor_x = event.position.x
				if duration > 0.0 and size.x > 0.0:
					selection_anchor = _time_at(event.position.x)
			elif selecting:
				if duration > 0.0 and size.x > 0.0 and not is_equal_approx(event.position.x, selection_anchor_x):
					selection_dragged = true
					set_selection(selection_anchor, _time_at(event.position.x))
				selecting = false
				if not selection_dragged:
					context_requested.emit(get_global_transform_with_canvas() * event.position)
			accept_event()
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			if event.pressed and duration > 0.0 and size.x > 0.0 and selection_end > selection_start:
				moving_selection = true
				selecting = false
				scrubbing = false
				move_anchor_x = event.position.x
				move_seconds_per_pixel = duration / (zoom * size.x)
				move_start = selection_start
				move_length = selection_end - selection_start
			elif not event.pressed and moving_selection:
				if size.x > 0.0:
					_move_selection_to(event.position.x)
				moving_selection = false
			accept_event()
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and size.x > 0.0:
			var direction := 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
			zoom_by(pow(2.0, direction * event.factor), event.position.x / size.x)
			accept_event()
	elif event is InputEventMouseMotion and size.x > 0.0 and (scrubbing or selecting or moving_selection):
		if moving_selection and duration > 0.0:
			_move_selection_to(event.position.x)
		elif selecting and duration > 0.0:
			if not is_equal_approx(event.position.x, selection_anchor_x):
				selection_dragged = true
			if selection_dragged:
				set_selection(selection_anchor, _time_at(event.position.x))
		elif scrubbing:
			seek_requested.emit(_time_at(event.position.x))
		accept_event()


func _draw() -> void:
	var theme := EditorInterface.get_editor_theme()
	var foreground := theme.get_color("font_color", "Label")
	var accent := theme.get_color("accent_color", "Editor")
	draw_rect(Rect2(Vector2.ZERO, size), theme.get_color("dark_color_2", "Editor"))
	var middle := size.y * 0.5
	if duration > 0.0 and selection_end > selection_start:
		var span := duration / zoom
		var left := clampf((selection_start - view_start) / span, 0.0, 1.0) * size.x
		var right := clampf((selection_end - view_start) / span, 0.0, 1.0) * size.x
		if right > left:
			draw_rect(Rect2(left, 0, right - left, size.y), Color(accent, 0.25))
			draw_line(Vector2(left, 0), Vector2(left, size.y), accent)
			draw_line(Vector2(right, 0), Vector2(right, size.y), accent)
	draw_line(Vector2(0, middle), Vector2(size.x, middle), Color(foreground, 0.3))
	if not peaks.is_empty():
		var columns := maxi(1, ceili(size.x))
		var start_bin := view_start / duration * peaks.size()
		var visible_bins := peaks.size() / zoom
		for x in columns:
			var first := clampi(floori(start_bin + visible_bins * x / columns), 0, peaks.size() - 1)
			var last := clampi(ceili(start_bin + visible_bins * (x + 1) / columns), first + 1, peaks.size())
			var low := 0.0
			var high := 0.0
			for i in range(first, last):
				low = minf(low, peaks[i].x)
				high = maxf(high, peaks[i].y)
			draw_line(Vector2(x, middle - clampf(high, -1.0, 1.0) * middle * 0.9), Vector2(x, middle - clampf(low, -1.0, 1.0) * middle * 0.9), accent)
	elif not message.is_empty():
		draw_string(theme.get_font("font", "Label"), Vector2(8, middle), message, HORIZONTAL_ALIGNMENT_LEFT, maxf(0.0, size.x - 16), theme.get_font_size("font_size", "Label"), foreground)
	if duration > 0.0:
		var fraction := (playback_position - view_start) / (duration / zoom)
		if fraction >= 0.0 and fraction <= 1.0:
			var x := fraction * size.x
			draw_line(Vector2(x, 0), Vector2(x, size.y), foreground, 2.0)
