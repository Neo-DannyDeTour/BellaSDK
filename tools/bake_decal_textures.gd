class_name BakeDecalTextures
extends SceneTree
## Offline headless tool baking all 54 deterministic blood and impact decal textures to PNG.
## Run with: godot --headless --script res://tools/bake_decal_textures.gd

## Output directory for pre-baked blood splatter decal PNGs.
const BLOOD_OUT_DIR: String = "res://assets/vfx/blood"

## Output directory for pre-baked bullet impact decal PNGs.
const IMPACT_OUT_DIR: String = "res://assets/vfx/impacts"

## Number of blood splatter texture variations.
const BLOOD_VARIATIONS: int = 4

## Pixel resolution for each blood splatter texture.
const BLOOD_TEX_SIZE: int = 128

## Number of bullet impact texture variations per surface type.
const IMPACT_VARIATIONS: int = 4

## Pixel resolution for each bullet impact texture.
const IMPACT_TEX_SIZE: int = 64

## Total number of PNG textures exported when baking completes.
const EXPECTED_TEXTURE_COUNT: int = 54


## Entry point executed by `godot --headless --script res://tools/bake_decal_textures.gd`.
func _initialize() -> void:
	var blood_abs: String = ProjectSettings.globalize_path(BLOOD_OUT_DIR)
	var impact_abs: String = ProjectSettings.globalize_path(IMPACT_OUT_DIR)

	var dir_err: Error = DirAccess.make_dir_recursive_absolute(blood_abs)
	if dir_err != OK:
		push_error("BakeDecalTextures: Failed to create blood output dir: %s" % blood_abs)
		quit(1)
		return

	dir_err = DirAccess.make_dir_recursive_absolute(impact_abs)
	if dir_err != OK:
		push_error("BakeDecalTextures: Failed to create impact output dir: %s" % impact_abs)
		quit(1)
		return

	var baked_count: int = 0
	var blood_count: int = _bake_blood_textures(blood_abs)
	if blood_count < 0:
		quit(1)
		return
	baked_count += blood_count

	var impact_count: int = _bake_impact_textures(impact_abs)
	if impact_count < 0:
		quit(1)
		return
	baked_count += impact_count

	if baked_count != EXPECTED_TEXTURE_COUNT:
		push_error(
			(
				"BakeDecalTextures: Expected %d textures, wrote %d."
				% [EXPECTED_TEXTURE_COUNT, baked_count]
			)
		)
		quit(1)
		return

	print("BakeDecalTextures: Successfully baked %d decal PNG textures." % baked_count)
	quit(0)


