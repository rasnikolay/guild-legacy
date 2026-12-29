extends Control

## У фасада и вывески один адрес, один фокус и одна команда.
const Warehouse := preload("res://studio/desktop/warehouse.gd")
const Geometry := preload("res://studio/desktop/yard/geometry.gd")
const UI := preload("res://r02/insignia/interface.gd")
const Art := preload("res://studio/desktop/facades.gd")
const Signboard := preload("res://studio/design/signboard.gd")
const TOP := 156
const FIELD := Rect2(548, TOP, 708, 628 - TOP)
# Проход между группами управления в координатах холста. На исходной
# камере проём арки на рисунке занимает x=850…934 и y=637…694.
const PASSAGE := Rect2(850, 640, 90, 80)
signal entered(op: String)

class Sign extends Button:
	var board: Signboard
	var door: Vector2
	var front: Rect2
	var facade := Rect2()
	var direction := Vector2.ZERO
	var start := Vector2.ZERO
	var dragged := false

	func _init(point := Vector2.ZERO, area := Rect2()) -> void:
		door = point
		front = area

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

var gate := Sign.new(Geometry.GATE_DOOR, Geometry.GATE_FRONT)
var store := Sign.new(Warehouse.DOOR, Warehouse.FRONT)
var smith := Sign.new(Geometry.SMITH_DOOR, Geometry.SMITH_FRONT)
var tavern := Sign.new(Geometry.TAVERN_DOOR, Geometry.TAVERN_FRONT)
var road := Sign.new()
var school := Sign.new()
var construction := Sign.new()
var site := preload("workshop_sign.gd").new()
var training := Sign.new()
var buildings: Array[Sign] = [store, tavern, smith, gate]
var actions := {
	"chapters":gate, "bag":store, "gear":smith, "tavern":tavern,
	"begin":road, "progress":school, "trial":training, "construction":construction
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
		if b in buildings:
			b.board = Signboard.new(b, op)
		else:
			UI.button(b, "primary" if b == road else "secondary")
		if b == construction:
			b.text = "Стройка"
			b.hide()
			b.draw.connect(site.paint.bind(b))
		else:
			b.draw.connect(Art.paint.bind(b, op))
		b.pressed.connect(func():
			if not b.dragged and not b.disabled and b.is_visible_in_tree():
				entered.emit(op))


func present(forge: bool, camera: Transform2D, road_title: String, lands := {}) -> void:
	site.present(construction, lands)
	if construction.visible:
		actions.construction = construction
	else:
		actions.erase("construction")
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
	var row := [road, school]
	if construction.visible: row.append(construction)
	row.append(training)
	if _overlay_bottom > 0: row.append(tavern)
	return row


func layout() -> void:
	var factor := interface_scale()
	var narrow := factor > 1.06 or (construction.visible and _overlay_bottom > 0)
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
	if front.size() == 4:
		widths = [118, 106, 100, 128] if narrow else [132, 94, 130, 96]
		if construction.visible:
			widths = [118, 106, 128, 100] if narrow else [132, 94, 96, 130]
	elif front.size() == 5:
		widths = [104, 82, 102, 80, 100]
	var x := 24 if front.size() == 5 else 48
	for i in front.size():
		var b: Sign = front[i]
		b.size.x = widths[i]
		if construction.visible:
			var font := b.get_theme_font("font")
			var points := b.get_theme_font_size("font_size")
			var space := b.size.x - b.get_theme_stylebox("normal").get_minimum_size().x
			while points > 12 and font.get_string_size(b.text,HORIZONTAL_ALIGNMENT_LEFT,-1,points).x > space:
				points -= 1
			b.add_theme_font_size_override("font_size", points)
		b.position = Vector2(x, 532 - b.size.y)
		b.facade = Rect2(0, 372 - b.position.y, b.size.x, b.position.y - 372)
		b.queue_redraw()
		x += widths[i] + (8 if front.size() >= 4 else 12)
	for b: Sign in [gate, store, smith]:
		b.size.x = ceilf(116 * factor)
	if _overlay_bottom == 0:
		tavern.size.x = store.size.x
	for b: Sign in buildings:
		b.board.fit()
	_arrange()


func frame_yard(view: Transform2D) -> void:
	_camera = view
	_arrange()


func _place(b: Sign, center: Vector2) -> void:
	b.position = (center - b.size / 2).clamp(FIELD.position, FIELD.end - b.size).round()


func _uncovered(front: Rect2, sign_rect: Rect2, door: Vector2) -> Rect2:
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
		if piece.has_point(door): return piece
		if piece.get_area() > best.get_area():
			best = piece
	return best


func _label(b: Sign, x: float, fronts: Array[Rect2]) -> void:
	# Сначала пробуем над фасадом, затем под ним. Если камера сдвинута
	# к краю, ищем свободное место между видимыми частями соседних зданий.
	var front := _camera * b.front
	var options := [front.position.y - b.size.y - 4, front.end.y + 4]
	for obstacle in fronts:
		options.append(obstacle.position.y - b.size.y - 4)
		options.append(obstacle.end.y + 4)
	var avoid_gate := _overlay_bottom == 0 and b != gate
	if avoid_gate:
		options.append(gate.position.y - b.size.y - 8)
		options.append(gate.get_rect().end.y + 8)
	var start := Vector2(FIELD.position.x, maxf(TOP, _overlay_bottom + 8))
	var least := INF
	for y: float in options:
		var pos := Vector2(x - b.size.x / 2, y).clamp(start, FIELD.end - b.size).round()
		var rect := Rect2(pos, b.size)
		if avoid_gate and rect.grow(8).intersects(gate.get_rect()):
			continue
		var covered := 0.0
		for obstacle in fronts:
			covered += rect.intersection(obstacle).get_area()
		if covered < least:
			b.position = pos
			least = covered
			if covered == 0: return


func _labels() -> void:
	if _forecourt:
		# Три похода или распределение вклада занимают правую колонку.
		_place(smith, Vector2(650, 352))
		_place(gate, Vector2(650, 464))
		_place(store, Vector2(650, 576))
		return
	var fronts: Array[Rect2] = []
	for b: Sign in buildings:
		fronts.append(_camera * b.front)
	# Пока сводка закрывает таверну, её вывеска стоит у пробного боя.
	# Среднюю полосу могут занять ворота, даже если сверху мало места.
	var middle := gate if _overlay_bottom > 0 else tavern
	if middle == tavern:
		_label(gate, (_camera * gate.door).x, fronts)
	# У края панорамы три вывески сохраняют порядок и расстояние для рамки фокуса.
	var gap := store.size.x + 16
	var left := FIELD.position.x + store.size.x / 2
	var right := FIELD.end.x - store.size.x / 2 - 2 * gap
	for b: Sign in [store, middle, smith]:
		var x := clampf((_camera * b.door).x, left, right)
		_label(b, x, fronts)
		left = x + gap
		right += gap


func _arrange() -> void:
	_labels()
	var top := maxf(92, _overlay_bottom + 4)
	var visible_yard := Rect2(540, top, 716, PASSAGE.position.y - top)
	var header := Rect2(540, 92, 658, TOP - 92)
	for b: Sign in buildings:
		var door := _camera * b.door
		var front := _camera * b.front
		var piece := front.intersection(visible_yard)
		if b == gate and PASSAGE.has_point(door):
			# Только проекция ворот внутри зазора, даже после сдвига камеры.
			var opening := Rect2(PASSAGE.position.x, top, PASSAGE.size.x, PASSAGE.end.y - top)
			piece = front.intersection(opening)
		piece = _uncovered(piece, header, door)
		for other: Sign in buildings:
			piece = _uncovered(piece, other.get_rect().grow(4), door)
		b.direction = Vector2.ZERO if piece.has_point(door) else b.get_rect().get_center().direction_to(door)
		b.facade = Rect2(piece.position - b.position, piece.size)
		b.queue_redraw()


func rows() -> Array:
	if _forecourt:
		return [[smith], [gate], [store]]
	if _overlay_bottom == 0:
		return [[tavern, smith], [store, gate]]
	return [[smith], [store, gate]]
