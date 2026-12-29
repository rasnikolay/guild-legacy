extends Control

signal observe(id: String)
signal inspect_bonus(id: String)
signal stop_repeat(id: String)

const Strip := preload("res://r02/insignia/party_strip.gd")
const Episodes := preload("res://r02/receipt/episodes.gd")
const Interface := preload("res://r02/insignia/interface.gd")
var _reviews: Array[Button] = []
var _sources: Array = []
var _held := []
var buttons: Array[Button] = []
var _ids: Array[String] = []
var _stop: Array[Button] = []
var _names: Array[Label] = []
var _bonus := {}
var _compact := false
var _current := ""
var _pressed := ""


func mount(host: Control, compact: bool) -> void:
	_compact = compact
	mouse_filter = MOUSE_FILTER_IGNORE
	host.add_child(self)
	position = Vector2(258, 96) if compact else Vector2(760, 92)
	for i in 3:
		var b := Button.new()
		add_child(b)
		buttons.append(b)
		b.position = Vector2(i * 265, 0) if compact else Vector2(0, i * 70)
		b.size = Vector2(256, 44) if compact else Vector2(496, 64)
		b.clip_text = true
		b.add_theme_font_size_override("font_size", 16)
		b.button_down.connect(_remember.bind(i))
		b.pressed.connect(_watch.bind(i))
		b.hide()
		if not compact:
			var stop := Button.new()
			add_child(stop)
			_stop.append(stop)
			stop.position = Vector2(-158, i * 70)
			stop.size = Vector2(148, 64)
			stop.text = "Остановить\nповтор"
			stop.add_theme_font_size_override("font_size", 16)
			stop.tooltip_text = "Отключить повтор и продолжение при закрытии. Текущий поход завершится как обычно."
			stop.button_down.connect(_remember.bind(i))
			stop.pressed.connect(_halt.bind(i))
			stop.hide()
			var review := Button.new()
			add_child(review)
			_reviews.append(review)
			review.add_theme_font_size_override("font_size", 15)
			review.button_down.connect(_remember.bind(i))
			review.pressed.connect(_review.bind(i))
			review.hide()
			var strip := Strip.new()
			b.add_child(strip)
			strip.position = Vector2(8, 24)
			var names := Label.new()
			names.position = Vector2(10, 1)
			names.size = Vector2(476, 21)
			names.mouse_filter = MOUSE_FILTER_IGNORE
			names.clip_text = true
			names.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			names.add_theme_font_size_override("font_size", 15)
			names.add_theme_color_override("font_color", Color("#ffda99"))
			b.add_child(names)
			_names.append(names)
			b.add_theme_font_size_override("font_size", 15)
			b.add_theme_constant_override("line_spacing", 0)
			b.alignment = HORIZONTAL_ALIGNMENT_RIGHT
			var box := StyleBoxEmpty.new()
			box.content_margin_left = 180
			box.content_margin_right = 12
			box.content_margin_top = 20
			box.content_margin_bottom = 0
			b.add_theme_stylebox_override("normal", box)
			for action in [b, stop, review]:
				Interface.button(action, "secondary")


static func _party(slots: Array, names: Dictionary, selected: Variant) -> String:
	var labels := PackedStringArray()
	for seat in slots.size():
		var id: Variant = slots[seat]
		if not id is String or id.is_empty():
			continue
		var label: String = names.get(id, "")
		if label.is_empty():
			label = "№" + id
		elif names.values().count(label) > 1:
			label = "№%s · %s (место %d)" % [id, label, seat + 1]
		if id == selected:
			label = "[" + label + "]"
		labels.append(label)
	return "   ·   ".join(labels)


static func numbers(slots: Array) -> String:
	var ids := PackedStringArray()
	for id in slots:
		if id is String and not id.is_empty():
			ids.append("№" + id)
	return ", ".join(ids)


static func pursuing(row: Dictionary, goal: Dictionary) -> bool:
	return goal.get("id") is String and not goal.id.is_empty() and not goal.get("selected",false) and row.get("until_focus") == goal.id and row.get("repeat") == true and row.get("assignment_id") == row.get("id") and row.get("id") is String and not row.id.is_empty()


