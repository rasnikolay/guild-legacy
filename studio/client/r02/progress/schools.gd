extends Control

# Круг и знамёна меняют только местный выбор. Подтверждение и ключи остаются у Skills.
signal closed()
signal chosen(id: String)
signal hero_requested(id: String)

const UI := preload("res://studio/design/ui.gd")
const Mastery := preload("res://studio/design/mastery.gd")
const Hall := preload("res://studio/design/school_hall.gd")
const Portrait := preload("res://r02/progress/portrait.gd")
const Company := preload("res://r02/insignia/company.gd")
const Marks := preload("res://r02/insignia/marks.gd")
const Skills := preload("res://r02/progress/skills.gd")
const KINDS := {"secondary":"Приём", "passive":"Пассивное", "branch":"Ветвь"}

var selected := ""
var detailed := false
var _groups: Array[Dictionary] = []
var _actions := {}
var _index := 0
var _book := {}
var _zoom := 1.0
var _circle := Mastery.new()
var _hall := Hall.new()
var _portrait := _hall.portrait
var _back := UI.button("Назад", "plain")
var _heading := UI.label("Школы мастерства", "page")
var _caption := UI.label("Л И Ч Н О Е   Р А З В И Т И Е", "key", UI.GOLD)
var _name := UI.label("", "item")
var _level := UI.label("", "item", UI.GOLD)
var _role := UI.label("", "key", UI.TITLE)
var _stats := UI.label("", "text")
var _balance := UI.label("", "item", UI.GOLD)
var _heroes: Array[Button] = []
var _active := 0
var _style := 0
var _guild_role := ""
var _flags := _circle.seals
var _rows: Array[Button] = []
var _mark := TextureRect.new()
var _title := UI.label("", "item", UI.GOLD)
var _detail := RichTextLabel.new()
var _price := UI.label("", "text")
var _open := UI.button("", "primary")
var _current := UI.label("", "text", UI.MUTED)
var _count := UI.label("", "text", UI.MUTED)


func _ready() -> void:
	for node in [_circle, _hall, _back, _heading, _caption, _name, _role, _level, _balance,
			_stats, _mark, _title, _detail, _price, _open, _current, _count]:
		add_child(node)
	_back.pressed.connect(leave)
	_circle.enter.pressed.connect(_enter)
	_open.focus_entered.connect(_restore)
	_open.pressed.connect(_choose)
	_detail.focus_mode = FOCUS_ALL
	_detail.add_theme_font_override("normal_font", UI.face("text"))
	_detail.add_theme_color_override("default_color", UI.INK)
	_detail.add_theme_stylebox_override("focus", UI.ring(false))
	_detail.gui_input.connect(_scroll)
	for label in [_balance, _count]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for label in [_name, _balance, _current, _title, _price, _stats, _role]:
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.mouse_filter = MOUSE_FILTER_PASS
	for i in Hall.HEROES.size():
		var hero := UI.button("", "plain")
		hero.toggle_mode = true
		hero.draw.connect(_draw_hero.bind(hero))
		hero.pressed.connect(_pick_hero.bind(i))
		var caption := UI.label("", "item")
		caption.clip_text = true
		caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		caption.mouse_filter = MOUSE_FILTER_IGNORE
		hero.add_child(caption)
		add_child(hero)
		_heroes.append(hero)
	for i in _flags.size():
		var flag := _flags[i]
		flag.pressed.connect(_visit.bind(i))
		flag.focus_entered.connect(_focus_group.bind(i))
		flag.gui_input.connect(_seal_input.bind(i))
		var row := UI.button("", "plain")
		add_child(row)
		_rows.append(row)
		row.toggle_mode = true
		row.pressed.connect(_pick_item.bind(i))
		row.focus_entered.connect(_pick_item.bind(i))
		row.mouse_entered.connect(_inspect.bind(i))
		row.mouse_exited.connect(_restore)
		if i == 0:
			row.add_child(TextureRect.new())
		else:
			row.draw.connect(_hall.banner.bind(row))
			for state in UI.STATES:
				row.add_theme_stylebox_override(state, StyleBoxEmpty.new())
			row.add_child(UI.label("", "item"))
			row.get_child(0).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			row.get_child(0).add_theme_constant_override("line_spacing", 0)
			row.add_child(UI.label("", "text"))
			for label in row.get_children():
				label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				label.mouse_filter = MOUSE_FILTER_IGNORE

