extends ColorRect

signal requested(command: Dictionary)
signal sharpen_requested(item_id: String)
signal closed()

const Navigator := preload("res://r02/map/navigator.gd")
const SweepPreview := preload("res://r02/insignia/sweep_preview.gd")
const Opening := preload("res://r02/insignia/opening.gd")

const Volley := preload("res://r02/map/volley.gd")
var _volley := Volley.new()
var _inspect := Button.new()
var _play := Button.new()
var _player := preload("res://r02/map/clip_player.gd").new()
var _streams := []
var _underlay: Array[Control] = []
var _rows := []
var _campaign := ""
var _revision := ""
var _who := ""
var return_preset := -1
var _from_editor := false
var _heading := Label.new()
var _note := Label.new()
var _back := Button.new()
var _rooms: Array[Button] = []
var _columns: Array[RichTextLabel] = []
var _watch: Array[Button] = []
var _watch_enabled := false
var _request := {}
var _route := Vector2i()
var _waiting := false
var _stale := false
var _blade := preload("res://r02/insignia/sharpen.gd").new()
var _return_enabled := false
var _focus_blade := false
var _preferred_item := ""


func _ready() -> void:
	set_anchors_preset(PRESET_CENTER)
	offset_left = -640
	offset_right = 640
	offset_top = -360
	offset_bottom = 360
	color = Color("#101e26")
	_place(_heading, Rect2(40, 22, 878, 54))
	_heading.add_theme_font_size_override("font_size", 25)
	_heading.clip_text = true
	_heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_place(_back, Rect2(942, 22, 298, 54))
	_back.pressed.connect(leave)
	for i in 3:
		var button := Button.new()
		_place(button, Rect2(40 + i * 198, 96, 182, 48))
		button.text = "Зал %d" % (i + 1)
		button.pressed.connect(_query.bind(i + 1))
		_rooms.append(button)
	_place(_note, Rect2(642, 86, 598, 70))
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_note.add_theme_font_size_override("font_size", 17)
	for i in 2:
		var panel := RichTextLabel.new()
		_place(panel, Rect2(40 + 610 * i, 168, 590, 518))
		panel.add_theme_font_size_override("normal_font_size", 18)
		var style := StyleBoxFlat.new()
		style.bg_color = Color("#19323d")
		style.set_content_margin_all(18)
		panel.add_theme_stylebox_override("normal", style)
		panel.focus_mode = FOCUS_ALL
		panel.focus_entered.connect(_mark_column.bind(i))
		_columns.append(panel)
		var watch := Button.new()
		_place(watch, Rect2(40 + 610 * i, 168, 590, 44))
		watch.clip_text = true
		watch.focus_entered.connect(_mark_column.bind(i))
		watch.pressed.connect(_choose_watch.bind(i))
		watch.hide()
		_watch.append(watch)
	_place(_blade, Rect2(40, 510, 1200, 116))
	_blade.button.pressed.connect(_open_forge)
	_place(_inspect, Rect2(40, 638, 1200, 48))
	_inspect.text = "Кого задел залп"
	_inspect.pressed.connect(_open_volley)
	_inspect.hide()
	add_child(_volley)
	_volley.closed.connect(_resume)
	_place(_play,Rect2(650,638,590,48))
	_play.text = "Показать приём"
	_play.pressed.connect(_show_clip)
	_play.hide()
	add_child(_player)
	_player.closed.connect(_return_clip)


func _show_clip() -> void:
	if _waiting or _stale or _streams.size() != 2 or not _play.is_visible_in_tree():
		return
	for node in get_children():
		if node is Control and node.visible:
			_underlay.append(node)
			node.hide()
	_player.open(_streams,_rows,_request.hero_id,_request.room,maxi(0,return_preset))


func _return_clip(index: int) -> void:
	for node in _underlay:
		node.show()
	_underlay.clear()
	if not _stale and is_visible_in_tree():
		_columns[index].grab_focus()


func _open_volley() -> void:
	if _stale or _waiting or _rows.size() != 2:
		return
	for node in get_children():
		if node != _volley and node != _player:
			node.hide()
	_volley.compare(_rows, _request.room, _who)


func _resume() -> void:
	for node in get_children():
		if node != _volley and node != _player:
			node.show()
	for button in _watch:
		button.visible = not button.text.is_empty() and not _stale
	_blade.visible = not _blade.item_id.is_empty() and not _stale
	_play.visible = not _streams.is_empty() and not _stale
	if _stale:
		_inspect.hide()
		_back.grab_focus()
	else:
		_inspect.grab_focus()


