extends Control

# Предпросмотр остаётся на клиенте. Адаптер проверяет занятость, ключ,
# связи, цены и каждый ранг ещё раз перед единственной записью кампании.
signal requested(command: Dictionary)
signal closed()

const UI := preload("res://studio/design/ui.gd")
const Art := preload("guild_card_art.gd")
const Routes := preload("guild_routes.gd")
const Chart := preload("guild_orbit.gd")
const PanelCard := preload("guild_card.gd")
const Reveal := preload("res://studio/design/reveal.gd")
const NAMES := ["Основатель", "Спутники", "Все герои", "Добыча"]

var _routes := Routes.new()
var _orbit := Chart.new()
var _card := PanelCard.new()
var _back := UI.button("", "plain")
var _reset := UI.button("Сбросить очки", "normal")
var _summary := UI.button("Мои бонусы", "plain")
var _plus := UI.button("+", "normal")
var _minus := UI.button("−", "normal")
var _center := UI.button("К выбору", "normal")
var _overview := UI.button("Весь круг", "normal")
var _zoom := UI.label("100%", "number")
var _directions: Array[Button] = []
var _tiers: Array[Button] = []
var _controls: Array[Control] = []
var _screen := ColorRect.new()
var _review := Control.new()
var _title := UI.label("", "title")
var _content := RichTextLabel.new()
var _balance := UI.label("", "control", Art.MINT)
var _cancel := UI.button("Назад", "normal")
var _confirm := UI.button("Подтвердить", "primary")
var _data: Dictionary
var _chosen := 0
var _paths := []
var _index := 0
var _quantity := 1
var _pending := false
var _mode := ""
var _origin: Control
var _font_scale := 1.0
var _rank_count := 0
var _talents := 0
var _card_light := Reveal.new()
var _review_light := Reveal.new()


func _init() -> void:
	name = "GuildCircle"
	mouse_filter = MOUSE_FILTER_STOP
	hide()


func _ready() -> void:
	add_child(_orbit)
	add_child(_card)
	_orbit.selected.connect(_select)
	_orbit.zoom_changed.connect(_zoom_update)
	_orbit.panel_requested.connect(_card.focus_first)
	_card.inspect.connect(_inspect)
	_card.amount_changed.connect(_amount)
	_card.alternate.connect(_alternate)
	_card.review.connect(_show_review.bind("buy"))
	_card.preview.connect(_show_review.bind("preview"))
	_card.map_requested.connect(_focus_map)
	_back.icon = UI.menu_icon(0)
	_back.expand_icon = true
	_back.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_back.tooltip_text = "К развитию героя · Esc"
	_back.accessibility_name = "Назад к развитию героя"
	_plus.accessibility_name = "Приблизить круг"
	_minus.accessibility_name = "Отдалить круг"
	_zoom.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zoom.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_zoom)
	for b: Button in [_back, _reset, _summary, _minus, _plus, _overview, _center]:
		_add_button(b)
	_back.pressed.connect(_close)
	_reset.pressed.connect(_show_review.bind("reset"))
	_summary.pressed.connect(_show_review.bind("summary"))
	_minus.pressed.connect(_zoom_by.bind(1.0/1.26))
	_plus.pressed.connect(_zoom_by.bind(1.26))
	_center.pressed.connect(_inspect_selected)
	_overview.pressed.connect(_whole)
	for i in NAMES.size():
		var b := UI.button(NAMES[i], "plain")
		b.add_theme_font_override("font", UI.face("title"))
		_add_button(b)
		_directions.append(b)
		b.tooltip_text = "Приблизить направление «%s»" % NAMES[i]
		b.pressed.connect(_direction.bind(i))
	for title in ["Пути", "Таланты", "Ранги"]:
		var b := UI.button(title, "normal")
		_add_button(b)
		b.pressed.connect(_tier.bind(_tiers.size()))
		_tiers.append(b)
	_build_review()
	get_parent().resized.connect(arrange)
	get_viewport().size_changed.connect(arrange)


func _add_button(b: Button) -> void:
	add_child(b)
	b.custom_minimum_size = Vector2(40,40)
	b.focus_mode = FOCUS_ALL
	_controls.append(b)


func _build_review() -> void:
	add_child(_screen)
	_screen.color = Color("00070ccb")
	_screen.mouse_filter = MOUSE_FILTER_STOP
	_screen.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_screen.hide()
	_screen.add_child(_review)
	_review.draw.connect(Art.frame.bind(_review))
	for child: Control in [_title, _content, _balance, _cancel, _confirm]:
		_review.add_child(child)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_balance.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_content.focus_mode = FOCUS_ALL
	_content.selection_enabled = true
	_content.bbcode_enabled = false
	_content.add_theme_font_override("normal_font", UI.face("text"))
	_content.add_theme_constant_override("line_separation", 6)
	_content.gui_input.connect(_scroll)
	_cancel.pressed.connect(_dismiss)
	_confirm.pressed.connect(_submit)
	_confirm.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.double_click:
			_confirm.accept_event())


