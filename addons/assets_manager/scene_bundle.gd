@tool
extends RefCounted

const MANIFEST := ".asset_manager_bundle.json"
const MODEL_FORMATS := ["dae", "fbx", "blend", "usd", "usda", "usdc", "usdz"]
const BINARY_FORMATS := ["scn", "res", "gdc", "gdextension", "gdns", "gdnlib", "cs"]

var _root := ""
var _source := ""
var _paths := {}
var _groups := {}
var _scene_paths := {}
var _scene_names := {}
var _locations := {}
var _contents := {}
var _queue: Array[String] = []
var _owners := {}
var _active_owner := ""
var _warnings: Array[String] = []
var _failure := ""
var _created_files: Array[String] = []
var _created_dirs: Array[String] = []

static func export_scene(source: String, output_dir: String) -> Dictionary:
	return new()._export(source, output_dir)


func _export(source: String, output_dir: String) -> Dictionary:
	_root = ProjectSettings.globalize_path("res://").replace("\\", "/").simplify_path()
	if _root != "/" and not (_root.length() == 3 and _root.substr(1) == ":/"):
		_root = _root.trim_suffix("/")
	if not source.begins_with("res://") or source.get_extension().to_lower() != "tscn":
		return {"error": "Source must be a safe res:// text scene (.tscn); binary scenes are unsupported."}
	var checked := _resolve(source, "res://")
	if checked != source or not _failure.is_empty():
		return {"error": "Unsafe scene path: " + source}
	if not output_dir.is_absolute_path() or output_dir.begins_with("res://") or output_dir.begins_with("user://"):
		return {"error": "Output directory must be an existing absolute filesystem path."}
	for component in output_dir.replace("\\", "/").split("/", false):
		if component == "." or component == "..":
			return {"error": "Output directory must not contain dot components."}
	output_dir = output_dir.replace("\\", "/").simplify_path()
	if output_dir != "/" and not (output_dir.length() == 3 and output_dir.substr(1) == ":/"):
		output_dir = output_dir.trim_suffix("/")
	if not DirAccess.dir_exists_absolute(output_dir) or not _check_absolute(output_dir):
		return {"error": "Output directory is missing, inaccessible, or contains a symlink: " + output_dir}
	if not _check_absolute(_root):
		return {"error": "Project directory is inaccessible or contains a symlink: " + _root}
	_source = source
	var scene_name := source.get_file().get_basename()
	if not _safe_component(scene_name):
		return {"error": "Unsafe bundle name: " + scene_name}
	var destination := output_dir.path_join(scene_name)
	if _exists(destination):
		return {"error": "Bundle destination already exists: " + destination}
	_paths[source] = source.get_file()
	_groups[source] = _paths
	_scene_paths[source] = source.get_file()
	_scene_names[scene_name.to_lower()] = source
	_locations[source.get_file().to_lower()] = source
	_owners[source.get_file()] = source
	_queue.append(source.get_file())
	var index := 0
	while index < _queue.size() and _failure.is_empty():
		var relative := _queue[index]
		_active_owner = _owners[relative]
		_paths = _groups[_active_owner]
		_scan(_locations[relative.to_lower()])
		index += 1
	if not _failure.is_empty():
		return {"error": _failure}

	var staging := ""
	for attempt in 100:
		var candidate := output_dir.path_join(".asset_manager_bundle_%s_%s" % [Time.get_ticks_usec(), randi()])
		if _exists(candidate):
			continue
		var error := DirAccess.make_dir_absolute(candidate)
		if error == OK:
			staging = candidate
			_created_dirs.append(staging)
			break
	if staging.is_empty():
		return {"error": "Could not create a unique staging directory in " + output_dir}

	var relative_files: Array[String] = []
	for relative in _queue:
		if not _write(staging, relative, _contents[relative]):
			return _abort()
		relative_files.append(relative)
	var manifest := {"version": 2, "scene": _scene_paths[source], "groups": _groups}
	if not _write(staging, MANIFEST, JSON.stringify(manifest, "\t").to_utf8_buffer()):
		return _abort()
	relative_files.append(MANIFEST)
	if _exists(destination):
		_failure = "Bundle destination appeared during export: " + destination
		return _abort()
	var error := DirAccess.rename_absolute(staging, destination)
	if error != OK:
		_failure = "Could not publish bundle: " + error_string(error)
		return _abort()
	var files: Array[String] = []
	for relative in relative_files:
		files.append(destination.path_join(relative))
	var result := {"scene": destination.path_join(_scene_paths[source]), "files": files}
	if not _warnings.is_empty():
		result["warnings"] = _warnings
	return result


