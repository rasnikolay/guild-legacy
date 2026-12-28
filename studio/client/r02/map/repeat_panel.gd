extends ColorRect

signal dismissed()
signal goal_changed()
signal inspect(option: Dictionary)

var paths := OptionButton.new()
var preview := {}
var _waiting := false
var _limit := Label.new()
var _home := preload("res://r02/insignia/repeat_home.gd").new()
var _applied := false
var _apply := Button.new()
var _target := ""
signal started(away: bool, until_focus: String)

const Navigator := preload("res://r02/map/navigator.gd")
var _panel := Panel.new()
var _details := RichTextLabel.new()
var _until := CheckBox.new()
var _node_id := ""
var personal := OptionButton.new()
var _away := CheckBox.new()
var _back := Button.new()
var _start := Button.new()
var _sent := false
var _warnings := {}
var _description := ""
var _terms := ""
var _title := Label.new()
var _lights := preload("res://r02/insignia/room_lights.gd").new()
var _badges := {}
var _route_name := ""
var _remaining := false
var _destinations := {}
var _separate_choices := []
var _remaining_team := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color("#050d15e8")
	add_child(_panel)
	_panel.set_anchors_preset(PRESET_CENTER)
	_panel.offset_left = -410
	_panel.offset_right = 410
	_panel.offset_top = -342
	_panel.offset_bottom = 342
	var box := StyleBoxFlat.new()
	box.bg_color = Color("#132732")
	box.border_color = Color("#c59f67")
	box.set_border_width_all(2)
	_panel.add_theme_stylebox_override("panel", box)
	_title.clip_text = true
	_title.add_theme_color_override("font_color", Color("#f6d69d"))
	_place(_title, Rect2(36, 20, 510, 48))
	_place(_lights, Rect2(552, 20, 232, 48))
	_place(_details, Rect2(36, 82, 748, 242))
	_details.add_theme_font_size_override("normal_font_size", 19)
	_details.focus_mode = FOCUS_ALL
	_place(_until, Rect2(36, 280, 748, 46))
	_until.clip_text = true
	personal.item_selected.connect(_warn)
	personal.fit_to_longest_item = false
	personal.clip_text = true
	personal.get_popup().max_size = Vector2i(1050, 480)
	_place(personal, Rect2(36, 332, 748, 46))
	_place(_away, Rect2(36, 392, 748, 48))
	_place(paths, Rect2(360, 392, 424, 48))
	paths.fit_to_longest_item = false
	paths.clip_text = true
	paths.item_selected.connect(_inspect)
	_away.text = "Продолжать при закрытии"
	# В примерке АФК скрыт. Место применения никогда не занимает отправка.
	_place(_apply, Rect2(36, 392, 316, 48))
	_apply.hide()
	_apply.pressed.connect(_apply_pair)
	_place(_home, Rect2(36,448,744,130))
	_limit.text = "До 8 часов за перерыв в личном темпе. На паузе время боя не идёт. На пределе повтор отключится, незавершённый поход останется на паузе. Награды даются за рассчитанные победы."
	_limit.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_limit.add_theme_color_override("font_color", Color("#b5d3d9"))
	_place(_limit, Rect2(38, 448, 744, 130))
	_place(_back, Rect2(36, 600, 246, 56))
	_back.text = "К карте   Esc"
	_back.pressed.connect(cancel)
	_place(_start, Rect2(298, 600, 486, 56))
	_start.clip_text = true
	_start.pressed.connect(_submit)
	_away.toggled.connect(_caption)
	_away.toggled.connect(func(_value):
		if not _remaining and preview.is_empty() and not _waiting:
			_warn(personal.selected))
	hide()


func _place(node: Control, rect: Rect2) -> void:
	_panel.add_child(node)
	node.position = rect.position
	node.size = rect.size


static func _reward(row: Dictionary) -> String:
	var payout: Variant = row.get("payout")
	if not payout is Dictionary or not payout.has("gold") or not payout.has("xp"):
		return ""
	var text := "При победе · %d золота в казну, %d опыта каждому." % [payout.gold,payout.xp]
	if payout.get("missing_after") is Dictionary:
		var left: Dictionary = payout.missing_after
		text += " До цели останется %d зол. / %d мет." % [left.gold,left.metal]
	return text + "\n"


