extends Control

## У фасада и вывески один адрес, один фокус и одна команда.
const Warehouse := preload("res://studio/desktop/warehouse.gd")
const Yard := preload("res://places/a/yard.gd")
const UI := preload("res://r02/insignia/interface.gd")
const Art := preload("res://studio/desktop/facades.gd")
const TOP := 156
const GATE := Vector2(880, 487)
const TAVERN_DOOR := Vector2(870, 210)
signal entered(op: String)

class Sign extends Button:
	var facade := Rect2()
	var direction := Vector2.ZERO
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
var tavern := Sign.new()
var road := Sign.new()
var school := Sign.new()
var training := Sign.new()
var actions := {
	"chapters":gate, "bag":store, "gear":smith, "tavern":tavern,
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


func present(forge: bool, camera: Transform2D, road_title: String) -> void:
	_forge = forge
	_road_title = road_title
	_camera = camera
	layout()


func fit_overlays(bottom: float, forecourt: bool) -> void:
	if bottom == _overlay_bottom and forecourt == _forecourt:
		return
	_overlay_bottom = bottom
	_forecourt = forecourt
	layout()


func _caption(b: Sign, title: String, hint: String) -> void:
	b.text = title
	b.tooltip_text = hint + "\nEsc · назад"
	b.accessibility_name = title + ". " + b.tooltip_text


func interface_scale() -> float:
	# keep может сохранить холст 1280 даже в окне 740. Компенсируем
	# уменьшение надписи и цели щелчка независимо от приближения мира.
	var pixel := get_viewport().get_final_transform().get_scale()
	var unit := minf(pixel.x, pixel.y) / get_window().content_scale_factor
	return 1.0 / clampf(unit, 1.0 / 1.75, 1.0)


func front_row() -> Array:
	return [road, school, training, tavern] if _overlay_bottom > 0 else [road, school, training]


func layout() -> void:
	var factor := interface_scale()
	var narrow := factor > 1.06
	_caption(gate, "Главы", "Карта глав")
	_caption(store, "Склад", "Открыть сумку гильдии")
	_caption(tavern, "Таверна", "Пригласить гостя или проверить занятость спутника")
	_caption(smith, "Кузница" if _forge else "Снаряжение",
			"Выбрать вещь в снаряжении → В кузницу" if _forge else "Сравнить вещи. Кузница откроется после первой победы")
	_caption(school, "Школа" if narrow else "Развитие", "Развитие героя и гильдии")
	_caption(training, "Проба" if narrow else "Пробный бой", "Пробный бой без наград")
	road.text = _road_title
	if narrow:
		road.text = "В путь" if _road_title == "Выбрать путь" else "Продолжить"
		if _overlay_bottom > 0 and road.text == "Продолжить":
			road.text = "Дальше"
	road.accessibility_name = _road_title
	for b: Sign in actions.values():
		b.add_theme_font_size_override("font_size", roundi(16 * factor))
		b.size.y = ceilf(48 * factor)
	# Ближний план у края сцены. Под арками остаётся строка подробностей.
	# Сводка похода занимает место таверны. Переносим весь вход к аркам.
	var front := front_row()
	var widths := [192, 130, 130]
	if _overlay_bottom > 0:
		widths = [118, 106, 100, 128] if narrow else [132, 94, 130, 96]
	var x := 48
	for i in front.size():
		var b: Sign = front[i]
		b.size.x = widths[i]
		b.position = Vector2(x, 532 - b.size.y)
		b.facade = Rect2(0, 372 - b.position.y, b.size.x, b.position.y - 372)
		b.queue_redraw()
		x += widths[i] + (8 if _overlay_bottom > 0 else 12)
	for b: Sign in [gate, store, smith]:
		b.size.x = ceilf(116 * factor)
	if _overlay_bottom == 0:
		tavern.size.x = store.size.x
	_arrange()


func frame_yard(view: Transform2D) -> void:
	_camera = view
	_arrange()


func _place(b: Sign, center: Vector2) -> void:
	var area := Rect2(548, TOP, 708, 628 - TOP)
	b.position = (center - b.size / 2).clamp(area.position, area.end - b.size).round()


func _uncovered(front: Rect2, sign_rect: Rect2) -> Rect2:
	if not front.intersects(sign_rect):
		return front
	# При сдвиге к краю мира вывеска остаётся в кадре и может оказаться
	# поверх соседнего дома. Подсветка и щелчок занимают одну видимую часть.
	var cut := front.intersection(sign_rect)
	var best := Rect2()
	for piece: Rect2 in [
		Rect2(front.position, Vector2(front.size.x, cut.position.y - front.position.y)),
		Rect2(front.position, Vector2(cut.position.x - front.position.x, front.size.y)),
		Rect2(Vector2(front.position.x, cut.end.y), Vector2(front.size.x, front.end.y - cut.end.y)),
		Rect2(Vector2(cut.end.x, front.position.y), Vector2(front.end.x - cut.end.x, front.size.y)),
	]:
		if piece.get_area() > best.get_area():
			best = piece
	return best


func _arrange() -> void:
	# Две строки вклада сдвигают жителей на передний план. Оставляем
	# свободными и их места, и всю правую колонку с живыми заданиями.
	if _forecourt:
		_place(gate, Vector2(650, 464))
		_place(store, Vector2(650, 576))
	else:
		var anchor := _camera * Warehouse.ORIGIN
		var reserve := store.size.x + 16 if _overlay_bottom == 0 else 0.0
		anchor.x = minf(anchor.x, 1256 - store.size.x * 1.5 - 16 - reserve)
		anchor.y = minf((_camera * Warehouse.FRONT).position.y - store.size.y / 2 - 6, 330)
		if _overlay_bottom > 0:
			anchor.y = 480
		_place(store, anchor)
		var threshold := _camera * GATE + Vector2(0, 60)
		threshold.x = maxf(threshold.x, store.position.x + store.size.x + 16 + gate.size.x / 2)
		threshold.y = maxf(threshold.y, 496)
		_place(gate, threshold)
	var height := minf(40, 100 - gate.size.y) if _forecourt else 40.0
	gate.facade = Rect2(gate.size.x / 2 - 28, -height, 56, height)
	gate.queue_redraw()
	var front := _camera * Rect2(Yard.ORIGIN + Vector2(36, 68), Vector2(170, 80))
	if _overlay_bottom > 0:
		_place(smith, Vector2(650, 352))
	else:
		var door := _camera * TAVERN_DOOR
		var left := store.get_rect().end.x + 16 + tavern.size.x / 2
		var right := 1256 - smith.size.x - 16 - tavern.size.x / 2
		var top := clampf(door.y + 12, TOP + 48, 330 - tavern.size.y / 2)
		_place(tavern, Vector2(clampf(door.x, left, right), top + tavern.size.y / 2))
		tavern.facade = Rect2(tavern.size.x / 2 - 36, -48, 72, 48)
		tavern.queue_redraw()
		var roof := _camera * (Yard.ORIGIN + Vector2(100, 25))
		roof.x = maxf(roof.x, tavern.get_rect().end.x + 16 + smith.size.x / 2)
		_place(smith, Vector2(roof.x, minf(roof.y - 28, 330)))
	# Нельзя войти через отрисованную поверх здания сводку.
	var top := maxf(92, _overlay_bottom + 4)
	var visible_yard := Rect2(540, top, 716, 640 - top)
	# Справа от переключателя остаётся видимая часть фасада при 200%.
	var header := Rect2(540, 92, 658, TOP - 92)
	var arch := gate.get_rect().grow_side(SIDE_TOP, height).grow(4)
	var inn := tavern.get_rect().grow_side(SIDE_TOP, tavern.facade.size.y).grow(4)
	store.facade = _uncovered((_camera * Warehouse.FRONT).intersection(visible_yard), arch)
	store.facade = _uncovered(store.facade, inn)
	store.facade = _uncovered(store.facade, header)
	store.facade = _uncovered(store.facade, smith.get_rect().grow(4))
	store.facade.position -= store.position
	var door := _camera * Warehouse.DOOR
	store.direction = Vector2.ZERO if visible_yard.has_point(door) else store.get_rect().get_center().direction_to(door)
	store.queue_redraw()
	smith.facade = _uncovered(front.intersection(visible_yard), arch)
	smith.facade = _uncovered(smith.facade, inn)
	smith.facade = _uncovered(smith.facade, header)
	smith.facade = _uncovered(smith.facade, store.get_rect().grow(4))
	smith.facade.position -= smith.position
	smith.queue_redraw()


func rows() -> Array:
	if _forecourt:
		return [[smith], [gate], [store]]
	if _overlay_bottom == 0:
		return [[tavern, smith], [store, gate]]
	return [[smith], [store, gate]]
