## Process-wide shared tileable 32x32x32 RGBA8 3D curl+FBM noise LUT for volumetric fog shaders.
@tool
class_name VolumetricNoiseLut
extends RefCounted

## Pre-allocated uniform [StringName] for the shared tileable 3D curl+FBM noise LUT.
const PARAM_NOISE_LUT: StringName = &"noise_lut"

## Cubic resolution of the shared RGBA8 3D noise LUT (32^3 * 4 bytes = 128 KiB VRAM).
const NOISE_LUT_SIZE: int = 32

## Maximum curl vector magnitude encoded into RGB [0, 1] channels of the 3D LUT.
const NOISE_LUT_CURL_RANGE: float = 1.5

## Process-wide cached tileable 32x32x32 RGBA8 3D noise LUT shared across volumetric fog systems.
static var _shared_noise_lut: ImageTexture3D = null


## Returns the process-wide cached tileable 32x32x32 RGBA8 3D noise LUT (curl RGB + FBM A).
static func get_shared_noise_lut() -> ImageTexture3D:
	if _shared_noise_lut == null:
		_shared_noise_lut = _build_noise_lut_3d()
	return _shared_noise_lut


## Builds a tileable 32x32x32 RGBA8 [ImageTexture3D] packing periodic divergence-free curl
## vectors in RGB and periodic 3-octave FBM density in A (128 KiB VRAM, no mipmaps).
static func _build_noise_lut_3d() -> ImageTexture3D:
	var n: int = NOISE_LUT_SIZE
	var slices: Array[Image] = _build_noise_lut_slices()
	var tex: ImageTexture3D = ImageTexture3D.new()
	tex.create(Image.FORMAT_RGBA8, n, n, n, false, slices)
	return tex


## Generates the 32 RGBA8 depth slices for the tileable 3D curl+FBM noise LUT.
static func _build_noise_lut_slices() -> Array[Image]:
	var n: int = NOISE_LUT_SIZE
	var n2: int = n * n
	var mask: int = n - 1

	# Build two independent period-4 scalar 3D fields for divergence-free curl = grad(A) x grad(B).
	var field_a: PackedFloat32Array = _sample_periodic_field(n, 4, Vector3.ZERO)
	var field_b: PackedFloat32Array = _sample_periodic_field(n, 4, Vector3(31.4, 47.2, 19.8))

	# Build periodic 3-octave FBM in [0.0, 0.908875] using periods 4, 8, and 16.
	var oct0: PackedFloat32Array = _sample_periodic_field(n, 4, Vector3(5.3, 11.7, 2.9))
	var oct1: PackedFloat32Array = _sample_periodic_field(n, 8, Vector3(13.7, 29.3, 7.1))
	var oct2: PackedFloat32Array = _sample_periodic_field(n, 16, Vector3(27.4, 58.6, 14.2))

	# Central finite difference divisor: 2 * (period / n) = 2 * (4 / 32) = 0.25 -> inv = 4.0.
	var inv_two_dx: float = float(n) / 8.0
	var inv_curl_range: float = 0.5 / NOISE_LUT_CURL_RANGE
	var slices: Array[Image] = []
	slices.resize(n)

	for z: int in range(n):
		var slice_bytes: PackedByteArray = PackedByteArray()
		slice_bytes.resize(n2 * 4)
		var zm: int = ((z - 1) & mask) * n2
		var zp: int = ((z + 1) & mask) * n2
		var z0: int = z * n2
		var byte_idx: int = 0

		for y: int in range(n):
			var ym: int = ((y - 1) & mask) * n
			var yp: int = ((y + 1) & mask) * n
			var y0: int = y * n

			for x: int in range(n):
				var xm: int = (x - 1) & mask
				var xp: int = (x + 1) & mask
				var idx: int = z0 + y0 + x

				var gax: float = (field_a[z0 + y0 + xp] - field_a[z0 + y0 + xm]) * inv_two_dx
				var gay: float = (field_a[z0 + yp + x] - field_a[z0 + ym + x]) * inv_two_dx
				var gaz: float = (field_a[zp + y0 + x] - field_a[zm + y0 + x]) * inv_two_dx

				var gbx: float = (field_b[z0 + y0 + xp] - field_b[z0 + y0 + xm]) * inv_two_dx
				var gby: float = (field_b[z0 + yp + x] - field_b[z0 + ym + x]) * inv_two_dx
				var gbz: float = (field_b[zp + y0 + x] - field_b[zm + y0 + x]) * inv_two_dx

				var cx: float = gay * gbz - gaz * gby
				var cy: float = gaz * gbx - gax * gbz
				var cz: float = gax * gby - gay * gbx

				var fbm: float = oct0[idx] * 0.55 + oct1[idx] * 0.2475 + oct2[idx] * 0.111375

				slice_bytes[byte_idx] = clampi(
					int(roundf((cx * inv_curl_range + 0.5) * 255.0)), 0, 255
				)
				slice_bytes[byte_idx + 1] = clampi(
					int(roundf((cy * inv_curl_range + 0.5) * 255.0)), 0, 255
				)
				slice_bytes[byte_idx + 2] = clampi(
					int(roundf((cz * inv_curl_range + 0.5) * 255.0)), 0, 255
				)
				slice_bytes[byte_idx + 3] = clampi(int(roundf(fbm * 255.0)), 0, 255)
				byte_idx += 4

		slices[z] = Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, slice_bytes)

	return slices