static func series_goal(row: Dictionary, short := false) -> String:
	var info: Variant = row.get("series_focus")
	if (not info is Dictionary or not info.get("id") is String or info.id.is_empty()
			or info.id != row.get("until_focus") or not info.get("title") is String or info.title.is_empty()
			or not info.get("selected") is bool or not info.get("funded") is bool or not info.get("missing") is Dictionary
			or not row.get("id") is String or row.id.is_empty() or row.get("assignment_id") != row.id):
		return ""
	for field in ["gold","metal"]:
		var n: Variant = info.missing.get(field)
		if not (n is int or n is float) or n < 0 or n > 4294967295 or n != int(n):
			return ""
	var title: String = "Цель серии · " + info.title
	if short:
		return title
	if info.selected:
		return title + " · уже оплачено"
	if info.funded:
		return title + " · сейчас хватает средств"
	return title + " · сейчас не хватает %d зол. / %d мет." % [info.missing.gold,info.missing.metal]


static func _assignment(row: Dictionary, goal := {}) -> String:
	var parts := PackedStringArray()
	if row.get("goal_name") is String and not row.goal_name.is_empty():
		parts.append("Цель · " + row.goal_name)
	var series := series_goal(row)
	if not series.is_empty():
		parts.append(series)
		if goal.get("id") != row.until_focus and goal.get("title") is String:
			parts.append("Закреплено отдельно · " + goal.title)
	elif pursuing(row,goal) and goal.get("title") is String:
		parts.append("До цели · " + goal.title)
	var paid: Variant = row.get("income")
	if paid is Dictionary and row.get("assignment_id") == row.get("id") and row.has("id") and paid.get("gold") is String and paid.get("metal") is String:
		parts.append("За серию · Получено %s зол. / %s мет." % [paid.gold,paid.metal])
	return " · ".join(parts)


static func valid_speed(speed: Variant) -> bool:
	# JSON may carry a whole speed as a float. Validate before conversion.
	return (speed is int or speed is float) and (speed == 1 or speed == 2 or speed == 4)


static func _watch_status(row: Dictionary, pace: String) -> String:
	if pace.is_empty() or not row.get("away") is bool or not row.get("id") is String or row.id.is_empty():
		return pace
	if not row.away:
		return pace + " · только в игре"
	if row.paused:
		return pace + " · АФК ждёт"
	if not row.get("repeat") is bool:
		return pace
	return pace + (" · и вне игры" if row.repeat else " · АФК до конца")