func configure(view: Dictionary, account: Dictionary) -> bool:
	_actions.clear()
	_groups.clear()
	if not view.get("skills") is Dictionary or not view.skills.get("schools") is Array \
			or view.get("hero_id","").is_empty() or account.get("hero_id") != view.hero_id \
			or not account.get("heroes") is Array or account.heroes.size() > _heroes.size() \
			or not account.heroes.any(func(person): return person.id == view.hero_id):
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


func present(view: Dictionary, account: Dictionary, returning := "", details := false) -> void:
	_book = view.skills
	detailed = details
	var styles := Company.palette(account.heroes.map(func(person): return person.id))
	for i in _heroes.size():
		var button := _heroes[i]
		button.visible = i < account.heroes.size()
		if not button.visible: continue
		var person: Dictionary = account.heroes[i]
		var caption := Portrait.display_name(person, account.heroes)
		button.set_meta("hero", person.id)
		button.set_meta("style", styles[person.id])
		button.get_child(0).text = caption
		button.tooltip_text = caption + " · Уровень " + person.level
		button.accessibility_name = button.tooltip_text
		if person.id == view.hero_id:
			_active = i
			_style = styles[person.id]
			_name.text = caption
			_level.text = "Уровень " + view.hero_level
			_name.tooltip_text = button.tooltip_text
			_name.accessibility_name = button.tooltip_text
			_portrait.accessibility_name = button.tooltip_text
			_role.text = person.get("role",{}).get("title","").to_upper()
			_guild_role = person.get("role",{}).get("guild_role","")
			_stats.text = "Атака %s   ·   Здоровье %s" % [person.attack,person.health]
	_balance.text = "%s золота   ·   %s металла" % [account.gold, account.metal]
	_balance.tooltip_text = _balance.text
	var equipped := PackedStringArray()
	for slot in ["secondary","passive","branch"]:
		var id: String = _book.get(slot,"")
		if _actions.has(id) and _actions[id].selected:
			equipped.append(_actions[id].title)
	_current.text = "У героя   ·   " + "   ·   ".join(equipped) if not equipped.is_empty() else "У героя пока нет выбранных умений"
	_current.tooltip_text = _current.text
	_count.text = "Открыто школ   %d из %d" % [_groups.filter(func(g): return _actions[g.study].selected).size(), _groups.size()]
	_index = 0
	var target: String = _book.get("secondary","") if returning.is_empty() else returning
	for i in _groups.size():
		if target in _groups[i].ids:
			_index = i
			break
	selected = target if detailed and target in _groups[_index].ids else _groups[_index].study
	show()
	_render()
	_focus_selection()


func _draw_hero(button: Button) -> void:
	Hall.medallion(button, button.get_meta("style",0), detailed)


func _pick_hero(index: int) -> void:
	_heroes[index].set_pressed_no_signal(index == _active)
	if index != _active and not _open.disabled:
		hero_requested.emit(_heroes[index].get_meta("hero"))


func _focus_selection() -> void:
	if detailed:
		_rows[_groups[_index].ids.find(selected)].grab_focus()
	else:
		_flags[_index].grab_focus()


func _pick_group(index: int) -> void:
	if not is_visible_in_tree() or detailed or index >= _groups.size(): return
	_index = index
	selected = _groups[index].study
	_render()


func _focus_group(index: int) -> void:
	if index != _index:
		_pick_group(index)


func _seal_input(event: InputEvent, index: int) -> void:
	# При возврате из книги неподвижный указатель не меняет выбранную школу.
	if event is InputEventMouseMotion and event.relative != Vector2.ZERO:
		_focus_group(index)


func _visit(index: int) -> void:
	_pick_group(index)
	_enter()


func _enter() -> void:
	if detailed or _circle.enter.disabled: return
	detailed = true
	_render()
	_focus_selection()


func leave() -> void:
	if not detailed:
		closed.emit()
		return
	detailed = false
	selected = _groups[_index].study
	_render()
	_focus_selection()


func _choose() -> void:
	if detailed and not _open.disabled:
		chosen.emit(selected)