## Samples a periodic trilinear smoothstep 3D value-noise lattice of [param period] onto an
## [param grid_size]^3 grid with zero boundary seams.
static func _sample_periodic_field(
	grid_size: int, period: int, seed_offset: Vector3
) -> PackedFloat32Array:
	var p2: int = period * period
	var lattice: PackedFloat32Array = PackedFloat32Array()
	lattice.resize(p2 * period)
	for lz: int in range(period):
		for ly: int in range(period):
			var row_base: int = lz * p2 + ly * period
			for lx: int in range(period):
				lattice[row_base + lx] = _periodic_hash31(lx, ly, lz, seed_offset)

	var idx0: PackedInt32Array = PackedInt32Array()
	var idx1: PackedInt32Array = PackedInt32Array()
	var frac: PackedFloat32Array = PackedFloat32Array()
	idx0.resize(grid_size)
	idx1.resize(grid_size)
	frac.resize(grid_size)

	var step_scale: float = float(period) / float(grid_size)
	for i: int in range(grid_size):
		var pos: float = float(i) * step_scale
		var i0: int = int(floorf(pos)) % period
		var f: float = pos - floorf(pos)
		idx0[i] = i0
		idx1[i] = (i0 + 1) % period
		frac[i] = f * f * (3.0 - 2.0 * f)

	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(grid_size * grid_size * grid_size)
	var out_idx: int = 0
	for z: int in range(grid_size):
		var z0_off: int = idx0[z] * p2
		var z1_off: int = idx1[z] * p2
		var fz: float = frac[z]
		for y: int in range(grid_size):
			var y0_off: int = idx0[y] * period
			var y1_off: int = idx1[y] * period
			var fy: float = frac[y]
			var zy00: int = z0_off + y0_off
			var zy10: int = z0_off + y1_off
			var zy01: int = z1_off + y0_off
			var zy11: int = z1_off + y1_off
			for x: int in range(grid_size):
				var x0: int = idx0[x]
				var x1: int = idx1[x]
				var fx: float = frac[x]
				var nx00: float = lerpf(lattice[zy00 + x0], lattice[zy00 + x1], fx)
				var nx10: float = lerpf(lattice[zy10 + x0], lattice[zy10 + x1], fx)
				var nx01: float = lerpf(lattice[zy01 + x0], lattice[zy01 + x1], fx)
				var nx11: float = lerpf(lattice[zy11 + x0], lattice[zy11 + x1], fx)
				var nxy0: float = lerpf(nx00, nx10, fy)
				var nxy1: float = lerpf(nx01, nx11, fy)
				out[out_idx] = lerpf(nxy0, nxy1, fz)
				out_idx += 1
	return out


## Deterministic 3D lattice hash returning a value in [0.0, 1.0).
static func _periodic_hash31(ix: int, iy: int, iz: int, seed_offset: Vector3) -> float:
	var px: float = fposmod((float(ix) + seed_offset.x) * 443.897, 1.0)
	var py: float = fposmod((float(iy) + seed_offset.y) * 441.423, 1.0)
	var pz: float = fposmod((float(iz) + seed_offset.z) * 437.195, 1.0)
	var d: float = px * (py + 19.19) + py * (pz + 19.19) + pz * (px + 19.19)
	px += d
	py += d
	pz += d
	return fposmod((px + py) * pz, 1.0)