func _place(node: Control, rect: Rect2) -> void:
	add_child(node)
	node.position = rect.position
	node.size = rect.size


func open(route: Dictionary, slots: Array, hero: Dictionary, room: int, problem: String,
		report: bool, sharpen_return_enabled := false, sweep_watch_enabled := false, home: Dictionary = {}) -> void:
	return_preset = -1
	_from_editor = not report
	_watch_enabled = sweep_watch_enabled
	_return_enabled = sharpen_return_enabled
	_focus_blade = false
	_preferred_item = ""
	if _volley.visible:
		_volley.leave()
	_campaign = home.get("campaign_id", "")
	_revision = home.get("revision", "")
	_who = hero.get("name", "")
	_back.text = "К итогу   Esc" if report else "К отряду   Esc"
	var current := _current_role(home, hero.get("id", ""))
	var label: String = hero.get("name", "Герой")
	if hero.get("id") is String and not hero.id.is_empty():
		label = "№%s %s" % [hero.id, label]
	if not current.is_empty():
		label += " · сейчас " + current
	_heading.text = "Сравнение · %s · %s · %s" % [label, route.title, Navigator.condition(route)]
	_heading.tooltip_text = _heading.text
	_route = Vector2i(int(route.id), int(route.difficulty))
	_request = {"op":"compare_sets", "key":route.key, "slots":slots.duplicate(), "hero_id":hero.get("id",""), "room":room}
	_stale = false
	_waiting = false
	show()
	if not problem.is_empty():
		_clear()
		invalidate(problem)
		_back.grab_focus()
	else:
		_query(room)


static func _current_role(home: Dictionary, hero_id: String) -> String:
	if hero_id.is_empty():
		return ""
	var found: Array = home.get("heroes", []).filter(func(row): return row.get("id") == hero_id)
	if found.size() != 1 or not found[0].get("role") is Dictionary:
		return ""
	return found[0].role.get("title", "")


func _mark_column(i: int) -> void:
	if not _waiting and not _stale and _rows.size() == 2:
		var preset: Variant = _rows[i].get("preset")
		# JSON may carry 0 and 1 as floats. Compare before converting so
		# a fractional value cannot select a different preset by truncation.
		var other: Variant = _rows[1 - i].get("preset")
		if ((preset is int or preset is float) and (preset == 0 or preset == 1)
				and (other is int or other is float) and other == 1 - int(preset)):
			return_preset = int(preset)
			if _from_editor:
				_back.text = "К набору №%d   Esc" % (return_preset + 1)


func _clear() -> void:
	if _player.visible:
		_player.leave()
	_streams = []
	_play.hide()
	_inspect.size.x = 1200
	_blade.reset()
	_rows = []
	_request.erase("watch_preset")
	for button in _watch:
		button.hide()
		button.text = ""
		button.tooltip_text = ""
	_inspect.hide()
	for panel in _columns:
		panel.position.y = 168
		panel.size.y = 518
		panel.accessibility_name = ""
		panel.accessibility_description = ""
		panel.clear()
		panel.scroll_to_line(0)


func _choose_watch(index: int) -> void:
	if not _watch_enabled or not _watch[index].is_visible_in_tree() or _watch[index].disabled:
		return
	if _rows.size() == 2 and not _sweep(_rows[index], _request, _route).is_empty():
		_query(_request.room, int(_rows[index].preset))


func _query(room: int, preset := -1) -> void:
	if _waiting or _stale:
		return
	_preferred_item = _blade.item_id
	_clear()
	_request.room = room
	if preset in [0, 1]:
		_request.watch_preset = preset
	_waiting = true
	_note.text = "Проверяем оба набора для одного строя…"
	_controls()
	requested.emit(_request.duplicate(true))


func _controls() -> void:
	_back.disabled = _waiting
	for i in _rooms.size():
		_rooms[i].disabled = _waiting or _stale
		_rooms[i].modulate = Color("#ffda99") if _request.room == i + 1 else Color.WHITE


func invalidate(message: String) -> void:
	return_preset = -1
	if _from_editor:
		_back.text = "К отряду   Esc"
	_stale = true
	if _volley.visible:
		_volley.leave()
	_clear()
	_note.text = message
	_controls()
	if not _waiting:
		_back.grab_focus()


