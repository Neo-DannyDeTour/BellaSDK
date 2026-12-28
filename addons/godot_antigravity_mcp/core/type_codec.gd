@tool
extends RefCounted

## Complete Godot 4 Variant <-> JSON codec with smart string parsing,
## inline SubResource instantiation, and safe deep serialization.


static func has_property(obj: Object, prop_name: String) -> bool:
	for p in obj.get_property_list():
		if String(p.get("name", "")) == prop_name:
			return true
	return false


static func get_property_type(obj: Object, prop_name: String) -> int:
	for p in obj.get_property_list():
		if String(p.get("name", "")) == prop_name:
			return int(p.get("type", TYPE_NIL))
	return TYPE_NIL


static func apply_properties_direct(obj: Object, props: Dictionary) -> Array[String]:
	var warnings: Array[String] = []
	for key_var in props.keys():
		var prop_name := String(key_var)
		var raw_val: Variant = props[key_var]
		if not has_property(obj, prop_name):
			warnings.append("Property '%s' not found on %s" % [prop_name, obj.get_class()])
			continue
		var target_type := get_property_type(obj, prop_name)
		obj.set(prop_name, coerce_value(raw_val, target_type))
	return warnings


static func instantiate_resource_from_dict(d: Dictionary) -> Variant:
	var res_type := String(d.get("_resource_type", d.get("type", ""))).strip_edges()
	if res_type.is_empty():
		var res_path := String(d.get("_resource_path", d.get("path", ""))).strip_edges()
		if res_path.begins_with("res://") and ResourceLoader.exists(res_path):
			return ResourceLoader.load(res_path)
		return null
	if not ClassDB.class_exists(res_type) or not ClassDB.can_instantiate(res_type):
		return null
	var res: Variant = ClassDB.instantiate(res_type)
	if not (res is Object):
		return null
	var sub_props: Dictionary = {}
	if d.has("properties") and d["properties"] is Dictionary:
		sub_props = d["properties"]
	else:
		for k in d.keys():
			var ks := String(k)
			if ks != "_resource_type" and ks != "type" and ks != "properties":
				sub_props[ks] = d[k]
	apply_properties_direct(res as Object, sub_props)
	return res


