extends RefCounted

const Art := preload("res://r02/gear/art.gd")
const Finish := preload("res://r02/gear/finish.gd")
const UI := preload("res://studio/design/ui.gd")
const HIT := UI.HIT
const LABEL := 24


# Только свечение от указателя меняется со временем. Этот узел не участвует
# в раскладке и вводе, а между переходами не получает кадры.
class Hover extends Node:
	var heat := 0.0
	var _target := 0.0
	var _bag: Control
	var _button: Button

	func _init(bag: Control, button: Button) -> void:
		name = "Hover"
		_bag = bag
		_button = button
		set_process(false)
		_button.visibility_changed.connect(_visibility)

	func _visibility() -> void:
		refresh(_button.is_hovered())

	func refresh(over: bool) -> void:
		var shown := _button.is_visible_in_tree() and not _button.disabled
		_target = 1.0 if shown and over else 0.0
		if not shown or _bag._reduced_motion:
			heat = _target
			_button.queue_redraw()
		set_process(heat != _target)

	func _process(delta: float) -> void:
		heat = _target if _bag._reduced_motion else move_toward(heat, _target, delta / 0.14)
		if is_equal_approx(heat, _target):
			heat = _target
			set_process(false)
		_button.queue_redraw()


static func prepare(bag, width: int, height: int) -> void:
	var list: GridContainer = bag._list
	var tiles: bool = bag._tiles()
	list.columns = (4 if width >= 480 else 3) if tiles else 1
	var gap := 8 if list.columns < 4 else 14
	list.add_theme_constant_override("h_separation", gap)
	list.add_theme_constant_override("v_separation", gap)
	if not tiles: return
	# Неполная страница сохраняет шаг полной. Выделение не двигает соседей.
	var rows := ceili(float(bag.PAGE) / list.columns)
	var h := clampi((height + gap) / rows - gap, 158, 218)
	# Ширину распределяет сам GridContainer за вычетом полосы прокрутки.
	# Фиксированный минимум по X мешал бы сужать ScrollContainer.
	list.set_meta("tile_height", h)
	for line: Panel in list.get_children():
		line.custom_minimum_size.y = h


static func _name(item: Dictionary) -> String:
	var short: String = item.get("short", "")
	return item.name if short.is_empty() else short


static func row(bag, line: Panel) -> void:
	var inspect: Button = line.get_node("Inspect")
	var item: Dictionary = inspect.get_meta("row")
	var title: Label = inspect.get_node("Title")
	var owner: Label = inspect.get_node("Caption")
	inspect.get_node("Stat").hide()
	if not inspect.has_node("Hover"):
		inspect.add_child(Hover.new(bag, inspect), false, Node.INTERNAL_MODE_BACK)
	if not inspect.has_meta("numbered"):
		var title_name := _name(item)
		inspect.set_meta("numbered", bag._filtered.any(func(other):
			return other.id != item.id and _name(other) == title_name))
	owner.visible = not item.owner.is_empty()
	title.add_theme_font_override("font", UI.face("control"))
	for label: Label in [title, owner]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
	var action: Button = line.get_node("Action")
	action.add_theme_stylebox_override("normal", UI.curved_box(Color("132d35"), UI.BRONZE, 12))
	action.size = Vector2(48, HIT)
	line.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.custom_minimum_size = Vector2(0, bag._list.get_meta("tile_height"))
	targets(bag, line)


static func _fit(label: Label, text: String, px: int, suffix := "") -> String:
	var font := label.get_theme_font("font")
	var width := label.size.x - 2
	while px > 15 and font.get_string_size(text + suffix, 0, -1, px).x > width:
		px -= 1
	label.add_theme_font_size_override("font_size", px)
	if font.get_string_size(text + suffix, 0, -1, px).x <= width: return text + suffix
	# Номер остаётся справа. Для длинного ID, как в примерке, показываем
	# окончание, полный номер всегда есть в подсказке и доступном имени.
	if font.get_string_size(suffix, 0, -1, px).x > width - 32:
		suffix = " №…" + suffix.right(4)
	for n in range(mini(64, text.length() - 1), 0, -1):
		var short := text.left(n) + "…" + suffix
		if font.get_string_size(short, 0, -1, px).x <= width: return short
	return suffix.strip_edges()