func _pick_item(index: int) -> void:
	if not detailed or index >= _groups[_index].ids.size(): return
	selected = _groups[_index].ids[index]
	_render()


func _inspect(index: int) -> void:
	if is_visible_in_tree() and detailed and _index < _groups.size() and index < _groups[_index].ids.size():
		_describe(_actions[_groups[_index].ids[index]])
		arrange()


func _restore() -> void:
	if is_visible_in_tree() and detailed and _actions.has(selected):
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
	_circle.visible = not detailed
	_hall.visible = detailed
	_caption.visible = not detailed
	_count.visible = not detailed
	for node in [_name, _stats, _mark, _title, _detail, _price, _open]:
		node.visible = detailed
	_heading.text = "Боевые школы" if detailed else "Школы мастерства"
	_back.text = "К школам" if detailed else "Назад"
	_back.tooltip_text = _back.text + " · Esc"
	for i in _heroes.size():
		var hero := _heroes[i]
		hero.set_pressed_no_signal(i == _active)
		hero.theme_type_variation = UI.button_variant("active" if i == _active and not detailed else "plain")
		if detailed:
			for state in UI.STATES: hero.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		else:
			for state in UI.STATES: hero.remove_theme_stylebox_override(state)
		if i == _active:
			hero.get_child(0).text = _guild_role if detailed and not _heroes[1].visible else _name.text
		hero.get_child(0).add_theme_color_override("font_color", UI.GOLD if i == _active else UI.INK)
		hero.queue_redraw()
	if not detailed:
		for row in _rows: row.hide()
		_render_circle()
	else:
		_render_banners()
	arrange()
	_link()


func _render_circle() -> void:
	for i in _groups.size():
		var group := _groups[i]
		var study: Dictionary = _actions[group.study]
		var state := Mastery.State.LEARNED if study.selected else (
			Mastery.State.AVAILABLE if _available(study) else Mastery.State.LOCKED)
		var status := _state(study,true)
		if state == Mastery.State.LOCKED:
			status = "%d умения" % (group.ids.size()-1) if group.ids.size() > 2 else "1 умение"
		_circle.set_seal(i, group.study, group.title, status, state, i == _index)
		_flags[i].accessibility_description = _description(study) + "\n" + _cost(study)
		if i == _index:
			_circle.title.text = group.title
			_circle.reason.text = _cost(study) if study.selected or _available(study) else study.reason
			if _circle.reason.text.is_empty():
				_circle.reason.text = study.condition
			_circle.enter.text = "Как открыть" if state == Mastery.State.LOCKED else "Открыть школу"
			_circle.enter.accessibility_name = _circle.enter.text + ". " + group.title


func _render_banners() -> void:
	var group := _groups[_index]
	for i in _rows.size():
		var row := _rows[i]
		row.visible = i < group.ids.size()
		if not row.visible: continue
		var action: Dictionary = _actions[group.ids[i]]
		var state := _state(action, i == 0)
		row.set_pressed_no_signal(selected == action.id)
		if i == 0:
			row.text = group.title
			row.add_theme_font_override("font", UI.face("item"))
			row.theme_type_variation = UI.button_variant("selected" if row.button_pressed else "plain")
			Marks.show_in(row.get_child(0), action.id)
		else:
			row.get_child(0).text = action.title
			row.get_child(0).add_theme_color_override("font_color", UI.GOLD if row.button_pressed else UI.TITLE)
			var kind: String = KINDS.get(action.category, "Умение")
			row.set_meta("locked", not action.selected and not _available(action))
			row.get_child(1).text = kind if row.get_meta("locked") else state
			row.get_child(1).add_theme_color_override("font_color", UI.GOOD if action.selected else UI.GOLD if _available(action) else UI.MUTED)
			state = kind + " · " + state
		row.accessibility_name = action.title + ". " + state
		row.accessibility_description = _description(action) + "\n" + _cost(action)
	_describe(_actions[selected])