static func _setting(row: Dictionary, key: String) -> String:
	var preview: Variant = row.get("preview")
	if row.get("reason", "") != "" or not preview is Dictionary or not preview.get("opening") is Dictionary:
		return ""
	var value: Variant = row.get(key)
	return value if value is String and not value.strip_edges().is_empty() else ""


static func _append_setting(panel: RichTextLabel, label: String, tone: Color, value: String, other: String) -> bool:
	var different: bool = not other.is_empty() and other != value
	panel.push_color(tone)
	panel.add_text("\n" + label + " · ")
	panel.pop()
	if different:
		panel.push_bgcolor(Color("#284e56"))
		panel.push_color(Color("#fff0bc"))
	panel.add_text(value)
	if different:
		panel.pop()
		panel.pop()
	return different


static func _append_role(panel: RichTextLabel, row: Dictionary, other: Dictionary) -> String:
	var role: Variant = row.get("role")
	if role is Dictionary:
		if row.get("matches_current") == true:
			panel.push_color(Color("#9be1bb"))
			panel.add_text("   ·   Как сейчас")
			panel.pop()
		if role.get("title") is String and not role.title.is_empty():
			panel.push_color(Color("#ffda99"))
			panel.add_text("\n" + role.title)
			panel.pop()
	var automatic: String = _setting(row, "automatic")
	var passive: String = _setting(row, "passive")
	var differences := PackedStringArray()
	if not automatic.is_empty():
		if _append_setting(panel, "Сам выберет", Color("#bcdbe6"), automatic, _setting(other, "automatic")):
			differences.append("Отличается автоматический выбор.")
	elif role is Dictionary and role.get("effect") is String and not role.effect.is_empty():
		panel.add_text("  ·  " + role.effect)
	if not passive.is_empty():
		if _append_setting(panel, "Пассивно", Color("#9be1bb"), passive, _setting(other, "passive")):
			differences.append("Отличается пассивное умение.")
	return " ".join(differences)


func _append_defense(panel: RichTextLabel, row: Dictionary, view: Dictionary) -> void:
	var defense: Variant = row.get("defense")
	if (not defense is Dictionary or not row.get("preview") is Dictionary
			or not row.preview.get("opening") is Dictionary or row.get("reason") != ""
			or _campaign.is_empty() or _revision.is_empty() or view.get("campaign_id") != _campaign
			or view.get("revision") != _revision or view.get("slots") != _request.slots
			or _request.slots.size() != 5 or _request.slots.count(_request.hero_id) != 1):
		return
	var alone: bool = _request.slots.count("") == 4
	if defense.get("can_share") != (not alone and defense.get("reaction") == "defense"):
		return
	if preload("res://r02/insignia/defense_marks.gd").append_to(panel,defense):
		panel.push_font_size(17)
		panel.add_text("  Один из двух может защитить союзника от обхода." if defense.can_share
				else ("  В одиночку оба заряда себе." if alone else "  Оба заряда себе."))
		panel.pop()
		panel.newline()


