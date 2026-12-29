extends Control

const Reports := preload("res://studio/reports.gd")
var reports := Reports.new()
const Runs := preload("res://studio/runs.gd")
const Share := preload("res://r02/insignia/share.gd")
var _shares: Array[Share] = []
var _share_text: Array[Label] = []
var runs := Runs.new()
const HeroPicker := preload("res://r02/hero_picker.gd")
var heroes := HeroPicker.new()

signal requested(op: String)
signal mute_changed(value: bool)
signal weather_changed(value: int)
signal place_changed(value: int)
signal zoom_changed(factor: float)
signal construction_due

const GOLD := Color("e6c488")
const LIGHT := Color("f7edda")
const MUTED := Color("b0c6c7")
const WEATHER := ["Погода · Авто", "Ясно", "Облачно", "Дождь", "Ночь"]
const VISTA := ["На террасу", "Во двор"]
const SOUND_TOGGLE := preload("res://features/sound_toggle/sound_toggle.tscn")

var _guild: Label
var _hero: Label
var _equipment: Label
const GuildGoal := preload("res://studio/guild_goal.gd")
var _pressed_goal := {}
var _pace: Label
var _practice_lines: Array[Label] = []
var _pressed_practice := {}
var _info: Label
var _buttons := {}
var _settings: Button
var _mute: Button
var _weather: Button
var _place: Button
var _mode := 0
var _side := 0
var _values: Array[Label] = []
var _ledger := preload("res://studio/desktop/ledger_panel.gd").new()
signal chapter_requested(pair: Vector2i)
signal lesson_requested(id: String)
const GuildUI := preload("res://r02/insignia/interface.gd")
const Navigation := preload("res://studio/navigation.gd")
var _briefing := preload("res://studio/briefing.gd").new()
var _badge := preload("res://r02/insignia/role.gd").new()
var _about := Button.new()
var _membership: Label
var _goal: Label
var _summary: Label
var _person := {}
var _account := {}
var _picker_dirty := false
var _person_name := ""
var _chapter := {}
var _focus_name := "begin"
var _entrances := preload("res://studio/desktop/entrances.gd").new()
var _transition_click := preload("res://studio/desktop/transition_click.gd").new()
const Panorama := preload("res://studio/desktop/panorama.gd")
var _panorama := Panorama.new()
const Outdoors := preload("res://studio/outdoors.gd")
var _yard: Outdoors
var _zoom_down: Button
var _zoom_reset: Button
var _zoom_up: Button
var _zoom := 1.0
var _target_zoom := 1.0
var _yard_window: Window
var _previous_canvas := Vector2i.ZERO
var _window_zoom := 0.0
var _busy := true
var _storage_hold := false


