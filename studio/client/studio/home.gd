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

const GOLD := Color("e6c488")
const LIGHT := Color("f7edda")
const MUTED := Color("b0c6c7")
const WEATHER := ["Погода · Авто", "Ясно", "Облачно", "Дождь", "Ночь"]
const VISTA := ["Двор", "Терраса"]
const SOUND_TOGGLE := preload("res://features/sound_toggle/sound_toggle.tscn")

var _guild: Label
var _hero: Label
var _equipment: Label
var _pace: Label
var _info: Label
var _buttons := {}
var _mute: Button
var _weather: Button
var _place: Button
var _mode := 0
var _side := 0
var _values: Array[Label] = []
var _face := SystemFont.new()
var _focus_name := "begin"
var _zoom_down: Button
var _zoom_reset: Button
var _zoom_up: Button
var _zoom := 1.0
var _target_zoom := 1.0
var _busy := true
var _storage_hold := false


func _ready() -> void:
	_face.font_names = PackedStringArray(["Georgia", "Times New Roman", "serif"])
	_label("Н А С Л Е Д И Е    Г И Л Ь Д И И", Rect2(119,59,360,32),15,GOLD)
	_guild = _label("У ворот гильдии",Rect2(64,115,464,67),47,LIGHT,true)
	_hero = _label("",Rect2(66,185,468,40),23,LIGHT)
	heroes.mount(self, Rect2(64, 181, 444, 42), "home")
	_equipment = _label("",Rect2(66,222,445,29),17,MUTED)
	var captions := ["Атака","Здоровье","Золото","Металл"]
	for i in captions.size():
		var x := 65.0+111.0*i
		_label(captions[i], Rect2(x,276,106,22),15,MUTED)
		_values.append(_label("",Rect2(x,298,106,37),26,LIGHT))
	_command("begin","Маршрут и отряд",Rect2(64,369,444,62),true)
	_command("map","Карта",Rect2(371,369,137,62))
	_buttons.map.hide()
	_command("preset_open", "Связка", Rect2(371, 369, 137, 62))
	_buttons.preset_open.hide()
	_buttons.preset_open.tooltip_text = "Сравнить сохранённые наборы и подготовить отправку"
	_command("bag","Сумка",Rect2(64,446,444,42))
	_command("gear","Снаряжение",Rect2(64,496,215,42))
	_command("progress","Развитие",Rect2(293,496,215,42))
	_command("trial","Тренировка",Rect2(64,546,215,42))
	_command("journal","Справочник",Rect2(293,546,215,42))
	_command("saves","Кампании",Rect2(64,596,215,42))
	_command("receipt","Итог вылазки",Rect2(293,596,215,42))
	_buttons.receipt.hide()
	_info = _label("Готовим кампанию…",Rect2(65,645,475,58),15,MUTED)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.max_lines_visible = 3
	_info.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_mute = SOUND_TOGGLE.instantiate()
	_mute.name = "Mute"
	add_child(_mute)
	_mute.position = Vector2(1064,24)
	_mute.toggled.connect(mute_changed.emit)
	_zoom_down = _make_button("ZoomOut","−",Rect2(748,650,44,46),false)
	_zoom_reset = _make_button("ZoomReset","100%",Rect2(794,650,78,46),false)
	_zoom_up = _make_button("ZoomIn","+",Rect2(874,650,44,46),false)
	_zoom_down.tooltip_text = "Отдалить двор"
	_zoom_reset.tooltip_text = "Вернуться к 100%"
	_zoom_up.tooltip_text = "Приблизить двор"
	_zoom_down.pressed.connect(func(): _zoom_to(_target_zoom - 0.1))
	_zoom_reset.pressed.connect(_zoom_to.bind(1.0))
	_zoom_up.pressed.connect(func(): _zoom_to(_target_zoom + 0.1))
	_place = _make_button("Place",VISTA[0],Rect2(928,650,138,46),false)
	_weather = _make_button("Weather",WEATHER[0],Rect2(1076,650,180,46),false)
	_place.add_theme_font_size_override(&"font_size",16)
	_weather.add_theme_font_size_override(&"font_size",16)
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
	_pace = _label("", Rect2(602, 27, 448, 55), 16, LIGHT)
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
	add_child(reports)
	reports.dismissed.connect(_buttons.receipt.grab_focus)
	_buttons.receipt.add_theme_font_size_override("font_size", 16)
	set_busy(true)


