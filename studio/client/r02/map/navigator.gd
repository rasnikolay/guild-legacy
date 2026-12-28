extends HBoxContainer

signal selected(index: int)
signal browse()
signal observe(id: String)

var watch := MenuButton.new()
var _rows: Array = []
var _deferred_rows: Variant

const Atlas := preload("res://r02/landscapes/atlas.gd")
const FIELDS := ["location_id", "id", "difficulty"]
const CAPTIONS := ["Локация", "Путь", "Сложность"]
var _routes: Array = []
var _index := 0
var _menus: Array[OptionButton] = []
var _arrows: Array[Button] = []
var _count := Label.new()
var _picture := TextureRect.new()
var _browse := Button.new()


func _ready() -> void:
	position = Vector2(40, 90)
	size = Vector2(1200, 46)
	add_theme_constant_override("separation", 10)
	_arrow("‹", -1)
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_picture.custom_minimum_size.x = 64
	add_child(_picture)
	_picture.add_child(_browse)
	_browse.text = "Карта"
	_browse.add_theme_font_size_override("font_size", 15)
	_browse.add_theme_constant_override("outline_size", 4)
	_browse.add_theme_color_override("font_outline_color", Color("07141e"))
	_browse.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_browse.tooltip_text = "Все пути"
	_browse.accessibility_name = "Все пути"
	_browse.flat = true
	_browse.pressed.connect(browse.emit)
	for i in 3:
		var menu := OptionButton.new()
		menu.fit_to_longest_item = false
		menu.clip_text = true
		menu.custom_minimum_size.x = [316, 318, 252][i]
		menu.add_theme_font_size_override("font_size", 17)
		menu.item_selected.connect(_choose.bind(i))
		menu.accessibility_name = CAPTIONS[i]
		_menus.append(menu)
		add_child(menu)
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_count.size_flags_horizontal = SIZE_EXPAND_FILL
	add_child(_count)
	_arrow("›", 1)
	add_child(watch)
	watch.hide()
	watch.custom_minimum_size.x = 158
	watch.add_theme_font_size_override("font_size", 16)
	watch.get_popup().index_pressed.connect(_watch)
	watch.get_popup().popup_hide.connect(_after_menu, CONNECT_DEFERRED)


func _after_menu() -> void:
	if _deferred_rows is Array:
		show_runs(_deferred_rows)


func show_runs(rows: Array) -> void:
	if watch.get_popup().visible:
		_deferred_rows = rows
		return
	_deferred_rows = null
	_rows = rows
	watch.visible = not rows.is_empty()
	watch.text = "Смотреть · %d" % rows.size()
	var menu := watch.get_popup()
	menu.clear()
	for row in rows:
		var team := PackedStringArray()
		for id in row.slots:
			if not id.is_empty():
				team.append(id)
		menu.add_item("Отряд %s · %s · зал %d · %s×%d" % ["·".join(team), row.title,
			int(row.room), "пауза " if row.paused else "", int(row.speed)])
	for i in _menus.size():
		_menus[i].custom_minimum_size.x = [240, 260, 210][i] if watch.visible else [316, 318, 252][i]


func _watch(index: int) -> void:
	if not watch.disabled and index >= 0 and index < _rows.size():
		observe.emit(_rows[index].id)


func _arrow(caption: String, step: int) -> void:
	var button := Button.new()
	button.custom_minimum_size.x = 48
	button.text = caption
	button.tooltip_text = "Предыдущий вариант" if step < 0 else "Следующий вариант"
	button.pressed.connect(move.bind(step))
	_arrows.append(button)
	add_child(button)


static func titled(route: Dictionary) -> String:
	var name: String = route.title
	if route.get("condition") is String and not route.condition.is_empty():
		name += " · " + condition(route)
	return name


static func condition(route: Dictionary) -> String:
	match route.get("condition", ""):
		"retinue": return "Свита"
		"water": return "У воды"
		"workshop": return "У мастерских"
		"normal": return "Обычная"
		"fortified": return "Укрепление"
		"crossfire": return "По рядам"
		"trial": return "Испытание"
		"practice": return "Учебная"
		"practice_hard": return "Усиленная"
	return str(route.get("condition", "Обычная"))


static func approach(route: Dictionary) -> bool:
	return route.get("condition") in ["water", "workshop"]


static func first_threat(room: Dictionary) -> String:
	if not room.get("first_threat") is Dictionary:
		return ""
	var first: Dictionary = room.first_threat
	return "Шаг %d · первых ударов %d · по отряду до защиты и прерываний %d" % [
		int(first.contact_tick), int(first.hits), int(first.raw_damage)]


static func ordered(route: Dictionary) -> bool:
	return route.get("condition") == "retinue"


static func matches_team(route: Dictionary, hero_ids: Array, team: Array) -> bool:
	if ordered(route):
		return hero_ids == team
	var available := hero_ids.duplicate()
	var selected := team.duplicate()
	available.sort()
	selected.sort()
	return available == selected


