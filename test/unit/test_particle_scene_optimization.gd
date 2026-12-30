## Regression tests enforcing shadow-casting disablement and smooth distance culling on all
## GPUParticles3D nodes across vfx/, environment/, props/, and levels/.
class_name TestParticleSceneOptimization
extends GutTest

## Directories audited for GPUParticles3D scene compliance.
const AUDIT_DIRECTORIES: Array[String] = [
	"res://vfx",
	"res://environment",
	"res://props",
	"res://levels",
]

## Scenes explicitly excluded from this audit (tracked under separate workstreams).
const EXCLUDED_SCENES: Array[String] = [
	"res://enemies/fire.tscn",
]

## Explicit allowlist for rare future emitters that intentionally require shadow casting.
## Keys use the format "res://path/to/scene.tscn::NodePath" mapped to a short justification.
const SHADOW_CASTING_ALLOWLIST: Dictionary = {}

## Explicit allowlist for rare future emitters that intentionally require infinite draw distance.
## Keys use the format "res://path/to/scene.tscn::NodePath" mapped to a short justification.
const UNLIMITED_RANGE_ALLOWLIST: Dictionary = {}

## Clean-clone-safe scenes instantiated via PackedScene to verify Godot runtime properties.
const RUNTIME_SPOT_CHECK_SCENES: Array[String] = [
	"res://vfx/water_leak.tscn",
	"res://vfx/gel_emitter.tscn",
	"res://environment/dust_volume.tscn",
	"res://environment/smoke_hazard.tscn",
	"res://environment/updraft_vent.tscn",
]


## Audits every .tscn file under vfx/, environment/, props/, and levels/ to verify that all
## non-exempt GPUParticles3D nodes disable shadow casting and configure positive self-fade ranges.
func test_all_covered_scenes_disable_particle_shadows_and_set_draw_distances() -> void:
	var scene_paths: Array[String] = _discover_scene_files(AUDIT_DIRECTORIES)
	assert_gt(scene_paths.size(), 0, "Audit must discover .tscn files under covered directories.")
	assert_true(
		scene_paths.has("res://levels/testbed.tscn"), "Audit must cover res://levels/testbed.tscn."
	)
	assert_true(
		scene_paths.has("res://levels/game_test.tscn"),
		"Audit must cover res://levels/game_test.tscn."
	)

	var audited_particle_nodes: int = 0
	var violations: Array[String] = []
	for scene_path: String in scene_paths:
		if EXCLUDED_SCENES.has(scene_path):
			continue
		var text: String = FileAccess.get_file_as_string(scene_path)
		assert_false(text.is_empty(), "Scene file must be readable: %s" % scene_path)
		if text.is_empty():
			continue

		var result: Dictionary = _audit_tscn_text(
			scene_path, text, SHADOW_CASTING_ALLOWLIST, UNLIMITED_RANGE_ALLOWLIST
		)
		audited_particle_nodes += int(result.get("particle_count", 0))
		var scene_violations: Array = result.get("violations", []) as Array
		for entry: Variant in scene_violations:
			violations.append(str(entry))

	assert_gte(
		audited_particle_nodes,
		50,
		"Audit must inspect all covered GPUParticles3D nodes across vfx, environment, props, levels."
	)
	assert_eq(
		violations.size(), 0, "Unoptimized GPUParticles3D nodes found:\n%s" % "\n".join(violations)
	)


