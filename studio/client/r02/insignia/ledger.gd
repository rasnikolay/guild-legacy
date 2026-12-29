extends RefCounted
## Внутри строки 24×24. Суммы, условие выдачи и доступный текст задаёт экран.
const Art := preload("res://r02/gear/art.gd")
const Marks := preload("res://r02/insignia/marks.gd")
const INK := Color("091722")
const LIGHT := Color("ffe3a3")
const ICE := Color("adede0")
const GLYPHS := {
	"shield": '<path fill="#ffe5ae" d="M1 4L10 1L19 4L15 7L19 8L17 14L10 19L3 14Z"/><path fill="#865034" d="M4 6L9 4V15L5 12Z"/><path fill="#35465d" d="M11 4L15 5L12 8L16 10L15 12L11 15Z"/>',
	# A through-cut remains visible at 1× even without the forecast colour.
	"shield_open": '<path fill="#ffe5ae" d="M1 4L9 1L6 9L10 10L5 16L2 13ZM14 2L19 4L18 13L10 19L15 9L11 8Z"/><path fill="#865034" d="M3 5L6 4L4 10L7 11L5 13L4 12Z"/><path fill="#35465d" d="M15 5L17 6L16 11L14 7Z"/>',
	"danger": '<path fill="#ffae80" d="M10 1L19 17H1Z"/><path fill="#091722" d="M9 6H11V11H9ZM9 13H11V15H9Z"/>',
	"choice": '<path stroke="#ffe3a3" stroke-width="2.2" fill="none" d="M10 18V12L4 8V4M10 12L16 8V4"/><circle fill="#ffe3a3" cx="4" cy="4" r="2.4"/><circle fill="#ffe3a3" cx="16" cy="4" r="2.4"/>',
}
static var _icons: Dictionary[String, Texture2D] = {}


static func mark(canvas: CanvasItem, at: Vector2, kind: String, forecast: bool) -> void:
	var stamp := icon(kind, forecast)
	if stamp != null:
		canvas.draw_texture_rect(stamp, Rect2(at - Vector2(12,12), Vector2(24,24)), false)


# RichTextLabel.add_image(stamp, 24, 24). Both hosts sample the same 2× art.
static func icon(kind: String, forecast: bool) -> Texture2D:
	var key := kind + ("?" if forecast else "!")
	if _icons.has(key):
		return _icons[key]
	var glyph := _glyph(kind)
	if glyph == null:
		return null
	var face := Image.create_empty(48, 48, false, Image.FORMAT_RGBA8)
	face.fill(Color.TRANSPARENT)
	face.fill_rect(Rect2i(2,2,44,44), INK)
	face.blend_rect(glyph, Rect2i(0,0,40,40), Vector2i(4,4))
	var rim := LIGHT if forecast else ICE
	for edge: int in [1,43]:
		face.fill_rect(Rect2i(1,edge,46,4), rim)
		face.fill_rect(Rect2i(edge,1,4,46), rim)
		if forecast:
			# Restore the backing, leaving an eleven-pixel break at 1×.
			face.fill_rect(Rect2i(13,edge,22,4), INK)
			face.fill_rect(Rect2i(edge,13,4,22), INK)
	var stamp := ImageTexture.create_from_image(face)
	_icons[key] = stamp
	return stamp


static func _glyph(kind: String) -> Image:
	if GLYPHS.has(kind):
		var image := Image.new()
		var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40" viewBox="0 0 20 20">%s</svg>' % GLYPHS[kind]
		if image.load_svg_from_string(svg) != OK:
			return null
		return image
	var source: Texture2D
	match kind:
		"gold", "metal", "alloy", "xp":
			source = Art.material(kind)
		"focus":
			source = Marks.texture(kind)
		_:
			return null
	if source == null:
		return null
	var pixels := source.get_image()
	if pixels == null or pixels.is_empty():
		return null
	if pixels.is_compressed() and pixels.decompress() != OK:
		return null
	pixels.convert(Image.FORMAT_RGBA8)
	pixels.resize(40,40,Image.INTERPOLATE_LANCZOS)
	return pixels
