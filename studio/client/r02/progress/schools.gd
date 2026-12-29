extends Control

# Здесь только выбор строки книги. Проверка цены, подтверждение и ключи остаются у Skills.
signal closed()
signal chosen(id: String)

const UI := preload("res://studio/design/ui.gd")
const Portrait := preload("res://r02/progress/portrait.gd")
const Marks := preload("res://r02/insignia/marks.gd")
const Skills := preload("res://r02/progress/skills.gd")
const TONES := [Color("15586a"), Color("375784"), Color("803341"), Color("20604e"), Color("764925")]
const KINDS := {"secondary":"Приём", "passive":"Пассивное", "branch":"Ветвь"}

var selected := ""
var _groups: Array[Dictionary] = []
var _actions := {}
var _index := 0
var _book := {}
var _zoom := 1.0
var _portrait := Portrait.new()
var _back := UI.button("Назад", "plain")
var _heading := UI.label("Школы", "page")
var _name := UI.label("", "item", UI.GOLD)
var _level := UI.label("", "text", UI.GOLD)
var _balance := UI.label("", "text", UI.GOLD)
var _flags: Array[Button] = []
var _rows: Array[Button] = []
var _title := UI.label("", "item", UI.GOLD)
var _detail := RichTextLabel.new()
var _price := UI.label("", "text")
var _open := UI.button("", "primary")
var _current := UI.label("", "text", UI.MUTED)


func _ready() -> void:
	for node in [_back, _heading, _portrait, _name, _level, _balance, _title, _detail, _price, _open, _current]:
		add_child(node)
	_back.pressed.connect(closed.emit)
	_open.focus_entered.connect(_restore)
	_open.pressed.connect(func(): chosen.emit(selected))
	_balance.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_detail.focus_mode = FOCUS_ALL
	_detail.add_theme_font_override("normal_font", UI.face("text"))
	_detail.add_theme_color_override("default_color", UI.INK)
	_detail.add_theme_stylebox_override("focus", UI.ring(false))
	_detail.gui_input.connect(_scroll)
	for label in [_name, _balance, _current, _title, _price]:
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.mouse_filter = MOUSE_FILTER_PASS
	for i in TONES.size():
		var flag := UI.button("", "plain")
		add_child(flag)
		_flags.append(flag)
		flag.toggle_mode = true
		flag.draw.connect(_banner.bind(flag, i))
		flag.pressed.connect(_pick_group.bind(i))
		var caption := UI.label("", "item")
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		flag.add_child(caption)
		var status := UI.label("", "note")
		status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		flag.add_child(status)
		var row := UI.button("", "plain")
		add_child(row)
		_rows.append(row)
		row.toggle_mode = true
		row.pressed.connect(_pick_item.bind(i))
		row.focus_entered.connect(_pick_item.bind(i))
		row.mouse_entered.connect(_inspect.bind(i))
		row.mouse_exited.connect(_restore)
		row.add_child(TextureRect.new())
		for label in [UI.label("", "text"), UI.label("", "note")]:
			label.clip_text = true
			label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			row.add_child(label)


func configure(view: Dictionary, account: Dictionary) -> bool:
	_actions.clear()
	_groups.clear()
	if not view.get("skills") is Dictionary or not view.skills.get("schools") is Array \
			or view.get("hero_id","").is_empty() or account.get("hero_id") != view.hero_id:
		return false
	for action: Dictionary in view.skills.actions:
		if Skills.category_for(view, action).is_empty():
			continue
		if _actions.has(action.id):
			return false
		_actions[action.id] = action
	for group in view.skills.schools:
		if not group is Dictionary or not group.get("title") is String or not group.get("items") is Array \
				or not _actions.has(group.get("study")):
			continue
		var ids := [group.study]
		for id in group.items:
			if id not in ids and _actions.has(id):
				ids.append(id)
		if ids.size() > _rows.size() or _groups.size() >= _flags.size():
			return false
		if ids.size() > 1:
			_groups.append({"title":group.title, "study":group.study, "ids":ids})
	return not _groups.is_empty()