func receive(view: Dictionary, error := "", current_slots: Variant = null) -> bool:
	if not _waiting:
		return false
	_waiting = false
	if not error.is_empty():
		invalidate(error)
		return false
	if (_stale or (current_slots != null and current_slots != _request.slots)
			or view.get("hero_id") != _request.hero_id or view.get("room") != _request.room
			or not view.get("sets") is Array or view.sets.size() != 2
			or view.get("route_id") != _route.x or view.get("difficulty") != _route.y):
		invalidate("Условия изменились. Откройте сравнение заново.")
		return false
	_rows = view.sets
	_streams = preload("res://r02/map/clip_frames.gd").read(view,_request,_route)
	_play.visible = not _streams.is_empty()
	_inspect.size.x = 590 if _play.visible else 1200
	_blade.present(view, int(_request.room), _return_enabled and view.get("sharpen_return_enabled", true) == true,
			_leader(_request, _route), _preferred_item)
	_inspect.visible = _rows.any(func(row): return row.get("preview") is Dictionary and not Volley.remaining(row.preview.get("opening")).is_empty())
	_note.text = "Оценка для одного строя. Победа не гарантирована."
	if _blade.visible:
		_note.text += " Внизу — заточка надетой вещи без смены набора."
	var requested_preset: int = _request.get("watch_preset", -1)
	var confirmed := false
	for i in 2:
		var row: Dictionary = view.sets[i]
		var panel := _columns[i]
		panel.size.y = 330 if _blade.visible else (458 if _inspect.visible or _play.visible else 518)
		panel.push_color(Color("#ffda99"))
		panel.add_text("%d · %s" % [int(row.preset) + 1, row.name])
		panel.pop()
		var differences: String = _append_role(panel, row, view.sets[1 - i])
		var reason: String = row.reason if row.get("reason") is String else ""
		panel.newline()
		_append_defense(panel,row,view)
		panel.accessibility_name = "№%s %s · набор %d" % [_request.hero_id, _who, int(row.preset) + 1]
		panel.accessibility_description = panel.get_parsed_text()
		if not differences.is_empty():
			panel.accessibility_description += "\n" + differences
		if not reason.is_empty():
			panel.accessibility_description += "\n" + reason
		panel.newline()
		var sweep := _sweep(row, _request, _route)
		if (_watch_enabled and not sweep.is_empty() and (row.preset == 0 or row.preset == 1)
				and row.preset != view.sets[1 - i].get("preset")):
			var button := _watch[i]
			var watched: Variant = view.get("watched_preset")
			var chosen: bool = (watched is int or watched is float) and requested_preset == row.preset and watched == row.preset
			button.text = ("Выбрано для сверки · набор %d" if chosen else "Сверить Размах в бою · набор %d") % (int(row.preset) + 1)
			button.tooltip_text = "Сравнить с итогом при том же плане. Набор и строй не меняются."
			button.disabled = chosen
			button.show()
			confirmed = confirmed or chosen
			panel.position.y += 52
			panel.size.y -= 52
		var leader := _leader(_request, _route)
		if not leader.is_empty():
			panel.push_font_size(17)
		if not reason.is_empty():
			panel.push_color(Color("#ffbc99"))
			panel.add_text(reason)
			panel.pop()
		else:
			panel.add_text(_description(row, not sweep.is_empty(), leader))
		if not leader.is_empty():
			panel.pop()
		if not sweep.is_empty():
			SweepPreview.append_to(panel, sweep)
		panel.add_text("\n\n" + row.skills + "\n\n" + "\n".join(row.items))
		panel.scroll_to_line(0)
	if requested_preset >= 0:
		_note.text = ("Выбор подтверждён. Сверка возможна при том же плане и двух попаданиях."
				if confirmed else "Выбор не подтверждён. Показан только прогноз.")
		_request.erase("watch_preset")
	_controls()
	if _focus_blade:
		restore_sharpen_focus(_preferred_item)
	else:
		_rooms[int(_request.room) - 1].grab_focus()
	return true


func restore_sharpen_focus(item_id := "") -> void:
	_focus_blade = _waiting
	_preferred_item = item_id
	if _waiting:
		return
	if not item_id.is_empty() and not _stale:
		_blade.select_item(item_id)
		if _blade.item_id != item_id:
			_note.text = "Для прежней вещи больше нет предложения. Проверьте текущий набор."
			_rooms[int(_request.room) - 1].grab_focus()
			return
	if _stale:
		_back.grab_focus()
	elif _blade.visible and _blade.button.visible:
		_blade.button.grab_focus()
	else:
		_rooms[int(_request.room) - 1].grab_focus()


func _open_forge() -> void:
	if _waiting or _stale or not _blade.button.is_visible_in_tree():
		return
	var item_id: String = _blade.item_id
	if item_id.is_empty():
		return
	invalidate("Обновите сравнение после возвращения из кузницы.")
	sharpen_requested.emit(item_id)


static func _sweep(row: Dictionary, request: Dictionary, route: Vector2i) -> Dictionary:
	if not str(row.get("reason", "")).is_empty() or not row.get("preview") is Dictionary:
		return {}
	return row.preview.sweep if SweepPreview.available(row.preview, request, route) else {}


static func _leader(request: Dictionary, route: Vector2i) -> String:
	if route.x != 4 or route.y not in [0, 1] or request.get("room") != 1:
		return ""
	for id in request.get("slots", []):
		if id is String and not id.is_empty():
			return id
	return ""


