@tool
extends RefCounted

const TypeCodec = preload("../core/type_codec.gd")
const SceneHandler = preload("scene_handler.gd")


static func handle_animation(payload: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"status": 409, "data": {"ok": false, "error": "No scene is currently open"}}
	var node_path := String(payload.get("node_path", "")).strip_edges()
	var node := SceneHandler.find_node(root, node_path)
	if not (node is AnimationPlayer):
		return {"status": 404, "data": {"ok": false, "error": "AnimationPlayer not found at: %s" % node_path}}

	var player := node as AnimationPlayer
	var action := String(payload.get("action", "list")).strip_edges().to_lower()
	var anim_name := String(payload.get("animation_name", "")).strip_edges()

	match action:
		"list":
			var anims: Array[Dictionary] = []
			for name_str in player.get_animation_list():
				var a := player.get_animation(name_str)
				if a != null:
					anims.append({
						"name": name_str,
						"length": a.length,
						"loop_mode": a.loop_mode,
						"step": a.step,
						"track_count": a.get_track_count(),
					})
			return {
				"status": 200,
				"data": {
					"ok": true,
					"current_animation": String(player.current_animation),
					"autoplay": String(player.autoplay),
					"animations": anims,
				},
			}
		"inspect":
			if anim_name.is_empty() or not player.has_animation(anim_name):
				return {"status": 404, "data": {"ok": false, "error": "Animation not found: %s" % anim_name}}
			var a := player.get_animation(anim_name)
			var tracks: Array[Dictionary] = []
			for t_idx in range(a.get_track_count()):
				var keys: Array[Dictionary] = []
				for k_idx in range(a.track_get_key_count(t_idx)):
					keys.append({
						"index": k_idx,
						"time": a.track_get_key_time(t_idx, k_idx),
						"value": TypeCodec.json_safe(a.track_get_key_value(t_idx, k_idx)),
						"transition": a.track_get_key_transition(t_idx, k_idx),
					})
				tracks.append({
					"index": t_idx,
					"type": a.track_get_type(t_idx),
					"path": String(a.track_get_path(t_idx)),
					"enabled": a.track_is_enabled(t_idx),
					"interpolation": a.track_get_interpolation_type(t_idx),
					"keys": keys,
				})
			return {
				"status": 200,
				"data": {
					"ok": true,
					"name": anim_name,
					"length": a.length,
					"loop_mode": a.loop_mode,
					"step": a.step,
					"tracks": tracks,
				},
			}
		"create":
			if anim_name.is_empty():
				return {"status": 400, "data": {"ok": false, "error": "Missing 'animation_name'"}}
			var lib_name := String(payload.get("library", ""))
			var lib: AnimationLibrary = null
			if player.has_animation_library(lib_name):
				lib = player.get_animation_library(lib_name)
			else:
				lib = AnimationLibrary.new()
				player.add_animation_library(lib_name, lib)
			var anim := Animation.new()
			anim.length = float(payload.get("length", 1.0))
			anim.step = float(payload.get("step", 0.0333333))
			anim.loop_mode = _parse_loop_mode(payload.get("loop_mode", "none"))
			var err := lib.add_animation(anim_name, anim)
			if err != OK:
				return {"status": 500, "data": {"ok": false, "error": "add_animation failed (err %d)" % err}}
			EditorInterface.mark_scene_as_unsaved()
			return {"status": 200, "data": {"ok": true, "created": anim_name, "length": anim.length}}
		"add_track":
			if anim_name.is_empty() or not player.has_animation(anim_name):
				return {"status": 404, "data": {"ok": false, "error": "Animation not found: %s" % anim_name}}
			var a := player.get_animation(anim_name)
			var ttype := _parse_track_type(String(payload.get("track_type", "value")))
			var tpath := String(payload.get("track_path", "")).strip_edges()
			if tpath.is_empty():
				return {"status": 400, "data": {"ok": false, "error": "Missing 'track_path' (e.g. 'Sprite2D:position')"}}
			var t_idx := a.add_track(ttype)
			a.track_set_path(t_idx, NodePath(tpath))
			if payload.has("keys") and payload["keys"] is Array:
				for k in (payload["keys"] as Array):
					if k is Dictionary:
						_insert_key_into_track(a, t_idx, ttype, k as Dictionary)
			EditorInterface.mark_scene_as_unsaved()
			return {"status": 200, "data": {"ok": true, "animation": anim_name, "track_index": t_idx, "track_path": tpath}}
		"insert_key":
			if anim_name.is_empty() or not player.has_animation(anim_name):
				return {"status": 404, "data": {"ok": false, "error": "Animation not found: %s" % anim_name}}
			var a := player.get_animation(anim_name)
			var t_idx := int(payload.get("track_index", 0))
			if t_idx < 0 or t_idx >= a.get_track_count():
				return {"status": 400, "data": {"ok": false, "error": "Invalid track_index: %d" % t_idx}}
			var k_idx := _insert_key_into_track(a, t_idx, a.track_get_type(t_idx), payload)
			EditorInterface.mark_scene_as_unsaved()
			return {"status": 200, "data": {"ok": true, "track_index": t_idx, "key_index": k_idx}}
		"preview":
			var sub := String(payload.get("mode", "seek")).strip_edges().to_lower()
			if not anim_name.is_empty() and player.has_animation(anim_name):
				player.assigned_animation = anim_name
			match sub:
				"play":
					player.play(anim_name if not anim_name.is_empty() else player.assigned_animation)
				"pause":
					player.pause()
				"stop":
					player.stop()
				"seek":
					player.seek(float(payload.get("time", 0.0)), true)
			return {"status": 200, "data": {"ok": true, "mode": sub, "position": player.current_animation_position}}

	return {"status": 400, "data": {"ok": false, "error": "Unknown animation action: %s" % action}}


