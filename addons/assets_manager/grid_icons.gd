@tool
extends RefCounted

const ICONS := {
	"Folders": ["#a47730", '<path d="M12 24h19l5 6h24v23H12z"/><path d="M12 30h48"/>'],
	"Images": ["#3c806d", '<rect x="14" y="17" width="44" height="38" rx="3"/><circle cx="26" cy="28" r="4"/><path d="M17 51l12-12 8 7 8-10 10 15"/>'],
	"3D": ["#536fa9", '<path d="M36 13l20 11v24L36 59 16 48V24zM16 24l20 11 20-11M36 35v24"/>'],
	"2D": ["#6587a7", '<path d="M14 48l8-27 25-6 12 23-22 18z"/><circle cx="22" cy="21" r="2"/><circle cx="47" cy="15" r="2"/><circle cx="59" cy="38" r="2"/><circle cx="37" cy="56" r="2"/>'],
	"Sound": ["#9a668b", '<path d="M15 31h9l11-9v28L24 41h-9zM42 28c6 4 6 12 0 16M48 22c10 7 10 21 0 28"/>'],
	"Video": ["#a46458", '<rect x="12" y="18" width="48" height="36" rx="3"/><path d="M18 18v36M54 18v36M12 27h6M12 45h6M54 27h6M54 45h6M30 27l14 9-14 9z"/>'],
	"Font": ["#708ca3", '<path d="M17 53l15-36h7l15 36M22 43h27M14 53h10M48 53h10"/>'],
	"Scenes": ["#7080a5", '<rect x="27" y="13" width="18" height="13" rx="2"/><rect x="11" y="46" width="18" height="13" rx="2"/><rect x="43" y="46" width="18" height="13" rx="2"/><path d="M36 26v10M20 46V36h32v10"/>'],
	"Scripts": ["#518a6c", '<path d="M25 14h25l7 7v38H25zM50 14v8h7M33 31l-6 5 6 5M49 31l6 5-6 5M44 28l-6 16"/>'],
	"Shaders": ["#966ca5", '<path d="M36 12l5 15 15 5-15 5-5 15-5-15-15-5 15-5zM53 45l2 5 5 2-5 2-2 5-2-5-5-2 5-2z"/>'],
	"Resources": ["#6b8190", '<path d="M21 13h23l11 11v35H21zM44 13v11h11M28 34h20M28 41h20M28 48h14"/>'],
	"Materials": ["#ae7958", '<circle cx="36" cy="36" r="22"/><path d="M15 36h42M36 14c-11 11-11 33 0 44M36 14c11 11 11 33 0 44"/>'],
	"Particles": ["#a577a5", '<path d="M36 27v18M27 36h18M29 29l14 14M43 29L29 43"/><circle cx="18" cy="19" r="2"/><circle cx="54" cy="20" r="3"/><circle cx="17" cy="52" r="3"/><circle cx="54" cy="53" r="2"/>'],
	"Animations": ["#8b78ae", '<circle cx="36" cy="36" r="21"/><path d="M36 23v14l10 7M36 12v5M36 55v5M12 36h5M55 36h5"/>'],
	"Tiles": ["#79965c", '<rect x="14" y="14" width="18" height="18" rx="2"/><rect x="40" y="14" width="18" height="18" rx="2"/><rect x="14" y="40" width="18" height="18" rx="2"/><rect x="40" y="40" width="18" height="18" rx="2"/>'],
	"Physics": ["#a36f5e", '<path d="M36 12l19 8v14c0 12-8 21-19 26-11-5-19-14-19-26V20zM26 36l7 7 14-16"/>'],
	"Navigation": ["#51938c", '<path d="M16 52l12-32 10 20 18-21-9 34zM28 20l10 20M38 40l9 13"/>'],
	"Environment": ["#658f81", '<circle cx="36" cy="36" r="22"/><path d="M19 48l11-14 8 9 6-7 10 12M42 25h.1"/>'],
	"ZIP": ["#a48756", '<path d="M20 13h25l9 9v37H20zM45 13v10h9M34 14v6h6v6h-6v6h6v6h-6v6h6v6h-6v7"/>'],
	"Other": ["#74808d", '<path d="M20 13h25l9 9v37H20zM45 13v10h9M29 36h16M29 43h16M29 50h10"/>'],
}


static func create(kind: String, pixel_size: int) -> Texture2D:
	var icon: Array = ICONS.get(kind, ICONS["Other"])
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="72" height="72" viewBox="0 0 72 72"><rect x="3" y="3" width="66" height="66" rx="10" fill="%s"/><g fill="none" stroke="#f7f9fc" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round">%s</g></svg>' % [icon[0], icon[1]]
	var image := Image.new()
	var error := image.load_svg_from_string(svg, float(pixel_size) / 72.0)
	if error != OK:
		push_error("Cannot render grid SVG icon %s: %s" % [kind, error_string(error)])
		return null
	return ImageTexture.create_from_image(image)