func _ready() -> void:
	_command("saves", "Кампании", Rect2(375, 96, 149, 44))
	_guild = _label("", Rect2(48, 98, 316, 40), 32, Color("fff0d1"))
	var title := SystemFont.new()
	title.font_names = PackedStringArray(["Georgia", "Times New Roman", "DejaVu Serif"])
	_guild.add_theme_font_override("font", title)
	add_child(_badge)
	_badge.position = Vector2(48, 150)
	_badge.size = Vector2(36, 36)
	_hero = _label("", Rect2(48, 146, 296, 44), 20, LIGHT)
	heroes.mount(self, Rect2(94, 146, 250, 44), "home")
	heroes.get_popup().popup_hide.connect(_sync_picker, CONNECT_DEFERRED)
	heroes.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_about)
	_about.position = Vector2(356, 146)
	_about.size = Vector2(168, 44)
	_about.text = "Герой и цель"
	_about.tooltip_text = "Герой и цель · F2"
	GuildUI.button(_about, "secondary")
	_about.pressed.connect(_show_briefing)
	_equipment = _label("", Rect2(48, 192, 232, 30), 18, GOLD)
	_membership = _label("", Rect2(288, 192, 236, 30), 17, MUTED)
	_membership.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var captions := ["Атака", "Здоровье"]
	for i in captions.size():
		var x := 48.0 + 240.0 * i
		_label(captions[i], Rect2(x, 222, 96, 36), 17, MUTED)
		_values.append(_label("", Rect2(x + 96, 222, 136, 36), 24, LIGHT))
	_goal = _label("", Rect2(48, 264, 476, 30), 21, GOLD)
	_summary = _label("", Rect2(48, 296, 476, 72), 17, LIGHT)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_summary.max_lines_visible = 3
	_summary.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	add_child(_entrances)
	_entrances.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_buttons.merge(_entrances.actions)
	_entrances.entered.connect(_request)
	_panorama.changed.connect(_entrances.frame_yard)
	_yard = get_node_or_null("../Outdoors") as Outdoors
	if _yard:
		_panorama.changed.connect(_yard.frame_yard)
	for sign in _entrances.buildings:
		sign.gui_input.connect(_start_drag)
	visibility_changed.connect(_panorama.release)
	_command("map", "Карта", Rect2(48, 548, 136, 48))
	_buttons.map.hide()
	_command("preset_open", "Связка", Rect2(48, 548, 136, 48))
	_buttons.preset_open.hide()
	_buttons.preset_open.tooltip_text = "Сравнить сохранённые наборы и подготовить отправку"
	_command("journal", "Справочник", Rect2(196, 548, 144, 48), false)
	_command("receipt", "Итоги", Rect2(352, 548, 172, 48), false)
	_buttons.receipt.hide()
	_info = _label("Готовим кампанию…", Rect2(48, 612, 476, 94), 17, MUTED)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.max_lines_visible = 4
	_info.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_mute = SOUND_TOGGLE.instantiate()
	_mute.name = "Mute"
	add_child(_mute)
	_mute.position = Vector2(1002,98)
	_mute.toggled.connect(mute_changed.emit)
	_settings = _make_button("Settings", "Настройки", Rect2(),false)
	_settings.accessibility_name = "Настройки"
	_settings.tooltip_text = "Настройки"
	_settings.draw.connect(_settings_mark)
	_zoom_down = _make_button("ZoomOut","−",Rect2(),false)
	_zoom_reset = _make_button("ZoomReset","100%",Rect2(),false)
	_zoom_up = _make_button("ZoomIn","+",Rect2(),false)
	_zoom_down.tooltip_text = "Отдалить двор"
	_zoom_reset.tooltip_text = "К исходному виду · 100%"
	_zoom_up.tooltip_text = "Приблизить двор"
	_zoom_down.pressed.connect(func(): _zoom_to(_target_zoom - 0.1))
	_zoom_reset.pressed.connect(_center.bind(1.0))
	_zoom_up.pressed.connect(func(): _zoom_to(_target_zoom + 0.1))
	_place = _make_button("Place",VISTA[0],Rect2(),false)
	_weather = _make_button("Weather",WEATHER[0],Rect2(),false)
	for switcher: Button in [_place, _weather]:
		for mode: String in ["normal", "hover", "pressed", "disabled"]:
			var box: StyleBoxFlat = switcher.get_theme_stylebox(mode)
			box.content_margin_right = 29
			box.content_margin_left = 5
		switcher.draw.connect(_cycle_mark.bind(switcher))
	_weather.tooltip_text = "Смена погоды. В режиме «Авто» день сменяется ночью."
	_place.tooltip_text = "Сменить вид двора"
	_place.pressed.connect(_switch_place)
	_weather.pressed.connect(_switch_weather)
	runs.mount(self, false)
	var goal := _make_button("GuildGoal","",Rect2(542,92,448,55),false)
	_buttons.guild_goal = goal
	goal.hide()
	goal.button_down.connect(func(): _pressed_goal = GuildGoal.capture(_account))
	goal.pressed.connect(_goal_pressed)
	_pace = _label("", goal.get_rect(), 16, LIGHT)
	_pace.add_theme_color_override("font_shadow_color", Color("#08141e"))
	_pace.add_theme_constant_override("shadow_outline_size", 4)
	for i in 2:
		var line := Panel.new()
		line.mouse_filter = MOUSE_FILTER_IGNORE
		line.position = Vector2(760, 302 + i * 66)
		line.size = Vector2(496, 60)
		line.add_theme_stylebox_override("panel", _style(Color("#0c1c25ed"), Color("#516267")))
		add_child(line)
		var share := Share.new()
		line.add_child(share)
		share.position = Vector2(8, 16)
		_shares.append(share)
		var text := Label.new()
		line.add_child(text)
		text.position = Vector2(116, 4)
		text.size = Vector2(370, 52)
		text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		text.clip_text = true
		text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		text.add_theme_font_size_override("font_size", 15)
		text.add_theme_color_override("font_color", LIGHT)
		text.mouse_filter = MOUSE_FILTER_PASS
		_share_text.append(text)
		line.hide()
	var practice := _make_button("Practice","",Rect2(760,92,496,66),false)
	_buttons.practice = practice
	practice.hide()
	for i in 3:
		var line := _label("",Rect2(12,2+i*20,472,21),15,MUTED if i == 1 else LIGHT)
		line.reparent(practice,false)
		_practice_lines.append(line)
	practice.button_down.connect(func(): _pressed_practice = _account)
	practice.pressed.connect(_practice_pressed)
	_ledger.mount(self)
	_values.append_array([_ledger.amounts.gold, _ledger.amounts.metal])
	_ledger.visibility_changed.connect(_show_entrances)
	add_child(reports)
	reports.visibility_changed.connect(_show_shares)
	add_child(_briefing)
	_briefing.visibility_changed.connect(_show_entrances)
	_briefing.dismissed.connect(_about.grab_focus)
	_briefing.route_requested.connect(chapter_requested.emit)
	_briefing.lesson_requested.connect(lesson_requested.emit)
	reports.dismissed.connect(_buttons.receipt.grab_focus)
	_buttons.receipt.add_theme_font_size_override("font_size", 16)
	set_busy(true)
	visibility_changed.connect(_canvas_visibility)
	tree_exiting.connect(_restore_canvas)
	_canvas_visibility()