func _scan(path: String) -> void:
	var absolute := ProjectSettings.globalize_path(path)
	if not _check_absolute(absolute) or not FileAccess.file_exists(absolute):
		_failure = "Missing, inaccessible, or symlinked dependency: " + path
		return
	var extension := path.get_extension().to_lower()
	if extension in MODEL_FORMATS:
		_failure = "External model and its sidecars cannot be bundled safely: " + path
		return
	if extension in BINARY_FORMATS:
		_failure = "Unsupported binary resource or external script/extension: " + path
		return
	var file := FileAccess.open(absolute, FileAccess.READ)
	if file == null:
		_failure = "Cannot read %s: %s" % [path, error_string(FileAccess.get_open_error())]
		return
	var bytes := file.get_buffer(file.get_length())
	var read_error := file.get_error()
	file.close()
	if read_error != OK and read_error != ERR_FILE_EOF:
		_failure = "Cannot read %s: %s" % [path, error_string(read_error)]
		return
	if bytes.slice(0, 4).get_string_from_ascii() in ["RSRC", "RSCC"]:
		_failure = "Binary Godot resources cannot be remapped safely: " + path
		return
	if extension == "glb":
		bytes = _scan_glb(path, bytes)
	elif extension in ["tscn", "tres", "gd", "gdshader", "gdshaderinc", "gltf", "obj", "mtl"]:
		var text := bytes.get_string_from_utf8()
		if text.to_utf8_buffer() != bytes:
			_failure = "Text dependency is not valid UTF-8: " + path
			return
		if extension in ["tscn", "tres"]:
			text = _resource_text(path, text)
		elif extension == "gd":
			text = _script_text(path, text)
		elif extension in ["gdshader", "gdshaderinc"]:
			text = _shader_text(path, text)
		elif extension == "gltf":
			text = _scan_gltf(path, text)
		elif extension == "obj":
			text = _scan_obj(path, text)
		else:
			text = _scan_mtl(path, text)
		bytes = text.to_utf8_buffer()
	_contents[_paths[path]] = bytes


func _add_dependency(raw: String, owner: String) -> String:
	var path := _resolve(raw, owner.get_base_dir())
	if not _failure.is_empty():
		return ""
	if not _paths.has(path):
		var relative := ""
		if path.get_extension().to_lower() == "tscn":
			if not _scene_paths.has(path):
				var folder := path.get_file().get_basename()
				if not _safe_component(folder) or _scene_names.has(folder.to_lower()):
					_failure = "Scene folder name collision: " + path
					return ""
				relative = folder.path_join(path.get_file())
				_scene_names[folder.to_lower()] = path
				_scene_paths[path] = relative
				_groups[path] = {path: relative}
				_locations[relative.to_lower()] = path
				_owners[relative] = path
				_queue.append(relative)
			relative = _scene_paths[path]
		else:
			var owner_dir := "" if _active_owner == _source else _active_owner.get_file().get_basename()
			relative = path.get_file() if owner_dir.is_empty() else owner_dir.path_join(path.get_file())
			if _locations.has(relative.to_lower()):
				_failure = "Dependency filename collision in scene folder: " + path
				return ""
			_locations[relative.to_lower()] = path
			_owners[relative] = _active_owner
			_queue.append(relative)
		_paths[path] = relative
	return path