static func coerce_value(val: Variant, target_type: int) -> Variant:
	if val == null:
		return null

	if val is String:
		var s := String(val).strip_edges()
		if target_type == TYPE_OBJECT:
			if s.is_empty():
				return null
			if s.begins_with("res://") or s.begins_with("uid://"):
				return ResourceLoader.load(s)
		if target_type == TYPE_NODE_PATH:
			return NodePath(s)
		if target_type == TYPE_STRING_NAME:
			return StringName(s)
		if target_type == TYPE_COLOR:
			return Color.from_string(s, Color.WHITE)
		# Smart GDScript literal string parsing (e.g. "Vector3(1, 2, 3)", "Color(1,0,0,1)")
		if target_type in [TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_VECTOR3, TYPE_VECTOR3I, TYPE_VECTOR4, TYPE_VECTOR4I, TYPE_RECT2, TYPE_RECT2I, TYPE_QUATERNION]:
			var parsed_str := _parse_tuple_string(s, target_type)
			if parsed_str != null:
				return parsed_str
		if target_type == TYPE_INT and s.is_valid_int():
			return int(s)
		if target_type == TYPE_FLOAT and s.is_valid_float():
			return float(s)
		if target_type == TYPE_BOOL:
			return s.to_lower() in ["true", "1", "yes"]

	if val is Dictionary:
		var d := val as Dictionary
		if target_type == TYPE_OBJECT or d.has("_resource_type") or d.has("_resource_path"):
			var res: Variant = instantiate_resource_from_dict(d)
			if res != null:
				return res
		match target_type:
			TYPE_VECTOR2:
				return Vector2(float(d.get("x", 0.0)), float(d.get("y", 0.0)))
			TYPE_VECTOR2I:
				return Vector2i(int(d.get("x", 0)), int(d.get("y", 0)))
			TYPE_VECTOR3:
				return Vector3(float(d.get("x", 0.0)), float(d.get("y", 0.0)), float(d.get("z", 0.0)))
			TYPE_VECTOR3I:
				return Vector3i(int(d.get("x", 0)), int(d.get("y", 0)), int(d.get("z", 0)))
			TYPE_VECTOR4:
				return Vector4(float(d.get("x", 0.0)), float(d.get("y", 0.0)), float(d.get("z", 0.0)), float(d.get("w", 0.0)))
			TYPE_VECTOR4I:
				return Vector4i(int(d.get("x", 0)), int(d.get("y", 0)), int(d.get("z", 0)), int(d.get("w", 0)))
			TYPE_RECT2:
				return Rect2(float(d.get("x", 0.0)), float(d.get("y", 0.0)), float(d.get("w", d.get("width", 0.0))), float(d.get("h", d.get("height", 0.0))))
			TYPE_RECT2I:
				return Rect2i(int(d.get("x", 0)), int(d.get("y", 0)), int(d.get("w", d.get("width", 0))), int(d.get("h", d.get("height", 0))))
			TYPE_COLOR:
				if d.has("hex"):
					return Color.from_string(String(d["hex"]), Color.WHITE)
				return Color(float(d.get("r", 1.0)), float(d.get("g", 1.0)), float(d.get("b", 1.0)), float(d.get("a", 1.0)))
			TYPE_QUATERNION:
				return Quaternion(float(d.get("x", 0.0)), float(d.get("y", 0.0)), float(d.get("z", 0.0)), float(d.get("w", 1.0)))
			TYPE_PLANE:
				var norm := Vector3(float(d.get("x", 0.0)), float(d.get("y", 1.0)), float(d.get("z", 0.0)))
				if d.has("normal") and d["normal"] is Dictionary:
					norm = coerce_value(d["normal"], TYPE_VECTOR3)
				return Plane(norm, float(d.get("d", 0.0)))
			TYPE_AABB:
				var pos: Vector3 = coerce_value(d.get("position", {}), TYPE_VECTOR3)
				var sz: Vector3 = coerce_value(d.get("size", {}), TYPE_VECTOR3)
				return AABB(pos, sz)
			TYPE_BASIS:
				if d.has("euler"):
					return Basis.from_euler(coerce_value(d["euler"], TYPE_VECTOR3))
				if d.has("x") and d.has("y") and d.has("z"):
					return Basis(
						coerce_value(d["x"], TYPE_VECTOR3),
						coerce_value(d["y"], TYPE_VECTOR3),
						coerce_value(d["z"], TYPE_VECTOR3)
					)
			TYPE_TRANSFORM2D:
				var rot := float(d.get("rotation", 0.0))
				var orig: Vector2 = coerce_value(d.get("origin", {"x": 0.0, "y": 0.0}), TYPE_VECTOR2)
				return Transform2D(rot, orig)
			TYPE_TRANSFORM3D:
				var b: Basis = Basis.IDENTITY
				if d.has("basis"):
					b = coerce_value(d["basis"], TYPE_BASIS)
				elif d.has("euler"):
					b = Basis.from_euler(coerce_value(d["euler"], TYPE_VECTOR3))
				var orig3: Vector3 = coerce_value(d.get("origin", {"x": 0.0, "y": 0.0, "z": 0.0}), TYPE_VECTOR3)
				return Transform3D(b, orig3)

	if val is Array:
		var arr := val as Array
		match target_type:
			TYPE_VECTOR2:
				if arr.size() >= 2:
					return Vector2(float(arr[0]), float(arr[1]))
			TYPE_VECTOR2I:
				if arr.size() >= 2:
					return Vector2i(int(arr[0]), int(arr[1]))
			TYPE_VECTOR3:
				if arr.size() >= 3:
					return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
			TYPE_VECTOR3I:
				if arr.size() >= 3:
					return Vector3i(int(arr[0]), int(arr[1]), int(arr[2]))
			TYPE_VECTOR4:
				if arr.size() >= 4:
					return Vector4(float(arr[0]), float(arr[1]), float(arr[2]), float(arr[3]))
			TYPE_VECTOR4I:
				if arr.size() >= 4:
					return Vector4i(int(arr[0]), int(arr[1]), int(arr[2]), int(arr[3]))
			TYPE_QUATERNION:
				if arr.size() >= 4:
					return Quaternion(float(arr[0]), float(arr[1]), float(arr[2]), float(arr[3]))
			TYPE_COLOR:
				if arr.size() >= 3:
					return Color(float(arr[0]), float(arr[1]), float(arr[2]), float(arr[3]) if arr.size() >= 4 else 1.0)
			TYPE_PACKED_STRING_ARRAY:
				var psa := PackedStringArray()
				for item in arr:
					psa.append(String(item))
				return psa
			TYPE_PACKED_INT32_ARRAY:
				var pia := PackedInt32Array()
				for item in arr:
					pia.append(int(item))
				return pia
			TYPE_PACKED_FLOAT32_ARRAY:
				var pfa := PackedFloat32Array()
				for item in arr:
					pfa.append(float(item))
				return pfa
			TYPE_PACKED_VECTOR2_ARRAY:
				var pv2 := PackedVector2Array()
				for item in arr:
					pv2.append(coerce_value(item, TYPE_VECTOR2))
				return pv2
			TYPE_PACKED_VECTOR3_ARRAY:
				var pv3 := PackedVector3Array()
				for item in arr:
					pv3.append(coerce_value(item, TYPE_VECTOR3))
				return pv3
			TYPE_PACKED_COLOR_ARRAY:
				var pca := PackedColorArray()
				for item in arr:
					pca.append(coerce_value(item, TYPE_COLOR))
				return pca

	if target_type == TYPE_INT and (val is float or val is int):
		return int(val)
	if target_type == TYPE_FLOAT and (val is float or val is int):
		return float(val)
	if target_type == TYPE_BOOL:
		return bool(val)
	return val