func open(route: Dictionary, team: Array, goal: int, allowed: bool, stop_on_goal := true, order := {}, focus := {}, goals: Array = []) -> void:
	_remaining = false
	_destinations.clear()
	_separate_choices.clear()
	checking(false)
	_sent = false
	_node_id = focus.get("id", "")
	_until.visible = not _node_id.is_empty()
	_until.set_pressed_no_signal(false)
	_details.size.y = 188 if _until.visible else 242
	_route_name = route.title
	_away.set_pressed_no_signal(false)
	var reason: String = route.repeat_reason
	if order.get("id") == "blueprint":
		reason = "За чертежом можно идти только один раз. Снимите заказ для повтора."
	if reason.is_empty() and not allowed:
		reason = route.get("locked_reason", "")
		if reason.is_empty():
			reason = "Выберите свободных героев в разделе «Отряд»." if team.is_empty() else "Отправка недоступна."
	var target := ""
	if goal >= 0:
		var item: Dictionary = route.loot[goal]
		target = "%s · %s · защищена от авторазбора" % [item.name, item.chance]
	var lines := PackedStringArray([
		"Отряд   " + (", ".join(team) if not team.is_empty() else "не выбран"),
		"Поражение завершает серию. Повтор можно отключить во дворе.",
	])
	if not target.is_empty():
		lines.insert(1, "Цель   " + target)
	_badges.clear()
	_warnings.clear()
	personal.clear()
	personal.visible = not goals.is_empty()
	if personal.visible:
		personal.add_item("Без остановки у личного рубежа")
		lines.append("Личный рубеж учитывает уровень и зачёты указанного приёма.")
		for row in goals:
			personal.add_item(row.caption)
			var i := personal.item_count - 1
			personal.set_item_metadata(i, row.goal)
			_badges[i] = row.get("badge", {})
			_warnings[i] = row.get("warning", "")
			personal.get_popup().set_item_tooltip(i, row.caption)
			personal.set_item_disabled(i, not row.reason.is_empty())
			if not row.reason.is_empty():
				lines.append(row.caption + " · " + row.reason)
				personal.get_popup().set_item_tooltip(i, row.caption + " · " + row.reason)
		personal.select(0)
		personal.disabled = not reason.is_empty()
	if _until.visible:
		_until.text = "До улучшения · " + focus.title
		_until.tooltip_text = "Когда условий и средств хватит, текущая вылазка завершится без следующего старта. Покупка только вручную."
		_until.disabled = not reason.is_empty() or not focus.ready or focus.funded or focus.selected
		if _until.disabled:
			lines.insert(1, "До улучшения · " + ("средства уже есть" if focus.funded else focus.source.text))
		else:
			lines.insert(1, _until.tooltip_text)
	if not order.is_empty():
		lines.insert(1, order.caption + " · " + order.risk)
	if personal.visible or _until.visible:
		lines.insert(1, "Первое выполненное условие отменит следующие старты. Начатый поход завершится. Покупка и продолжение только вручную.")
	if goal >= 0:
		lines.insert(1, "Находка завершит повтор." if stop_on_goal else "Находка не завершает повтор.")
	if not reason.is_empty():
		lines.insert(1, "Недоступно · " + reason)
	_target = target
	_terms = "\n\n".join(lines)
	_description = "%s · фон ×2\n%s%s\n%s" % [Navigator.titled(route), _reward(route) if order.is_empty() else "", _condition(route.repeat_condition, route.get("best","")), _terms]
	_warn(0)
	_start.disabled = not reason.is_empty()
	_away.disabled = _start.disabled
	show()
	_back.grab_focus()