func _add_model_sidecar(raw: String, owner: String, uri: bool, material := false) -> String:
	if raw.is_empty() or raw.begins_with("/") or raw.begins_with("\\") or raw.contains(":") or raw.contains("?") or raw.contains("#"):
		_failure = "Unsafe model dependency in %s: %s" % [owner, raw]
		return ""
	var name := raw
	if uri:
		if raw.contains("\\"):
			_failure = "Unsupported glTF URI in %s: %s" % [owner, raw]
			return ""
		var i := 0
		while i < raw.length():
			if raw.substr(i, 1) == "%":
				if i + 2 >= raw.length() or not raw.substr(i + 1, 2).is_valid_hex_number(false):
					_failure = "Invalid glTF URI escape in %s: %s" % [owner, raw]
					return ""
				i += 3
			else:
				i += 1
		name = raw.uri_decode()
		if name.begins_with("/") or name.contains("\\") or name.contains(":") or name.contains("?") or name.contains("#"):
			_failure = "Unsafe decoded glTF URI in %s: %s" % [owner, raw]
			return ""
	else:
		if raw.contains('"') or raw.contains("'"):
			_failure = "Quoted model dependencies are unsupported in %s: %s" % [owner, raw]
			return ""
		name = raw.replace("\\", "/")
	if material and name.get_extension().to_lower() != "mtl":
		_failure = "Unsupported OBJ material library (expected .mtl) in %s: %s" % [owner, raw]
		return ""
	if not material and name.get_extension().to_lower() in ["tscn", "tres", "gd", "gdshader", "gdshaderinc", "gltf", "glb", "obj", "mtl"]:
		_failure = "Model sidecar has an unsupported resource format in %s: %s" % [owner, raw]
		return ""
	var dep := _add_dependency(name, owner)
	if not _failure.is_empty():
		return ""
	return _relative(_paths[owner], _paths[dep])


func _scan_glb(path: String, bytes: PackedByteArray) -> PackedByteArray:
	if bytes.size() < 20 or bytes.decode_u32(0) != 0x46546c67 or bytes.decode_u32(4) != 2 or bytes.decode_u32(8) != bytes.size():
		_failure = "Invalid or unsupported GLB header: " + path
		return bytes
	var offset := 12
	var first := true
	var json_bytes := PackedByteArray()
	while offset < bytes.size():
		if bytes.size() - offset < 8:
			_failure = "Truncated GLB chunk header: " + path
			return bytes
		var length := bytes.decode_u32(offset)
		var kind := bytes.decode_u32(offset + 4)
		offset += 8
		if length % 4 != 0 or length > bytes.size() - offset:
			_failure = "Invalid GLB chunk length: " + path
			return bytes
		if first:
			if kind != 0x4e4f534a:
				_failure = "GLB does not begin with a JSON chunk: " + path
				return bytes
			json_bytes = bytes.slice(offset, offset + length)
		elif kind == 0x4e4f534a:
			_failure = "GLB contains multiple JSON chunks: " + path
			return bytes
		first = false
		offset += length
	var text := json_bytes.get_string_from_utf8()
	if text.to_utf8_buffer() != json_bytes:
		_failure = "Invalid UTF-8 GLB JSON: " + path
		return bytes
	var json_text := _scan_gltf(path, text)
	if not _failure.is_empty():
		return bytes
	var encoded := json_text.to_utf8_buffer()
	while encoded.size() % 4 != 0:
		encoded.append(0x20)
	var output := bytes.slice(0, 20)
	output.encode_u32(12, encoded.size())
	output.append_array(encoded)
	output.append_array(bytes.slice(20 + json_bytes.size()))
	output.encode_u32(8, output.size())
	return output


func _scan_gltf(path: String, text: String) -> String:
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		_failure = "Invalid glTF JSON: " + path
		return text
	for section in ["buffers", "images"]:
		var entries: Variant = parsed.get(section, [])
		if not entries is Array:
			_failure = "Invalid glTF %s in %s" % [section, path]
			return text
		for entry in entries:
			if not entry is Dictionary:
				_failure = "Invalid glTF %s entry in %s" % [section, path]
				return text
	_scan_gltf_uris(path, parsed)
	return JSON.stringify(parsed) if _failure.is_empty() else text


