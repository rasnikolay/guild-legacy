extends Control

## У фасада и вывески один адрес, один фокус и одна команда.
const Warehouse := preload("res://studio/desktop/warehouse.gd")
const Geometry := preload("res://studio/desktop/yard/geometry.gd")
const Signboard := preload("res://studio/design/signboard.gd")
const Art := preload("res://studio/desktop/facades.gd")
const Light := preload("res://studio/desktop/yard_light.gd")
var field := Rect2(12, 12, 1256, 604)
var frame := Geometry.FRAME
var reduced_motion := false
var dragging := false
signal entered(op: String)

class Sign extends Button:
	var light := Light.new(self)
	var board: RefCounted
	var caption := ""
	var always_label := false
	var anchor: Vector2
	var door: Vector2
	var front: Rect2
	var sections: Array[Rect2]
	var facade := Rect2()
	var exposed: Array[Rect2] = []
	var direction := Vector2.ZERO
	var start := Vector2.ZERO
	var dragged := false

	func _init(point: Vector2, area: Rect2, parts: Array[Rect2] = []) -> void:
		door = point
		front = area
		sections.assign(parts if not parts.is_empty() else [area])

	func available() -> bool:
		return not disabled and is_visible_in_tree() and get_focus_mode_with_override() != FOCUS_NONE

	func _has_point(point: Vector2) -> bool:
		if not available(): return false
		if Rect2(Vector2.ZERO, size).has_point(point): return true
		if board is Art and board.label_contains(point):
			for other in get_parent().buildings:
				if other != self and other.get_rect().has_point(position + point): return false
			return true
		for piece in exposed:
			if piece.has_point(point): return true
		return false

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				start = event.global_position
				dragged = false
			elif event.canceled or start.distance_to(event.global_position) > 6:
				dragged = true
		elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			dragged = dragged or start.distance_to(event.global_position) > 6
		elif event is InputEventKey and event.is_action_pressed("ui_accept"):
			dragged = false

# Стойки арки, скат и боковая стена склада, наковальня, лестница таверны.
# Отдельные участки на холсте 1280 × 720 оставляют мостовую между ними свободной.
var gate := Sign.new(Geometry.GATE_DOOR, Geometry.GATE_FRONT, [
	Geometry.GATE_FRONT, Rect2(818, 576, 15, 58), Rect2(937, 576, 15, 58)])
# Огонь в окне левой башни. Скат, дозорная площадка и кладка до
# жаровни следуют силуэту. С x = 818 у основания начинается стойка ворот.
var tower := Sign.new(Vector2(781, 534), Rect2(726, 464, 107, 188), [
	Rect2(775, 464, 12, 16), Rect2(766, 480, 30, 9), Rect2(753, 489, 56, 11),
	Rect2(740, 500, 83, 9), Rect2(726, 509, 107, 9), Rect2(734, 518, 93, 37),
	Rect2(740, 555, 78, 79), Rect2(739, 634, 42, 18)])
var store := Sign.new(Warehouse.DOOR, Warehouse.FRONT, [
	Warehouse.FRONT, Rect2(658, 240, 68, Warehouse.FRONT.position.y - 240),
	Rect2(619, 283, Warehouse.FRONT.position.x - 619, 64)])
var smith := Sign.new(Geometry.SMITH_DOOR, Geometry.SMITH_FRONT, [
	Geometry.SMITH_FRONT.grow_side(SIDE_TOP, -24), Rect2(1044, 261, 120, 24), Rect2(1040, 351, 106, 11)])
var tavern := Sign.new(Geometry.TAVERN_DOOR, Geometry.TAVERN_FRONT, [
	Geometry.TAVERN_FRONT, Rect2(839, 256, 84, 70)])