## Loads and instantiates representative stub-free particle scenes to confirm Godot deserializes
## SHADOW_CASTING_SETTING_OFF, positive visibility ranges, and VISIBILITY_RANGE_FADE_SELF.
func test_runtime_instantiated_particle_scenes_match_optimization_contract() -> void:
	var verified_count: int = 0
	for scene_path: String in RUNTIME_SPOT_CHECK_SCENES:
		var packed: PackedScene = load(scene_path) as PackedScene
		assert_not_null(packed, "%s must load cleanly as PackedScene." % scene_path)
		if packed == null:
			continue

		var root: Node = packed.instantiate()
		assert_not_null(root, "%s must instantiate cleanly." % scene_path)
		if root == null:
			continue
		add_child_autofree(root)

		var emitters: Array[GPUParticles3D] = []
		_collect_owned_gpu_particles(root, root, emitters)
		assert_gt(
			emitters.size(), 0, "%s must contain at least one GPUParticles3D node." % scene_path
		)

		for particles: GPUParticles3D in emitters:
			verified_count += 1
			var rel_path: String = str(root.get_path_to(particles))
			var label: String = "%s::%s" % [scene_path, rel_path]
			assert_eq(
				particles.cast_shadow,
				GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
				"%s must disable shadow casting." % label
			)
			assert_gt(
				particles.visibility_range_end,
				0.0,
				"%s must configure a positive visibility_range_end." % label
			)
			assert_gt(
				particles.visibility_range_end_margin,
				0.0,
				"%s must configure a positive visibility_range_end_margin." % label
			)
			assert_eq(
				particles.visibility_range_fade_mode,
				GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF,
				"%s must enable VISIBILITY_RANGE_FADE_SELF." % label
			)

			if scene_path == "res://environment/updraft_vent.tscn":
				assert_almost_eq(
					particles.visibility_range_end,
					40.0,
					0.001,
					"%s must preserve 40.0m visibility_range_end." % label
				)

	assert_gt(verified_count, 0, "Runtime spot check must verify GPUParticles3D nodes.")


## Verifies that the scene-audit helper flags regressions with scene/node paths and honors
## explicit shadow-casting and unlimited-range allowlist entries.
func test_audit_helper_reports_violations_and_respects_allowlist() -> void:
	var sample_scene: String = "res://vfx/synthetic_test.tscn"
	var sample_tscn: String = """[gd_scene format=3]

[node name="Root" type="Node3D"]

[node name="BadEmitter" type="GPUParticles3D" parent="."]
amount = 32
"""
	var unallowed: Dictionary = _audit_tscn_text(sample_scene, sample_tscn, {}, {})
	assert_eq(int(unallowed.get("particle_count", 0)), 1)
	var unallowed_violations: Array = unallowed.get("violations", []) as Array
	assert_gt(
		unallowed_violations.size(),
		0,
		"Audit helper must flag a GPUParticles3D missing cast_shadow=0 and visibility_range_end."
	)
	var joined: String = "\n".join(PackedStringArray(unallowed_violations))
	assert_true(
		joined.contains("res://vfx/synthetic_test.tscn::BadEmitter"),
		"Violation output must include the offending scene and node path."
	)

	var key: String = "res://vfx/synthetic_test.tscn::BadEmitter"
	var allowlisted: Dictionary = _audit_tscn_text(
		sample_scene,
		sample_tscn,
		{key: "Intentional shadow caster"},
		{key: "Intentional infinite range"}
	)
	var allowlisted_violations: Array = allowlisted.get("violations", []) as Array
	assert_eq(
		allowlisted_violations.size(),
		0,
		"Allowlisted emitter must be exempted from shadow and range checks."
	)


## Recursively collects all .tscn file paths under the given root directories in sorted order.
func _discover_scene_files(root_dirs: Array[String]) -> Array[String]:
	var results: Array[String] = []
	for root_dir: String in root_dirs:
		_collect_scenes_recursive(root_dir, results)
	results.sort()
	return results


## Depth-first directory traversal helper for _discover_scene_files().
func _collect_scenes_recursive(dir_path: String, out_paths: Array[String]) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return

	dir.list_dir_begin()
	var entry_name: String = dir.get_next()
	while not entry_name.is_empty():
		if not entry_name.begins_with("."):
			var full_path: String = dir_path.path_join(entry_name)
			if dir.current_is_dir():
				_collect_scenes_recursive(full_path, out_paths)
			elif entry_name.ends_with(".tscn"):
				out_paths.append(full_path)
		entry_name = dir.get_next()
	dir.list_dir_end()


