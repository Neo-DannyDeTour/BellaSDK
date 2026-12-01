@tool
extends RefCounted

var thread := Thread.new()
var mutex := Mutex.new()
var cancelled := false
var library := ""
var project_destination := false


func cancel() -> void:
	mutex.lock()
	cancelled = true
	mutex.unlock()


func is_cancelled() -> bool:
	mutex.lock()
	var result := cancelled
	mutex.unlock()
	return result


func _discard(path: String, message: String) -> Dictionary:
	var error := DirAccess.remove_absolute(path)
	if error != OK:
		message += " Could not remove incomplete file %s: %s." % [path, error_string(error)]
	return {"error": message}


func extract(stream: AudioStream, start: float, end: float, rate: int, output: String) -> Dictionary:
	var total := roundi((end - start) * rate)
	if total <= 0 or total > 1073741814:
		return {"error": "The selected region is too short or too large for a WAV file."}
	var playback := stream.instantiate_playback()
	if playback == null:
		return {"error": "Could not decode the selected audio."}
	var temporary := output.get_base_dir().path_join("." + output.get_file() + ".tmp")
	if FileAccess.file_exists(output) or FileAccess.file_exists(temporary) or DirAccess.dir_exists_absolute(output) or DirAccess.dir_exists_absolute(temporary):
		return {"error": "Extraction target already exists: " + output}
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return {"error": "Cannot create extraction file: %s (%s)." % [temporary, error_string(FileAccess.get_open_error())]}
	file.store_buffer("RIFF".to_ascii_buffer())
	file.store_32(36 + total * 4)
	file.store_buffer("WAVEfmt ".to_ascii_buffer())
	file.store_32(16)
	file.store_16(1)
	file.store_16(2)
	file.store_32(rate)
	file.store_32(rate * 4)
	file.store_16(4)
	file.store_16(16)
	file.store_buffer("data".to_ascii_buffer())
	file.store_32(total * 4)
	playback.start(start)
	var written := 0
	var failure := ""
	while written < total:
		if is_cancelled():
			failure = "Audio extraction was cancelled."
			break
		var frames := playback.mix_audio(1.0, mini(4096, total - written))
		if frames.is_empty():
			# Godot's resampler can withhold a few frames at the end of a stream.
			var tail_limit := ceili(rate * 0.002)
			if written > 0 and total - written <= tail_limit and absf(stream.get_length() - (start + float(written) / rate)) <= 0.002 and end <= stream.get_length() + 1.0 / rate:
				var tail := PackedByteArray()
				tail.resize((total - written) * 4)
				file.store_buffer(tail)
				if file.get_error() != OK:
					failure = "Could not write extracted audio: " + error_string(file.get_error())
				else:
					written = total
			else:
				failure = "Audio ended before the selected region could be decoded."
			break
		var data := PackedByteArray()
		data.resize(frames.size() * 4)
		for i in frames.size():
			data.encode_s16(i * 4, roundi(clampf(frames[i].x, -1.0, 1.0) * 32767.0))
			data.encode_s16(i * 4 + 2, roundi(clampf(frames[i].y, -1.0, 1.0) * 32767.0))
		file.store_buffer(data)
		if file.get_error() != OK:
			failure = "Could not write extracted audio: " + error_string(file.get_error())
			break
		written += frames.size()
	playback.stop()
	file.flush()
	if file.get_error() != OK and failure.is_empty():
		failure = "Could not finish extracted audio: " + error_string(file.get_error())
	file.close()
	if not failure.is_empty():
		return _discard(temporary, failure)
	if is_cancelled():
		return _discard(temporary, "Audio extraction was cancelled.")
	if FileAccess.file_exists(output) or DirAccess.dir_exists_absolute(output):
		return _discard(temporary, "Extraction target already exists: " + output)
	var error := DirAccess.rename_absolute(temporary, output)
	if error != OK:
		return _discard(temporary, "Could not save extracted audio: " + error_string(error))
	return {"path": output}