func _canvas_visibility() -> void:
	if not is_visible_in_tree():
		_ledger.hide()
		_restore_canvas()
	elif _yard_window == null:
		_yard_window = get_window()
		_previous_canvas = _yard_window.content_scale_size
		_yard_window.size_changed.connect(_fit_canvas)
		_fit_canvas()


func _restore_canvas() -> void:
	if _yard_window == null:
		return
	var window := _yard_window
	_yard_window = null
	window.size_changed.disconnect(_fit_canvas)
	if window.content_scale_size != _previous_canvas:
		window.content_scale_size = _previous_canvas


func _fit_canvas() -> void:
	# Камера и зоны нажатия живут в одном дворе 1280 × 720. При 125%
	# keep оставил бы от него 1024 × 576. Саму настройку окна сохраняем.
	_window_zoom = _yard_window.content_scale_factor
	var canvas := _previous_canvas.max(Vector2i((Panorama.FRAME * _window_zoom).round()))
	if _yard_window.content_scale_size != canvas:
		_yard_window.content_scale_size = canvas
	_entrances.layout()
	_ledger.layout(_entrances.interface_scale())
	_layout_tools()


func _layout_tools() -> void:
	var factor := _entrances.interface_scale()
	var compact := factor > 1.06
	var buttons := [_settings, _zoom_down, _zoom_reset, _zoom_up, _place, _weather]
	var widths := [70, 70, 90, 70, 138, 150] if compact else [120, 44, 74, 44, 132, 164]
	var gaps := [6, 3, 3, 0, 8, 0] if compact else [8, 4, 4, 0, 8, 0]
	var height := minf(70, ceilf(46 * factor))
	_settings.text = "" if compact else "Настройки"
	var x := _entrances.PASSAGE.position.x - 4
	for i in 4:
		x -= widths[i] + gaps[i]
	for i in buttons.size():
		var button: Button = buttons[i]
		if button == _place:
			x = _entrances.PASSAGE.end.x + 4
		var font := 16 if button in [_place, _weather] else 17
		button.add_theme_font_size_override("font_size", mini(24, roundi(font * factor)))
		button.size = Vector2(widths[i], height)
		button.position = Vector2(x, minf(650, 712 - height))
		x += widths[i] + gaps[i]
	_place.text = "Терраса" if compact and _side == 0 else VISTA[_side]
	_weather.text = "Авто" if compact and _mode == 0 else WEATHER[_mode]
	_place.accessibility_name = VISTA[_side]
	_weather.accessibility_name = WEATHER[_mode]


func _settings_mark() -> void:
	if not _settings.text.is_empty(): return
	var center := _settings.size / 2
	var radius := minf(center.x, center.y) * 0.39
	var color := MUTED if _settings.disabled else GOLD
	_settings.draw_arc(center, radius * 0.72, 0, TAU, 40, color, radius * 0.42, true)
	for i in 8:
		var spoke := Vector2.RIGHT.rotated(i * TAU / 8) * radius
		_settings.draw_line(center + spoke * 0.78, center + spoke * 1.18, color, radius * 0.4, true)


func _label(text: String, area: Rect2, points: int, color: Color) -> Label:
	var node := Label.new()
	add_child(node)
	node.position = area.position
	node.size = area.size
	node.mouse_filter = MOUSE_FILTER_IGNORE
	node.clip_text = true
	node.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	node.add_theme_color_override(&"font_color",color)
	node.add_theme_font_size_override(&"font_size",points)
	node.text = text
	return node