func _describe(current: Dictionary) -> void:
	Marks.show_in(_mark, current.id)
	var study := _is_study(current.id)
	_mark.visible = not study
	_title.text = current.title
	if study:
		_title.text = "Изучено" if current.selected else "Изучение" if _available(current) else "Как открыть"
	_title.tooltip_text = current.title
	_detail.text = _description(current, true)
	_detail.scroll_to_line(0)
	_price.text = _cost(current)
	_price.add_theme_color_override("font_color", UI.GOOD if current.selected else UI.GOLD)
	_open.text = "К изучению" if _is_study(current.id) else "К выбору"
	if not _available(current):
		_open.text = "Открыть в книге"
	_open.accessibility_name = _open.text + ". " + current.title


func _description(current: Dictionary, summary := false) -> String:
	var lines := PackedStringArray([current.effect])
	if not current.selected:
		# В краткой подписи школы достаточно ближайшего препятствия.
		# У умения сохраняем личные требования, даже если школа пока закрыта.
		var study := _is_study(current.id)
		if not summary or current.reason.is_empty() or not study:
			lines.append(current.condition)
		if not summary or study or not current.get("busy_reason","").is_empty():
			if not current.reason.is_empty() and current.reason not in lines:
				lines.append(current.reason)
	var base: String = Skills.BASE_MOVE.get(current.id, current.id)
	if _book.mastery.has(base) and _actions.has(base):
		lines.append("Владение · %s  %s" % [_actions[base].title, _book.mastery[base]])
	return "\n".join(lines)


func _is_study(id: String) -> bool:
	return _groups.any(func(group): return group.study == id)


func _cost(current: Dictionary) -> String:
	if current.selected:
		return "Открыто для гильдии" if _is_study(current.id) else "Уже выбрано у героя"
	if int(current.gold) == 0 and int(current.metal) == 0:
		return "Бесплатно"
	return "Цена   ·   %d золота   ·   %d металла" % [current.gold, current.metal]


func _link() -> void:
	var chain: Array[Control] = [_back]
	for hero in _heroes:
		if hero.visible and not hero.disabled: chain.append(hero)
	var choices := _rows if detailed else _flags
	for button in choices:
		if button.visible: chain.append(button)
	if detailed:
		chain.append_array([_detail, _open])
	else:
		chain.append(_circle.enter)
	for i in chain.size():
		var node := chain[i]
		node.focus_previous = node.get_path_to(chain[i-1])
		node.focus_next = node.get_path_to(chain[(i+1) % chain.size()])
		node.focus_neighbor_left = node.focus_previous
		node.focus_neighbor_right = node.focus_next
		node.focus_neighbor_top = node.focus_previous
		node.focus_neighbor_bottom = node.focus_next
		if node is Button and node in _flags:
			var index := _flags.find(node)
			node.focus_neighbor_left = node.get_path_to(_flags[posmod(index-1,_groups.size())])
			node.focus_neighbor_right = node.get_path_to(_flags[(index+1) % _groups.size()])
			node.focus_neighbor_bottom = node.get_path_to(_circle.enter)
		elif node is Button and node in _rows and node != _rows[0]:
			node.focus_neighbor_top = node.get_path_to(_rows[0])
			node.focus_neighbor_bottom = node.get_path_to(_open)
	if detailed:
		_open.focus_neighbor_top = _open.get_path_to(_rows[_groups[_index].ids.find(selected)])
		_rows[0].focus_neighbor_right = _rows[0].get_path_to(_open)
	else:
		_circle.enter.focus_neighbor_top = _circle.enter.get_path_to(_flags[_index])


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
		if node is Label:
			Mastery.fit(node,rect,points)
			return
		node.add_theme_font_size_override("font_size", points)
	node.position = rect.position
	node.size = rect.size