# Мост, верхний дом со ступенями и две крыши у подхода к площади.
var road := Sign.new(Vector2(366, 389), Rect2(316, 371, 106, 52))
var school := Sign.new(Vector2(474, 267), Rect2(443, 232, 60, 58))
var construction := Sign.new(Vector2(532, 320), Rect2(496, 291, 74, 54))
var site := preload("workshop_sign.gd").new()
var training := Sign.new(Vector2(665, 424), Rect2(627, 391, 76, 62))
var buildings: Array[Sign] = [store, tavern, smith, gate, road, school, construction, training, tower]
var actions := {
	"chapters":gate, "world_lands":tower, "bag":store, "gear":smith, "tavern":tavern,
	"begin":road, "progress":school, "trial":training, "construction":construction
}
var _reserved: Array[Rect2] = []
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
		if op in Signboard.MARKS:
			b.board = Signboard.new(b, op)
			# Вместо мгновенной замены фона свет ложится на исходную плашку.
			b.add_theme_stylebox_override("hover", b.get_theme_stylebox("normal"))
		else:
			b.board = Art.new(b, op)
		b.draw.connect(Art.pointer.bind(b))
		if b == construction:
			b.hide()
		b.pressed.connect(func():
			if not b.dragged and b.available():
				entered.emit(op))


func _process(delta: float) -> void:
	if not is_visible_in_tree(): return
	for b in buildings:
		b.light.advance(delta, reduced_motion, dragging)
		if b.board is Art:
			b.z_index = 1 if b.light.level > 0 else 0


# Галерея оставляет на панораме только четыре большие вывески.
func front_row() -> Array[Sign]:
	return [road, school, construction, training, tower]


func present(forge: bool, camera: Transform2D, road_title: String, lands := {}) -> void:
	site.present(construction, lands)
	if construction.visible:
		actions.construction = construction
	else:
		actions.erase("construction")
	buildings.assign([store, tavern, smith, gate])
	for sign in front_row():
		if sign.visible: buildings.append(sign)
	_forge = forge
	_road_title = road_title
	_camera = camera
	layout()


func reserve(canvas: Vector2, areas: Array[Rect2]) -> void:
	frame = canvas
	field.size = frame - Vector2(24, 116)
	_reserved = areas
	_arrange()


func _caption(b: Sign, title: String, hint: String) -> void:
	if b.board is Signboard:
		b.text = title
	else:
		b.caption = title
	b.accessibility_name = title
	b.accessibility_description = hint + "\nEsc · назад"


func interface_scale() -> float:
	# keep может сохранить холст 1280 даже в окне 740. Компенсируем
	# уменьшение надписи и цели щелчка независимо от приближения мира.
	var pixel := get_viewport().get_final_transform().get_scale()
	var unit := minf(pixel.x, pixel.y) / get_window().content_scale_factor
	return 1.0 / clampf(unit, 1.0 / 1.75, 1.0)


func layout() -> void:
	var factor := interface_scale()
	_caption(gate, "Главы", "Карта глав · M")
	_caption(tower, "Карта мира", "Открыть земли на карте мира")
	tower.accessibility_name = "Дозорная башня · Земли"
	_caption(store, "Склад", "Открыть сумку гильдии · I")
	_caption(tavern, "Таверна", "Пригласить гостя или проверить занятость спутника")
	_caption(smith, "Кузница" if _forge else "Снаряжение",
			"Выбрать вещь в снаряжении → В кузницу" if _forge else "Сравнить вещи. Кузница откроется после первой победы")
	_caption(school, "Школа", "Развитие героя и гильдии · P")
	_caption(training, "Пробный бой", "Пробный бой без наград")
	road.caption = _road_title
	road.always_label = _road_title != "Выбрать путь"
	road.accessibility_name = _road_title
	var points := roundi(16 * factor)
	for b: Sign in actions.values():
		b.add_theme_font_size_override("font_size", points)
		var width := b.get_theme_font("font").get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
		b.size = Vector2(ceilf(width + 54 * factor), ceilf(48 * factor)) if b.board is Signboard else Vector2.ONE * ceilf(48 * factor)
		b.board.fit()
	_arrange()


func advance() -> bool:
	var previous := construction.caption
	var due := site.advance(construction)
	if previous != construction.caption:
		layout()
	return due


func frame_yard(view: Transform2D) -> void:
	if view != _camera:
		cancel_press()
	_camera = view
	_arrange()


func cancel_press() -> void:
	for sign in buildings:
		if sign.button_pressed:
			sign.dragged = true