func _label(text: String, area: Rect2, points: int, color: Color, book := false) -> Label:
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
	if book:
		node.add_theme_font_override(&"font",_face)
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
	button.add_theme_font_size_override(&"font_size",23 if primary else 18)
	var base := Color("e3b978") if primary else Color("0d1d25eb")
	var edge := Color("f6d395") if primary else Color("516267")
	for state: String in ["normal","hover","pressed","disabled"]:
		var bg := base
		var border := edge
		match state:
			"hover":
				bg = Color("f0ca8d") if primary else Color("25333aed")
				border = GOLD
			"pressed":
				bg = base.darkened(0.13)
				border = GOLD
			"disabled":
				bg = base.darkened(0.21)
		button.add_theme_stylebox_override(state,_style(bg,border,inset))
	var focus := _style(Color.TRANSPARENT,LIGHT)
	focus.set_expand_margin_all(3.0)
	button.add_theme_stylebox_override(&"focus",focus)
	for state: String in ["font_color","font_focus_color","font_hover_color","font_pressed_color"]:
		button.add_theme_color_override(state, Color("241b11") if primary else LIGHT)
	return button


func _cycle_mark(button: Button) -> void:
	var center := Vector2(button.size.x - 20, button.size.y * 0.5)
	for side: int in [-1, 1]:
		var angle := 0.0 if side == 1 else PI
		button.draw_arc(center, 7.0, angle - 2.45, angle - 0.12, 14, GOLD, 1.5, true)
		var tip := center + Vector2(7,-0.5) * side
		button.draw_polyline(PackedVector2Array([tip + Vector2(-4,-2) * side, tip,
				tip + Vector2(2,-4) * side]), GOLD, 1.5, true)


func _command(op: String, caption: String, area: Rect2, primary := false) -> void:
	var button := _make_button(op.capitalize(),caption,area,primary,not primary)
	_buttons[op]=button
	button.pressed.connect(_request.bind(op))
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
		"begin":
			center.x=b.size.x-32
			line=PackedVector2Array([Vector2(-6,-8),Vector2(3,0),Vector2(-6,8)])
			color=Color("4c331c")
		"bag":
			line=PackedVector2Array([Vector2(-9,-5),Vector2(-7,10),Vector2(7,10),Vector2(9,-5),Vector2(-9,-5)])
			b.draw_arc(center+Vector2(0,-5),5,PI,TAU,16,color,1.5,true)
		"gear":
			line=PackedVector2Array([Vector2(0,-11),Vector2(10,-7),Vector2(8,3),Vector2(0,12),Vector2(-8,3),Vector2(-10,-7),Vector2(0,-11),Vector2(0,7)])
		"journal":
			line=PackedVector2Array([Vector2(-11,-9),Vector2(0,-6),Vector2(11,-9),Vector2(11,7),Vector2(0,10),Vector2(-11,7),Vector2(-11,-9)])
			b.draw_line(center+Vector2(0,-6),center+Vector2(0,10),color,1.5,true)
		"progress":
			line=PackedVector2Array([Vector2(-11,3),Vector2(0,-9),Vector2(11,3)])
			b.draw_line(center+Vector2(0,-9),center+Vector2(0,10),color,1.5,true)
			b.draw_circle(center+Vector2(0,9),2.5,color)
		"saves":
			line=PackedVector2Array([Vector2(-9,-7),Vector2(-9,9),Vector2(9,9),Vector2(9,-7),Vector2(-9,-7)])
			b.draw_line(center+Vector2(-6,-11),center+Vector2(6,-11),color,1.5,true)
			b.draw_line(center+Vector2(-4,-2),center+Vector2(4,-2),color,1.5,true)
		"receipt":
			b.draw_circle(center,9,color,false,1.6,true)
			line=PackedVector2Array([Vector2(0,-6),Vector2(0,0),Vector2(5,2)])
		"trial":
			b.draw_circle(center,10,color,false,1.5,true)
			b.draw_circle(center,5,color,false,1.3,true)
			b.draw_circle(center,1.8,color)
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
	var center := Vector2(85,75)
	for radius in [14.0,18.0]:
		draw_arc(center,radius,0,TAU,48,Color("b49762"),1.1,true)
	for i in 4:
		var axis := Vector2.UP.rotated(i*PI*0.5)
		var side := axis.orthogonal()
		var tip := center + axis*(27.0 if i%2==0 else 21.0)
		draw_colored_polygon(PackedVector2Array([center,tip,center+side*5.0]),GOLD)
		draw_colored_polygon(PackedVector2Array([center,tip,center-side*5.0]),Color("906332"))
	for y in [264,349]:
		draw_line(Vector2(65,y),Vector2(508,y),Color("af946865"),1,true)
	for j in 3:
		var x:=169.0+111.0*j
		draw_line(Vector2(x,281),Vector2(x,330),Color("adc8c12d"),1,true)