func present(view: Dictionary, account: Dictionary, returning := "") -> void:
	_book = view.skills
	_portrait.present(account, view.hero_id)
	_name.text = _portrait._name.text
	_level.text = "Уровень " + view.hero_level
	_name.tooltip_text = _name.text + " · " + _level.text
	_name.accessibility_name = _name.tooltip_text
	_balance.text = "%s золота   ·   %s металла" % [account.gold, account.metal]
	_balance.tooltip_text = _balance.text
	var equipped := PackedStringArray()
	for slot in ["secondary","passive","branch"]:
		var id: String = _book.get(slot,"")
		if _actions.has(id) and _actions[id].selected:
			equipped.append(_actions[id].title)
	_current.text = "У героя   ·   " + "   ·   ".join(equipped) if not equipped.is_empty() else "У героя пока нет выбранных умений"
	_current.tooltip_text = _current.text
	_index = 0
	var target: String = _book.get("secondary","") if returning.is_empty() else returning
	for i in _groups.size():
		if target in _groups[i].ids:
			_index = i
			break
	selected = target if target in _groups[_index].ids else _groups[_index].study
	show()
	_render()
	if returning.is_empty():
		_flags[_index].grab_focus()
	else:
		_rows[_groups[_index].ids.find(selected)].grab_focus()


func _pick_group(index: int) -> void:
	_index = index
	selected = _groups[index].study
	_render()


func _pick_item(index: int) -> void:
	selected = _groups[_index].ids[index]
	_render()


func _inspect(index: int) -> void:
	if is_visible_in_tree() and _index < _groups.size() and index < _groups[_index].ids.size():
		_describe(_actions[_groups[_index].ids[index]])
		arrange()


func _restore() -> void:
	if is_visible_in_tree() and _actions.has(selected):
		_describe(_actions[selected])
		arrange()


func _available(action: Dictionary) -> bool:
	return action.available and not action.selected and not action.key.is_empty()


func _state(action: Dictionary, study: bool) -> String:
	if action.selected:
		return "Открыто" if study else "Выбрано"
	if not _available(action):
		if not action.get("busy_reason","").is_empty():
			return "Герой занят"
		if action.get("ready") and not action.get("funded", true):
			return "Не хватает"
		return "Закрыто"
	return "Доступно"


func _render() -> void:
	for i in _flags.size():
		var flag := _flags[i]
		flag.visible = i < _groups.size()
		if not flag.visible:
			continue
		var group := _groups[i]
		var study: Dictionary = _actions[group.study]
		var state := _state(study, true)
		flag.set_pressed_no_signal(i == _index)
		flag.get_child(0).text = group.title
		flag.get_child(1).text = state
		flag.get_child(1).add_theme_color_override("font_color", UI.GOOD if study.selected else UI.GOLD if _available(study) else UI.MUTED)
		flag.accessibility_name = group.title + ". " + state
		flag.queue_redraw()
	var ids: Array = _groups[_index].ids
	for i in _rows.size():
		var row := _rows[i]
		row.visible = i < ids.size()
		if not row.visible:
			continue
		var action: Dictionary = _actions[ids[i]]
		var kind: String = "Гильдия" if i == 0 else KINDS.get(action.category, "Умение")
		var state := kind + "   ·   " + _state(action, i == 0)
		row.set_pressed_no_signal(selected == action.id)
		row.theme_type_variation = UI.button_variant("selected" if row.button_pressed else "plain")
		Marks.show_in(row.get_child(0), action.id, _available(action) or action.selected)
		row.get_child(1).text = action.title
		row.get_child(1).add_theme_color_override("font_color", UI.GOLD if row.button_pressed else UI.INK)
		row.get_child(2).text = state
		row.get_child(2).add_theme_color_override("font_color", UI.GOOD if action.selected else UI.MUTED)
		row.accessibility_name = action.title + ". " + state
		row.accessibility_description = _description(action) + "\n" + _cost(action)
	_describe(_actions[selected])
	_link()
	arrange()


