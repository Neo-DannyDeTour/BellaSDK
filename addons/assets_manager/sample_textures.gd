@tool
extends RefCounted

const NAMES = [
	"White", "Black", "Checkerboard", "Stripes", "Grid", "Polka dots",
	"Rings", "Spiral", "Rainbow", "Gradient", "Radial gradient", "Noise",
	"Clouds", "Marble", "Wood", "Cells", "Bricks", "Waves", "Crosshatch", "Flame"
]
const SIZE := 96


static func create(index: int) -> ImageTexture:
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = 24680
	noise.frequency = 0.045
	if index == 15:
		noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	for y in SIZE:
		for x in SIZE:
			var u := (float(x) + 0.5) / SIZE
			var v := (float(y) + 0.5) / SIZE
			var dx := u - 0.5
			var dy := v - 0.5
			var radius := Vector2(dx, dy).length()
			var angle := atan2(dy, dx)
			var color := Color.WHITE
			match index:
				1: color = Color.BLACK
				2: color = Color(0.9, 0.9, 0.9) if (int(x / 12) + int(y / 12)) % 2 == 0 else Color(0.2, 0.24, 0.3)
				3: color = Color(0.15, 0.3, 0.8) if int(x / 8) % 2 == 0 else Color(0.95, 0.8, 0.2)
				4: color = Color(0.9, 0.9, 0.9) if x % 16 < 2 or y % 16 < 2 else Color(0.08, 0.12, 0.18)
				5: color = Color(0.95, 0.35, 0.3) if Vector2((x % 24) - 12, (y % 24) - 12).length() < 7.0 else Color(0.12, 0.05, 0.16)
				6:
					var ring := 0.5 + 0.5 * cos(radius * 65.0)
					color = Color(ring, ring, ring)
				7:
					var swirl := 0.5 + 0.5 * sin(angle * 5.0 + radius * 45.0)
					color = Color(0.2 + 0.8 * swirl, 0.1, 0.9 - 0.7 * swirl)
				8: color = Color.from_hsv(u, 0.85, 0.95)
				9: color = Color(u, v, 1.0 - u)
				10:
					var gradient := clampf(1.0 - radius * 1.8, 0.0, 1.0)
					color = Color(gradient, gradient, gradient)
				11:
					var random := fposmod(sin(float(x * 127 + y * 311)) * 43758.5453, 1.0)
					color = Color(random, random, random)
				12:
					var cloud := clampf(0.5 + noise.get_noise_2d(x, y), 0.0, 1.0)
					color = Color(0.18 + cloud * 0.7, 0.3 + cloud * 0.65, 0.45 + cloud * 0.55)
				13:
					var vein := pow(absf(sin(u * 18.0 + noise.get_noise_2d(x, y) * 5.0)), 8.0)
					color = Color(0.85 - vein * 0.55, 0.86 - vein * 0.55, 0.84 - vein * 0.5)
				14:
					var grain := 0.5 + 0.5 * sin(radius * 80.0 + noise.get_noise_2d(x, y) * 5.0)
					color = Color(0.3 + grain * 0.45, 0.12 + grain * 0.25, 0.04 + grain * 0.12)
				15:
					var cell := absf(noise.get_noise_2d(x * 1.6, y * 1.6))
					color = Color(0.12 + cell, 0.7 - cell * 0.5, 0.35 + cell * 0.5)
				16:
					var row := int(y / 16)
					var mortar := y % 16 < 2 or (x + (row % 2) * 12) % 24 < 2
					color = Color(0.78, 0.75, 0.65) if mortar else Color(0.58, 0.19, 0.12)
				17:
					var wave := 0.5 + 0.5 * sin(v * 40.0 + sin(u * 18.0) * 2.0)
					color = Color(0.03, 0.2 + wave * 0.55, 0.45 + wave * 0.55)
				18:
					var hatch := (x + y) % 14 < 2 or (x - y + SIZE * 2) % 14 < 2
					color = Color(0.12, 0.12, 0.12) if hatch else Color(0.9, 0.85, 0.7)
				19:
					var fire := clampf((1.0 - v) * 0.6 + noise.get_noise_2d(x, y) * 0.5 + 0.25, 0.0, 1.0)
					color = Color(clampf(fire * 2.0, 0.0, 1.0), clampf(fire * 2.0 - 0.5, 0.0, 1.0), clampf(fire * 3.0 - 2.0, 0.0, 1.0))
			image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)
