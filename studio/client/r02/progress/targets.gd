extends Control

signal closed()
signal travel(destination: String, goal: Dictionary)

const Art := preload("res://r02/gear/art.gd")
const SLOTS := ["Клинок", "Броня", "Перчатки", "Ботинки"]
var _sets: Array = []
var _rows: Array = []
var _preset := OptionButton.new()
var _slot := OptionButton.new()
var _sample := Control.new()
var _list := ItemList.new()
var _detail := RichTextLabel.new()
var _stop := CheckBox.new()
var _source := Button.new()
var _routes := OptionButton.new()
var _equip := Button.new()
var _metal := Button.new()
var _forge := Button.new()
var _back := Button.new()
var _heading := Label.new()
var _row := {}
var _waiting := false


func _place(node: Control, rect: Rect2, caption := "") -> void:
	add_child(node)
	node.position = rect.position
	node.size = rect.size
	node.add_theme_font_size_override("font_size", 18)
	if node is Button:
		node.text = caption
		node.clip_text = true


func _ready() -> void:
	set_anchors_preset(PRESET_CENTER)
	offset_left = -640
	offset_top = -360
	offset_right = 640
	offset_bottom = 360
	var bg := ColorRect.new()
	bg.color = Color("#101e26")
	_place(bg, Rect2(0, 0, 1280, 720))
	_place(_heading, Rect2(40, 18, 660, 56))
	_heading.clip_text = true
	_heading.add_theme_color_override("font_color", Color("#ffda99"))
	_place(_equip, Rect2(718, 20, 264, 46), "Применить набор…")
	_equip.pressed.connect(_go.bind("gear"))
	_place(_back, Rect2(996, 20, 244, 46), "К развитию   Esc")
	_back.pressed.connect(leave)
	_preset.fit_to_longest_item = false
	_place(_preset, Rect2(40, 86, 360, 48))
	_place(_slot, Rect2(412, 86, 202, 48))
	_slot.fit_to_longest_item = false
	_place(_sample, Rect2(566, 86, 48, 48))
	_sample.mouse_filter = MOUSE_FILTER_IGNORE
	_sample.hide()
	_sample.draw.connect(_draw_sample)
	for title in SLOTS:
		_slot.add_item(title)
	_preset.item_selected.connect(_filter)
	_slot.item_selected.connect(_filter)
	_place(_list, Rect2(40, 150, 574, 450))
	_list.item_selected.connect(_choose)
	_routes.fit_to_longest_item = false
	_place(_routes, Rect2(640, 86, 600, 48))
	_routes.item_selected.connect(_change_source)
	_place(_detail, Rect2(640, 150, 600, 390))
	_detail.add_theme_font_size_override("normal_font_size", 18)
	_detail.focus_mode = FOCUS_ALL
	_place(_stop, Rect2(640, 552, 600, 48), "Завершить повтор при первой находке")
	_place(_metal, Rect2(40, 626, 276, 56), "За ресурсами")
	_place(_forge, Rect2(328, 626, 286, 56), "К заточке")
	_place(_source, Rect2(640, 626, 600, 56), "Карта · защитить цель набора")
	_source.pressed.connect(_go.bind("set_target"))
	_metal.pressed.connect(_go.bind("map"))
	_forge.pressed.connect(_go.bind("forge"))


func present(view: Dictionary, account: Dictionary, context: Dictionary) -> void:
	_waiting = false
	_sets = view.loadouts
	_heading.text = "Цель набора   ·   %s      Золото %s    Металл %s" % [view.hero_name, account.gold, account.metal]
	if not str(view.get("message", "")).is_empty():
		_heading.text = view.message + "  " + _heading.text
	_heading.tooltip_text = _heading.text
	_preset.clear()
	for i in _sets.size():
		_preset.add_item("%d · %s" % [i + 1, _sets[i].name])
	_preset.select(clampi(int(context.get("preset", 0)), 0, _sets.size() - 1))
	_slot.select(clampi(int(context.get("slot", 0)), 0, 3))
	show()
	_refresh(context)


func _filter(_index: int) -> void:
	_refresh({})


