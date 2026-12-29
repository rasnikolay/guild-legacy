extends Control

# В личном листе показываем тот же погрудный портрет, что в меню героев.
const UI := preload("res://studio/design/ui.gd")
const Portraits := preload("res://actors/portraits/portraits.gd")
const GOLD := preload("res://studio/design/resources/gold.svg")
const SEAL := preload("res://r02/progress/seal.svg")
const SHADE := Color("0b1c22")
var portrait: Texture2D
static var _light: GradientTexture2D


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	clip_contents = true


func present(id: String, caption: String) -> void:
	portrait = Portraits.get_portrait(int(id)) if id.is_valid_int() else null
	accessibility_name = caption if portrait else ""
	queue_redraw()


static func glow(canvas: CanvasItem, at: Vector2, radius: float, color: Color) -> void:
	if _light == null:
		_light = GradientTexture2D.new()
		_light.width = 512
		_light.height = 512
		_light.fill = GradientTexture2D.FILL_RADIAL
		_light.fill_from = Vector2(0.5, 0.5)
		_light.fill_to = Vector2(1.0, 0.5)
		_light.gradient = Gradient.new()
		_light.gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0)])
	canvas.draw_texture_rect(_light, Rect2(at - Vector2.ONE * radius, Vector2.ONE * 2 * radius), false, color)


static func _gem(canvas: CanvasItem, at: Vector2, r: float) -> void:
	canvas.draw_colored_polygon(PackedVector2Array([at + Vector2.UP * r, at + Vector2.RIGHT * r * 0.68,
			at + Vector2.DOWN * r, at + Vector2.LEFT * r * 0.68]), UI.GOLD)


func _draw() -> void:
	var compact := size.y <= 160
	var side := minf(size.y - 4, size.x + 14)
	var center := Vector2(size.x / 2, side * 0.53)
	draw_rect(Rect2(Vector2.ZERO, size), SHADE)
	glow(self, center, side * 0.84, Color("4a9380e6"))
	glow(self, center + Vector2(-0.15, -0.23) * side, side * 0.52, Color("ffc071bb"))
	for r: float in [0.435, 0.458]:
		draw_arc(center, side * r, 0, TAU, 120, Color("d8bb7e88"), 1, true)
	for i in 48:
		var ray := Vector2.from_angle(i * TAU / 48)
		if i % 6 == 0:
			_gem(self, center + ray * side * 0.458, side * 0.024)
		else:
			draw_line(center + ray * side * 0.436, center + ray * side * 0.455, Color("d8bb7e66"), 1, true)
	if portrait:
		draw_texture_rect(portrait, Rect2(center.x - side / 2, center.y - side / 2, side, side), false)
	var top := side * (0.79 if compact else 0.62)
	draw_polygon(PackedVector2Array([Vector2(0, top), Vector2(size.x, top),
			Vector2(size.x, side * 1.03), Vector2(0, side * 1.03)]),
			PackedColorArray([Color(SHADE, 0), Color(SHADE, 0), SHADE, SHADE]))
	if not compact:
		draw_rect(Rect2(0, side * 1.03, size.x, size.y - side * 1.03), SHADE)
		var at := Vector2(center.x, size.y - 12)
		for direction in [-1, 1]:
			draw_line(at + Vector2(12 * direction, 0), at + Vector2(side * 0.32 * direction, 0), Color("a5875077"), 1)
		_gem(self, at, 5)


static func stat(canvas: CanvasItem, at: Vector2, health: bool, tone: Color, factor := 1.0) -> void:
	canvas.draw_set_transform(at, 0, Vector2.ONE * factor)
	if health:
		canvas.draw_polyline(PackedVector2Array([Vector2(0, 10), Vector2(-10, 0), Vector2(-10, -6), Vector2(-6, -9),
				Vector2(-3, -9), Vector2(0, -6), Vector2(3, -9), Vector2(6, -9), Vector2(10, -6), Vector2(10, 0), Vector2(0, 10)]), tone, 1.7, true)
		canvas.draw_polyline(PackedVector2Array([Vector2(-6, 0), Vector2(-2, 0), Vector2(0, -3),
				Vector2(2, 2), Vector2(3, 0), Vector2(6, 0)]), tone, 1.3, true)
	else:
		canvas.draw_polyline(PackedVector2Array([Vector2(-7, 3), Vector2(6, -10), Vector2(11, -11),
				Vector2(10, -6), Vector2(-3, 7), Vector2(-7, 3)]), tone, 1.6, true)
		canvas.draw_line(Vector2(-10, 0), Vector2(0, 10), tone, 2, true)
		canvas.draw_line(Vector2(-6, 6), Vector2(-11, 11), tone, 2, true)
		canvas.draw_circle(Vector2(-11, 11), 2, tone, true, -1, true)
	canvas.draw_set_transform(Vector2.ZERO, 0)


static func emblem(canvas: CanvasItem, at: Vector2, factor: float) -> void:
	canvas.draw_set_transform(at, 0, Vector2.ONE * factor)
	glow(canvas, Vector2.ZERO, 142, Color("82ddbd7b"))
	for r in [46, 50, 59]:
		canvas.draw_arc(Vector2.ZERO, r, 0, TAU, 100, UI.GOLD if r == 50 else Color("af9165a0"), 1.3, true)
	for i in 24:
		var ray := Vector2.from_angle(i * TAU / 24)
		canvas.draw_line(ray * 54, ray * 58, UI.BRONZE, 1, true)
		if i % 6 == 0: _gem(canvas, ray * 59, 5)
	for dir in [-1, 1]:
		var stem := Vector2(dir * 34, 40)
		for i in 6:
			var end := stem + Vector2(15 * dir, -2 - i * 3)
			canvas.draw_line(stem, end, UI.GOLD, 1.5, true)
			for side in [-1, 1]:
				var base := stem.lerp(end, 0.35)
				var tip := base + Vector2(dir * (9 + side * 7), side * 15 - i)
				var normal := (tip - base).orthogonal().normalized() * 3.5
				var mid := base.lerp(tip, 0.43)
				canvas.draw_colored_polygon(PackedVector2Array([base, mid + normal, tip, mid - normal]), Color("cda562"))
				canvas.draw_line(base, tip, UI.GOLD, 1, true)
			stem=end
		_gem(canvas, stem + Vector2(dir * 7, -7), 4)
	canvas.draw_arc(Vector2(0, -7), 13, PI, TAU, 40, UI.GOLD, 3, true)
	canvas.draw_style_box(UI.box(Color("514328"), UI.GOLD, 2), Rect2(-20, -8, 40, 31))
	canvas.draw_circle(Vector2(0, 4), 4, UI.FOCUS, true, -1, true)
	canvas.draw_line(Vector2(0, 4), Vector2(0, 14), UI.FOCUS, 3, true)
	canvas.draw_set_transform(Vector2.ZERO, 0)
