extends RefCounted

const ATLAS := preload("emblems.svg")
const KINDS := ["gear", "bag", "search", "compare", "pin", "forge"]
static var _sheet: Image
static var _icons := {}


static func icon(kind: String, pixels: int) -> Texture2D:
	var index := KINDS.find(kind)
	if index < 0 or pixels <= 0: return null
	var key := Vector2i(index, pixels)
	if not _icons.has(key):
		if _sheet == null: _sheet = ATLAS.get_image()
		# Уменьшаем только свой квадрат, чтобы в кромку не попал соседний знак.
		var side := _sheet.get_height()
		var image := _sheet.get_region(Rect2i(index * side, 0, side, side))
		image.resize(pixels, pixels, Image.INTERPOLATE_LANCZOS)
		_icons[key] = ImageTexture.create_from_image(image)
	return _icons[key]