func _scan_gltf_uris(path: String, value: Variant) -> void:
	if not _failure.is_empty():
		return
	if value is Dictionary:
		for key in value:
			var item: Variant = value[key]
			if key == "uri":
				if not item is String:
					_failure = "Invalid glTF URI in " + path
					return
				if item.begins_with("data:"):
					if not item.contains(","):
						_failure = "Invalid embedded glTF data URI in " + path
						return
				else:
					var relative := _add_model_sidecar(item, path, true)
					if _failure.is_empty():
						value[key] = relative.uri_encode()
			else:
				_scan_gltf_uris(path, item)
			if not _failure.is_empty():
				return
	elif value is Array:
		for item in value:
			_scan_gltf_uris(path, item)
			if not _failure.is_empty():
				return


func _scan_obj(path: String, text: String) -> String:
	var lines := text.split("\n")
	for index in lines.size():
		var raw_line := lines[index]
		var line := raw_line.strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		if line.ends_with("\\"):
			_failure = "OBJ line continuations are unsupported: " + path
			return text
		var parts := line.split(" ", false, 1)
		var directive := parts[0].to_lower()
		if directive == "mtllib":
			if parts.size() != 2:
				_failure = "Missing OBJ material library in " + path
				return text
			var relative := _add_model_sidecar(parts[1].strip_edges(), path, false, true)
			if not _failure.is_empty():
				return text
			lines[index] = "mtllib " + relative
		elif directive in ["call", "csh", "maplib", "shadow_obj", "trace_obj"]:
			_failure = "Unsupported OBJ external directive in %s: %s" % [path, directive]
			return text
		elif line.contains("\t") and line.get_slice("\t", 0).to_lower() in ["mtllib", "call", "csh", "maplib", "shadow_obj", "trace_obj"]:
			_failure = "Unsupported OBJ directive syntax in " + path
			return text
	return "\n".join(lines)


func _scan_mtl(path: String, text: String) -> String:
	var lines := text.split("\n")
	for index in lines.size():
		var raw_line := lines[index]
		var line := raw_line.strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		if line.ends_with("\\"):
			_failure = "MTL line continuations are unsupported: " + path
			return text
		var normalized := line.replace("\t", " ")
		var parts := normalized.split(" ", false, 1)
		var directive := parts[0].to_lower()
		var value := parts[1].strip_edges() if parts.size() > 1 else ""
		if directive.begins_with("map_") or directive in ["bump", "disp", "decal", "refl", "norm"]:
			if line.contains("\t"):
				_failure = "Unsupported tab in MTL texture directive in %s: %s" % [path, line]
				return text
			var option := ""
			if value.begins_with("-bm ") and directive in ["bump", "map_bump"]:
				var bump_parts := value.split(" ", false, 2)
				if bump_parts.size() != 3 or not bump_parts[1].is_valid_float():
					_failure = "Invalid MTL bump option in %s: %s" % [path, line]
					return text
				option = "-bm " + bump_parts[1] + " "
				value = bump_parts[2].strip_edges()
			if value.is_empty() or value.begins_with("-"):
				_failure = "Unsupported MTL texture options in %s: %s" % [path, line]
				return text
			var relative := _add_model_sidecar(value, path, false)
			if not _failure.is_empty():
				return text
			lines[index] = directive + " " + option + relative
		elif directive in ["ka", "kd", "ks", "ke", "tf"]:
			if value.to_lower().begins_with("spectral"):
				_failure = "Unsupported MTL spectral dependency in %s: %s" % [path, line]
				return text
		elif directive not in ["newmtl", "illum", "ns", "ni", "d", "tr", "sharpness", "pm", "pr", "ps", "pc", "pcr", "aniso", "anisor"]:
			_failure = "Unsupported MTL directive in %s: %s" % [path, directive]
			return text
	return "\n".join(lines)