static func _reply(hit: Dictionary) -> String:
	var reply: Variant = hit.get("reply")
	if not reply is Dictionary or reply.get("actor_id") != hit.remaining[1].id or hit.remaining[1].hp <= 0:
		return ""
	var kind: String = {"pressure":"прямой удар", "heavy":"тяжёлый удар", "flank":"обход"}.get(reply.get("threat"), "")
	var start := int(reply.get("start_tick", -1))
	var due := int(reply.get("contact_tick", -1))
	if kind.is_empty() or start <= hit.tick or due <= start:
		return ""
	var plan := "Шаг %d · враг №%d · %s намечен на %d" % [start, reply.actor_id, kind, due]
	if reply.get("stop_tick") == null and reply.get("reason") == null:
		return plan
	if reply.get("stop_tick") == null or reply.get("reason") not in ["stagger", "death"]:
		return ""
	var stop := int(reply.stop_tick)
	if stop <= start or stop >= due:
		return ""
	return plan + "\nШаг %d · %s" % [stop, "замах сорван" if reply.reason == "stagger" else "враг выбывает, удар отменён"]


static func summary(row: Dictionary, request := {}, route := Vector2i(-1, -1)) -> String:
	var sweep := _sweep(row, request, route)
	var text := _description(row, not sweep.is_empty(), _leader(request, route))
	if not sweep.is_empty():
		text += "\n" + "\n".join(SweepPreview.lines(sweep))
	return text


static func _description(row: Dictionary, has_sweep: bool, leader: String) -> String:
	if not str(row.get("reason", "")).is_empty():
		return row.reason
	if not row.get("preview") is Dictionary or not row.preview.get("opening") is Dictionary:
		return "Нет точного прогноза."
	var p: Dictionary = row.preview
	var lines := PackedStringArray(["Здоровье %d · обычный удар по группе %d, по цели со щитом %d" % [p.max_hp, p.group, p.shielded]])
	var hit := Opening.first(p.opening, leader)
	if hit.is_empty():
		lines.append("После залпа · целей %d · щит %d" % [p.opening.targets, p.opening.shield])
		var first := Navigator.first_threat(p.opening)
		if not first.is_empty():
			lines.append(first)
	else:
		lines.append("Прогноз · здоровье целей")
		lines.append("Шаг %d · первый удар    %s" % [hit.tick, Opening.pair_hp(hit.remaining)])
		lines.append("Встречный удар уже готов · сила до защиты %d" % hit.incoming)
		var reply := _reply(hit)
		if not reply.is_empty():
			lines.append(reply)
		lines.append("После всего залпа    " + Opening.pair_hp(p.opening.remaining))
	var exclusion := _exclusion(p)
	if p.get("early_win", false) or p.opening.targets == 0:
		lines.append("Залп завершает зал. Следующего приёма нет." if exclusion.is_empty() else exclusion)
		return "\n".join(lines)
	if not exclusion.is_empty():
		lines.append(exclusion)
	if has_sweep:
		return "\n".join(lines)
	elif p.get("exchange") is Dictionary:
		var e: Dictionary = p.exchange
		var attack: String = {"sweep":"Размах", "brace_hit":"Защитный удар"}.get(e.attack, "Приём")
		if e.get("second_hp_after_volley") != null:
			lines.append("Шаг 16 · здоровье целей · первая — %d, вторая — %d" % [e.hp_after_volley, e.second_hp_after_volley])
		else:
			lines.append("Шаг 16 · у каждой цели осталось %d здоровья" % e.hp_after_volley)
		lines.append("Шаг 76 · %s · урон %d и %d" % [attack, e.damage[0], e.damage[1]])
		lines.append("Шаг 86 · здоровье %d/%d · заблокировано %d" % [e.hp_after_pair, p.max_hp, e.blocked])
	elif exclusion.is_empty() and hit.is_empty():
		lines.append("После залпа точного прогноза нет.")
	return "\n".join(lines)


static func _exclusion(preview: Dictionary) -> String:
	var targets := int(preview.opening.targets)
	if targets != 0 and targets != 1:
		return ""
	var reason := "volley_end" if targets == 0 else "single_target"
	var secondary: bool = preview.get("secondary_excluded") == reason
	var reserve: bool = preview.get("reserve_excluded") == reason
	if not secondary and not reserve:
		return ""
	var which := "второго приёма" if secondary else "запасного приёма"
	if secondary and reserve:
		which = "второго и запасного приёмов"
	if targets == 0:
		return "Залп завершает зал до %s." % which
	return "Одна цель. Для %s нужны две." % which


func leave() -> void:
	if _player.visible:
		_player.leave()
	elif _volley.visible:
		_volley.leave()
	elif not _waiting:
		_clear()
		hide()
		closed.emit()
