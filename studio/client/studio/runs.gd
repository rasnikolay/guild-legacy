extends Control

signal observe(id: String)
signal inspect_bonus(id: String)
signal stop_repeat(id: String)

const Strip := preload("res://r02/insignia/party_strip.gd")
var buttons: Array[Button] = []
var _ids: Array[String] = []
var _stop: Array[Button] = []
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
			var strip := Strip.new()
			b.add_child(strip)
			strip.position = Vector2(8, 14)
			b.alignment = HORIZONTAL_ALIGNMENT_RIGHT
			for state in ["normal", "hover", "pressed", "disabled"]:
				var box := StyleBoxFlat.new()
				box.bg_color = Color("#18323b") if state == "hover" else Color("#0c1c25ed")
				box.border_color = Color("#e6c488") if state == "hover" else Color("#516267")
				box.set_border_width_all(1)
				box.content_margin_left = 180
				box.content_margin_right = 12
				b.add_theme_stylebox_override(state, box)


func present(home: Dictionary, current := "") -> void:
	_current = current
	_ids.clear()
	_bonus.clear()
	var runs: Array = home.get("runs", [])
	var roster := []
	for hero in home.get("heroes", []):
		roster.append(hero.id)
	for i in buttons.size():
		var b := buttons[i]
		b.visible = i < runs.size() and (not _compact or runs.size() > 1)
		if not _compact:
			var bonus: bool = b.visible and runs[i].get("bonus", false) and runs[i].get("can_decline", false)
			var away_only: bool = b.visible and runs[i].get("away", false) and not runs[i].get("repeat", false)
			_stop[i].visible = b.visible and (bonus or away_only or runs[i].get("repeat", false))
			if bonus:
				_bonus[runs[i].id] = true
			_stop[i].text = "Итог или\nотказ" if bonus else "Остановить\nповтор"
			_stop[i].tooltip_text = "Проверить выдачу и отказаться от добавки" if bonus else "Отключить повтор и АФК после этой вылазки."
			if away_only and not bonus:
				_stop[i].text = "Снять АФК"
				_stop[i].tooltip_text = "Повтор уже остановлен. Не продолжать эту вылазку после закрытия игры."
		if not b.visible:
			continue
		var row: Dictionary = runs[i]
		_ids.append(row.id)
		var status := ("Пауза ×" if row.paused else "×") + str(int(row.speed))
		var group := PackedStringArray()
		for id in row.slots:
			if not id.is_empty():
				group.append(id)
		var who := "Отряд " + "·".join(group)
		var where := "%s · зал %d/3" % [row.title, int(row.room)]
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
		if row.get("repeat", false):
			status += " · %s %d" % ["АФК" if row.get("away", false) else "Повтор", int(row.cycle)]
		elif row.get("away", false):
			status += " · АФК без повтора"
		b.tooltip_text = "%s · %s · %s" % [who, where, status]
		if _compact:
			b.text = "%s · зал %d · %s" % [who, int(row.room), status.get_slice(" · ", 0)]
		else:
			b.get_child(0).present(row.slots, roster, int(row.scene_id), row.paused, false)
			b.text = "%s\n%s   ·   Смотреть" % [where, status]
		b.accessibility_name = "Смотреть · " + b.tooltip_text
	set_busy(false)


func set_busy(busy: bool) -> void:
	for i in buttons.size():
		buttons[i].disabled = busy or i >= _ids.size() or _ids[i] == _current
		if not _compact:
			_stop[i].disabled = busy or not _stop[i].visible


func _remember(index: int) -> void:
	_pressed = _ids[index] if index < _ids.size() else ""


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