func _style(bg: Color, edge: Color, inset := 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color=bg
	style.border_color=edge
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = inset
	style.content_margin_right = 8 if inset > 0 else 0
	return style


func _make_button(id: String, caption: String, area: Rect2, primary: bool, icon := false) -> Button:
	var button := Button.new()
	button.name = id
	add_child(button)
	button.text=caption
	button.position=area.position
	button.size=area.size
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	var inset := 49 if icon else 0
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT if icon else HORIZONTAL_ALIGNMENT_CENTER
	button.clip_text = true
	if icon or id in ["Weather", "Place"]:
		button.add_theme_stylebox_override("normal", _style(Color.TRANSPARENT, Color.TRANSPARENT, inset))
	GuildUI.button(button, "primary" if primary else "secondary")
	return button


func _cycle_mark(button: Button) -> void:
	var center := Vector2(button.size.x - 20, button.size.y * 0.5)
	for side: int in [-1, 1]:
		var angle := 0.0 if side == 1 else PI
		button.draw_arc(center, 7.0, angle - 2.45, angle - 0.12, 14, GOLD, 1.5, true)
		var tip := center + Vector2(7,-0.5) * side
		button.draw_polyline(PackedVector2Array([tip + Vector2(-4,-2) * side, tip,
				tip + Vector2(2,-4) * side]), GOLD, 1.5, true)


func _command(op: String, caption: String, area: Rect2, icon := true) -> void:
	var button := _make_button(op.capitalize(),caption,area,false,icon)
	_buttons[op] = button
	button.pressed.connect(_request.bind(op))
	if icon:
		button.draw.connect(_mark.bind(button,op))


func _mark(b: Button, op: String) -> void:
	var center := Vector2(26.0,b.size.y*0.5)
	var color := GOLD if not b.disabled else MUTED
	var line := PackedVector2Array()
	match op:
		"preset_open":
			var icon := preload("res://r02/insignia/marks.gd").texture("preset")
			if icon != null:
				b.draw_texture_rect(icon, Rect2(10, 15, 32, 32), false)
		"map":
			line=PackedVector2Array([Vector2(-11,-7),Vector2(-4,-10),Vector2(4,-7),Vector2(11,-10),Vector2(11,7),Vector2(4,10),Vector2(-4,7),Vector2(-11,10),Vector2(-11,-7)])
			for x in [-4,4]:
				b.draw_line(center+Vector2(x,-7),center+Vector2(x,7),color,1.3,true)
		"saves":
			line=PackedVector2Array([Vector2(-9,-7),Vector2(-9,9),Vector2(9,9),Vector2(9,-7),Vector2(-9,-7)])
			b.draw_line(center+Vector2(-6,-11),center+Vector2(6,-11),color,1.5,true)
			b.draw_line(center+Vector2(-4,-2),center+Vector2(4,-2),color,1.5,true)
	if line.size()>1:
		for i in line.size():
			line[i]+=center
		b.draw_polyline(line,color,1.7,true)


func _draw() -> void:
	var fade := PackedVector2Array([Vector2.ZERO,Vector2(775,0),Vector2(775,720),Vector2(0,720)])
	var shade := Color("060f17fa")
	var edge := Color("060f1700")
	draw_polygon(fade,PackedColorArray([shade,edge,edge,shade]))
	var panel := PackedVector2Array([Vector2.ZERO,Vector2(490,0),Vector2(673,0),
			Vector2(673,720),Vector2(490,720),Vector2(0,720)])
	draw_polygon(panel,PackedColorArray([shade,Color("07141edc"),edge,edge,Color("07141edc"),shade]))
	draw_line(Vector2(48,260),Vector2(524,260),Color("af946865"),1,true)


func reset_focus() -> void:
	_panorama.stop()
	_panorama.zoom(_zoom, true)
	_pressed_goal = {}
	_focus_name = "begin"
	_ledger.hide()
	_briefing.hide()


func _layout_activity() -> void:
	# У третьего похода слева от строки есть действия. Сохраняем для них
	# место над кузницей, перенося цель и звук в правую колонку.
	var full := runs.buttons[2].visible
	runs.position.y = 92 if full else 154
	_pace.position = Vector2(760, 302) if full else Vector2(542, 92)
	_buttons.guild_goal.position = _pace.position
	_mute.position = Vector2(1064, 364) if full else Vector2(1002, 98)
	for i in _shares.size():
		_shares[i].get_parent().position.y = (416 if full else 302) + i * 66


func _show_practice() -> void:
	var button: Button = _buttons.practice
	var lines := preload("res://studio/practice.gd").lines(_account,_person)
	for i in _practice_lines.size():
		_practice_lines[i].text = lines[i] if i < lines.size() else ""
	button.accessibility_name = "\n".join(lines)
	button.tooltip_text = ""
	button.visible = not lines.is_empty() and not reports.visible
	if lines.is_empty():
		return
	var count := 0
	for run in runs.buttons:
		if run.visible:
			count += 1
	var next := 416 if count == 3 else 154 + count * 70
	if not _share_text[0].text.is_empty():
		next = int(_shares[1].get_parent().position.y) + 66
	button.position.y = next
	button.tooltip_text = (button.accessibility_name + "\n" + _account.practice.effect + "\n" + _account.practice.reason).strip_edges()


func _goal_pressed() -> void:
	var address := _pressed_goal
	_pressed_goal = {}
	if _busy or not _buttons.guild_goal.is_visible_in_tree():
		return
	if address.is_empty() or address != GuildGoal.capture(_account):
		message("Условия изменились. Проверьте цель заново.",true)
		return
	_request("guild_goal")


func _practice_pressed() -> void:
	var previous := _pressed_practice
	_pressed_practice = {}
	if _busy or not _buttons.practice.is_visible_in_tree():
		return
	if previous.get("revision") != _account.get("revision") or previous.get("hero_id") != _account.get("hero_id") or previous.get("practice") != _account.get("practice"):
		message("Условия изменились. Проверьте героя и цену заново.",true)
		return
	_request("practice")


func _show_shares() -> void:
	_show_practice()
	for i in _shares.size():
		_shares[i].get_parent().visible = not reports.visible and not _share_text[i].text.is_empty()
	_show_entrances()


func _show_entrances() -> void:
	_entrances.visible = _side == 0 and not reports.visible and not _briefing.visible and not _ledger.visible
	if _entrances.visible:
		_entrances.fit_overlays(_overlay_bottom(), runs.buttons[2].visible or not _share_text[0].text.is_empty())


func _overlay_bottom() -> float:
	var bottom := _mute.get_rect().end.y if runs.buttons[2].visible else 0.0
	for button in runs.buttons:
		if button.visible:
			bottom = maxf(bottom, runs.position.y + button.get_rect().end.y)
	for line in _share_text:
		if not line.text.is_empty():
			bottom = maxf(bottom, line.get_parent().get_rect().end.y)
	if _buttons.practice.visible:
		bottom = maxf(bottom, _buttons.practice.get_rect().end.y)
	return bottom


func _show_briefing() -> void:
	if _busy or _storage_hold:
		return
	_sync_picker()
	reports.hide()
	_focus_name = "about"
	_briefing.open(_person_name, _person, _chapter, true, _account)
	# При F2 указатель неподвижен. Снимаем наведение и таймер подсказки двора.
	get_viewport().update_mouse_cursor_state()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_transition_click.reset()


func _input(event: InputEvent) -> void:
	# Обе стороны входа проверяем до того, как GUI нового экрана получит щелчок.
	var modal := focus_behavior_recursive == FOCUS_BEHAVIOR_DISABLED
	if _transition_click.consume(event, self, _ledger.visible or modal):
		get_viewport().set_input_as_handled()
		return
	if modal or not is_visible_in_tree():
		return
	if _ledger.visible:
		_panorama.release()
		_ledger.handle(event)
		return
	if _panorama.travel == Panorama.Travel.IN:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			_panorama.stop()
			set_busy(false)
			_entrances.store.grab_focus()
		get_viewport().set_input_as_handled()
		return
	if _busy or reports.visible or heroes.get_popup().visible:
		_panorama.release()
		return
	if event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_panorama.release()
	if event is InputEventMouseMotion and _panorama.drag(event):
		for sign in _entrances.buildings:
			if sign.button_pressed:
				sign.dragged = true
		get_viewport().set_input_as_handled()
		return
	if not event is InputEventKey or not event.pressed:
		return
	if _briefing.visible:
		if event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			_briefing.close()
		elif Navigation.details(event, _briefing.back, _briefing.body, _briefing.other if _briefing.route.disabled else _briefing.route):
			get_viewport().set_input_as_handled()
		return
	if _panorama.travel == Panorama.Travel.OUT:
		_panorama.stop()
	if _entrances.visible and not event.is_command_or_control_pressed() and not event.alt_pressed:
		var key: Key = event.physical_keycode if event.physical_keycode else event.keycode
		if key == KEY_0:
			_center(0.8)
			get_viewport().set_input_as_handled()
			return
		if _panorama.step(key):
			get_viewport().set_input_as_handled()
			return
	if event.keycode == KEY_F2 and not event.echo and not _about.disabled:
		get_viewport().set_input_as_handled()
		_show_briefing()
		return
	if event.keycode == KEY_ESCAPE and _side != 0 and not event.echo:
		get_viewport().set_input_as_handled()
		_switch_place()
		_entrances.gate.grab_focus()
		return
	if event.keycode == KEY_F3 and not event.echo and _entrances.visible and not _storage_hold:
		get_viewport().set_input_as_handled()
		_entrances.gate.grab_focus()
		return
	if event.keycode not in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_TAB]:
		return
	var rows := [_ledger.bar.buttons(), [_buttons.saves, _buttons.guild_goal, _mute], [heroes, _about],
		_entrances.front_row(),
		[_buttons.map, _buttons.preset_open, _buttons.journal, _buttons.receipt], [_buttons.practice]]
	for i in runs.buttons.size():
		rows[i + 2].append_array([runs._reviews[i], runs._stop[i], runs.buttons[i]])
	rows.append_array(_entrances.rows())
	rows.append([_settings, _zoom_down, _zoom_reset, _zoom_up, _place, _weather])
	Navigation.link(rows)
	_buttons.saves.focus_neighbor_top = _buttons.saves.get_path_to(_ledger.strip)
	if Navigation.move(get_viewport().gui_get_focus_owner(), event.keycode):
		get_viewport().set_input_as_handled()


