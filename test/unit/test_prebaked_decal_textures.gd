## Regression tests verifying BloodManager and ImpactManager use pre-imported decal textures.
class_name TestPrebakedDecalTextures
extends GutTest

## BloodManager script under test.
const BLOOD_MANAGER_SCRIPT: GDScript = preload("res://vfx/blood_manager.gd")

## ImpactManager script under test.
const IMPACT_MANAGER_SCRIPT: GDScript = preload("res://vfx/impact_manager.gd")


## Verifies BloodManager populates pre-imported Texture2D assets rather than runtime ImageTextures.
func test_blood_manager_uses_preimported_textures() -> void:
	var blood_mgr: Node3D = BLOOD_MANAGER_SCRIPT.new() as Node3D
	add_child_autofree(blood_mgr)

	var albedos: Array = _get_array_prop(blood_mgr, &"_splatter_albedos")
	var normals: Array = _get_array_prop(blood_mgr, &"_splatter_normals")
	var wet_orm: Variant = blood_mgr.get(&"_wet_orm_tex")

	assert_eq(albedos.size(), 4, "BloodManager should load 4 splatter albedo textures.")
	assert_eq(normals.size(), 4, "BloodManager should load 4 splatter normal textures.")
	_assert_preimported_array(albedos, "res://assets/vfx/blood/", "_splatter_albedos")
	_assert_preimported_array(normals, "res://assets/vfx/blood/", "_splatter_normals")
	_assert_preimported_texture(wet_orm, "res://assets/vfx/blood/", "_wet_orm_tex")


## Verifies ImpactManager populates pre-imported Texture2D assets rather than runtime ImageTextures.
func test_impact_manager_uses_preimported_textures() -> void:
	var impact_mgr: Node3D = IMPACT_MANAGER_SCRIPT.new() as Node3D
	add_child_autofree(impact_mgr)

	var array_props: Array[StringName] = [
		&"_albedos",
		&"_normals",
		&"_wood_albedos",
		&"_wood_normals",
		&"_metal_albedos",
		&"_metal_normals",
		&"_metal_orms",
		&"_dirt_albedos",
		&"_dirt_normals",
		&"_glass_albedos",
		&"_glass_normals",
	]

	for prop: StringName in array_props:
		var textures: Array = _get_array_prop(impact_mgr, prop)
		assert_eq(textures.size(), 4, "ImpactManager.%s should contain 4 textures." % String(prop))
		_assert_preimported_array(textures, "res://assets/vfx/impacts/", String(prop))

	var matte_orm: Variant = impact_mgr.get(&"_orm")
	_assert_preimported_texture(matte_orm, "res://assets/vfx/impacts/", "_orm")


## Helper retrieving an Array property safely from [param target].
func _get_array_prop(target: Object, prop_name: StringName) -> Array:
	var raw: Variant = target.get(prop_name)
	return raw if raw is Array else []


## Asserts every element in [param textures] is a pre-imported Texture2D and not an ImageTexture.
func _assert_preimported_array(textures: Array, expected_prefix: String, label: String) -> void:
	for idx: int in range(textures.size()):
		_assert_preimported_texture(textures[idx], expected_prefix, "%s[%d]" % [label, idx])


## Asserts [param tex] is a pre-imported Texture2D asset under [param expected_prefix].
func _assert_preimported_texture(tex: Variant, expected_prefix: String, label: String) -> void:
	assert_true(tex is Texture2D, "%s should be a Texture2D." % label)
	assert_false(
		tex is ImageTexture, "%s must be a pre-imported asset, not a runtime ImageTexture." % label
	)
	if tex is Texture2D:
		var typed_tex: Texture2D = tex as Texture2D
		assert_true(
			typed_tex.resource_path.begins_with(expected_prefix),
			(
				"%s resource_path should start with %s (got %s)."
				% [label, expected_prefix, typed_tex.resource_path]
			)
		)
