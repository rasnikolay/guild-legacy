extends RefCounted

## У места и карточки книги одна палитра. Меняется только краска под знаком
## и подписями. Фокус, нажатие и содержимое обновляет сама кнопка.
const UI := preload("res://studio/design/ui.gd")
const Art := preload("res://r02/progress/personal_art.gd")
const SELECT := 0.16
const HOVER := 0.13
const WRITE := 0.18
var selection := 0.0
var hover := 0.0
var _selected := 0.0
var _hot := 0.0
var _elapsed := WRITE
var _from := Color.TRANSPARENT
var _tone := UI.GOOD
var _panel := UI.curved_box(UI.FIELD, UI.RULE, 16)


func _init() -> void:
	_panel.shadow_size = 5
	_panel.shadow_color = Color("00071066")
	_panel.shadow_offset = Vector2(0, 3)


func aim(chosen: bool, over: bool, immediate: bool) -> void:
	_selected = 1.0 if chosen else 0.0
	_hot = 1.0 if over else 0.0
	if immediate:
		selection = _selected
		hover = _hot
		_elapsed = WRITE


func moving() -> bool:
	return selection != _selected or hover != _hot or _elapsed < WRITE


func advance(delta: float) -> void:
	selection = move_toward(selection, _selected, delta / SELECT)
	hover = move_toward(hover, _hot, delta / HOVER)
	_elapsed = minf(WRITE, _elapsed + delta)


func changed_place(cleared: bool) -> void:
	# При быстрой правке того же места продолжаем с уже видимого оттенка.
	_from = accent()
	_tone = UI.GOLD if cleared else UI.GOOD
	_elapsed = 0.0


func accent() -> Color:
	var phase := _elapsed / WRITE
	var color := _from.lerp(_tone, smoothstep(0.0, 0.4, phase))
	color.a *= 1.0 - smoothstep(0.4, 1.0, phase)
	return color


func weight() -> float:
	return smoothstep(0.0, 1.0, selection)


func paint(card: Button, place: bool) -> void:
	var chosen := weight()
	var heat := smoothstep(0.0, 1.0, hover)
	var fill := Color("183541") if place else Color("0a202c")
	var edge := Color("647780") if place else UI.RULE
	_panel.bg_color = fill.lerp(Color("433421"), chosen).lightened(0.08 * heat)
	_panel.border_color = edge.lerp(UI.GOLD, minf(1.0, chosen + heat))
	card.draw_style_box(_panel, Rect2(Vector2.ZERO, card.size))
	var center := Vector2(card.size.x / 2, 1.5)
	if chosen + heat > 0.0:
		var span := Vector2(card.size.x * 0.36, 0)
		_line(card, center - span, center + span, Color(UI.FOCUS, 0.65 * chosen + 0.3 * heat))
	if _elapsed >= WRITE: return
	# Два коротких отблеска у знака, ниже номера и выше строки названия.
	var ink := accent()
	for side in [-1.0, 1.0]:
		var at := Vector2(center.x + side * 30.0, 34)
		Art.glow(card, at, 16, Color(ink, ink.a * 0.24))
		_line(card, at, Vector2(center.x + side * (center.x - 16), 34), Color(ink, ink.a * 0.86))


static func _line(card: Button, a: Vector2, b: Vector2, ink: Color) -> void:
	var clear := Color(ink, 0)
	card.draw_polyline_colors(PackedVector2Array([a, (a + b) * 0.5, b]),
			PackedColorArray([clear, ink, clear]), 1.6, true)