func _describe(current: Dictionary) -> void:
	_title.text = current.title
	_title.tooltip_text = current.title
	_detail.text = _description(current)
	_detail.scroll_to_line(0)
	_price.text = _cost(current)
	_price.add_theme_color_override("font_color", UI.GOOD if current.selected else UI.GOLD)
	_open.text = "К изучению" if current.id == _groups[_index].study else "К выбору"
	if not _available(current):
		_open.text = "Открыть в книге" if current.selected else "К условиям"
	_open.accessibility_name = _open.text + ". " + current.title


func _description(current: Dictionary) -> String:
	var lines := PackedStringArray([current.effect])
	if not current.selected:
		lines.append(current.condition)
		if not current.reason.is_empty() and not current.reason in lines:
			lines.append(current.reason)
	var base: String = Skills.BASE_MOVE.get(current.id, current.id)
	if _book.mastery.has(base) and _actions.has(base):
		lines.append("Владение · %s  %s" % [_actions[base].title, _book.mastery[base]])
	return "\n\n".join(lines)


func _cost(current: Dictionary) -> String:
	if current.selected:
		return "Открыто для гильдии" if current.id == _groups[_index].study else "Уже выбрано у героя"
	if int(current.gold) == 0 and int(current.metal) == 0:
		return "Бесплатно"
	return "Цена   ·   %d золота   ·   %d металла" % [current.gold, current.metal]


func _link() -> void:
	var chain: Array[Control] = [_back]
	for button in _flags + _rows:
		if button.visible:
			chain.append(button)
	chain.append_array([_detail, _open])
	for i in chain.size():
		var node := chain[i]
		node.focus_previous = node.get_path_to(chain[i-1])
		node.focus_next = node.get_path_to(chain[(i+1) % chain.size()])
		node.focus_neighbor_left = node.focus_previous
		node.focus_neighbor_right = node.focus_next
		node.focus_neighbor_top = node.focus_previous
		node.focus_neighbor_bottom = node.focus_next
		if node is Button and node in _flags:
			node.focus_neighbor_bottom = node.get_path_to(_rows[0])
		elif node is Button and node in _rows:
			node.focus_neighbor_right = node.get_path_to(_open)
	_rows[0].focus_neighbor_top = _rows[0].get_path_to(_flags[_index])
	_open.focus_neighbor_left = _open.get_path_to(_rows[_groups[_index].ids.find(selected)])