static func _parse_tuple_string(s: String, target_type: int) -> Variant:
	var open_idx := s.find("(")
	var close_idx := s.rfind(")")
	if open_idx == -1 or close_idx <= open_idx:
		return null
	var inner := s.substr(open_idx + 1, close_idx - open_idx - 1)
	var parts := inner.split(",", false)
	var nums: Array[float] = []
	for p in parts:
		var ps := p.strip_edges()
		if ps.is_valid_float():
			nums.append(float(ps))
	match target_type:
		TYPE_VECTOR2:
			if nums.size() >= 2:
				return Vector2(nums[0], nums[1])
		TYPE_VECTOR2I:
			if nums.size() >= 2:
				return Vector2i(int(nums[0]), int(nums[1]))
		TYPE_VECTOR3:
			if nums.size() >= 3:
				return Vector3(nums[0], nums[1], nums[2])
		TYPE_VECTOR3I:
			if nums.size() >= 3:
				return Vector3i(int(nums[0]), int(nums[1]), int(nums[2]))
		TYPE_VECTOR4:
			if nums.size() >= 4:
				return Vector4(nums[0], nums[1], nums[2], nums[3])
		TYPE_VECTOR4I:
			if nums.size() >= 4:
				return Vector4i(int(nums[0]), int(nums[1]), int(nums[2]), int(nums[3]))
		TYPE_RECT2:
			if nums.size() >= 4:
				return Rect2(nums[0], nums[1], nums[2], nums[3])
		TYPE_RECT2I:
			if nums.size() >= 4:
				return Rect2i(int(nums[0]), int(nums[1]), int(nums[2]), int(nums[3]))
		TYPE_QUATERNION:
			if nums.size() >= 4:
				return Quaternion(nums[0], nums[1], nums[2], nums[3])
	return null