func arrange() -> void:
	if not is_visible_in_tree() or _groups.is_empty(): return
	var area: Vector2 = get_parent().size
	if area.x <= 0 or area.y <= 0: return
	var w := clampf(roundf(720.0 * area.x / area.y), 740, 1280)
	size = Vector2(w, 720)
	scale = Vector2.ONE * minf(area.x / w, area.y / 720)
	position = (area - size * scale.x) / 2
	_zoom = clampf(1.0 / scale.x, 1.0, 1.25)
	var left := roundf(w*0.29)
	var n := _heroes.filter(func(b): return b.visible).size()
	for i in n:
		var hero := _heroes[i]
		var label := hero.get_child(0) as Label
		if detailed:
			var step := floorf((left-12) / n)
			_place(hero,Rect2(10+step*i,511,step-10,96))
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_place(label,Rect2(0,68,step-10,28),18)
		else:
			var step := minf(224, floorf((w-286) / n))
			_place(hero,Rect2(20+step*i,73,step-10,54))
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			_place(label,Rect2(60,4,step-74,46),19)
	for label in [_role,_level]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if detailed else HORIZONTAL_ALIGNMENT_RIGHT
	if detailed:
		_arrange_hall(w,left)
	else:
		_place(_heading,Rect2(84,23,w-504,40),26)
		_place(_caption,Rect2(86,3,w-506,22),11)
		_place(_balance,Rect2(w-420,6,282,54),20)
		_place(_back,Rect2(w-118,8,102,50),16)
		_place(_role,Rect2(w-290,75,134,50),14)
		_place(_level,Rect2(w-148,75,126,50),19)
		_place(_current,Rect2(26,136,w-278,34),16)
		_place(_count,Rect2(w-244,136,222,34),16)
		_circle.arrange(w, _groups.size(),_zoom)
	queue_redraw()


func _arrange_hall(w: float, left: float) -> void:
	_hall.arrange(w,left,_style)
	_place(_heading, Rect2(100,10,w-444,64),38)
	_place(_balance, Rect2(w-330,10,302,64),23)
	_place(_back, Rect2(20,630,138,54),17)
	_place(_current, Rect2(178,630,w-466,54),16)
	_place(_open, Rect2(w-264,630,238,54),18)
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(_role, Rect2(8,324,left-16,26),14)
	_place(_name, Rect2(10,350,left-20,70),46)
	_place(_level, Rect2(12,421,left-24,36),21)
	_place(_stats, Rect2(6,460,left-12,32),16)
	var group := _groups[_index]
	var room := w-left
	var step := minf(286, floorf((room-28) / (group.ids.size()-1)))
	var first: float = left + (room - step*(group.ids.size()-1))/2
	var study := _rows[0]
	var px := roundi(22*_zoom)
	var text_width := study.get_theme_font("font").get_string_size(study.text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
	var span := minf(room-36, text_width+112)
	_place(study,Rect2(left+(room-span)/2,92,span,50),22)
	_place(study.get_child(0),Rect2(9,6,38,38))
	for i in range(1,group.ids.size()):
		_hall.dress(_rows[i], group.ids[i], Rect2(first+(i-1)*step+5,152,step-10,220), _zoom)
	var pad := 28 if w > 960 else 16
	var x := left+pad
	var indent := 52 if _mark.visible else 0
	_price.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var cost_width := minf(room*0.52, _price.get_theme_font("font").get_string_size(_price.text, HORIZONTAL_ALIGNMENT_LEFT,-1,roundi(17*_zoom)).x + 4)
	_place(_mark,Rect2(x,393,42,42))
	_place(_title,Rect2(x+indent,392,room-2*pad-indent-cost_width-10,44),25)
	_place(_price,Rect2(w-pad-cost_width,392,cost_width,44),17)
	_detail.add_theme_font_size_override("normal_font_size",roundi(16*_zoom))
	_detail.add_theme_constant_override("paragraph_separation",5)
	_place(_detail,Rect2(x,444,room-2*pad,154))


func _draw() -> void:
	if detailed: return
	draw_rect(Rect2(Vector2.ZERO,size),Color("0f191f"))
	draw_rect(Rect2(0,66,size.x,67),Color("112229"))
	var colors := PackedColorArray([Color("14232a"),Color("14232a"),Color("08111b"),Color("08111b")])
	draw_polygon(PackedVector2Array([Vector2(0,174),Vector2(size.x,174),size,Vector2(0,720)]),colors)
	for y in [66,133,174]:
		draw_line(Vector2(0,y),Vector2(size.x,y), UI.RULE)
	Mastery.emblem(self,Rect2(20,7,54,54),1)


func set_locked(locked: bool, draft := false, switching := false) -> void:
	_back.disabled = switching
	_open.disabled = locked
	_circle.enter.disabled = locked
	for button in _heroes:
		button.disabled = locked or draft
	if is_visible_in_tree() and not _groups.is_empty():
		_link()
