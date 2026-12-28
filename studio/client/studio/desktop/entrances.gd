extends Control

## У фасада и вывески один адрес, один фокус и одна команда.
const Outdoors := preload("res://studio/outdoors.gd")
const Yard := preload("res://places/a/yard.gd")
const UI := preload("res://r02/insignia/interface.gd")
const Art := preload("res://studio/desktop/facades.gd")
const GATE := Vector2(880, 487)
const STORE := Vector2(696, 548)
signal entered(op: String)

class Sign extends Button:
	var facade := Rect2()
	var start := Vector2.ZERO
	var dragged := false

	func _has_point(point: Vector2) -> bool:
		return Rect2(Vector2.ZERO, size).has_point(point) or facade.has_point(point)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				start = event.global_position
				dragged = false
			elif event.canceled or start.distance_to(event.global_position) > 6:
				dragged = true
		elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			dragged = dragged or start.distance_to(event.global_position) > 6
		elif event is InputEventKey and event.pressed:
			dragged = false

var gate := Sign.new()
var store := Sign.new()
var smith := Sign.new()
var road := Sign.new()
var school := Sign.new()
var training := Sign.new()
var actions := {
	"chapters":gate, "bag":store, "gear":smith,
	"begin":road, "progress":school, "trial":training
}
var _overlay_bottom := 0.0
var _forecourt := false
var _camera := Transform2D.IDENTITY
var _road_title := ""
var _forge := false


func _ready() -> void:
	name = "Entrances"
	mouse_filter = MOUSE_FILTER_IGNORE
	for op: String in actions:
		var b: Sign = actions[op]
		add_child(b)
		b.name = op.capitalize()
		b.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		b.clip_text = true
		UI.button(b, "primary" if b == road else "secondary")
		b.draw.connect(Art.paint.bind(b, op))
		b.pressed.connect(func():
			if not b.dragged and not b.disabled and b.is_visible_in_tree():
				entered.emit(op))
	get_viewport().size_changed.connect(_layout)


func present(forge: bool, zoom: float, road_title: String) -> void:
	_forge = forge
	_road_title = road_title
	_camera = Outdoors.yard_transform(zoom)
	_layout()


func fit_overlays(bottom: float, forecourt: bool) -> void:
	if bottom == _overlay_bottom and forecourt == _forecourt:
		return
	_overlay_bottom = bottom
	_forecourt = forecourt
	_arrange()


func _caption(b: Sign, title: String, hint: String) -> void:
	b.text = title
	b.tooltip_text = hint + "\nEsc · назад"
	b.accessibility_name = title + ". " + b.tooltip_text


func _layout() -> void:
	# keep может сохранить холст 1280 даже в окне 740. Компенсируем
	# уменьшение надписи и цели щелчка независимо от приближения мира.
	var pixel := get_viewport().get_final_transform().get_scale().x
	var factor := 1.0 / clampf(pixel, 0.57, 1.0)
	var narrow := factor > 1.06
	_caption(gate, "Главы", "Карта глав")
	_caption(store, "Склад", "Открыть сумку гильдии")
	_caption(smith, "Кузница" if _forge else "Снаряжение",
			"Выбрать вещь в снаряжении → В кузницу" if _forge else "Сравнить вещи. Кузница откроется после первой победы")
	_caption(school, "Школа" if narrow else "Развитие", "Развитие героя и гильдии")
	_caption(training, "Проба" if narrow else "Пробный бой", "Пробный бой без наград")
	road.text = _road_title
	if narrow:
		road.text = "В путь" if _road_title == "Выбрать путь" else "Продолжить"
	road.accessibility_name = _road_title
	for b: Sign in actions.values():
		b.add_theme_font_size_override("font_size", roundi(16 * factor))
		b.size.y = ceilf(48 * factor)
	# Ближний план у края сцены. Под арками остаётся строка подробностей.
	var x := 48
	for b: Sign in [road, school, training]:
		b.size.x = 192 if b == road else 130
		b.position = Vector2(x, 532 - b.size.y)
		b.facade = Rect2(0, 372 - b.position.y, b.size.x, b.position.y - 372)
		b.queue_redraw()
		x += int(b.size.x) + 12
	for b: Sign in [gate, store, smith]:
		b.size.x = ceilf(116 * factor)
	_arrange()


func set_zoom(zoom: float) -> void:
	_camera = Outdoors.yard_transform(zoom)
	_arrange()


func _place(b: Sign, center: Vector2) -> void:
	var area := Rect2(548, 92, 708, 536)
	b.position = (center - b.size / 2).clamp(area.position, area.end - b.size).round()


func _arrange() -> void:
	# Две строки вклада сдвигают жителей на передний план. Оставляем
	# свободными и их места, и всю правую колонку с живыми заданиями.
	if _forecourt:
		_place(gate, Vector2(650, 464))
		_place(store, Vector2(650, 576))
	else:
		_place(store, _camera * STORE)
		var threshold := _camera * GATE + Vector2(0, 60)
		threshold.x = maxf(threshold.x, store.position.x + store.size.x + 16 + gate.size.x / 2)
		_place(gate, threshold)
	for b: Sign in [gate, store]:
		var height := minf(40, 100 - b.size.y) if _forecourt else 40.0
		b.facade = Rect2(b.size.x / 2 - 28, -height, 56, height)
		b.queue_redraw()
	var front := _camera * Rect2(Yard.ORIGIN + Vector2(36, 68), Vector2(170, 80))
	if _overlay_bottom > 0:
		_place(smith, Vector2(650, 352))
	else:
		var roof := _camera * (Yard.ORIGIN + Vector2(100, 25))
		_place(smith, roof - Vector2(0, 28))
	# Нельзя войти через отрисованную поверх здания сводку.
	var top := maxf(92, _overlay_bottom + 4)
	smith.facade = front.intersection(Rect2(540, top, 716, 628 - top))
	smith.facade.position -= smith.position
	smith.queue_redraw()


func rows() -> Array:
	if _forecourt:
		return [[smith], [gate], [store]]
	return [[smith], [store, gate]]