func _resolve(raw: String, base: String) -> String:
	if raw.is_empty() or raw.contains("\\") or raw.contains("?") or raw.contains("#"):
		_failure = "Unsafe dependency path: " + raw
		return ""
	var parts: Array[String] = []
	if raw.begins_with("res://"):
		raw = raw.trim_prefix("res://")
	elif raw.contains("://") or raw.begins_with("/") or raw.contains(":"):
		_failure = "Unsupported dependency path: " + raw
		return ""
	else:
		parts.assign(base.trim_prefix("res://").split("/", false))
	for component in raw.split("/", true):
		if component == "..":
			if parts.is_empty():
				_failure = "Dependency escapes project: " + raw
				return ""
			parts.pop_back()
		elif component == ".":
			continue
		elif not _safe_component(component):
			_failure = "Unsafe dependency path: " + raw
			return ""
		else:
			parts.append(component)
	if parts.is_empty():
		_failure = "Dependency is not a file: " + raw
		return ""
	return "res://" + "/".join(parts)


func _safe_component(part: String) -> bool:
	if part.is_empty() or part == "." or part == ".." or part.ends_with(".") or part.ends_with(" "):
		return false
	for c in part:
		if c.unicode_at(0) < 32 or c in ["<", ">", ":", "\"", "|", "?", "*", "/", "\\"]:
			return false
	var stem := part.get_slice(".", 0).to_upper()
	if stem in ["CON", "PRN", "AUX", "NUL"] or (stem.length() == 4 and (stem.begins_with("COM") or stem.begins_with("LPT")) and stem.substr(3, 1) in ["1", "2", "3", "4", "5", "6", "7", "8", "9"]):
		return false
	return true


func _check_absolute(path: String) -> bool:
	var current := path.simplify_path()
	while true:
		var parent := current.get_base_dir()
		if parent == current or parent.is_empty():
			return DirAccess.dir_exists_absolute(current)
		var dir := DirAccess.open(parent)
		if dir == null or dir.is_link(current.get_file()):
			return false
		current = parent
	return false


func _exists(path: String) -> bool:
	var parent := DirAccess.open(path.get_base_dir())
	return FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path) or (parent != null and parent.is_link(path.get_file()))


func _relative(from_file: String, target_file: String) -> String:
	var from := from_file.get_base_dir().split("/", false)
	var to := target_file.split("/", false)
	var common := 0
	while common < from.size() and common < to.size() and from[common] == to[common]:
		common += 1
	var result: Array[String] = []
	for i in range(common, from.size()):
		result.append("..")
	for i in range(common, to.size()):
		result.append(to[i])
	return "/".join(result)


func _regex(pattern: String) -> RegEx:
	var regex := RegEx.new()
	regex.compile(pattern)
	return regex


func _resource_text(path: String, text: String) -> String:
	var declarations := _regex(r'(?ms)^[ \t]*\[(gd_scene|gd_resource|ext_resource)\b((?:"(?:\\.|[^"\\])*"|[^\]"])*)\]')
	var attribute := _regex(r'(?:^|\s)path\s*=\s*"((?:\\.|[^"\\])*)"')
	var uid := _regex(r'\s+uid\s*=\s*"[^"]*"')
	var replacements: Array[Dictionary] = []
	var external_count := 0
	for declaration in declarations.search_all(text):
		var tag := declaration.get_string(1)
		var attributes := declaration.get_string(2)
		if tag == "ext_resource":
			external_count += 1
			var match_path := attribute.search(attributes)
			if match_path == null:
				_failure = "External resource has no path in " + path
				return text
			var raw: Variant = JSON.parse_string('"' + match_path.get_string(1) + '"')
			if not raw is String:
				_failure = "Invalid external resource path in " + path
				return text
			var dep := _add_dependency(raw, path)
			if not _failure.is_empty():
				return text
			var new_path := _relative(_paths[path], _paths[dep])
			attributes = attributes.substr(0, match_path.get_start(1)) + new_path + attributes.substr(match_path.get_end(1))
		attributes = uid.sub(attributes, "", true)
		replacements.append({"start": declaration.get_start(), "end": declaration.get_end(), "text": "[" + tag + attributes + "]"})
	if external_count != _regex(r'(?m)^[ \t]*\[ext_resource\b').search_all(text).size():
		_failure = "Malformed external resource declaration in " + path
		return text
	if _regex(r'(?m)^[ \t]*\[sub_resource[^\]]*\btype\s*=\s*"GDScript"').search(text) != null:
		_failure = "Embedded scripts cannot be bundled safely: " + path
		return text
	if text.contains("#include") and _regex(r'(?m)^[ \t]*\[(?:sub_resource|gd_resource)[^\]]*\btype\s*=\s*"Shader"').search(text) != null:
		_failure = "Embedded shaders with includes cannot be bundled safely: " + path
		return text
	text = _replace(text, replacements)
	# String-valued properties can be used as paths by scripts, but need importer remapping.
	var literals := _regex(r'"((?:\\.|[^"\\])*)"')
	for literal in literals.search_all(text):
		var value: Variant = JSON.parse_string('"' + literal.get_string(1) + '"')
		if value is String and value.begins_with("uid://"):
			_failure = "UID-only reference cannot be safely bundled in " + path
			return text
		if value is String and value.begins_with("res://"):
			if value.ends_with("/"):
				_warn("Dynamic project path in %s: %s" % [path, value])
			else:
				_add_dependency(value, path)
	return text