func _scroll(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed:
		return
	var bar := _content.get_v_scroll_bar()
	match event.keycode:
		KEY_HOME: bar.value = 0
		KEY_END: bar.value = bar.max_value
		KEY_UP: bar.value -= 38
		KEY_DOWN: bar.value += 38
		KEY_PAGEUP: bar.value -= bar.page
		KEY_PAGEDOWN: bar.value += bar.page
		_: return
	_content.accept_event()


func present(data: Dictionary) -> void:
	var refresh: bool = visible and not _data.is_empty() and _data.hero == data.hero
	_pending = false
	_mode = ""
	_screen.hide()
	_card_light.stop()
	_data = data
	_rank_count = 0
	_talents = 0
	for row in data.nodes:
		if int(row.id) > 0 and int(row.rank) > 0:
			_talents += 1
			_rank_count += int(row.rank)
	_routes.setup(data)
	if not refresh or _talents == 0:
		_chosen = 0
	show()
	arrange()
	_data.text_scale = _font_scale
	if refresh:
		_orbit.refresh(_data)
	else:
		_orbit.setup(_data)
	_reset.disabled = _talents == 0 or not data.locked.is_empty()
	_reset.tooltip_text = data.locked if not data.locked.is_empty() else "Вернуть все вложенные очки"
	_select(_chosen, data.get("message",""))
	_zoom_update(_orbit.factor)
	_focus_map()


func arrange() -> void:
	if not is_inside_tree() or not visible or not is_node_ready():
		return
	var area: Vector2 = get_parent().size
	if area.x <= 0 or area.y <= 0:
		return
	_font_scale = clampf(get_window().content_scale_factor, 1, 1.25)
	size = Vector2(1280, clampf(roundf(1280 * area.y / area.x),720,844))
	scale = Vector2.ONE * minf(area.x / size.x, area.y / size.y)
	position = (area - scale * size) * 0.5
	var h := size.y
	_orbit.position = Vector2(10,74)
	_orbit.size = Vector2(898,h-137)
	_card.position = Vector2(924,74)
	_card.size = Vector2(340,h-87)
	_place(_back,12,11,45,46)
	_place(_reset,1080,12,184,44,16)
	_place(_summary,908,12,160,44,16)
	for i in _directions.size():
		_place(_directions[i],20 if i < 2 else 714,116 if i % 2 == 0 else h-153,184,50,21)
	var y := h-53
	_place(_minus,18,y,44,42,22)
	_place(_zoom,63,y,78,42)
	_place(_plus,142,y,44,42,22)
	_place(_overview,198,y,135,42)
	_place(_center,346,y,139,42)
	for i in _tiers.size():
		_place(_tiers[i],536+121*i,y,120,42,15)
	_review.size = Vector2(638,minf(h-98,598))
	_review.position = ((size-_review.size)*0.5).round()
	var rh := _review.size.y
	_place(_title,28,21,582,50,26)
	_place(_content,39,87,560,rh-239)
	_content.add_theme_font_size_override("normal_font_size", roundi(17 * _font_scale))
	_place(_balance,25,rh-137,588,40,17)
	_place(_cancel,40 if _confirm.visible else 208,rh-78,222,48,17)
	_place(_confirm,278,rh-78,320,48,18)
	queue_redraw()


func _place(c: Control, x: float, y: float, w: float, h: float, px := 16) -> void:
	if c is Button or c is Label:
		var font := c.get_theme_font("font")
		var n := roundi(px*_font_scale)
		while n > 13 and font.get_string_size(c.text,HORIZONTAL_ALIGNMENT_LEFT,-1,n).x > w-22:
			n -= 1
		c.add_theme_font_size_override("font_size",n)
	c.position = Vector2(x,y)
	c.size = Vector2(w,h)


func _select(id: int, message := "") -> void:
	if _pending or _screen.visible or id < 0 or id >= _data.nodes.size():
		return
	var changed := _chosen != id
	_chosen = id
	_quantity = 1
	_index = 0
	_paths = _routes.choices(id)
	_highlight(message)
	if changed:
		_card_light.play(_card, _data.get("reduced_motion",false) == true, Reveal.PANEL, 0.14)


func _highlight(message := "") -> void:
	var path: Array = [] if _paths.is_empty() else _paths[_index].path
	var highlights := []
	if not path.is_empty() and int(_paths[_index].source) != _chosen:
		highlights.append(_paths[_index].source)
	highlights.append_array(path)
	_orbit.highlight(_chosen,highlights)
	_card.present(_data,_chosen,path,_index,maxi(1,_paths.size()),_quantity,_pending,message)
	queue_redraw()


func _inspect(id: int) -> void:
	_select(id)
	_inspect_selected()


func _inspect_selected() -> void:
	_orbit.focus_node(_chosen, true)
	_focus_map()


func _amount(quantity: int) -> void:
	if _pending:
		return
	_quantity = clampi(quantity,1,int(_data.nodes[_chosen].max)-int(_data.nodes[_chosen].rank))
	_highlight()


func _alternate() -> void:
	if _paths.size() > 1 and not _pending:
		_index = (_index + 1) % _paths.size()
		_highlight()


func _focus_map() -> void:
	if is_visible_in_tree() and not _screen.visible:
		_orbit.grab_focus()


func _direction(index: int) -> void:
	_orbit.direction(index, true)
	_focus_map()


func _whole() -> void:
	_orbit.overview(true)
	_focus_map()


func _tier(index: int) -> void:
	if index == 0:
		_whole()
	else:
		_orbit.zoom_to(1.79 if index == 1 else 2.7)
		_focus_map()


func _zoom_by(multiplier: float) -> void:
	_orbit.zoom_by(multiplier, true)
	_focus_map()


func _zoom_update(factor: float) -> void:
	_zoom.text = "%d%%" % roundi(factor*100.0)
	_minus.disabled = factor <= 1.0
	_plus.disabled = factor >= 5.0
	var tier := 0 if factor < 1.38 else (1 if factor < 2.16 else 2)
	for b in _directions:
		b.visible = is_equal_approx(factor,1.0)
	for i in _tiers.size():
		_tiers[i].theme_type_variation = UI.button_variant("active" if i == tier else "normal")
		_tiers[i].accessibility_description = "Текущий масштаб" if i == tier else ""
	_cycle([_orbit]+_controls)
	queue_redraw()


func _cycle(items: Array) -> void:
	var active := items.filter(func(c: Control): return c.visible and not (c is Button and c.disabled))
	for i in active.size():
		var c: Control = active[i]
		c.focus_previous = c.get_path_to(active[i-1])
		c.focus_next = c.get_path_to(active[(i+1)%active.size()])


func _append(line: String, tone := UI.INK) -> void:
	_content.push_color(tone)
	_content.add_text(line + "\n")
	_content.pop()


func _show_review(mode: String) -> void:
	if _pending or _screen.visible or (mode == "reset" and _reset.disabled):
		return
	if mode in ["buy","preview"] and _paths.is_empty(): return
	if mode == "buy" and _card._buy.disabled:
		return
	_origin = get_viewport().gui_get_focus_owner()
	_mode = mode
	_screen.show()
	_review_light.play(_screen, _data.get("reduced_motion",false) == true, Color(0.88,0.94,1.0,0.87))
	_content.clear()
	_confirm.visible = mode in ["buy", "reset"]
	_confirm.disabled = not _confirm.visible
	_cancel.disabled = false
	if mode == "reset":
		_title.text = "Сбросить очки гильдии?"
		_append("Все изученные таланты и их ранги будут сняты. Сердце останется в центре, его бонус вернётся при изучении первого таланта.")
		_append("\nДоли металла за прошлые победы останутся в казне.",UI.MUTED)
		_balance.text = "Вернётся очков · %d" % int(_data.spent)
		_confirm.text = "Вернуть очки"
	elif mode == "summary":
		_summary_info()
	else:
		_title.text = "Весь путь" if mode == "preview" else "Подтвердить выбор"
		var price := int(_paths[_index].price) + (_quantity-1)*int(_data.nodes[_chosen].cost)
		var path: Array = _paths[_index].path
		for i in path.size():
			var node: Dictionary = _data.nodes[int(path[i])]
			var count := _quantity if i == path.size()-1 else 1
			var ranks := "  ·  +%d" % count if count > 1 else ""
			_append("%d.  %s%s    ·    %d очк." % [i+1,node.name,ranks,count*int(node.cost)],UI.GOLD)
			_append("%s. %s%s\n" % [NAMES[int(node.group)],"За ранг  ·  " if count>1 else "",node.effect])
		if mode == "preview":
			_balance.text = "Цена  %d     ·     В наличии  %d" % [price, int(_data.points)]
		else:
			_balance.text = "Цена  %d     ·     Останется очков  %d" % [price,int(_data.points)-price]
		_confirm.text = "Подтвердить   ·   %d" % price
	_content.accessibility_name = _content.get_parsed_text()
	_content.scroll_to_line(0)
	arrange()
	_cycle([_content,_cancel,_confirm])
	_cancel.grab_focus()


func _summary_info() -> void:
	_title.text = "Усиления гильдии"
	var b: Dictionary = _data.current
	_append("Уровень %d   ·   %s" % [int(_data.level), _data.name], UI.GOLD)
	_append(_data.bonus)
	if int(_data.attuned) != 0 and int(_data.attuned) != int(_data.level):
		_append("Новый уровень применится после возвращения отрядов.", UI.MUTED)
	_append("\n%s  ·  Боевые прибавки" % _data.get("hero_name", "Выбранный герой"), UI.GOLD)
	_append("Атака  +%d      Здоровье  +%d" % [int(b.attack),int(b.health)])
	_append("Обычный удар по одной цели  +%d\nПротив группы  +%d      По щиту  +%d" % [int(b.single),int(b.group),int(b.shield)])
	if b.echo:
		_append("Действует «Эхо мастерства».", Art.MINT)
	_append("\nДобыча  ·  Вылазки", UI.GOLD)
	_append("Долей металла  %d / 100. За победу основателя в одиночку +%d, со спутником +%d." % [int(_data.metal),int(_data.metal_solo),int(_data.metal_group)])
	_append("Один спутник +%d, отряд без основателя +%d." % [int(_data.metal_ally),int(_data.metal_escorts)])
	_append("\nНа старте 4 очка. Каждая победа в вылазке даёт ещё одно, пока хватает мест для развития. Первая победа повышает уровень гильдии, затем уровень растёт каждые пять побед до 100. С первого изученного таланта каждый уровень даёт всем героям +1 здоровья и сокращает откат приёмов на 1% (до 25%).",UI.MUTED)
	_balance.text = "Вложено очков  %d     ·     Свободно  %d" % [int(_data.spent),int(_data.points)]


func _dismiss() -> void:
	if _pending:
		return
	_screen.hide()
	_mode = ""
	if is_instance_valid(_origin) and _origin.is_visible_in_tree():
		_origin.grab_focus()
	else:
		_focus_map()


func _submit() -> void:
	if _pending or not _screen.visible or _confirm.disabled or _mode not in ["buy","reset"]:
		return
	var command := {"op":"circle_reset","key":_data.key}
	if _mode == "buy":
		command.op = "circle_learn"
		command.path = _paths[_index].path.duplicate()
		command.quantity = _quantity
	_pending = true
	_confirm.disabled = true
	_cancel.disabled = true
	_balance.text = "Сохраняем изменения…"
	_content.grab_focus()
	requested.emit(command)


func show_error(message: String) -> void:
	_pending = false
	_dismiss()
	_highlight(message)


func cancel() -> void:
	if _pending:
		return
	if _screen.visible:
		_dismiss()
	elif get_viewport().gui_get_focus_owner() != null and _card.is_ancestor_of(get_viewport().gui_get_focus_owner()):
		_focus_map()
	else:
		_close()


func _close() -> void:
	if not _pending:
		closed.emit()


func leave() -> void:
	hide()
	_screen.hide()
	_pending = false
	_mode = ""
	_data = {}
	_paths.clear()
	_origin = null


func _text(value: String, at: Vector2, width: float, px: int, color: Color, role := "text") -> void:
	var font := UI.face(role)
	var height := roundi(px*_font_scale)
	while height>12 and font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,height).x > width:
		height -= 1
	draw_string(font,at,value,HORIZONTAL_ALIGNMENT_LEFT,width,height,color)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("07171c"))
	if _data.is_empty():
		return
	draw_line(Vector2(15,65),Vector2(size.x-15,65),Color("987b47"),1)
	for x in [323,663,813]:
		draw_line(Vector2(x,11),Vector2(x,53),Color("705d3c"),1)
	draw_texture_rect(Art.icon("r"),Rect2(64,12,42,42),false,UI.GOLD)
	_text("Круг гильдии",Vector2(116,44),196,29,UI.TITLE,"title")
	_text("Гильдия   ·   Уровень %d" % int(_data.level), Vector2(341,27),312,19,UI.GOLD,"item")
	_text(_data.bonus, Vector2(341,50),312,14,Art.MINT)
	_text("Таланты   %d / %d" % [_talents,_data.nodes.size()-1],Vector2(678,27),132,14,UI.INK)
	_text("Ранги    %d / %d" % [_rank_count,int(_data.total_ranks)],Vector2(678,50),132,14,UI.MUTED)
	Art.jewel(self,Vector2(836,32),23)
	_text(str(int(_data.points)),Vector2(854,41),57,24,UI.GOLD,"number")
	if is_equal_approx(_orbit.factor,1.0):
		for b in _directions:
			var p := b.position + Vector2(b.size.x/2,b.size.y)
			draw_line(p-Vector2(65,0),p+Vector2(65,0),Color("8b754c"),1)