func open_remaining(route: Dictionary, team: Array, source: Dictionary, choices: Array) -> void:
	open(route, team, -1, true, true, {}, {}, choices)
	_remaining = true
	_remaining_team = ", ".join(team)
	personal.set_item_text(0, "Выберите одно условие остановки")
	var lines := PackedStringArray([route.title + " · фон ×2 · " + ", ".join(team),
		"Продолжение серии №" + source.assignment_id + " · одно условие. Поражение завершит серию."])
	if not source.get("stop_reason", "").is_empty():
		lines.append("Прежняя остановка · " + source.stop_reason)
	for row in choices:
		lines.append(row.caption + (" · " + row.reason if not row.reason.is_empty() else ""))
	if source.get("focus") is Dictionary:
		var focus: Dictionary = source.focus
		lines.append("Общая цель отдельно · " + (focus.reason if not focus.reason.is_empty() else "не хватает %s золота и %s металла" % [focus.missing.gold, focus.missing.metal]))
	for i in choices.size():
		if choices[i].has("revision"):
			_destinations[i+1] = choices[i].title
			if choices[i].get("separate",false):
				_separate_choices.append(i+1)
	if not _destinations.is_empty():
		personal.set_item_text(0,"Выберите путь или условие остановки")
		lines[0] = "Пути к цели · %s · фон ×2 · %s" % [source.loot.name,", ".join(team)]
		lines[1] = "При победе · шанс вещи и награда. Поражение завершит серию."
	_description = ("\n" if not _destinations.is_empty() else "\n\n").join(lines)
	_warn(0)
	if not _destinations.is_empty():
		personal.grab_focus()


static func _condition(condition: String, best: String) -> String:
	return condition + (" · рекорд " + best if not best.is_empty() else "")


func _heading(index: int, rooms: Array) -> void:
	var badge: Dictionary = _badges.get(index,{})
	var hero: String = personal_goal().get("hero_id","") if not badge.is_empty() else ""
	var owner: String = personal_goal().get("hero_id","")
	_title.text = badge.title if not hero.is_empty() else ("№%s · Повтор похода" % owner if not owner.is_empty() else "Повтор похода")
	if not _destinations.is_empty():
		_title.text = "Новая серия" if _destinations.has(index) else "Выбор пути"
	_title.tooltip_text = _title.text
	_title.add_theme_font_size_override("font_size", 32 if hero.is_empty() else 24)
	_lights.present(hero, rooms)


func _warn(index: int) -> void:
	_home.present({}, {}, {})
	_limit.show()
	if preview.has("formation"):
		_start.disabled = _sent or _waiting
	_apply.hide()
	_applied = false
	_away.show()
	personal.tooltip_text = personal.get_popup().get_item_tooltip(index) if index > 0 else ""
	personal.accessibility_name = personal.get_item_text(index) if index >= 0 and index < personal.item_count else ""
	preview = {}
	_heading(index, _badges.get(index,{}).get("rooms",[]))
	_caption(_away.button_pressed)
	_back.text = "К карте   Esc"
	show_paths([])
	if _remaining:
		_start.disabled = _sent or personal.disabled or index <= 0 or personal.is_item_disabled(index)
	var warning: String = _warnings.get(index, "")
	var description := _description
	if _remaining and index > 0 and not personal.is_item_disabled(index):
		description = "%s · фон ×2 · %s\nПоражение завершит серию." % [_destinations.get(index,_route_name),_remaining_team]
	_details.text = description if warning.is_empty() else warning + "\n\n" + description
	_details.scroll_to_line(0)
	if not _remaining and index > 0 and not warning.is_empty():
		goal_changed.emit()


func show_paths(options: Array) -> void:
	paths.clear()
	paths.visible = not options.is_empty()
	_away.size.x = 316 if paths.visible else 748
	if not paths.visible:
		return
	if options[0].has("formation"):
		paths.add_item("Проверить пару здесь" if options.size() == 1 else "Проверить пару или путь")
	else:
		var action := "Проверить путь" if options[0].rooms.is_empty() else "Сменить путь"
		paths.add_item(action + " · " + options[0].title if options.size() == 1 else action + "…")
	for option in options:
		var caption := "Проверить пару здесь"
		if not option.has("formation"):
			caption = ("Проверить · " if option.rooms.is_empty() else "Осмотреть · ") + option.title
		paths.add_item(caption)
		paths.set_item_metadata(paths.item_count - 1, option)
		paths.get_popup().set_item_tooltip(paths.item_count - 1, caption)
	paths.select(0)
	paths.tooltip_text = paths.get_item_text(0)


func _inspect(index: int) -> void:
	if _waiting or _sent or not paths.visible:
		return
	if index == 0:
		_warn(personal.selected)
		return
	inspect.emit(paths.get_item_metadata(index))


func checking(value: bool) -> void:
	_waiting = value
	for button in [personal, paths, _start, _back, _away]:
		button.disabled = value
	if value:
		_heading(personal.selected, [])
		_details.text = "Проверяем три зала для выбранного строя…"