func _refresh(context: Dictionary) -> void:
	_routes.hide()
	_rows.clear()
	_list.clear()
	var current := -1
	for item in _sets[_preset.selected].targets:
		if int(item.slot) != _slot.selected:
			continue
		if item.route_id == context.get("route_id") and item.difficulty == context.get("difficulty") and item.name == context.get("name") and (
				not context.has("index") or (item.get("index") == context.index and item.get("version") == context.get("version"))):
			current = _rows.size()
		var line := "%s · %s · %s%%" % [preload("res://r02/map/navigator.gd").titled(item), item.name, item.percent]
		_list.add_item(line)
		_list.set_item_tooltip(_rows.size(), line + "\n" + item.reason)
		if item.key.is_empty():
			_list.set_item_custom_fg_color(_rows.size(), Color("#aab7bf"))
		elif current < 0:
			current = _rows.size()
		_rows.append(item)
	_row = {}
	_equip.disabled = _rows.is_empty()
	_stop.button_pressed = false
	_detail.text = "Для этого места пока нет предложений."
	_source.disabled = true
	_stop.disabled = true
	_metal.hide()
	_forge.hide()
	if not _rows.is_empty():
		current = maxi(0, current)
		_list.select(current)
		_list.ensure_current_is_visible()
		_choose(current)
		_list.grab_focus()
	else:
		_refresh_sample()
		_slot.grab_focus()


func _refresh_sample() -> void:
	var slot: Variant = _row.get("slot")
	var shape: Variant = _row.get("shape")
	var tint: Variant = _row.get("color")
	_sample.visible = ((slot is int or slot is float) and slot == _slot.selected
			and slot >= 0 and slot < Art.SHAPES.size()
			and shape is String and shape in Art.SHAPES[int(slot)]
			and tint is String and Art.TIERS.has(tint)
			and not _row.get("key", "").is_empty() and not _row.get("name", "").is_empty())
	_slot.size.x = 146 if _sample.visible else 202
	_detail.accessibility_description = ("Образец · %s. Отделка находки может отличаться." % _row.name
			if _sample.visible else "")
	_sample.queue_redraw()


func _draw_sample() -> void:
	if _sample.visible:
		# The owner and protection in the row describe the previous item.
		var sample := {"shape":_row.shape, "color":_row.color}
		Art.new(_sample).icon(_sample.size * 0.5, _slot.selected, sample, 21.0)


static func _chance(row: Dictionary) -> String:
	if row.get("guaranteed", false):
		return "Гарантия за победу №%s" % row.guarantee_number if row.get("guarantee_number") != null else "Гарантия за следующую победу"
	if not row.get("success_tenths") is Array:
		return "Шанс за несколько побед неизвестен · таблица меняется"
	var values := PackedStringArray()
	for n in row.success_tenths:
		values.append(("%.1f" % (float(n) / 10.0)).replace(".", ",") + "%")
	return " / ".join(values)


func _source_row(source: Dictionary) -> int:
	if source.get("key","").is_empty():
		return -1
	for i in _rows.size():
		var row: Dictionary = _rows[i]
		if row.key != source.key:
			continue
		for field in ["route_id","difficulty","index","version","percent"]:
			if source.has(field) and row.get(field) != source[field]:
				return -1
		return i
	return -1


func _change_source(index: int) -> void:
	if _waiting or index < 0 or index >= _routes.item_count:
		return
	var key: String = _routes.get_item_metadata(index)
	for i in _rows.size():
		if not key.is_empty() and _rows[i].key == key:
			_list.select(i)
			_list.ensure_current_is_visible()
			_choose(i)
			return