func _request(op: String) -> void:
	if _busy:
		return
	if _storage_hold:
		if op not in ["begin", "bag", "saves"]:
			return
		if op == "begin":
			requested.emit("resume_storage")
			return
	_focus_name=op
	if op == "receipt" and reports.has_rows():
		reports.toggle()
		return
	reports.hide()
	if op == "bag" and _yard and not _storage_hold:
		_target_zoom = _zoom
		_panorama.approach()
		set_busy(true)
		return
	requested.emit(op)


func _switch_weather() -> void:
	_mode=(_mode+1)%WEATHER.size()
	_layout_tools()
	weather_changed.emit(_mode)


func _switch_place() -> void:
	_side=1-_side
	_layout_tools()
	_show_entrances()
	if not _storage_hold:
		_navigation_hint()
	place_changed.emit(_side)


func set_busy(busy: bool) -> void:
	if _panorama.travel in [Panorama.Travel.IN, Panorama.Travel.INSIDE]:
		busy = true
	if busy:
		_panorama.release()
	reports.set_busy(busy or _storage_hold)
	runs.set_busy(busy or _storage_hold)
	_busy = busy
	heroes.disabled = busy or _storage_hold
	_about.disabled = heroes.disabled
	_ledger.set_busy(heroes.disabled)
	for op in _buttons:
		_buttons[op].disabled = busy or (_storage_hold and op not in ["begin", "bag", "saves"])
	for control: Button in [_settings, _zoom_down,_zoom_reset,_zoom_up,_place,_weather]:
		control.disabled=busy
	_place.disabled = busy or _storage_hold