func present(home: Dictionary, current := "") -> void:
	_current = current
	_ids.clear()
	_sources.clear()
	_bonus.clear()
	var runs: Array = home.get("runs", [])
	var roster := []
	var names := {}
	for hero in home.get("heroes", []):
		roster.append(hero.id)
		if hero.get("name") is String:
			names[hero.id] = hero.name
	for i in buttons.size():
		var b := buttons[i]
		b.visible = i < runs.size() and (not _compact or runs.size() > 1)
		if not _compact:
			if not b.visible:
				_reviews[i].hide()
			var bonus: bool = b.visible and runs[i].get("bonus", false) and runs[i].get("can_decline", false)
			var away_only: bool = b.visible and runs[i].get("away") == true and runs[i].get("repeat") == false
			_stop[i].visible = b.visible and (bonus or away_only or runs[i].get("repeat", false))
			if bonus:
				_bonus[runs[i].id] = true
			_stop[i].text = "Итог или\nотказ" if bonus else "Остановить\nповтор"
			_stop[i].tooltip_text = "Проверить выдачу и отказаться от добавки" if bonus else "Отключить повтор и АФК после этой вылазки."
			if away_only and not bonus:
				_stop[i].text = "Снять АФК"
				_stop[i].tooltip_text = "Повтор уже остановлен. Не продолжать эту вылазку после закрытия игры."
		if not b.visible:
			if not _compact:
				_names[i].text = ""
			b.text = ""
			b.tooltip_text = ""
			b.accessibility_name = ""
			continue
		var row: Dictionary = runs[i]
		_ids.append(row.id)
		var pace := ""
		var speed: Variant = row.get("speed")
		if row.get("paused") is bool and valid_speed(speed):
			pace = ("Пауза ×" if row.paused else "×") + str(int(speed))
		var who := ""
		var where := "%s · зал %d/3" % [preload("res://r02/map/navigator.gd").titled(row), int(row.room)]
		var task := _assignment(row,home.focus if home.get("focus") is Dictionary else {})
		if row.get("bonus", false) or int(row.room) == 4:
			where = "%s · за чертежом" % row.title
		elif row.get("escort_failed", false):
			where += " · охрана сорвана"
		elif row.get("order") == "escort":
			where += " · охрана №" + str(row.get("protected_hero_id", ""))
		elif row.get("order") == "mining":
			where += " · добыча"
		elif row.get("order") == "blueprint":
			where += " · за чертежом"
		var held: bool = home.get("storage_hold", false) == true
		var action: String = "Остановлено" if held else _watch_status(row, pace)
		var status: String = action
		if not held and row.get("repeat") == true and (row.get("cycle") is int or row.get("cycle") is float):
			status += (" · " if not status.is_empty() else "") + "Повтор %d" % int(row.cycle)
		if _compact:
			var group := PackedStringArray()
			for id in row.slots:
				if not id.is_empty():
					group.append(id)
			who = "Отряд " + "·".join(group)
			b.text = "%s · зал %d" % [who, int(row.room)]
			if not status.is_empty():
				b.text += " · " + status.get_slice(" · ", 0)
		else:
			var rooms := Episodes.rooms(row)
			var window := Episodes.rear(row)
			_sources.append([row.id, row.get("attempt_id"), row.get("cycle"), row.room])
			_reviews[i].visible = not row.get("bonus", false) and (not rooms.is_empty() or not window.is_empty())
			if _reviews[i].visible:
				var review := _reviews[i]
				review.position = Vector2(-222 if _stop[i].visible else -158, i * 70)
				review.size = Vector2(58 if _stop[i].visible else 148, 64)
				review.text = ("Залы" if _stop[i].visible else "Разбор зала") if window.is_empty() else "Тыл"
				review.clip_text = true
				review.tooltip_text = "Завершённые залы · " + str(row.title) if window.is_empty() else Episodes.caption(window)
				review.accessibility_name = review.tooltip_text
			var strip := b.get_child(0) as Strip
			strip.visible = row.get("paused") is bool
			if strip.visible:
				strip.present(row.slots, roster, int(row.scene_id), row.paused, false)
			who = _party(row.slots, names, home.get("hero_id", ""))
			var caption := _names[i]
			caption.text = who
			if not task.is_empty():
				caption.text += " · " + task
				var font := caption.get_theme_font("font")
				if font.get_string_size(caption.text,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x > caption.size.x:
					var series := series_goal(row,true)
					caption.text = numbers(row.slots) + " · " + (task if series.is_empty() else series)
					if not series.is_empty() and task.contains("За серию · Получено "):
						var with_income := caption.text + " · " + task.substr(task.rfind("Получено "))
						if font.get_string_size(with_income,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x <= caption.size.x:
							caption.text = with_income
			b.text = "%s\n%s" % [where, "Смотреть" if action.is_empty() else action + " · Смотреть"]
		b.tooltip_text = "%s · %s" % [who, where]
		if not status.is_empty():
			b.tooltip_text += " · " + status
		if not task.is_empty():
			b.tooltip_text += "\n" + task
		b.accessibility_name = "Смотреть · " + b.tooltip_text
	if not _compact:
		_link_rows()
	set_busy(false)


func _link_rows() -> void:
	# Нельзя оставить ссылку на исчезнувший разбор при смене вылазки.
	var above := {}
	for i in _ids.size():
		var left: Button
		for action: Button in [_reviews[i], _stop[i], buttons[i]]:
			if not action.visible:
				continue
			action.focus_neighbor_left = action.get_path_to(left) if left else NodePath()
			action.focus_neighbor_right = NodePath()
			if left:
				left.focus_neighbor_right = left.get_path_to(action)
			left = action
			var upper: Button = above.get(action.position.x)
			action.focus_neighbor_top = action.get_path_to(upper) if upper else NodePath()
			action.focus_neighbor_bottom = NodePath()
			if upper:
				upper.focus_neighbor_bottom = upper.get_path_to(action)
			above[action.position.x] = action


func set_busy(busy: bool) -> void:
	for i in buttons.size():
		buttons[i].disabled = busy or i >= _ids.size() or _ids[i] == _current
		if not _compact:
			_stop[i].disabled = busy or not _stop[i].visible
			_reviews[i].disabled = busy or not _reviews[i].visible


func _remember(index: int) -> void:
	_pressed = _ids[index] if index < _ids.size() else ""
	_held = _sources[index] if index < _sources.size() else []


func _review(index: int) -> void:
	if not _reviews[index].is_visible_in_tree() or _reviews[index].disabled or _held != _sources[index]:
		return
	set_busy(true)
	inspect_bonus.emit(_ids[index])


func _halt(index: int) -> void:
	if not is_visible_in_tree() or _stop[index].disabled or _pressed != _ids[index]:
		return
	set_busy(true)
	if _bonus.has(_ids[index]):
		inspect_bonus.emit(_ids[index])
	else:
		stop_repeat.emit(_ids[index])


func _watch(index: int) -> void:
	if not is_visible_in_tree() or buttons[index].disabled:
		return
	# Между нажатием и отпусканием другая группа могла закончить поход.
	if not _pressed.is_empty() and _pressed != _ids[index]:
		return
	set_busy(true)
	observe.emit(_ids[index])