## Bakes 9 blood decal PNGs (4 albedos, 4 normals, 1 wet ORM) using BloodManager formulas.
func _bake_blood_textures(out_dir: String) -> int:
	var count: int = 0
	var orm_img: Image = Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	orm_img.fill(Color(1.0, 0.14, 0.0, 1.0))
	if not _save_png(orm_img, out_dir.path_join("blood_wet_orm.png")):
		return -1
	count += 1

	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_octaves = 3
	noise.frequency = 0.065

	var center: Vector2 = Vector2(BLOOD_TEX_SIZE * 0.5, BLOOD_TEX_SIZE * 0.5)
	var max_radius: float = float(BLOOD_TEX_SIZE) * 0.46

	for var_idx: int in range(BLOOD_VARIATIONS):
		noise.seed = 104729 + var_idx * 7919
		var albedo_img: Image = Image.create_empty(
			BLOOD_TEX_SIZE, BLOOD_TEX_SIZE, false, Image.FORMAT_RGBA8
		)
		var bump_img: Image = Image.create_empty(
			BLOOD_TEX_SIZE, BLOOD_TEX_SIZE, false, Image.FORMAT_RGBA8
		)

		for y: int in range(BLOOD_TEX_SIZE):
			for x: int in range(BLOOD_TEX_SIZE):
				var offset: Vector2 = Vector2(float(x), float(y)) - center
				var dist: float = offset.length() / max_radius
				var angle: float = atan2(offset.y, offset.x)

				# Polar noise creates radial streaks and satellite droplets.
				var streak_n: float = noise.get_noise_2d(
					cos(angle) * 28.0 + float(var_idx * 19), sin(angle) * 28.0 + dist * 16.0
				)
				var detail_n: float = noise.get_noise_2d(float(x) * 1.4, float(y) * 1.4)
				var threshold: float = 0.52 + streak_n * 0.34 + detail_n * 0.16
				var mask: float = clampf((threshold - dist) * 6.5, 0.0, 1.0)

				# Secondary outer satellite droplets near impact perimeter.
				if mask <= 0.01 and dist < 0.92 and detail_n > 0.46 and streak_n > 0.15:
					mask = clampf((detail_n - 0.46) * 4.0, 0.0, 0.95)

				var thickness: float = clampf(mask * (1.1 - dist * 0.45), 0.0, 1.0)
				var red_tone: float = lerpf(0.42, 0.14, thickness)
				albedo_img.set_pixel(x, y, Color(red_tone, 0.008, 0.012, mask))
				bump_img.set_pixel(x, y, Color(thickness, thickness, thickness, 1.0))

		bump_img.bump_map_to_normal_map(3.2)

		var albedo_path: String = out_dir.path_join("blood_splatter_%d_albedo.png" % var_idx)
		var normal_path: String = out_dir.path_join("blood_splatter_%d_normal.png" % var_idx)
		if not _save_png(albedo_img, albedo_path) or not _save_png(bump_img, normal_path):
			return -1
		count += 2

	return count


## Bakes 45 impact decal PNGs (5 surfaces x 4 variants + 4 metal ORMs + 1 matte ORM).
func _bake_impact_textures(out_dir: String) -> int:
	var count: int = 0
	var orm_img: Image = Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	orm_img.fill(Color(1.0, 0.9, 0.0, 1.0))
	if not _save_png(orm_img, out_dir.path_join("impact_matte_orm.png")):
		return -1
	count += 1

	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_octaves = 2
	noise.frequency = 0.08

	for var_idx: int in range(IMPACT_VARIATIONS):
		if not _bake_concrete_variant(noise, var_idx, out_dir):
			return -1
		count += 2

		if not _bake_wood_variant(noise, var_idx, out_dir):
			return -1
		count += 2

		if not _bake_metal_variant(noise, var_idx, out_dir):
			return -1
		count += 3

		if not _bake_dirt_variant(noise, var_idx, out_dir):
			return -1
		count += 2

		if not _bake_glass_variant(noise, var_idx, out_dir):
			return -1
		count += 2

	return count


## Bakes one concrete bullet hole variation (crater, soot ring, radial cracks).
func _bake_concrete_variant(noise: FastNoiseLite, var_idx: int, out_dir: String) -> bool:
	noise.seed = 7349 + var_idx * 104729
	var center: Vector2 = Vector2(IMPACT_TEX_SIZE * 0.5, IMPACT_TEX_SIZE * 0.5)
	var max_radius: float = float(IMPACT_TEX_SIZE) * 0.5
	var albedo_img: Image = Image.create_empty(
		IMPACT_TEX_SIZE, IMPACT_TEX_SIZE, false, Image.FORMAT_RGBA8
	)
	var bump_img: Image = Image.create_empty(
		IMPACT_TEX_SIZE, IMPACT_TEX_SIZE, false, Image.FORMAT_RGBA8
	)

	for y: int in range(IMPACT_TEX_SIZE):
		for x: int in range(IMPACT_TEX_SIZE):
			var offset: Vector2 = Vector2(float(x), float(y)) - center
			var dist: float = offset.length() / max_radius
			var angle: float = atan2(offset.y, offset.x)

			var edge_n: float = noise.get_noise_2d(cos(angle) * 12.0, sin(angle) * 12.0)
			var core_radius: float = 0.2 + edge_n * 0.05
			var core: float = clampf((core_radius - dist) * 30.0, 0.0, 1.0)
			var soot: float = clampf(1.0 - (dist - core_radius) / 0.35, 0.0, 1.0) * 0.7

			# Polar noise ridges form thin radial cracks fading toward the rim.
			var crack_n: float = noise.get_noise_2d(
				cos(angle) * 40.0 + float(var_idx * 31), sin(angle) * 40.0
			)
			var crack: float = clampf((absf(crack_n) - 0.55) * 8.0, 0.0, 1.0)
			crack *= clampf(1.0 - dist, 0.0, 1.0)

			var alpha: float = clampf(maxf(maxf(core, soot), crack), 0.0, 1.0)
			var tone: float = lerpf(0.12, 0.02, core)
			albedo_img.set_pixel(x, y, Color(tone, tone, tone, alpha))

			var rim: float = clampf(1.0 - absf(dist - core_radius) * 10.0, 0.0, 1.0)
			var height: float = clampf(0.5 - core * 0.5 + rim * 0.25 - crack * 0.15, 0.0, 1.0)
			bump_img.set_pixel(x, y, Color(height, height, height, 1.0))

	return _save_variant(albedo_img, bump_img, out_dir, "concrete_%d" % var_idx, 4.0)