static func _square(line: Panel) -> Rect2:
	var side := floorf(minf(line.size.x - 16, line.size.y - HIT - LABEL - 22))
	return Rect2(floorf((line.size.x - side) / 2), 7, side, side)


static func targets(bag, line: Panel) -> void:
	if line.size.x <= 0 or line.size.y <= 0: return
	var inspect: Button = line.get_node("Inspect")
	var item: Dictionary = inspect.get_meta("row")
	var action: Button = line.get_node("Action")
	# У выбранного экземпляра две независимые цели. Подпись принадлежит
	# просмотру, а нижнее место занимает либо владелец, либо молоток.
	action.position = Vector2(floorf((line.size.x - action.size.x) / 2), line.size.y - HIT - 3)
	inspect.size = Vector2(line.size.x, action.position.y - 3 if action.visible else line.size.y)
	var title: Label = inspect.get_node("Title")
	title.position = Vector2(0, _square(line).end.y + 4)
	title.size = Vector2(line.size.x, LABEL)
	title.text = _fit(title, _name(item), bag._layout.points, " №" + item.id if inspect.get_meta("numbered") else "")
	var owner: Label = inspect.get_node("Caption")
	if owner.visible:
		owner.position = title.position + Vector2(0, LABEL)
		owner.size = title.size
		owner.text = _fit(owner, bag._hero_names.get(item.get("owner_id"), item.owner), bag._layout.points - 1)
	inspect.queue_redraw()


static func paint(_bag, line: Panel, active: bool, over: bool) -> void:
	var inspect: Button = line.get_node("Inspect")
	# При возврате из партии фокус может покинуть ещё старую строку.
	var hover := inspect.get_node_or_null("Hover") as Hover
	if hover == null: return
	inspect.set_meta("active", active)
	# При уходе клавиатурного фокуса курсор может оставаться над вещью.
	hover.refresh(over or inspect.is_hovered())
	inspect.get_node("Title").add_theme_color_override("font_color", Finish.GOLD if active else UI.TITLE)
	inspect.queue_redraw()


static func icon(_bag, button: Button, item: Dictionary) -> void:
	var area := _square(button.get_parent())
	if area.size.x <= 0: return
	var art := Art.new(button)
	var tone := art.tint(item)
	var focus := button.has_focus()
	var active: bool = button.get_meta("active", false)
	var hover: Hover = button.get_node("Hover")
	var hot := smoothstep(0.0, 1.0, hover.heat)
	var radius := area.size.x * 0.5
	if active or focus or hot > 0.0:
		var edge := UI.FOCUS if focus else Color(Finish.GOLD, 0.95 if active else 0.72 * hot)
		var ring := UI.curved_box(Color.TRANSPARENT, edge, mini(16, roundi(radius*0.3)) + 4, 2 if focus else 1)
		ring.draw_center = false
		ring.set_corner_radius(CORNER_TOP_RIGHT, 8)
		ring.set_corner_radius(CORNER_BOTTOM_LEFT, 8)
		ring.shadow_color = Color(Finish.GOLD, (0.18 if active or focus else 0.0) + 0.14 * hot)
		ring.shadow_size = 6
		button.draw_style_box(ring, area.grow(4))
	# Оправа перекрывает внутреннюю часть тени, сохраняя глубину под рисунком.
	Finish.socket(button, area.get_center(), radius, tone.lerp(UI.FOCUS, 0.36 * hot))
	art.tile(area.get_center(), int(item.slot), item, radius - 4)