## Parses a .tscn file's text and audits every GPUParticles3D node block against shadow and
## visibility-range requirements while honoring optional allowlists.
func _audit_tscn_text(
	scene_path: String, text: String, shadow_allowlist: Dictionary, range_allowlist: Dictionary
) -> Dictionary:
	var lines: PackedStringArray = text.split("\n")
	var particle_count: int = 0
	var violations: Array[String] = []

	var in_particles: bool = false
	var current_node_path: String = ""
	var props: Dictionary = {}

	for raw_line: String in lines:
		var line: String = raw_line.strip_edges()
		if line.begins_with("["):
			if in_particles:
				_evaluate_particle_props(
					scene_path,
					current_node_path,
					props,
					shadow_allowlist,
					range_allowlist,
					violations
				)
				in_particles = false
				props.clear()

			if line.begins_with("[node ") and line.contains('type="GPUParticles3D"'):
				in_particles = true
				particle_count += 1
				current_node_path = _extract_node_path(line)
		elif in_particles:
			var eq_idx: int = line.find("=")
			if eq_idx > 0 and not line.begins_with(";"):
				var prop_name: String = line.substr(0, eq_idx).strip_edges()
				var prop_value: String = line.substr(eq_idx + 1).strip_edges()
				props[prop_name] = prop_value

	if in_particles:
		_evaluate_particle_props(
			scene_path, current_node_path, props, shadow_allowlist, range_allowlist, violations
		)

	return {"particle_count": particle_count, "violations": violations}


## Validates parsed GPUParticles3D properties and appends descriptive violation strings.
func _evaluate_particle_props(
	scene_path: String,
	node_path: String,
	props: Dictionary,
	shadow_allowlist: Dictionary,
	range_allowlist: Dictionary,
	violations: Array[String]
) -> void:
	var node_key: String = "%s::%s" % [scene_path, node_path]

	if not shadow_allowlist.has(node_key):
		var cast_shadow_val: int = int(
			str(props.get("cast_shadow", str(GeometryInstance3D.SHADOW_CASTING_SETTING_ON)))
		)
		if cast_shadow_val != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			violations.append(
				(
					"%s has cast_shadow=%d (expected %d / SHADOW_CASTING_SETTING_OFF)"
					% [node_key, cast_shadow_val, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF]
				)
			)

	if not range_allowlist.has(node_key):
		var range_end: float = float(str(props.get("visibility_range_end", "0.0")))
		var range_margin: float = float(str(props.get("visibility_range_end_margin", "0.0")))
		var fade_mode: int = int(
			str(
				props.get(
					"visibility_range_fade_mode",
					str(GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED)
				)
			)
		)
		if range_end <= 0.0:
			violations.append(
				"%s has visibility_range_end=%s (expected > 0.0)" % [node_key, str(range_end)]
			)
		if range_margin <= 0.0:
			violations.append(
				(
					"%s has visibility_range_end_margin=%s (expected > 0.0)"
					% [node_key, str(range_margin)]
				)
			)
		if fade_mode != GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF:
			(
				violations
				. append(
					(
						"%s has visibility_range_fade_mode=%d (expected %d / VISIBILITY_RANGE_FADE_SELF)"
						% [node_key, fade_mode, GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF]
					)
				)
			)


## Extracts a readable relative node path from a .tscn [node ...] header line.
func _extract_node_path(header_line: String) -> String:
	var node_name: String = _extract_quoted_attr(header_line, "name")
	var parent_path: String = _extract_quoted_attr(header_line, "parent")
	if parent_path.is_empty() or parent_path == ".":
		return node_name
	return "%s/%s" % [parent_path, node_name]


## Extracts the value of an attribute like name="Foo" from a .tscn section header.
func _extract_quoted_attr(header_line: String, attr_name: String) -> String:
	var token: String = '%s="' % attr_name
	var start_idx: int = header_line.find(token)
	if start_idx == -1:
		return ""
	var val_start: int = start_idx + token.length()
	var val_end: int = header_line.find('"', val_start)
	if val_end == -1:
		return ""
	return header_line.substr(val_start, val_end - val_start)


## Collects GPUParticles3D nodes owned by scene_root (or scene_root itself).
func _collect_owned_gpu_particles(
	node: Node, scene_root: Node, out_emitters: Array[GPUParticles3D]
) -> void:
	if node is GPUParticles3D and (node == scene_root or node.owner == scene_root):
		out_emitters.append(node as GPUParticles3D)
	for child: Node in node.get_children():
		_collect_owned_gpu_particles(child, scene_root, out_emitters)