func _request(op: String) -> void:
	if _storage_hold:
		if _busy or op not in ["begin", "bag", "saves"]:
			return
		if op == "begin":
			requested.emit("resume_storage")
			return
	_focus_name=op
	if op == "receipt" and reports.has_rows():
		reports.toggle()
		return
	reports.hide()
	requested.emit(op)


func _switch_weather() -> void:
	_mode=(_mode+1)%WEATHER.size()
	_weather.text=WEATHER[_mode]
	weather_changed.emit(_mode)


func _switch_place() -> void:
	_side=1-_side
	_place.text=VISTA[_side]
	place_changed.emit(_side)


func set_busy(busy: bool) -> void:
	reports.set_busy(busy or _storage_hold)
	runs.set_busy(busy or _storage_hold)
	_busy = busy
	heroes.disabled = busy or _storage_hold
	for op in _buttons:
		_buttons[op].disabled = busy or (_storage_hold and op not in ["begin", "bag", "saves"])
	for control: Button in [_zoom_down,_zoom_reset,_zoom_up,_place,_weather]:
		control.disabled=busy


func _gui_input(event: InputEvent) -> void:
	if _busy or not is_visible_in_tree():
		return
	if event is InputEventMagnifyGesture and event.factor > 0.0:
		_zoom_to(_target_zoom * event.factor)
	elif event is InputEventMouseButton and event.pressed and event.button_index in [
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var amount: float = event.factor if event.factor > 0.0 else 1.0
		_zoom_to(_target_zoom + (0.1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -0.1) * amount)
	else:
		return
	accept_event()


func _zoom_to(value: float) -> void:
	if not _busy and is_visible_in_tree() and is_finite(value):
		_target_zoom = clampf(value, 0.8, 2.0)


func _process(delta: float) -> void:
	if _busy or not is_visible_in_tree() or _target_zoom == _zoom:
		return
	_zoom = lerpf(_zoom, _target_zoom, 1.0 - exp(-18.0 * delta))
	if absf(_target_zoom - _zoom) < 0.0001:
		_zoom = _target_zoom
	_zoom_reset.text = "%d%%" % roundi(_zoom * 100.0)
	zoom_changed.emit(_zoom)


func message(text: String, failure := false) -> void:
	_info.text=text
	_info.tooltip_text=text
	_info.mouse_filter=MOUSE_FILTER_PASS
	_info.add_theme_color_override(&"font_color", Color("ffc5aa") if failure else MUTED)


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
	if tempo is Dictionary and tempo.get("new_speed") in [1, 2, 4] and tempo.get("cleared_speed") in [1, 2, 4]:
		lines.append("Старт · новое ×%d · пройденное ×%d" % [tempo.new_speed, tempo.cleared_speed])
	return "\n".join(lines)


func refresh_live(data: Dictionary, muted: bool) -> void:
	if not heroes.get_popup().visible:
		heroes.present(data)
	present(data, muted, false)


func present(data: Dictionary, muted: bool, focus_entry := true) -> void:
	_mute.set_pressed_no_signal(muted)
	_guild.text = "«%s»" % data.guild
	_hero.text = "%s     ·     Уровень %s" % [data.founder,data.level]
	_hero.visible = heroes.current.is_empty()
	var person: Dictionary = data if _hero.visible else heroes.current
	_equipment.text = data.weapon
	if not _hero.visible:
		if not person.busy_reason.is_empty():
			_equipment.text = person.busy_reason
		elif person.id != data.heroes[0].id:
			_equipment.text = "Свободен  ·  выбор для сравнения и развития"
	for label: Label in [_guild,_hero,_equipment]:
		label.tooltip_text=label.text
		label.mouse_filter=MOUSE_FILTER_PASS
	var amounts := [person.attack,person.health,data.gold,data.metal]
	for i in amounts.size():
		_values[i].text=amounts[i]
		_values[i].tooltip_text=amounts[i]
		_values[i].mouse_filter=MOUSE_FILTER_PASS
	runs.present(data)
	_pace.text = _pace_caption(data)
	_pace.visible = not _pace.text.is_empty()
	var goal: Dictionary = data.focus if data.get("focus") is Dictionary else {}
	for i in _shares.size():
		var share := _shares[i]
		var shown := share.tracked(goal, i)
		share.get_parent().visible = shown
		var text := _share_text[i]
		text.text = ""
		if shown:
			var group: Dictionary = goal.distribution.groups[i]
			text.text = share.caption + "\n" + share.names + " · " + str(group.get("title", ""))
		text.tooltip_text = text.text
	var active := int(data.room) > 0 and not data.has("runs")
	_buttons.begin.text="Продолжить  ·  %d / 3" % data.room if active else "Маршрут и отряд"
	_buttons.preset_open.visible = not active and data.get("has_preset", false)
	_buttons.begin.size.x = 293 if active or _buttons.preset_open.visible else 444
	_buttons.begin.tooltip_text = "Вернуться к текущей вылазке" if active else "Подготовить отряд, посмотреть награды и шансы до старта"
	_buttons.map.visible = active
	_buttons.map.tooltip_text = "Отряд, маршруты, добыча и шансы"
	var rows: Array = data.get("reports", [])
	var caption := reports.update_rows(rows, data.get("runs", []))
	_buttons.receipt.text = caption if reports.has_rows() else "Итог вылазки"
	_buttons.receipt.visible = data.last or reports.has_rows()
	_buttons.saves.size.x = 215 if _buttons.receipt.visible else 444
	_buttons.gear.tooltip_text="Сравнить вещи и открыть кузницу" if data.forge else "Кузница откроется после первой победы"
	_storage_hold = data.get("storage_hold", false) == true
	set_busy(false)
	if _storage_hold:
		reports.hide()
		_buttons.preset_open.hide()
		_buttons.map.hide()
		_buttons.begin.size.x = 444
		_buttons.begin.text = "Продолжить походы"
		_buttons.begin.tooltip_text = "Проверить место в сохранении и продолжить с остановленного шага."
		message("Походы остановлены. Освободите место в сохранении через разбор в сумке. Затем нажмите «Продолжить походы».", true)
		if focus_entry and is_visible_in_tree():
			_buttons.bag.grab_focus()
		return
	var focus: Button = _buttons.get(_focus_name,_buttons.begin)
	if focus_entry and is_visible_in_tree():
		(focus if focus.visible else _buttons.begin).grab_focus()
	if focus_entry:
		message("")