func _choose(index: int) -> void:
	_row = _rows[index]
	_refresh_sample()
	var item := _row
	var lines := PackedStringArray(["%s · %s · %s%% за победу" % [item.title, item.name, item.percent]])
	if _sample.visible:
		lines[0] = "Образец · " + lines[0] + ". Отделка находки может отличаться."
	_routes.clear()
	var sources: Array = item.get("sources",[]).filter(func(source): return _source_row(source) >= 0)
	_routes.visible = not sources.is_empty()
	_detail.position.y = 150 if _routes.visible else 90
	_detail.size.y = 390 if _routes.visible else 450
	if _routes.visible:
		lines.append("Одна и та же вещь · шанс получить хотя бы одну за 1 / 2 / 3 / 4 независимые победы")
		var current := -1
		for source in sources:
			var title := "%s · %s%%" % [preload("res://r02/map/navigator.gd").titled(source), source.percent]
			var i := _routes.item_count
			var terms := preload("res://r02/map/loot_sources.gd").terms(source,source.get("risk"))
			var danger: String = source.get("danger","")
			var detail := title
			if not terms.is_empty():
				detail += "\n" + terms
			if not danger.is_empty() and not source.get("risk") is Dictionary:
				detail += "\n" + danger
			_routes.add_item(title + (" · %d золота" % source.gold if not terms.is_empty() else ""))
			_routes.get_popup().set_item_tooltip(i,detail)
			_routes.set_item_metadata(i, source.key)
			if source.key == item.key:
				current = i
			lines.append(detail + "\n" + _chance(source))
		_routes.select(current)
		if current < 0:
			_routes.text = "Выбрать доступный источник"
	elif item.has("success_tenths"):
		lines.append(_chance(item))
	elif item.miss_three_percent == null:
		lines.append("Состав добычи изменится. Риск за три победы неизвестен.")
	else:
		lines.append("После трёх побед риск остаться без цели — %s%%." % str(item.miss_three_percent).replace(".", ","))
	lines.append("Сейчас · " + (item.previous if not item.previous.is_empty() else "свободное место"))
	if not item.owner.is_empty():
		lines.append("Носит · " + item.owner)
	if not item.before.is_empty():
		lines.append("Было · " + item.before + "\nСтанет · " + item.after)
	if not item.reason.is_empty():
		lines.append(item.reason)
	lines.insert(1, "Первая находка закрепится до ручного снятия защиты. Без отметки она не остановит серию. Замена в наборе — по подтверждению в итогах.")
	_stop.tooltip_text = "Серия остановится по первому из отмеченных условий. За остальными можно отправиться вручную."
	if not item.repeat_reason.is_empty():
		lines.append("Повтор · " + item.repeat_reason)
	_stop.button_pressed = false
	_source.disabled = item.key.is_empty() or _waiting
	_stop.disabled = _source.disabled or not item.repeat_reason.is_empty()
	_forge.visible = item.sharpen is Dictionary
	_metal.visible = _forge.visible and item.sharpen.source_route != null
	if _forge.visible:
		var cost: Dictionary = item.sharpen
		lines.append("Заточка текущей вещи · золото %s, металл %s. Не хватает %s и %s." % [cost.gold, cost.metal, cost.missing_gold, cost.missing_metal])
	if item.get("pair_sharpen") is Dictionary:
		var pair: Dictionary = item.pair_sharpen
		lines.append("Первая заточка двух вещей · золото %s, металл %s. Не хватает %s золота и %s металла." % [pair.gold, pair.metal, pair.missing_gold, pair.missing_metal])
	_detail.text = ("\n" if sources.size() > 1 else "\n\n").join(lines)
	_detail.scroll_to_line(0)


func _go(destination: String) -> void:
	if _waiting or _row.is_empty() or (destination == "set_target" and _source.disabled):
		return
	_waiting = true
	var cost: Dictionary = _row.sharpen if _row.sharpen is Dictionary and destination in ["map", "forge"] else {}
	travel.emit(destination, {"id":"targets", "context":_row, "key":_row.key, "stop":_stop.button_pressed,
		"title":_row.name if cost.is_empty() else "Заточка", "selected":false,
		"gold":cost.get("gold", 0), "metal":cost.get("metal", 0), "item_id":cost.get("id", ""),
		"source_route":cost.get("source_route", _row.route_id), "source_difficulty":cost.get("source_difficulty", _row.difficulty)})


func show_error(message: String) -> void:
	_waiting = false
	_detail.text = message + "\n\n" + _detail.text
	_detail.scroll_to_line(0)


func menu_open() -> bool:
	return _routes.get_popup().visible or _slot.get_popup().visible or _preset.get_popup().visible


func leave() -> void:
	if not _waiting:
		hide()
		closed.emit()