static func json_safe(val: Variant, depth: int = 0) -> Variant:
	if depth > 8:
		return str(val)
	match typeof(val):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING:
			return val
		TYPE_VECTOR2:
			var v2 := val as Vector2
			return {"x": v2.x, "y": v2.y}
		TYPE_VECTOR2I:
			var v2i := val as Vector2i
			return {"x": v2i.x, "y": v2i.y}
		TYPE_VECTOR3:
			var v3 := val as Vector3
			return {"x": v3.x, "y": v3.y, "z": v3.z}
		TYPE_VECTOR3I:
			var v3i := val as Vector3i
			return {"x": v3i.x, "y": v3i.y, "z": v3i.z}
		TYPE_VECTOR4:
			var v4 := val as Vector4
			return {"x": v4.x, "y": v4.y, "z": v4.z, "w": v4.w}
		TYPE_VECTOR4I:
			var v4i := val as Vector4i
			return {"x": v4i.x, "y": v4i.y, "z": v4i.z, "w": v4i.w}
		TYPE_RECT2:
			var r2 := val as Rect2
			return {"x": r2.position.x, "y": r2.position.y, "width": r2.size.x, "height": r2.size.y}
		TYPE_RECT2I:
			var r2i := val as Rect2i
			return {"x": r2i.position.x, "y": r2i.position.y, "width": r2i.size.x, "height": r2i.size.y}
		TYPE_COLOR:
			var c := val as Color
			return {"r": c.r, "g": c.g, "b": c.b, "a": c.a, "hex": "#" + c.to_html(true)}
		TYPE_QUATERNION:
			var q := val as Quaternion
			return {"x": q.x, "y": q.y, "z": q.z, "w": q.w}
		TYPE_PLANE:
			var pl := val as Plane
			return {"normal": json_safe(pl.normal, depth + 1), "d": pl.d}
		TYPE_AABB:
			var bb := val as AABB
			return {"position": json_safe(bb.position, depth + 1), "size": json_safe(bb.size, depth + 1)}
		TYPE_BASIS:
			var bs := val as Basis
			return {"x": json_safe(bs.x, depth + 1), "y": json_safe(bs.y, depth + 1), "z": json_safe(bs.z, depth + 1), "euler": json_safe(bs.get_euler(), depth + 1)}
		TYPE_TRANSFORM2D:
			var t2 := val as Transform2D
			return {"origin": json_safe(t2.origin, depth + 1), "rotation": t2.get_rotation(), "scale": json_safe(t2.get_scale(), depth + 1)}
		TYPE_TRANSFORM3D:
			var t3 := val as Transform3D
			return {"origin": json_safe(t3.origin, depth + 1), "basis": json_safe(t3.basis, depth + 1)}
		TYPE_NODE_PATH, TYPE_STRING_NAME:
			return String(val)
		TYPE_PACKED_STRING_ARRAY:
			var out_ps: Array[String] = []
			for s in (val as PackedStringArray):
				out_ps.append(s)
			return out_ps
		TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY:
			var out_n: Array = []
			var limit := mini(val.size(), 256)
			for i in range(limit):
				out_n.append(val[i])
			return out_n
		TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_COLOR_ARRAY:
			var out_v: Array = []
			var limit := mini(val.size(), 256)
			for i in range(limit):
				out_v.append(json_safe(val[i], depth + 1))
			return out_v
		TYPE_PACKED_BYTE_ARRAY:
			var pba := val as PackedByteArray
			return {"_type": "PackedByteArray", "size": pba.size()}
		TYPE_ARRAY:
			var out_arr: Array = []
			for item in (val as Array):
				out_arr.append(json_safe(item, depth + 1))
			return out_arr
		TYPE_DICTIONARY:
			var out_dict: Dictionary = {}
			for k in (val as Dictionary).keys():
				out_dict[str(k)] = json_safe((val as Dictionary)[k], depth + 1)
			return out_dict
		TYPE_OBJECT:
			if val == null or not is_instance_valid(val):
				return null
			if val is Resource:
				var res := val as Resource
				return {"type": res.get_class(), "path": res.resource_path}
			if val is Node:
				var n := val as Node
				return {"type": n.get_class(), "name": String(n.name)}
			return {"type": (val as Object).get_class()}
		_:
			return str(val)