func _replace(text: String, replacements: Array[Dictionary]) -> String:
	replacements.reverse()
	for item in replacements:
		text = text.substr(0, item.start) + item.text + text.substr(item.end)
	return text


func _warn(message: String) -> void:
	if not _warnings.has(message):
		_warnings.append(message)


func _script_text(path: String, text: String) -> String:
	var tokens: Dictionary = {}
	var masked := ""
	var i := 0
	while i < text.length():
		var ch := text.substr(i, 1)
		if ch == "#":
			var end := text.find("\n", i)
			if end < 0:
				end = text.length()
			masked += " ".repeat(end - i)
			i = end
		elif ch == '"' or ch == "'":
			var start := i
			var triple := text.substr(i, 3) == ch.repeat(3)
			var delimiter := ch.repeat(3 if triple else 1)
			i += delimiter.length()
			var value := ""
			var closed := false
			while i < text.length():
				if text.substr(i, delimiter.length()) == delimiter:
					i += delimiter.length()
					closed = true
					break
				if text.substr(i, 1) == "\\":
					if i + 1 >= text.length():
						break
					var escaped := text.substr(i + 1, 1)
					if escaped == "\\" or escaped == ch:
						value += escaped
					else:
						value += "\\" + escaped
					i += 2
				else:
					value += text.substr(i, 1)
					i += 1
			if not closed:
				_failure = "Unterminated script string in " + path
				return text
			tokens[start] = {"end": i, "value": value, "quote": ch, "triple": triple}
			masked += ch + " ".repeat(i - start - 1)
		else:
			masked += ch
			i += 1
	var calls := _regex(r'\b(?:load|preload|load_threaded_request)\s*\(\s*')
	var call_tokens := {}
	var replacements: Array[Dictionary] = []
	for call in calls.search_all(masked):
		var pos := call.get_end()
		if not tokens.has(pos):
			_warn("Dynamic resource loading in " + path + " cannot be bundled automatically.")
			continue
		call_tokens[pos] = true
		var token: Dictionary = tokens[pos]
		var value: String = token.value
		if _dynamic_suffix(masked, token.end):
			_warn("Constructed resource path in " + path + " cannot be bundled automatically.")
			continue
		if value.begins_with("uid://"):
			_failure = "UID-only script dependency cannot be safely bundled in " + path
			return text
		if value.is_empty() or value.ends_with("/"):
			_warn("Dynamic resource loading in " + path + " cannot be bundled automatically.")
			continue
		var is_preload := call.get_string().strip_edges().begins_with("preload")
		var resolved_value := value
		if not is_preload and not value.contains("://"):
			resolved_value = "res://" + value
		var dep := _add_dependency(resolved_value, path)
		if not _failure.is_empty():
			return text
		if not value.begins_with("res://"):
			var replacement: String
			if is_preload:
				replacement = _relative(_paths[path], _paths[dep])
			else:
				replacement = dep
			replacements.append({"start": pos, "end": token.end, "text": JSON.stringify(replacement)})
	for pos in tokens:
		if call_tokens.has(pos):
			continue
		var token: Dictionary = tokens[pos]
		var value: String = token.value
		if value.begins_with("uid://"):
			_failure = "UID-only script reference cannot be safely bundled in " + path
			return text
		if value.begins_with("res://"):
			if value.ends_with("/") or value == "res://" or _dynamic_suffix(masked, token.end):
				_warn("Dynamic project path in %s: %s" % [path, value])
			else:
				_add_dependency(value, path)
	var file_calls := _regex(r'\b(?:ResourceLoader\.(?:exists|load_threaded_get)|FileAccess\.(?:open|file_exists)|DirAccess\.(?:open|dir_exists_absolute))\s*\(\s*')
	for call in file_calls.search_all(masked):
		var pos := call.get_end()
		if not tokens.has(pos) or _dynamic_suffix(masked, tokens[pos].end):
			_warn("Dynamic file or resource access in " + path + " cannot be bundled automatically.")
	return _replace(text, replacements)