# На краю кадра часть одной двери может лежать под панелью или чужим
# знаком. Оставляем доступными все неперекрытые участки фасада.
func _cut(parts: Array[Rect2], cover: Rect2) -> void:
	for i in range(parts.size() - 1, -1, -1):
		var front := parts[i]
		if not front.intersects(cover): continue
		parts.remove_at(i)
		var cut := front.intersection(cover)
		for piece: Rect2 in [
			Rect2(front.position, Vector2(front.size.x, cut.position.y - front.position.y)),
			Rect2(front.position.x, cut.position.y, cut.position.x - front.position.x, cut.size.y),
			Rect2(front.position.x, cut.end.y, front.size.x, front.end.y - cut.end.y),
			Rect2(cut.end.x, cut.position.y, front.end.x - cut.end.x, cut.size.y),
		]:
			if piece.has_area(): parts.append(piece)


# В первую очередь оставляем место над своей дверью. Если у края кадра
# сталкиваются две подписи, подбираем ближайший свободный промежуток.
func _place(b: Sign, occupied: Array[Rect2], openings: Array[Rect2]) -> void:
	var door := _camera * b.door
	var lift := minf(56, (b.door.y - b.front.position.y) * _camera.x.x * 0.8)
	var inset := Vector2.ZERO
	if b == tower:
		# Над шпилем оставляем место и для раскрытой влево подписи.
		# Сама кнопка остаётся над огнём и не сдвигается при наведении.
		lift = (b.door.y - b.front.position.y) * _camera.y.y + 3
		inset.x = b.board.plate.position.x - b.board.expanded().position.x
	var extent := b.size + inset
	var target := (door - Vector2(b.size.x / 2, lift + b.size.y * 1.2) - inset).round()
	var limit := field.end - extent
	var nearest := target.clamp(field.position, limit)
	var xs := [nearest.x]
	var ys := [nearest.y]
	for rect in occupied:
		xs.append(rect.position.x - extent.x)
		xs.append(rect.end.x)
		ys.append(rect.position.y - b.size.y)
		ys.append(rect.end.y)
	var best := INF
	for x: float in xs:
		if x < field.position.x or x > limit.x: continue
		for y: float in ys:
			if y < field.position.y or y > limit.y: continue
			var rect := Rect2(Vector2(x, y), extent)
			var cost := rect.position.distance_squared_to(nearest)
			if cost >= best: continue
			for obstacle in occupied:
				if obstacle.intersects(rect):
					cost = INF
					break
			if cost >= best: continue
			for opening in openings:
				if opening.intersects(rect):
					cost += 1000000.0
			if cost < best:
				best = cost
				b.position = rect.position + inset
				if cost == 0: return


func _arrange() -> void:
	var occupied := _reserved.duplicate()
	var openings: Array[Rect2] = []
	var visible_doors: Array[Sign] = []
	var outside: Array[Sign] = []
	for b in buildings:
		if not b.visible: continue
		var point := _camera * b.door
		if field.has_point(point):
			openings.append(Rect2(point - Vector2(9,9), Vector2(18,18)))
			visible_doors.append(b)
		else:
			outside.append(b)
	for b: Sign in visible_doors + outside:
		if b == tower: continue
		_place(b, occupied, openings)
		occupied.append(b.get_rect().grow(10))
	if tower.visible:
		for section in gate.sections:
			occupied.append(_camera * section)
		_place(tower, occupied, openings)
	# Поля между вывесками нужны только при расстановке. Непосредственно
	# под кромкой вывески уже может начинаться дверь.
	var covers := _reserved.duplicate()
	for b in buildings:
		if b.visible: covers.append(b.get_rect())
	for b in buildings:
		if not b.visible: continue
		var door := _camera * b.door
		b.exposed.clear()
		b.facade = Rect2()
		for section in b.sections:
			var front := (_camera * section).intersection(Rect2(Vector2.ZERO, frame))
			if front.has_area(): b.exposed.append(front)
		for area in covers: _cut(b.exposed, area)
		b.anchor = door - b.position
		for i in b.exposed.size():
			var piece := Rect2(b.exposed[i].position - b.position, b.exposed[i].size)
			b.exposed[i] = piece
			if piece.has_point(b.anchor) or (not b.facade.has_point(b.anchor) and piece.get_area() > b.facade.get_area()):
				b.facade = piece
		b.direction = Vector2.ZERO if b.facade.has_point(b.anchor) else b.get_rect().get_center().direction_to(door)
		b.queue_redraw()


func rows() -> Array:
	return [[school, tavern, smith], [road, construction, training, store, gate, tower]]