## Bakes one wood bullet hole variation (elongated dark splintered gouge).
func _bake_wood_variant(noise: FastNoiseLite, var_idx: int, out_dir: String) -> bool:
	noise.seed = 19283 + var_idx * 65537
	var center: Vector2 = Vector2(IMPACT_TEX_SIZE * 0.5, IMPACT_TEX_SIZE * 0.5)
	var max_radius: float = float(IMPACT_TEX_SIZE) * 0.5
	var albedo_img: Image = Image.create_empty(
		IMPACT_TEX_SIZE, IMPACT_TEX_SIZE, false, Image.FORMAT_RGBA8
	)
	var bump_img: Image = Image.create_empty(
		IMPACT_TEX_SIZE, IMPACT_TEX_SIZE, false, Image.FORMAT_RGBA8
	)

	for y: int in range(IMPACT_TEX_SIZE):
		for x: int in range(IMPACT_TEX_SIZE):
			var offset: Vector2 = Vector2(float(x), float(y)) - center
			# Stretch vertically to mimic grain-aligned wood splinters.
			var stretched: Vector2 = Vector2(
				offset.x / (max_radius * 0.58), offset.y / (max_radius * 0.92)
			)
			var dist: float = stretched.length()
			var grain_n: float = noise.get_noise_2d(
				float(x) * 2.4 + float(var_idx * 17), float(y) * 0.35
			)
			var core_radius: float = 0.28 + grain_n * 0.08
			var core: float = clampf((core_radius - dist) * 20.0, 0.0, 1.0)

			var splinter_streak: float = clampf(
				(grain_n + 0.15) * 1.4 * (1.0 - absf(stretched.x) * 1.3), 0.0, 1.0
			)
			splinter_streak *= clampf(1.0 - dist * 0.9, 0.0, 1.0)

			var alpha: float = clampf(maxf(core, splinter_streak * 0.85), 0.0, 1.0)
			var red: float = lerpf(0.32, 0.05, core)
			var green: float = lerpf(0.20, 0.03, core)
			var blue: float = lerpf(0.10, 0.02, core)
			albedo_img.set_pixel(x, y, Color(red, green, blue, alpha))

			var rim: float = clampf(1.0 - absf(dist - core_radius) * 9.0, 0.0, 1.0)
			var height: float = clampf(
				0.5 - core * 0.45 + rim * 0.22 + splinter_streak * 0.18, 0.0, 1.0
			)
			bump_img.set_pixel(x, y, Color(height, height, height, 1.0))

	return _save_variant(albedo_img, bump_img, out_dir, "wood_%d" % var_idx, 3.8)