static func _parse_loop_mode(val: Variant) -> int:
	if val is int or val is float:
		return int(val)
	match String(val).to_lower():
		"linear", "loop":
			return Animation.LOOP_LINEAR
		"pingpong", "ping_pong":
			return Animation.LOOP_PINGPONG
		_:
			return Animation.LOOP_NONE


static func _parse_track_type(s: String) -> int:
	match s.to_lower():
		"position_3d": return Animation.TYPE_POSITION_3D
		"rotation_3d": return Animation.TYPE_ROTATION_3D
		"scale_3d": return Animation.TYPE_SCALE_3D
		"blend_shape": return Animation.TYPE_BLEND_SHAPE
		"method": return Animation.TYPE_METHOD
		"bezier": return Animation.TYPE_BEZIER
		"audio": return Animation.TYPE_AUDIO
		"animation": return Animation.TYPE_ANIMATION
		_: return Animation.TYPE_VALUE


static func _insert_key_into_track(a: Animation, t_idx: int, ttype: int, d: Dictionary) -> int:
	var t := float(d.get("time", 0.0))
	var v: Variant = d.get("value", null)
	match ttype:
		Animation.TYPE_POSITION_3D:
			return a.position_track_insert_key(t_idx, t, TypeCodec.coerce_value(v, TYPE_VECTOR3))
		Animation.TYPE_ROTATION_3D:
			return a.rotation_track_insert_key(t_idx, t, TypeCodec.coerce_value(v, TYPE_QUATERNION))
		Animation.TYPE_SCALE_3D:
			return a.scale_track_insert_key(t_idx, t, TypeCodec.coerce_value(v, TYPE_VECTOR3))
		Animation.TYPE_BLEND_SHAPE:
			return a.blend_shape_track_insert_key(t_idx, t, float(v))
		_:
			var coerced: Variant = v
			if d.has("value_type"):
				coerced = TypeCodec.coerce_value(v, _string_to_type(String(d["value_type"])))
			return a.track_insert_key(t_idx, t, coerced, float(d.get("transition", 1.0)))


static func _string_to_type(s: String) -> int:
	match s.to_lower():
		"vector2": return TYPE_VECTOR2
		"vector3": return TYPE_VECTOR3
		"color": return TYPE_COLOR
		"quaternion": return TYPE_QUATERNION
		"float": return TYPE_FLOAT
		"int": return TYPE_INT
		"bool": return TYPE_BOOL
		_: return TYPE_NIL