func _start_drag(event: InputEvent) -> void:
	if _busy or not _entrances.is_visible_in_tree():
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and event.global_position.x >= 540:
		if _panorama.travel == Panorama.Travel.OUT:
			_panorama.stop()
		_panorama.press(event.global_position)


func _gui_input(event: InputEvent) -> void:
	if _busy or _ledger.visible or not is_visible_in_tree():
		return
	_start_drag(event)
	if event is InputEventMagnifyGesture and event.factor > 0.0:
		_zoom_to(_target_zoom * event.factor)
	elif event is InputEventMouseButton and event.pressed and event.button_index in [
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var amount: float = event.factor if event.factor > 0.0 else 1.0
		_zoom_to(_target_zoom + (0.1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -0.1) * amount)
	else:
		return
	accept_event()


func _center(value: float) -> void:
	_panorama.stop()
	_panorama.zoom(_zoom, true)
	_zoom_to(value)


func _zoom_to(value: float) -> void:
	if not _busy and is_visible_in_tree() and is_finite(value):
		if _panorama.travel == Panorama.Travel.OUT:
			_panorama.stop()
		_target_zoom = clampf(value, 0.8, 2.0)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	if not _busy and _entrances.visible and _entrances.site.advance(_entrances.construction):
		construction_due.emit()
	if _yard_window != null and _window_zoom != _yard_window.content_scale_factor:
		_fit_canvas()
	if _panorama.advance(delta):
		requested.emit("bag")
		return
	if _busy or _target_zoom == _zoom:
		return
	_zoom = lerpf(_zoom, _target_zoom, 1.0 - exp(-18.0 * delta))
	if absf(_target_zoom - _zoom) < 0.0001:
		_zoom = _target_zoom
	_zoom_reset.text = "%d%%" % roundi(_zoom * 100.0)
	zoom_changed.emit(_zoom)
	_panorama.zoom(_zoom)


func message(text: String, failure := false) -> void:
	_info.text=text
	_info.tooltip_text=text
	_info.mouse_filter=MOUSE_FILTER_PASS
	_info.add_theme_color_override(&"font_color", Color("ffc5aa") if failure else MUTED)


static func _goal_caption(goal: Dictionary, rows: Array) -> String:
	if goal.get("selected",false) or not goal.get("title") is String or not goal.get("missing") is Dictionary:
		return ""
	var need: Dictionary = goal.missing
	if not need.has("gold") or not need.has("metal"):
		return ""
	var left := PackedStringArray()
	if need.gold:
		left.append("%d золота" % need.gold)
	if need.metal:
		left.append("%d металла" % need.metal)
	var title := "На что копим · " + str(goal.title)
	if not goal.get("distribution") is Dictionary:
		var team := rows.filter(func(row): return Runs.pursuing(row,goal))
		if team.size() == 1:
			var ids := Runs.numbers(team[0].get("slots",[]))
			if not ids.is_empty():
				title += " · " + ids
	return title + "\n" + ("Средств хватает" if left.is_empty() else "Осталось добыть · " + ", ".join(left))


static func _share_caption(goal: Dictionary, index: int, rows: Array, fallback: String) -> String:
	var group: Dictionary = goal.distribution.groups[index]
	var heading := Runs.numbers(group.slots) + " · " + str(goal.title)
	var facts: Variant = goal.get("contribution")
	if not facts is Dictionary or not facts.get("groups") is Array or index >= facts.groups.size():
		return heading + " · план\n" + fallback
	var fact: Dictionary = facts.groups[index]
	if fact.status == "unstarted":
		return heading + " · план\n" + fallback
	if fact.status not in ["running","done"]:
		return heading + "\n" + fallback
	var state := "завершено"
	if fact.status == "running":
		var live := rows.filter(func(row): return row.get("assignment_id") == fact.get("assignment_id") and row.get("slots") == group.slots)
		if live.size() != 1:
			return heading + "\nПроверьте назначение"
		state = "пауза" if live[0].get("paused",false) else "в пути"
	var detail := fallback
	if fact.status in ["running","done"] and fact.get("gold") is String and fact.get("metal") is String:
		var period := "за серию" if fact.get("series",false) else "за поход"
		detail = "Зачислено %s золота" % fact.gold
		if fact.metal != "0":
			detail += " / %s металла" % fact.metal
		detail += " · " + period
	return heading + " · " + state + "\n" + detail


static func _pace_caption(data: Dictionary) -> String:
	var lines := PackedStringArray()
	var rows: Variant = data.get("runs")
	if rows is Array and not rows.is_empty() and not data.get("storage_hold", false):
		var active := 0
		var away := 0
		var known_away := true
		for row in rows:
			if not row is Dictionary or not row.get("paused") is bool:
				active = -1
				break
			if row.paused:
				continue
			active += 1
			if not row.get("away") is bool:
				known_away = false
			elif row.away:
				away += 1
		if active >= 0:
			var counts := "Отряды в пути · сейчас %d" % active
			if known_away:
				counts += " · после закрытия %d" % away
			lines.append(counts)
	var tempo: Variant = data.get("tempo")
	if tempo is Dictionary and Runs.valid_speed(tempo.get("new_speed")) and Runs.valid_speed(tempo.get("cleared_speed")):
		lines.append("Старт · новое ×%d · пройденное ×%d" % [int(tempo.new_speed), int(tempo.cleared_speed)])
	return "\n".join(lines)


# Пока список открыт, сохраняем соответствие индекса и номера для item_selected.
func _sync_picker() -> void:
	if _picker_dirty and not heroes.get_popup().visible:
		_picker_dirty = false
		heroes.present(_account)


func refresh_live(data: Dictionary, muted: bool) -> void:
	_picker_dirty = heroes.get_popup().visible
	if not _picker_dirty:
		heroes.present(data)
	present(data, muted, false)


static func lead(chapter: Dictionary) -> String:
	if chapter.get("summary") is String and not chapter.summary.is_empty():
		return chapter.summary.replace(". Пройдите", ".\nПройдите")
	var paths: Array = chapter.get("routes", [])
	match chapter.get("stage"):
		"vaults":
			return "На воротах пока только черта порога.\nПройдите три зала первого пути."
		"pass":
			if paths.size() == 1:
				return "Дорога к воротам отмечена. Следующий путь — «%s»." % paths[0].title
		"promises":
			if paths.size() == 2:
				return "У ворот две записки. Выберите одну из двух дорог или примите спутников в отряд."
		"eyes":
			if paths.size() == 1:
				return "Одна дорога пройдена. Осталось пройти путь «%s»." % paths[0].title
		"complete":
			return "Две стрелки сошлись над воротами. Выберите дальнейший путь."
	return "Проверьте состав отряда перед отправкой. В бою герои действуют сами."


func present(data: Dictionary, muted: bool, focus_entry := true, yard_line := "") -> void:
	_mute.set_pressed_no_signal(muted)
	_guild.text = "«%s»" % data.guild
	_hero.text = "%s     ·     Уровень %s" % [data.founder,data.level]
	var person: Dictionary = data
	_hero.visible = true
	for row in data.get("heroes", []):
		if row.get("id") == data.get("hero_id"):
			person = row
			_hero.hide()
			break
	_person = person
	_account = data
	_person_name = person.get("name", data.founder)
	_chapter = data.briefing if data.get("briefing") is Dictionary else {}
	var role: Dictionary = person.role if person.get("role") is Dictionary else {}
	_badge.present(role.get("id"))
	heroes.position.x = 94 if _badge.visible else 48
	heroes.size.x = 344 - heroes.position.x
	_equipment.text = role.get("title", "")
	_membership.text = role.get("guild_role", "")
	_goal.text = _chapter.get("title", "Выберите маршрут")
	_summary.text = lead(_chapter)
	if data.get("storage_hold", false):
		_briefing.hide()
		_goal.text = "Походы остановлены"
		_summary.text = "Откройте сумку и освободите место. Продолжить можно только вручную."
	for label: Label in [_guild, _hero, _equipment, _membership, _goal, _summary]:
		label.tooltip_text=label.text
		label.mouse_filter=MOUSE_FILTER_PASS
	if not _chapter.is_empty() and not data.get("storage_hold", false):
		_summary.tooltip_text = _chapter.text
	var amounts := [person.attack,person.health]
	for i in amounts.size():
		_values[i].text=amounts[i]
		_values[i].tooltip_text=amounts[i]
		_values[i].mouse_filter=MOUSE_FILTER_PASS
	_ledger.present(data)
	runs.present(data)
	_layout_activity()
	_pace.text = _pace_caption(data)
	_pace.tooltip_text = _pace.text
	var goal: Dictionary = data.focus if data.get("focus") is Dictionary else {}
	var heading := _goal_caption(goal,data.get("runs",[]))
	if not data.get("storage_hold",false) and not heading.is_empty():
		_pace.text = heading
		_pace.tooltip_text = heading + "\n" + _pace.tooltip_text
	var address := GuildGoal.capture(data)
	var button: Button = _buttons.guild_goal
	button.visible = not address.is_empty()
	button.tooltip_text = ""
	button.accessibility_name = ""
	_pace.mouse_filter = MOUSE_FILTER_PASS
	_pace.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	if button.visible:
		var title: String = heading.get_slice("\n",0).trim_prefix("На что копим · ") if address.pinned else address.title
		var trained: bool = data.get("yard",{}).get("training") == true
		var fact := "Тренировка ✓ · " if trained else ("Есть победа · " if int(data.get("wins",0)) > 0 else "")
		var purpose := "Цель" if address.pinned else "Совет"
		_pace.text = fact + purpose + " · " + title + "\n" + GuildGoal.action(address)
		_pace.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_pace.mouse_filter = MOUSE_FILTER_IGNORE
		button.tooltip_text = (_pace.text + "\n" + _pace_caption(data)).strip_edges()
		button.accessibility_name = button.tooltip_text
	_pace.visible = not _pace.text.is_empty()
	for i in _shares.size():
		var share := _shares[i]
		var shown := share.tracked(goal, i)
		share.get_parent().visible = shown and not reports.visible
		var text := _share_text[i]
		text.text = ""
		if shown:
			var group: Dictionary = goal.distribution.groups[i]
			text.text = _share_caption(goal,i,data.get("runs",[]),share.caption)
			text.tooltip_text = text.text + "\n" + share.names + " · " + preload("res://r02/map/navigator.gd").titled(group)
		else:
			text.tooltip_text = ""
		text.accessibility_name = text.tooltip_text
	_show_practice()
	var active := int(data.room) > 0 and not data.has("runs")
	var road := "К бою · %d / 3" % data.room if active else "Выбрать путь"
	_buttons.preset_open.visible = not active and data.get("has_preset", false)
	_buttons.begin.tooltip_text = "Вернуться к текущей вылазке" if active else "Подготовить отряд, посмотреть награды и шансы до старта"
	_buttons.map.visible = active
	_buttons.map.tooltip_text = "Отряд, маршруты, добыча и шансы"
	var rows: Array = data.get("reports", [])
	var caption := reports.update_rows(rows, data.get("runs", []))
	_buttons.receipt.text = caption if reports.has_rows() else "Итог вылазки"
	_buttons.receipt.visible = data.last or reports.has_rows()
	_storage_hold = data.get("storage_hold", false) == true
	if _storage_hold and _side:
		_switch_place()
	if _storage_hold:
		_ledger.hide()
		_panorama.stop()
	elif focus_entry:
		_panorama.back()
	_entrances.present(data.forge, _panorama.view, "Продолжить" if _storage_hold else road, data.get("lands",{}))
	_show_entrances()
	set_busy(false)
	if _storage_hold:
		reports.hide()
		_buttons.preset_open.hide()
		_buttons.map.hide()
		_buttons.begin.tooltip_text = "Проверить место в сохранении и продолжить с остановленного шага."
		message("Походы остановлены. Откройте склад, освободите место через разбор в сумке и нажмите «Продолжить».", true)
		if focus_entry and is_visible_in_tree():
			_buttons.bag.grab_focus()
		return
	if _briefing.visible:
		_briefing.open(_person_name, _person, _chapter, true, _account)
		return
	if _ledger.visible:
		return
	var focus: Button = _about if _focus_name == "about" else _buttons.get(_focus_name,_buttons.begin)
	if focus_entry and is_visible_in_tree():
		if not focus.is_visible_in_tree():
			focus = _buttons.begin if _entrances.visible else _place
		focus.grab_focus()
	if focus_entry:
		_navigation_hint(yard_line)


func _navigation_hint(yard_line := "") -> void:
	var keys := "F2 · Герой и цель     " + ("Esc · Во двор" if _side else "F3 · Фокус на воротах")
	var help := keys + "\nСтрелки · выбор     Enter · открыть     Esc · назад"
	if not _side:
		help += "\nWASD или перетаскивание · обзор     0 · весь двор"
	message(help if yard_line.is_empty() else yard_line + "\n" + keys)