## Bakes one metal bullet impact variation (dark metallic dent + specular ORM rim).
func _bake_metal_variant(noise: FastNoiseLite, var_idx: int, out_dir: String) -> bool:
	noise.seed = 41893 + var_idx * 8191
	var center: Vector2 = Vector2(IMPACT_TEX_SIZE * 0.5, IMPACT_TEX_SIZE * 0.5)
	var max_radius: float = float(IMPACT_TEX_SIZE) * 0.5
	var albedo_img: Image = Image.create_empty(
		IMPACT_TEX_SIZE, IMPACT_TEX_SIZE, false, Image.FORMAT_RGBA8
	)
	var bump_img: Image = Image.create_empty(
		IMPACT_TEX_SIZE, IMPACT_TEX_SIZE, false, Image.FORMAT_RGBA8
	)
	var orm_img: Image = Image.create_empty(
		IMPACT_TEX_SIZE, IMPACT_TEX_SIZE, false, Image.FORMAT_RGBA8
	)

	for y: int in range(IMPACT_TEX_SIZE):
		for x: int in range(IMPACT_TEX_SIZE):
			var offset: Vector2 = Vector2(float(x), float(y)) - center
			var dist: float = offset.length() / max_radius
			var angle: float = atan2(offset.y, offset.x)

			var edge_n: float = noise.get_noise_2d(cos(angle) * 14.0, sin(angle) * 14.0)
			var core_radius: float = 0.23 + edge_n * 0.03
			var core: float = clampf((core_radius - dist) * 28.0, 0.0, 1.0)
			var rim: float = clampf(1.0 - absf(dist - core_radius) * 13.0, 0.0, 1.0)
			var scorch: float = clampf(1.0 - (dist - core_radius) / 0.25, 0.0, 1.0) * 0.45

			var alpha: float = clampf(maxf(maxf(core, rim * 0.9), scorch), 0.0, 1.0)
			var base_tone: float = lerpf(0.14, 0.03, core)
			var rim_tone: float = lerpf(base_tone, 0.62, rim)
			albedo_img.set_pixel(x, y, Color(rim_tone, rim_tone * 1.02, rim_tone * 1.06, alpha))

			var height: float = clampf(0.5 - core * 0.5 + rim * 0.38, 0.0, 1.0)
			bump_img.set_pixel(x, y, Color(height, height, height, 1.0))

			# ORM: R=AO, G=Roughness (low specular rim), B=Metallic.
			var ao: float = lerpf(1.0, 0.35, core)
			var rough: float = lerpf(0.62, 0.16, rim)
			var metal: float = lerpf(0.75, 0.96, maxf(rim, core))
			orm_img.set_pixel(x, y, Color(ao, rough, metal, 1.0))

	if not _save_png(orm_img, out_dir.path_join("metal_%d_orm.png" % var_idx)):
		return false
	return _save_variant(albedo_img, bump_img, out_dir, "metal_%d" % var_idx, 4.5)


## Bakes one dirt bullet divot variation (soft dark soil crater).
func _bake_dirt_variant(noise: FastNoiseLite, var_idx: int, out_dir: String) -> bool:
	noise.seed = 52103 + var_idx * 4999
	var center: Vector2 = Vector2(IMPACT_TEX_SIZE * 0.5, IMPACT_TEX_SIZE * 0.5)
	var max_radius: float = float(IMPACT_TEX_SIZE) * 0.5
	var albedo_img: Image = Image.create_empty(
		IMPACT_TEX_SIZE, IMPACT_TEX_SIZE, false, Image.FORMAT_RGBA8
	)
	var bump_img: Image = Image.create_empty(
		IMPACT_TEX_SIZE, IMPACT_TEX_SIZE, false, Image.FORMAT_RGBA8
	)

	for y: int in range(IMPACT_TEX_SIZE):
		for x: int in range(IMPACT_TEX_SIZE):
			var offset: Vector2 = Vector2(float(x), float(y)) - center
			var dist: float = offset.length() / max_radius
			var clump_n: float = noise.get_noise_2d(
				float(x) * 1.1 + float(var_idx * 23), float(y) * 1.1
			)
			var core_radius: float = 0.28 + clump_n * 0.08
			var core: float = clampf((core_radius - dist) * 14.0, 0.0, 1.0)
			var ring: float = clampf(1.0 - (dist - core_radius) / 0.36, 0.0, 1.0) * 0.65
			var alpha: float = clampf(maxf(core, ring), 0.0, 1.0)

			var r_col: float = lerpf(0.18, 0.06, core)
			var g_col: float = lerpf(0.13, 0.04, core)
			var b_col: float = lerpf(0.08, 0.02, core)
			albedo_img.set_pixel(x, y, Color(r_col, g_col, b_col, alpha))

			var rim: float = clampf(1.0 - absf(dist - core_radius) * 8.0, 0.0, 1.0)
			var height: float = clampf(0.5 - core * 0.42 + rim * 0.2, 0.0, 1.0)
			bump_img.set_pixel(x, y, Color(height, height, height, 1.0))

	return _save_variant(albedo_img, bump_img, out_dir, "dirt_%d" % var_idx, 3.0)


