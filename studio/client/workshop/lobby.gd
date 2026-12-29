extends Control
signal close_requested()
signal action_requested(action: Dictionary)

const ACTORS := {"a": preload("res://actors/a/actor.tscn"), "b": preload("res://actors/b/actor.tscn")}
const Place := preload("res://places/b/location.tscn")
const WARM := Color("fbefd7")
const GOLD := Color("f0c687")
const MOSS := Color("a4ddc9")
const ASH := Color("bed0d0")

var buttons := {}
var _place
var _portraits := []
var _note: Label
var _title_font := SystemFont.new()
var _time := 0.0
var _return_to := "invite"


func _ready() -> void:
	_title_font.font_names = PackedStringArray(["Georgia", "Cambria", "Times New Roman"])
	_place = Place.instantiate()
	add_child(_place)
	_place.set_environment(0.0, 0.68, 0.0, 0.34)
	var shade := ColorRect.new()
	shade.color = Color("07131b93")
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = MOUSE_FILTER_IGNORE


func _label(words: String, x: int, y: int, w: int, h: int, pt: int, tint: Color, title := false) -> Label:
	var l := Label.new()
	add_child(l)
	l.text = words
	l.position = Vector2(x, y)
	l.size = Vector2(w, h)
	l.add_theme_color_override("font_color", tint)
	if title: l.add_theme_font_override("font", _title_font)
	l.add_theme_font_size_override("font_size", pt)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.tooltip_text = words
	return l


func _skin(fill: Color, edge: Color) -> StyleBoxFlat:
	var plate := StyleBoxFlat.new()
	plate.bg_color = fill
	plate.border_color = edge
	plate.set_border_width_all(1)
	plate.set_corner_radius_all(7)
	return plate


func _panel(rect: Rect2, fill: Color, edge: Color) -> void:
	var plate := Panel.new()
	add_child(plate)
	plate.position = rect.position
	plate.size = rect.size
	plate.mouse_filter = MOUSE_FILTER_IGNORE
	plate.add_theme_stylebox_override("panel", _skin(fill,edge))


func _button(code: String, words: String, box: Rect2, request: Dictionary, primary := false) -> Button:
	var b := Button.new()
	add_child(b)
	b.text = words
	b.position = box.position
	b.size = box.size
	b.focus_mode = FOCUS_ALL
	b.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size",19)
	for state in ["normal","hover","pressed","disabled","focus"]:
		var fg := Color("1b2326") if primary else WARM
		var fill := Color("e6bb7c") if primary else Color("203640")
		var edge := Color("eac58b") if primary else Color("6c8587")
		if state == "hover": fill = fill.lightened(0.13)
		if state == "pressed": fill = fill.darkened(0.12)
		if state == "disabled":
			fg = Color("85969b")
			edge = Color("41575f")
			fill = Color("152730")
		var skin := _skin(fill,edge)
		if state == "focus":
			skin = _skin(Color.TRANSPARENT, Color("fff3c9"))
			skin.set_border_width_all(2)
			skin.set_expand_margin_all(4.0)
		b.add_theme_stylebox_override(state,skin)
		b.add_theme_color_override(("font_color" if state == "normal" else "font_" + state + "_color"),fg)
	buttons[code] = b
	b.pressed.connect(_choose.bind(code, request))
	return b


func _choose(code: String, action: Dictionary) -> void:
	_return_to = code
	if action.is_empty(): close_requested.emit()
	else: action_requested.emit(action)


func _hero(data: Dictionary, x: int, index: int) -> void:
	var edge := Color("987d55") if index == 0 else Color("50847c")
	_panel(Rect2(x,175,515,305), Color("10222aef"), edge)
	var tone := GOLD if index == 0 else MOSS
	var where := "Вне строя"
	if data.slot != null:
		var place := int(data.slot)
		where = "Передний ряд  ·  %d" % (place+1) if place<2 else "Задний ряд  ·  %d" % (place-1)
	_label(where.to_upper(),x+30,196,460,27,15,tone)
	_panel(Rect2(x+26,237,174,164),Color("0a1720a8"),Color("354d54"))
	var actor = ACTORS[data.role].instantiate()
	actor.position = Vector2(x + (91 if data.role == "a" else 108),373)
	actor.scale = Vector2.ONE * 1.67
	add_child(actor)
	if actor.has_method("set_shapes"):
		actor.set_blade(data.appearance.wide)
		actor.set_gear(data.appearance.chest,data.appearance.gloves,data.appearance.boots)
		actor.set_shapes(data.appearance.shapes)
	_portraits.append(actor)
	actor.pose("idle",0.0,Vector2.RIGHT)
	_label(data.name,x+221,237,265,42,27,WARM,true)
	_label("Уровень %s" % data.level,x+221,282,265,29,18,ASH)
	_label("Опыт  %s" % data.xp,x+221,315,265,29,17,ASH)
	_label("Надето  %d / 4" % data.gear.size(),x+221,362,265,30,17,tone)
	_label("   ·   ".join(data.gear),x+28,415,456,37,17,WARM)


func show_roster(data: Dictionary, previous: String) -> void:
	for n in get_children().slice(2):
		n.hide()
		n.queue_free()
	_portraits.clear()
	buttons.clear()
	_panel(Rect2(66,56,1148,608), Color("0d1b25da"),Color("84908a"))
	_label("ПОДГОТОВКА   /   ОТРЯД",108,79,488,31,15,GOLD)
	_label(data.guild,106,108,592,53,39,WARM,true)
	_label("Золото  %s" % data.gold,718,90,230,44,20,GOLD)
	_button("back","Назад",Rect2(970,86,199,50),{})
	_hero(data.roster[0],107,0)
	if data.roster.size()==2:
		_hero(data.roster[1],654,1)
	else:
		_panel(Rect2(654,175,515,305), Color("0f202adb"),Color("4b686c"))
		_label("ВТОРОЙ УЧАСТНИК",690,200,348,34,15,MOSS)
		_label("Свободное место",689,250,452,46,30,WARM,true)
		_label("После приглашения выберите место в строю.",690,301,454,44,17,ASH)
		_button("invite","Пригласить",Rect2(690,381,238,55),{"invite":true}).disabled = not data.invite
	_note = _label(data.note,112,495,1046,44,19,ASH)
	_button("lineup","Расстановка",Rect2(108,561,232,60),{"open":"lineup"}).disabled = data.locked
	_button("exchange","Снаряжение",Rect2(358,561,232,60),{"open":"exchange"})
	_button("reopen","Открыть заново",Rect2(608,561,241,60),{"reopen":true})
	_button("battle","Продолжить" if data.locked else "Начать бой",Rect2(868,561,300,60),{"open":"battle"},true)
	var focus := previous if buttons.has(previous) else _return_to
	if not buttons.has(focus) or buttons[focus].disabled:
		focus = "battle" if data.locked else "lineup"
	buttons[focus].grab_focus()


func show_error(text: String) -> void:
	_note.text = text


func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close_requested.emit()


func _process(delta: float) -> void:
	_time += delta
	_place.set_environment(_time,0.68,0.0,0.34)
	for i in _portraits.size():
		_portraits[i].pose("idle", fposmod(_time*0.52+i*0.29,1.0), Vector2.RIGHT)
