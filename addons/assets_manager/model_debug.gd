@tool
extends Node3D

const NORMAL_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float normal_length = 0.1;
void vertex() {
	vec3 world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 face_normal = MODEL_NORMAL_MATRIX * CUSTOM0.xyz;
	bool front_facing = dot(face_normal, CAMERA_POSITION_WORLD - world_position) > 0.0;
	if (!front_facing) {
		POSITION = vec4(0.0, 0.0, 2.0, 1.0);
	} else {
		vec3 world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
		vec3 camera_bias = normalize(CAMERA_POSITION_WORLD - world_position) * normal_length * 0.001;
		POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world_position + world_normal * normal_length * UV.x + camera_bias, 1.0);
	}
}
void fragment() {
	ALBEDO = vec3(1.0, 0.75, 0.15);
	ALPHA = 0.99;
}
"""

var overlays: Array[Dictionary] = []
var normal_material: ShaderMaterial
var errors: Array[String] = []


static func mesh_statistics(node: Node) -> Dictionary:
	var result := {"meshes": 0, "vertices": 0, "triangles": 0}
	_add_statistics(node, result)
	return result


static func _add_statistics(node: Node, result: Dictionary) -> void:
	if node is MeshInstance3D and node.mesh and node.is_visible_in_tree():
		result["meshes"] += 1
		if not node.mesh is ArrayMesh:
			result["triangles"] += node.mesh.get_faces().size() / 3
		for surface in node.mesh.get_surface_count():
			if node.mesh is ArrayMesh:
				var vertices: int = node.mesh.surface_get_array_len(surface)
				var indices: int = node.mesh.surface_get_array_index_len(surface)
				result["vertices"] += vertices
				var count := indices if indices > 0 else vertices
				var primitive: Mesh.PrimitiveType = node.mesh.surface_get_primitive_type(surface)
				if primitive == Mesh.PRIMITIVE_TRIANGLES:
					result["triangles"] += count / 3
				elif primitive == Mesh.PRIMITIVE_TRIANGLE_STRIP:
					result["triangles"] += maxi(0, count - 2)
			else:
				var arrays: Array = node.mesh.surface_get_arrays(surface)
				var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				result["vertices"] += vertices.size()
	for child in node.get_children():
		_add_statistics(child, result)


func configure(scene: Node, wireframe: bool, normals: bool, length: float) -> void:
	process_priority = 100
	var wire_material := StandardMaterial3D.new()
	wire_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wire_material.no_depth_test = true
	wire_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wire_material.albedo_color = Color(0.1, 0.9, 1.0, 0.99)
	var shader := Shader.new()
	shader.code = NORMAL_SHADER
	normal_material = ShaderMaterial.new()
	normal_material.shader = shader
	set_normal_length(length)
	_add_overlays(scene, wireframe, normals, wire_material)
	_sync_overlays()


func set_normal_length(length: float) -> void:
	if normal_material:
		normal_material.set_shader_parameter("normal_length", length)
		for overlay in overlays:
			var instance: MeshInstance3D = overlay["instance"]
			instance.extra_cull_margin = length * 2.0


func _add_overlays(node: Node, wireframe: bool, normals: bool, wire_material: Material) -> void:
	if node is MeshInstance3D and node.mesh:
		if wireframe:
			_add_overlay(node, false, wire_material)
		if normals:
			_add_overlay(node, true, normal_material)
	for child in node.get_children():
		_add_overlays(child, wireframe, normals, wire_material)


func _add_overlay(source: MeshInstance3D, normals: bool, material: Material) -> void:
	var error_count := errors.size()
	var culling: Array[Dictionary] = []
	var generated := _make_lines(source.mesh, normals, source.name, culling)
	if generated.get_surface_count() == 0:
		if normals and errors.size() == error_count:
			errors.append("No vertex normals available for " + str(source.name))
		return
	var instance := MeshInstance3D.new()
	instance.mesh = generated
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	var skeleton := source.get_node_or_null(source.skeleton) as Skeleton3D
	if source.skin or skeleton:
		if skeleton == null:
			errors.append("Cannot resolve skeleton for " + str(source.name))
			instance.free()
			return
		instance.skin = source.skin
		instance.skeleton = instance.get_path_to(skeleton)
	overlays.append({"source": source, "instance": instance, "culling": culling})
	if normals:
		instance.extra_cull_margin = float(normal_material.get_shader_parameter("normal_length")) * 2.0


func _make_lines(mesh: Mesh, normals: bool, mesh_name: StringName, culling: Array[Dictionary]) -> ArrayMesh:
	var result := ArrayMesh.new()
	if not (mesh is ArrayMesh or mesh is PrimitiveMesh or mesh is ImmediateMesh):
		errors.append("Unsupported mesh type for overlay: " + str(mesh_name))
		return result
	if not mesh is ArrayMesh and not normals:
		var faces := mesh.get_faces()
		if not faces.is_empty():
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = faces
			arrays[Mesh.ARRAY_INDEX] = _line_indices(arrays, Mesh.PRIMITIVE_TRIANGLES, faces.size())
			result.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
		return result
	if mesh is ArrayMesh:
		result.blend_shape_mode = mesh.blend_shape_mode
		for index in mesh.get_blend_shape_count():
			result.add_blend_shape(mesh.get_blend_shape_name(index))
	for surface in mesh.get_surface_count():
		var source := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
		if vertices.is_empty():
			continue
		var normal_vectors: PackedVector3Array = source[Mesh.ARRAY_NORMAL] if source[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		if normals and normal_vectors.size() != vertices.size():
			errors.append("%s surface %d has no vertex normals." % [mesh_name, surface])
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		var indices := PackedInt32Array()
		var corners := PackedInt32Array()
		var animated: bool = normals and (result.get_blend_shape_count() > 0 or source[Mesh.ARRAY_BONES] != null)
		var flags := 0
		if (source[Mesh.ARRAY_BONES] == null) != (source[Mesh.ARRAY_WEIGHTS] == null):
			errors.append("Incomplete skin weights in %s surface %d." % [mesh_name, surface])
			continue
		if normals:
			var surface_data := RenderingServer.mesh_get_surface(mesh.get_rid(), surface)
			var primitive: Mesh.PrimitiveType = surface_data.get("primitive", -1)
			corners = _triangle_indices(source, primitive, vertices.size())
			if corners.is_empty():
				errors.append("%s surface %d has no triangle faces for normals." % [mesh_name, surface])
				continue
			var line_vertices := PackedVector3Array()
			var line_normals := PackedVector3Array()
			var uv := PackedVector2Array()
			var face_normals := PackedFloat32Array()
			for triangle in corners.size() / 3:
				var a := corners[triangle * 3]
				var b := corners[triangle * 3 + 1]
				var c := corners[triangle * 3 + 2]
				# Godot uses clockwise front faces; shared vertices can belong to faces with different facing.
				var face_normal := (vertices[c] - vertices[a]).cross(vertices[b] - vertices[a]).normalized()
				for index in [a, b, c]:
					for endpoint in 2:
						line_vertices.append(vertices[index])
						line_normals.append(normal_vectors[index])
						uv.append(Vector2(endpoint, 0.0))
						face_normals.append(face_normal.x)
						face_normals.append(face_normal.y)
						face_normals.append(face_normal.z)
			arrays[Mesh.ARRAY_VERTEX] = line_vertices
			arrays[Mesh.ARRAY_NORMAL] = line_normals
			arrays[Mesh.ARRAY_TEX_UV] = uv
			arrays[Mesh.ARRAY_CUSTOM0] = face_normals
			flags |= Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
			if animated:
				flags |= Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE
		else:
			indices = _line_indices(source, mesh.surface_get_primitive_type(surface), vertices.size())
			if indices.is_empty():
				continue
			arrays[Mesh.ARRAY_VERTEX] = vertices
			arrays[Mesh.ARRAY_INDEX] = indices
		if source[Mesh.ARRAY_BONES] != null and source[Mesh.ARRAY_WEIGHTS] != null:
			var bones: PackedInt32Array = source[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = source[Mesh.ARRAY_WEIGHTS]
			var stride := bones.size() / vertices.size()
			if stride not in [4, 8] or bones.size() != vertices.size() * stride or weights.size() != bones.size():
				errors.append("Invalid skin weights in %s surface %d." % [mesh_name, surface])
				continue
			if stride == 8:
				flags |= Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
			if normals:
				var doubled_bones := PackedInt32Array()
				var doubled_weights := PackedFloat32Array()
				for index in corners:
					for repeat in 2:
						for influence in stride:
							doubled_bones.append(bones[index * stride + influence])
							doubled_weights.append(weights[index * stride + influence])
				arrays[Mesh.ARRAY_BONES] = doubled_bones
				arrays[Mesh.ARRAY_WEIGHTS] = doubled_weights
			else:
				arrays[Mesh.ARRAY_BONES] = bones
				arrays[Mesh.ARRAY_WEIGHTS] = weights
		var shapes: Array[Array] = []
		var source_shapes: Array = mesh.surface_get_blend_shape_arrays(surface) if mesh is ArrayMesh else []
		for shape in source_shapes:
			var shape_arrays := []
			shape_arrays.resize(Mesh.ARRAY_MAX)
			var shape_vertices: PackedVector3Array = shape[Mesh.ARRAY_VERTEX] if shape[Mesh.ARRAY_VERTEX] != null else PackedVector3Array()
			if shape_vertices.size() != vertices.size():
				errors.append("Incomplete blend shape vertices in %s surface %d." % [mesh_name, surface])
				break
			shape_arrays[Mesh.ARRAY_VERTEX] = _expand_vectors(shape_vertices, corners) if normals else shape_vertices
			if normals:
				var shape_normals: PackedVector3Array = shape[Mesh.ARRAY_NORMAL] if shape[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
				if shape_normals.size() != vertices.size():
					errors.append("Incomplete blend shape normals in %s surface %d." % [mesh_name, surface])
					break
				shape_arrays[Mesh.ARRAY_NORMAL] = _expand_vectors(shape_normals, corners)
			shapes.append(shape_arrays)
		if shapes.size() != result.get_blend_shape_count():
			errors.append("Incomplete blend shapes in %s surface %d." % [mesh_name, surface])
			continue
		result.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays, shapes, {}, flags)
		if animated:
			var generated_surface := result.get_surface_count() - 1
			var format := result.surface_get_format(generated_surface)
			var count := corners.size() * 2
			var attribute_stride := RenderingServer.mesh_surface_get_format_attribute_stride(format, count)
			var face_offset := RenderingServer.mesh_surface_get_format_offset(format, count, Mesh.ARRAY_CUSTOM0)
			var data: PackedByteArray = RenderingServer.mesh_get_surface(result.get_rid(), generated_surface)["attribute_data"]
			culling.append({"surface": generated_surface, "vertices": vertices, "corners": corners,
				"bones": source[Mesh.ARRAY_BONES], "weights": source[Mesh.ARRAY_WEIGHTS],
				"shapes": source_shapes, "mode": result.blend_shape_mode,
				"data": data, "stride": attribute_stride, "offset": face_offset})
	return result


func _expand_vectors(vectors: PackedVector3Array, corners: PackedInt32Array) -> PackedVector3Array:
	var result := PackedVector3Array()
	for index in corners:
		result.append(vectors[index])
		result.append(vectors[index])
	return result


func _triangle_indices(arrays: Array, primitive: Mesh.PrimitiveType, vertex_count: int) -> PackedInt32Array:
	var source: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if source.is_empty():
		source.resize(vertex_count)
		for index in vertex_count:
			source[index] = index
	var result := PackedInt32Array()
	if primitive == Mesh.PRIMITIVE_TRIANGLES:
		for index in (source.size() / 3) * 3:
			result.append(source[index])
	elif primitive == Mesh.PRIMITIVE_TRIANGLE_STRIP:
		for index in maxi(0, source.size() - 2):
			result.append(source[index + (index % 2)])
			result.append(source[index + 1 - (index % 2)])
			result.append(source[index + 2])
	return result


func _line_indices(arrays: Array, primitive: Mesh.PrimitiveType, vertex_count: int) -> PackedInt32Array:
	var source: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if source.is_empty():
		source.resize(vertex_count)
		for index in vertex_count:
			source[index] = index
	var result := PackedInt32Array()
	if primitive == Mesh.PRIMITIVE_TRIANGLES:
		for triangle in source.size() / 3:
			_append_edges(result, source[triangle * 3], source[triangle * 3 + 1], source[triangle * 3 + 2])
	elif primitive == Mesh.PRIMITIVE_TRIANGLE_STRIP:
		for index in maxi(0, source.size() - 2):
			_append_edges(result, source[index], source[index + 1], source[index + 2])
	elif primitive == Mesh.PRIMITIVE_LINES:
		result = source
	elif primitive == Mesh.PRIMITIVE_LINE_STRIP:
		for index in maxi(0, source.size() - 1):
			result.append(source[index])
			result.append(source[index + 1])
	return result


func _append_edges(result: PackedInt32Array, a: int, b: int, c: int) -> void:
	result.append(a)
	result.append(b)
	result.append(b)
	result.append(c)
	result.append(c)
	result.append(a)


func _process(_delta: float) -> void:
	_sync_overlays()


func _sync_overlays() -> void:
	for overlay in overlays:
		var source: MeshInstance3D = overlay["source"]
		var instance: MeshInstance3D = overlay["instance"]
		if not is_instance_valid(source):
			instance.hide()
			continue
		instance.visible = source.is_visible_in_tree()
		instance.global_transform = source.global_transform
		for index in mini(source.get_blend_shape_count(), instance.get_blend_shape_count()):
			instance.set_blend_shape_value(index, source.get_blend_shape_value(index))
		if instance.visible:
			for surface in overlay["culling"]:
				_update_face_normals(source, instance.mesh, surface)


func _update_face_normals(source: MeshInstance3D, mesh: ArrayMesh, surface: Dictionary) -> void:
	var base: PackedVector3Array = surface["vertices"]
	var shapes: Array = surface["shapes"]
	var geometry_pose := []
	var shape_weights := PackedFloat32Array()
	for shape_index in shapes.size():
		var weight := source.get_blend_shape_value(shape_index)
		shape_weights.append(weight)
		geometry_pose.append(weight)
	var skin_reference := source.get_skin_reference()
	var transforms: Array[Transform3D] = []
	if skin_reference != null and surface["bones"] != null:
		var skeleton := source.get_node_or_null(source.skeleton) as Skeleton3D
		if skeleton == null:
			_hide_invalid_surface(mesh, surface, "Cannot resolve skeleton for " + str(source.name))
			return
		skeleton.force_update_all_bone_transforms()
		var skin := skin_reference.get_skin()
		if skin.get_bind_count() == 0:
			_hide_invalid_surface(mesh, surface, "Skin has no bones for " + str(source.name))
			return
		for bind in skin.get_bind_count():
			var bone := skin.get_bind_bone(bind)
			if not skin.get_bind_name(bind).is_empty():
				bone = skeleton.find_bone(skin.get_bind_name(bind))
			if bone < 0 or bone >= skeleton.get_bone_count():
				_hide_invalid_surface(mesh, surface, "Cannot resolve a skin bone for " + str(source.name))
				return
			transforms.append(skeleton.get_bone_global_pose(bone) * skin.get_bind_pose(bind))
	geometry_pose.append(transforms)
	var corners: PackedInt32Array = surface["corners"]
	var geometry_changed: bool = surface.get("geometry_pose") != geometry_pose
	if geometry_changed:
		var vertices := base.duplicate()
		for shape_index in shapes.size():
			var weight := shape_weights[shape_index]
			if weight == 0.0:
				continue
			var shape_vertices: PackedVector3Array = shapes[shape_index][Mesh.ARRAY_VERTEX]
			for index in vertices.size():
				var delta := shape_vertices[index]
				if surface["mode"] == Mesh.BLEND_SHAPE_MODE_NORMALIZED:
					delta -= base[index]
				vertices[index] += delta * weight
		if not transforms.is_empty():
			var bones: PackedInt32Array = surface["bones"]
			var weights: PackedFloat32Array = surface["weights"]
			var influences := bones.size() / vertices.size()
			for index in vertices.size():
				var point := vertices[index]
				var transformed := point
				for influence in influences:
					var offset := index * influences + influence
					var weight := weights[offset]
					if weight == 0.0:
						continue
					if bones[offset] < 0 or bones[offset] >= transforms.size():
						_hide_invalid_surface(mesh, surface, "Invalid skin index for " + str(source.name))
						return
					transformed += (transforms[bones[offset]] * point - point) * weight
				vertices[index] = transformed
		var data: PackedByteArray = surface["data"]
		var stride: int = surface["stride"]
		var face_offset: int = surface["offset"]
		for triangle in corners.size() / 3:
			var a := vertices[corners[triangle * 3]]
			var face_normal := (vertices[corners[triangle * 3 + 2]] - a).cross(vertices[corners[triangle * 3 + 1]] - a).normalized()
			for vertex in 6:
				var offset := (triangle * 6 + vertex) * stride + face_offset
				data.encode_float(offset, face_normal.x)
				data.encode_float(offset + 4, face_normal.y)
				data.encode_float(offset + 8, face_normal.z)
		mesh.surface_update_attribute_region(surface["surface"], 0, data)
		surface["geometry_pose"] = geometry_pose
		surface.erase("skin_error")


func _hide_invalid_surface(mesh: ArrayMesh, surface: Dictionary, message: String) -> void:
	if surface.has("skin_error"):
		return
	errors.append(message)
	push_error(message)
	surface["skin_error"] = true
	var data: PackedByteArray = surface["data"]
	var corners: PackedInt32Array = surface["corners"]
	for index in corners.size() * 2:
		var offset: int = index * surface["stride"] + surface["offset"]
		data.encode_float(offset, 0.0)
		data.encode_float(offset + 4, 0.0)
		data.encode_float(offset + 8, 0.0)
	mesh.surface_update_attribute_region(surface["surface"], 0, data)
	surface.erase("geometry_pose")