## Bakes one glass impact variation (tight core puncture + pale star fractures).
func _bake_glass_variant(noise: FastNoiseLite, var_idx: int, out_dir: String) -> bool:
	noise.seed = 67411 + var_idx * 3571
	var center: Vector2 = Vector2(IMPACT_TEX_SIZE * 0.5, IMPACT_TEX_SIZE * 0.5)
	var max_radius: float = float(IMPACT_TEX_SIZE) * 0.5
	var albedo_img: Image = Image.create_empty(
		IMPACT_TEX_SIZE, IMPACT_TEX_SIZE, false, Image.FORMAT_RGBA8
	)
	var bump_img: Image = Image.create_empty(
		IMPACT_TEX_SIZE, IMPACT_TEX_SIZE, false, Image.FORMAT_RGBA8
	)

	for y: int in range(IMPACT_TEX_SIZE):
		for x: int in range(IMPACT_TEX_SIZE):
			var offset: Vector2 = Vector2(float(x), float(y)) - center
			var dist: float = offset.length() / max_radius
			var angle: float = atan2(offset.y, offset.x)

			var core: float = clampf((0.12 - dist) * 32.0, 0.0, 1.0)
			var ray_n: float = noise.get_noise_2d(
				cos(angle) * 52.0 + float(var_idx * 41), sin(angle) * 52.0
			)
			var star_crack: float = clampf((absf(ray_n) - 0.5) * 9.0, 0.0, 1.0)
			star_crack *= clampf(1.0 - dist * 1.05, 0.0, 1.0)

			var ring_crack: float = clampf(1.0 - absf(dist - 0.34) * 28.0, 0.0, 1.0) * 0.75
			var alpha: float = clampf(maxf(core, maxf(star_crack, ring_crack)), 0.0, 1.0)
			var tone: float = lerpf(0.84, 0.12, core)
			albedo_img.set_pixel(x, y, Color(tone * 0.94, tone * 0.98, tone, alpha * 0.85))

			var height: float = clampf(0.5 - core * 0.4 + star_crack * 0.3, 0.0, 1.0)
			bump_img.set_pixel(x, y, Color(height, height, height, 1.0))

	return _save_variant(albedo_img, bump_img, out_dir, "glass_%d" % var_idx, 3.5)


## Converts bump map to normal map and saves both albedo and normal PNGs.
func _save_variant(
	albedo_img: Image, bump_img: Image, out_dir: String, prefix: String, bump_strength: float
) -> bool:
	bump_img.bump_map_to_normal_map(bump_strength)
	var albedo_path: String = out_dir.path_join("%s_albedo.png" % prefix)
	var normal_path: String = out_dir.path_join("%s_normal.png" % prefix)
	return _save_png(albedo_img, albedo_path) and _save_png(bump_img, normal_path)


## Saves [param img] to [param abs_path] and reports an error on failure.
func _save_png(img: Image, abs_path: String) -> bool:
	var err: Error = img.save_png(abs_path)
	if err != OK:
		push_error("BakeDecalTextures: Failed to save %s (error %d)." % [abs_path, err])
		return false
	return true
