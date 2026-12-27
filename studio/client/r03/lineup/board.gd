extends Control

const PAPER := Color("#f8ecd5")
const SOFT := Color("#bed2d8")
const GOLD := Color("#ebc58a")
const INK := Color("#091219")
const BRASS := Color("#9c764c")
const PLACES := ["F1", "F2", "B1", "B2", "B3"]
const BOXES := [
	Rect2(586, 168, 228, 120), Rect2(842, 168, 228, 120),
	Rect2(458, 366, 228, 120), Rect2(714, 366, 228, 120), Rect2(970, 366, 228, 120),
]

var _serif := SystemFont.new()
var _initial := PackedStringArray()
var _count := ""
var _state := ""
var _empty := true


func _ready() -> void:
	_serif.font_names = PackedStringArray(["Georgia", "Times New Roman", "serif"])
	_serif.font_weight = 700


func update_board(initial: PackedStringArray, count: String, state: String, empty: bool) -> void:
	_initial = initial
	_count = count
	_state = state
	_empty = empty
	queue_redraw()


func _caption(x: int, y: int, title: String, px: int, color: Color = PAPER,
		width: int = -1, serif: bool = false) -> void:
	var face: Font = _serif if serif else get_theme_default_font()
	var align := HORIZONTAL_ALIGNMENT_CENTER if width > 0 else HORIZONTAL_ALIGNMENT_LEFT
	draw_string(face, Vector2(x, y + 2), title, align, width, px, INK)
	draw_string(face, Vector2(x, y), title, align, width, px, color)


func _diamond(at: Vector2, radius: float, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array([at + Vector2.UP * radius, at + Vector2.RIGHT * radius,
		at + Vector2.DOWN * radius, at + Vector2.LEFT * radius]), color)


func _pennant() -> void:
	draw_colored_polygon(PackedVector2Array([Vector2(39, 21), Vector2(81, 21), Vector2(79, 69),
		Vector2(60, 59), Vector2(41, 69)]), Color("#8c412b"))
	draw_colored_polygon(PackedVector2Array([Vector2(60, 21), Vector2(81, 21), Vector2(79, 69),
		Vector2(60, 59)]), Color("#602e22"))
	draw_line(Vector2(35, 20), Vector2(85, 20), GOLD, 3)
	draw_line(Vector2(43, 24), Vector2(45, 62), BRASS, 2)
	draw_line(Vector2(77, 24), Vector2(75, 62), BRASS, 2)
	for point in [Vector2(54, 35), Vector2(66, 35), Vector2(49, 47), Vector2(60, 47), Vector2(71, 47)]:
		_diamond(point, 4, GOLD)


func _landscape() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 531
	var moon := Vector2(518, 167)
	draw_rect(Rect2(408, 96, 840, 426), Color("#213643"))
	for i in 28:
		draw_circle(moon, 25 + i * 2.8, Color("#bde3ed08"))
	draw_circle(moon, 24, Color("#ccdee0"), true, -1.0, true)
	for i in 45:
		var point := Vector2(rng.randf_range(418, 1160), rng.randf_range(110, 211))
		draw_line(point, point + Vector2(rng.randf_range(16, 72), -2), Color("#acccd519"), 2)
	var shades := [Color("#445d6a"), Color("#2f4957"), Color("#1a313e"), Color("#11242e")]
	for layer in shades.size():
		var ridge := PackedVector2Array()
		for i in 141:
			var rise := 22.0 * sin(i * 0.13 + layer) + 10.0 * cos(i * 0.27 - layer)
			var y := 202.0 + layer * 50 + rise + rng.randf_range(-6, 6)
			ridge.append(Vector2(408 + i * 6, y))
		draw_polyline(ridge, Color("#7994a477"), 3, true)
		ridge.append(Vector2(1248, 522))
		ridge.append(Vector2(408, 522))
		draw_colored_polygon(ridge, shades[layer])
	for i in 360:
		var p := Vector2(rng.randf_range(412, 1210), rng.randf_range(102, 517))
		draw_line(p, p + Vector2(rng.randf_range(2, 33), -1), Color("#cbd4bf0c"))
	for x in [700, 956]:
		for side in [-1, 1]:
			var end := Vector2(x + side * 128, 366)
			draw_dashed_line(Vector2(x, 288), end, Color("#e4c69087"), 2, 5)
	for y in [135, 332]:
		draw_line(Vector2(612, y), Vector2(725, y), BRASS)
		draw_line(Vector2(931, y), Vector2(1044, y), BRASS)
		_diamond(Vector2(725, y), 4, GOLD)
		_diamond(Vector2(931, y), 4, GOLD)


func _draw() -> void:
	_pennant()
	_caption(102, 59, "Строй отряда", 39, PAPER, -1, true)
	_caption(637, 53, "Tab и стрелки   ·   Выбор          Enter   ·   Действие          Esc   ·   Отмена", 17, SOFT)
	for y in [80, 616]:
		draw_line(Vector2(32, y), Vector2(1248, y), BRASS)
		for x in [32, 1248]:
			_diamond(Vector2(x, y), 5, GOLD)
	draw_rect(Rect2(32, 96, 360, 426), Color("#102029"))
	_landscape()
	for box: Rect2 in [Rect2(32, 96, 360, 426), Rect2(408, 96, 840, 426)]:
		draw_rect(box, Color("#687980"), false, 1)
		draw_rect(box.grow(-5), Color("#946b3e92"), false, 1)
	_caption(52, 141, "Участники", 26, PAPER, -1, true)
	_caption(284, 140, _count, 19, GOLD, 86)
	if _empty:
		_caption(52, 262, "Нет доступных участников", 18, SOFT, 320)
	_caption(408, 143, "Передний ряд", 23, PAPER, 840, true)
	_caption(408, 340, "Задний ряд", 23, PAPER, 840, true)
	draw_line(Vector2(52, 427), Vector2(372, 427), BRASS)
	_caption(52, 451, "Исходный строй", 17, SOFT, 320)
	for i in _initial.size():
		var x: int = 52 + i * 64
		_caption(x, 476, PLACES[i], 15, SOFT, 64)
		_caption(x, 502, _initial[i], 20, GOLD, 64)
	_caption(219, 667, _state, 19, GOLD)