func describe_path(option: Dictionary, problem := "") -> void:
	checking(false)
	preview = option
	if option.is_empty():
		_warn(personal.selected)
		_details.text = problem + "\n\n" + _details.text
		(paths if paths.visible else personal).grab_focus()
		return
	var route: String = option.title + " · фон ×2"
	_heading(personal.selected, option.rooms)
	_caption(_away.button_pressed)
	paths.set_item_text(0, "Вернуться к исходному пути")
	paths.tooltip_text = route
	_back.text = "К прежнему пути   Esc"
	_details.text = route + "\n" + _reward(option) + "После залпа по залам · %d / %d / %d. Есть зал с двумя или более целями. Зачёт зависит от применения приёма.\n" % option.rooms + _condition(option.condition,option.best) + "\n" + _terms
	_details.scroll_to_line(0)
	_start.grab_focus()


func describe_pair(option: Dictionary, home: Dictionary, focus: Dictionary, applied: bool) -> void:
	checking(false)
	preview = option
	_applied = applied
	_limit.hide()
	_away.hide()
	paths.hide()
	var goal := personal_goal().duplicate()
	goal.missing_uses = option.formation.missing_uses
	_home.present(home, goal, focus)
	_heading(personal.selected, option.rooms)
	_back.text = "К тройке   Esc"
	_apply.text = "Строй применён" if applied else "Применить этот строй"
	_apply.disabled = applied
	_apply.focus_mode = FOCUS_NONE if applied else FOCUS_ALL
	_apply.show()
	_start.disabled = not applied
	_start.text = "Начать повтор парой"
	_start.tooltip_text = _start.text
	_start.accessibility_name = _start.text
	var text := "%s · фон ×2 · №%s и №%s" % [_route_name, option.slots[0], option.slots[1]]
	text += "\nПосле залпа по залам · %d / %d / %d" % option.rooms
	text += "\nВозможен зачёт при применении приёма. Поражение завершит серию."
	if not _target.is_empty():
		text += "\nДо находки · " + _target
	_details.text = text
	_details.scroll_to_line(0)
	_back.grab_focus()


func personal_goal() -> Dictionary:
	if not personal.visible or personal.selected <= 0 or personal.is_item_disabled(personal.selected):
		return {}
	return personal.get_item_metadata(personal.selected)


func _caption(away: bool) -> void:
	var destination: String = preview.get("title",_route_name)
	_start.text = ("Начать и продолжать вне игры" if away else "Начать повтор в игре") + " · " + destination
	if personal.selected in _separate_choices:
		_start.text = "Открыть отдельный поход · " + _destinations[personal.selected]
	elif _destinations.has(personal.selected):
		_start.text = ("Новая серия вне игры · " if away else "Новая серия · ") + _destinations[personal.selected]
	_start.tooltip_text = _start.text
	_start.accessibility_name = _start.text


func review_separate(route: Dictionary, team: Array, index: int, away: bool) -> void:
	open(route,team,index,true)
	_away.set_pressed_no_signal(away)
	_route_name = Navigator.titled(route)
	_caption(away)
	_title.text = "Отдельная серия"
	_title.tooltip_text = _title.text
	_details.text = "Без привязки к набору и личного рубежа.\n" + _details.text
	_back.text = "К итогу   Esc"
	_back.grab_focus()


func _apply_pair() -> void:
	if (_sent or _waiting or _applied or _apply.disabled or not _apply.is_visible_in_tree()
			or not preview.has("formation")):
		return
	inspect.emit(preview)


func _submit() -> void:
	if _sent or _start.disabled or not is_visible_in_tree() or (_remaining and (personal.selected <= 0 or personal.is_item_disabled(personal.selected))):
		return
	if preview.has("formation") and not _applied:
		return
	_sent = true
	_start.disabled = true
	started.emit(_away.button_pressed, _node_id if _until.visible and _until.button_pressed and not _until.disabled else "")


func cancel() -> void:
	if _waiting:
		return
	if not preview.is_empty() and not _sent:
		_warn(personal.selected)
		(paths if paths.visible else personal).grab_focus()
		return
	if not _sent and is_visible_in_tree():
		hide()
		dismissed.emit()