func _scroll(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed:
		return
	var bar := _detail.get_v_scroll_bar()
	match event.keycode:
		KEY_HOME: bar.value = 0
		KEY_END: bar.value = bar.max_value
		KEY_PAGEDOWN: bar.value += bar.page
		KEY_PAGEUP: bar.value -= bar.page
		_: return
	_detail.accept_event()


func _place(node: Control, rect: Rect2, px := 0) -> void:
	if px > 0:
		var points := roundi(px * _zoom)
		var font := node.get_theme_font("font")
		if node is Label and node.autowrap_mode != TextServer.AUTOWRAP_OFF:
			for word in node.text.split(" "):
				while points > 16 and (font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x > rect.size.x
						or font.get_height(points)*2 + node.get_theme_constant("line_spacing") > rect.size.y):
					points -= 1
		elif node is Label and node != _name and node != _balance and node != _current:
			while points > 16 and font.get_string_size(node.text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x > rect.size.x:
				points -= 1
		node.add_theme_font_size_override("font_size", points)
	node.position = rect.position
	node.size = rect.size


func arrange() -> void:
	if not is_visible_in_tree() or _groups.is_empty():
		return
	var area: Vector2 = get_parent().size
	if area.x <= 0 or area.y <= 0:
		return
	var w := clampf(roundf(720.0 * area.x / area.y), 740, 1280)
	size = Vector2(w, 720)
	scale = Vector2.ONE * minf(area.x / w, area.y / 720)
	position = (area - size * scale.x) / 2
	_zoom = clampf(1.0 / scale.x, 1.0, 1.25)
	var wide := w >= 1100
	var pad := 28 if wide else 20
	var left := 362 if wide else pad
	var room := w - left - pad
	_portrait.visible = wide and not _portrait.accessibility_name.is_empty()
	_portrait.position = Vector2(8, 118)
	_name.visible = not wide
	_level.visible = not wide
	_place(_back, Rect2(pad, 12, 92, 48), 16)
	_place(_heading, Rect2(pad+106, 8, 148, 56), 28)
	_place(_name, Rect2(260, 3, w-550, 34), 18)
	_place(_level, Rect2(260, 37, w-550, 30), 16)
	_place(_balance, Rect2(w-pad-262, 12, 262, 48), 16)
	var span := floorf((room + 8) / _groups.size())
	for i in _groups.size():
		var flag := _flags[i]
		_place(flag, Rect2(left+i*span, 86, span-8, 181))
		_place(flag.get_child(0), Rect2(3, 92, span-14, 52), 18)
		_place(flag.get_child(1), Rect2(2, 146, span-12, 28), 15)
	var column := clampf(floorf(room * 0.45), 320, 392)
	for i in _groups[_index].ids.size():
		var row := _rows[i]
		_place(row, Rect2(left, 282 + 72*i, column, 64))
		_place(row.get_child(0), Rect2(9, 10, 44, 44))
		_place(row.get_child(1), Rect2(63, 3, column-73, 30), 17)
		_place(row.get_child(2), Rect2(63, 33, column-73, 27), 15)
	var x := left+column+24
	var available := w-pad-x
	_place(_title, Rect2(x, 282, available, 44), 22)
	_detail.add_theme_font_size_override("normal_font_size", roundi(16*_zoom))
	_place(_detail, Rect2(x, 330, available, 242))
	_place(_price, Rect2(x, 580, available, 40), 17)
	_place(_current, Rect2(pad, 646, w-pad*2-278, 52), 16)
	_place(_open, Rect2(w-pad-256, 646, 256, 52), 18)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), UI.DARK)
	draw_rect(Rect2(0, 72, size.x, 202), UI.PANEL)
	draw_rect(Rect2(0, 274, size.x, 358), UI.FIELD)
	for y in [72, 632]:
		draw_line(Vector2(0,y), Vector2(size.x,y), UI.BRONZE)
	if _portrait.visible:
		draw_line(Vector2(352,72), Vector2(352,632), UI.BRONZE)
	var edge := _detail.position.x-12
	draw_line(Vector2(edge,288),Vector2(edge,615),UI.RULE)


func _banner(flag: Button, index: int) -> void:
	if not flag.visible or index >= _groups.size():
		return
	var w := flag.size.x
	var center := Vector2(w/2, 42)
	var selected_flag := flag.button_pressed
	var rim := UI.GOLD if selected_flag or flag.is_hovered() else UI.BRONZE
	var cloth: Color = TONES[index]
	var shape := PackedVector2Array([Vector2(7,6), Vector2(w-7,6), Vector2(w-7,66),
		Vector2(w/2,90), Vector2(7,66)])
	flag.draw_colored_polygon(shape, cloth if selected_flag else cloth.darkened(0.38))
	shape.append(shape[0])
	flag.draw_polyline(shape, rim, 2 if selected_flag else 1, true)
	flag.draw_line(Vector2(3,6), Vector2(w-3,6), rim, 3)
	for x in [14,w-14]:
		flag.draw_line(Vector2(x,10),Vector2(x,60),Color(rim,0.42))
	for i in 8:
		var direction := Vector2.RIGHT.rotated(i*TAU/8)
		flag.draw_line(center+direction*33,center+direction*39,rim,2,true)
	flag.draw_circle(center,34,UI.FIELD)
	flag.draw_arc(center,34,0,TAU,64,rim,2,true)
	flag.draw_arc(center,30,0,TAU,64,cloth.lightened(0.25),1,true)
	var art := Marks.texture(_groups[index].study)
	if art:
		flag.draw_texture_rect(art, Rect2(center-Vector2(26,26),Vector2(52,52)), false)
	if selected_flag:
		flag.draw_line(Vector2(12,178),Vector2(w-12,178),UI.GOLD,3)