# Индексы остаются индексами ответа. Отсутствие ключа запрещает отправку, но не осмотр.
static func options(routes: Array, current: int, level: int) -> Array[int]:
	var result: Array[int] = []
	var seen := {}
	for i in routes.size():
		var row: Dictionary = routes[i]
		if row.get("unlocked") != true or not row.has(FIELDS[level]):
			continue
		if level > 0 and row.location_id != routes[current].location_id:
			continue
		if level > 1 and row.id != routes[current].id:
			continue
		var value := int(row[FIELDS[level]])
		if not seen.has(value):
			seen[value] = result.size()
			result.append(i)
		elif i == current:
			result[seen[value]] = i
	return result


static func variants(routes: Array) -> Array[int]:
	var result: Array[int] = []
	for row in routes:
		if ordered(row) and row.get("unlocked", true):
			for i in routes.size():
				if routes[i].get("unlocked", true) and routes[i].id == row.id:
					result.append(i)
			break
	return result


static func sequence(routes: Array) -> Array:
	var order := range(routes.size()).filter(func(i): return routes[i].get("unlocked", true))
	var linked := variants(routes)
	if linked.size() == 2:
		order.erase(linked[1])
		order.insert(order.find(linked[0]) + 1, linked[1])
	return order


static func page(routes: Array, index: int) -> Array[int]:
	var indices: Array[int] = []
	if routes.is_empty():
		return indices
	var linked := variants(routes)
	if index in linked:
		return linked
	var paired := approach(routes[index])
	for i in routes.size():
		if routes[i].get("unlocked", true) and approach(routes[i]) == paired and i not in linked:
			indices.append(i)
	if index not in indices:
		return []
	var offset := indices.find(index)
	offset -= offset % 3
	return indices.slice(offset, offset + 3)


static func pair(route: Dictionary) -> Vector2i:
	return Vector2i(int(route.id), int(route.get("difficulty", 0)))


func present(routes: Array, index: int) -> void:
	_routes = routes
	_index = index
	visible = not routes.is_empty() and routes[index].has("difficulty")
	if not visible:
		_picture.texture = null
		return
	_count.text = ""
	var current: Dictionary = routes[index]
	_picture.texture = Atlas.location(int(current.location_id))
	if _picture.texture == null:
		_picture.texture = Atlas.preview(int(current.get("scene_id", current.id)))
	for level in _menus.size():
		var menu := _menus[level]
		menu.clear()
		for i in options(routes, index, level):
			var row: Dictionary = routes[i]
			var id := int(row[FIELDS[level]])
			var caption: String = [row.location, row.title, condition(row)][level]
			if level == 2 and approach(row):
				caption = "Обычная"
			menu.add_item(caption, id)
			menu.set_item_metadata(menu.item_count - 1, i)
		menu.select(menu.get_item_index(int(current[FIELDS[level]])))
		menu.accessibility_name = "Подход" if level == 1 and approach(current) else CAPTIONS[level]
		menu.text = menu.accessibility_name + " · " + menu.get_item_text(menu.selected)
		menu.tooltip_text = menu.text


func _choose(row: int, level: int) -> void:
	var index := int(_menus[level].get_item_metadata(row))
	if level == 1:
		# При смене пути оставляем выбранную сложность, если она существует.
		for i in _routes.size():
			if _routes[i].unlocked and _routes[i].id == _routes[index].id and _routes[i].difficulty == _routes[_index].difficulty:
				index = i
				break
	selected.emit(index)


func move(step: int) -> void:
	if not _routes.is_empty():
		var order := sequence(_routes)
		var target := order.find(_index) + step
		if target >= 0 and target < order.size():
			selected.emit(order[target])


func controls(blocked: bool) -> Array[Button]:
	var order: Array[Button] = []
	if visible:
		watch.disabled = blocked
		if watch.visible and not blocked:
			order.append(watch)
		for button: Button in [_arrows[0], _browse, _menus[0], _menus[1], _menus[2], _arrows[1]]:
			button.disabled = blocked or (button is OptionButton and (button as OptionButton).item_count < 2)
			if not button.disabled:
				order.append(button)
	return order


func handles(event: InputEventKey, owner: Control) -> bool:
	if watch.get_popup().visible or (owner == watch and event.keycode != KEY_ESCAPE):
		return true
	for menu in _menus:
		if menu.get_popup().visible:
			return true
	return ((owner is OptionButton and owner in _menus) or (owner is Button and owner in _arrows)) and event.keycode != KEY_ESCAPE


static func sweep_excluded(rows: Array) -> bool:
	if rows.size() != 3:
		return false
	var seen := {}
	for row in rows:
		var room := int(row.get("room", 0))
		var targets := int(row.get("targets", -1))
		if room not in [1, 2, 3] or seen.has(room) or targets not in [0, 1]:
			return false
		if row.get("sweep_excluded") != ("volley_end" if targets == 0 else "single_target"):
			return false
		seen[room] = true
	return true