func _dynamic_suffix(masked: String, end: int) -> bool:
	var rest := masked.substr(end).strip_edges(true, false)
	return rest.begins_with("+") or rest.begins_with("%") or rest.begins_with(".")


func _shader_text(path: String, text: String) -> String:
	var masked := ""
	var i := 0
	var block := false
	var quoted := false
	while i < text.length():
		var pair := text.substr(i, 2)
		var ch := text.substr(i, 1)
		if block:
			if pair == "*/":
				masked += "  "
				i += 2
				block = false
			else:
				masked += "\n" if ch == "\n" else " "
				i += 1
		elif not quoted and pair == "/*":
			masked += "  "
			i += 2
			block = true
		elif not quoted and pair == "//":
			var end := text.find("\n", i)
			if end < 0:
				end = text.length()
			masked += " ".repeat(end - i)
			i = end
		else:
			masked += ch
			if ch == '"':
				quoted = not quoted
			i += 1
	if block:
		_failure = "Unterminated shader comment in " + path
		return text
	var include := _regex(r'(?m)^[ \t]*#include[ \t]+"([^"]+)"')
	var replacements: Array[Dictionary] = []
	for item in include.search_all(masked):
		var dep := _add_dependency(item.get_string(1), path)
		if not _failure.is_empty():
			return text
		replacements.append({"start": item.get_start(1), "end": item.get_end(1), "text": _relative(_paths[path], _paths[dep])})
	if replacements.size() != _regex(r'(?m)^[ \t]*#include\b').search_all(masked).size():
		_failure = "Unsupported shader include in " + path
	if masked.contains("uid://"):
		_failure = "UID-only shader reference cannot be safely bundled in " + path
	return _replace(text, replacements)


func _write(staging: String, relative: String, bytes: PackedByteArray) -> bool:
	var target := staging.path_join(relative)
	var directory := staging
	var parts := relative.get_base_dir().split("/", false)
	for part in parts:
		if part == ".":
			continue
		directory = directory.path_join(part)
		if not DirAccess.dir_exists_absolute(directory):
			var error := DirAccess.make_dir_absolute(directory)
			if error != OK:
				_failure = "Could not create bundle directory %s: %s" % [directory, error_string(error)]
				return false
			_created_dirs.append(directory)
	if _exists(target):
		_failure = "Bundle staging collision: " + target
		return false
	var file := FileAccess.open(target, FileAccess.WRITE)
	if file == null:
		_failure = "Could not create bundle file %s: %s" % [target, error_string(FileAccess.get_open_error())]
		return false
	_created_files.append(target)
	file.store_buffer(bytes)
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK:
		_failure = "Could not write bundle file %s: %s" % [target, error_string(error)]
		return false
	return true


func _abort() -> Dictionary:
	_created_files.reverse()
	_created_dirs.reverse()
	for path in _created_files:
		var error := DirAccess.remove_absolute(path)
		if error != OK:
			_failure += "\nCould not remove created file %s: %s" % [path, error_string(error)]
	for path in _created_dirs:
		var error := DirAccess.remove_absolute(path)
		if error != OK:
			_failure += "\nCould not remove created directory %s: %s" % [path, error_string(error)]
	return {"error": _failure}
