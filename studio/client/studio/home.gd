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
var _zoom := 1.0
var _target_zoom := 1.0
var _yard_window: Window
var _previous_canvas := Vector2i.ZERO
var _window_zoom := 0.0
var _previous_aspect: Window.ContentScaleAspect
var _fitting := false
var _busy := true
var _storage_hold := false


const Art := preload("res://studio/desktop/ornaments.gd")
const YardLight := preload("res://studio/desktop/yard_light.gd")
var _tool_lights: Array[YardLight] = []
const UI := preload("res://studio/design/ui.gd")
var _sheet := ColorRect.new()
var _card := Control.new()
var _activity := Control.new()
var _menu := Button.new()
var _stocks := Button.new()
var _lands := Button.new()
var _close: Button
var _details: Button
var _title: Label
var _count: Label
var _zoom_pivot := Vector2.INF


func _ready() -> void:
	add_child(_entrances)
	_entrances.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_buttons.merge(_entrances.actions)
	_entrances.entered.connect(_request.bind(true))
	_panorama.changed.connect(_entrances.frame_yard)
	_yard = get_node_or_null("../Outdoors") as Outdoors
	if _yard:
		_panorama.changed.connect(_yard.frame_yard)
		_yard.frame_yard(_panorama.view)
	for sign in _entrances.buildings:
		sign.mouse_force_pass_scroll_events = false
		sign.gui_input.connect(_camera_input.bind(sign))
	visibility_changed.connect(_release_camera)
	visibility_changed.connect(_entrances.cancel_press)
	_mount_tools()
	add_child(_sheet)
	_sheet.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_sheet.color = Color("06141cd9")
	_sheet.mouse_force_pass_scroll_events = false
	_sheet.hide()
	_sheet.visibility_changed.connect(_show_entrances)
	_mount_sheet()
	_info = _label("", Rect2(), 16, LIGHT, self)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.max_lines_visible = 3
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info.hide()
	_ledger.mount(self, _sheet, _stocks, _lands)
	_values.append_array([_ledger.amounts.gold, _ledger.amounts.metal])
	_ledger.visibility_changed.connect(_show_entrances)
	add_child(reports)
	reports.visibility_changed.connect(_show_shares)
	add_child(_briefing)
	_briefing.visibility_changed.connect(_show_entrances)
	_briefing.dismissed.connect(_return_from_details)
	_briefing.route_requested.connect(chapter_requested.emit)
	_briefing.lesson_requested.connect(lesson_requested.emit)
	reports.dismissed.connect(_buttons.receipt.grab_focus)
	_buttons.receipt.add_theme_font_size_override("font_size", 16)
	set_busy(true)
	visibility_changed.connect(_canvas_visibility)
	tree_exiting.connect(_restore_canvas)
	_canvas_visibility()


func _mount_tools() -> void:
	var saves := Button.new()
	_buttons.saves = saves
	saves.tooltip_text = "Кампании"
	saves.accessibility_name = saves.tooltip_text
	saves.pressed.connect(_request.bind("saves"))
	for button: Button in [saves, _about]:
		_tool_lights.append(YardLight.new(button))
		add_child(button)
		button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		for state: String in UI.STATES:
			button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		button.add_theme_stylebox_override("focus", UI.ring())
	saves.draw.connect(Art.crest.bind(saves))
	_about.draw.connect(Art.underline.bind(_about))
	_about.tooltip_text = "Герой и цель · F2"
	_about.accessibility_name = _about.tooltip_text
	_about.pressed.connect(_show_briefing)
	_title = _label("G U I L D   L E G A C Y", Rect2(), 10, UI.FOCUS, self)
	_title.add_theme_font_override("font", UI.face("key"))
	_guild = _label("", Rect2(), 28, UI.TITLE, self)
	_guild.add_theme_font_override("font", UI.face("title"))
	for label in [_title, _guild]:
		label.add_theme_constant_override("shadow_outline_size", 5)
		label.add_theme_constant_override("shadow_offset_y", 2)
		label.add_theme_color_override("font_shadow_color", Color("030909b0"))
	_settings = Button.new()
	_settings.name = "Settings"
	_place = Button.new()
	_weather = Button.new()
	for button in [_lands, _stocks, _menu, _settings, _place, _weather]:
		_tool_lights.append(YardLight.new(button))
		add_child(button)
	Art.tool(_lands, "Карта мира · Земли", "lands")
	_lands.pressed.connect(_request.bind("world_lands"))
	Art.tool(_stocks, "Запасы и люди", "stocks")
	Art.tool(_menu, "Дела гильдии", "menu")
	Art.tool(_settings, "Настройки", "settings")
	Art.tool(_place, VISTA[0], "place")
	Art.tool(_weather, WEATHER[0], "weather")
	_stocks.pressed.connect(_ledger.open_overview)
	_menu.pressed.connect(_open_sheet)
	_count = _label("", Rect2(), 14, UI.ON_GOLD, self)
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_count.add_theme_stylebox_override("normal", UI.box(GOLD, UI.ON_GOLD))
	_count.hide()
	_place.pressed.connect(_switch_place)
	_weather.pressed.connect(_switch_weather)


func _mount_sheet() -> void:
	_sheet.add_child(_card)
	_sheet.add_child(_activity)
	var backing := Panel.new()
	_card.add_child(backing)
	backing.mouse_filter = MOUSE_FILTER_IGNORE
	backing.position = Vector2(26, 82)
	backing.size = Vector2(520, 500)
	backing.add_theme_stylebox_override("panel", UI.box(Color("0b1c20fa"), UI.BRONZE))
	_label("Дела гильдии", Rect2(48,98,276,42), 26, UI.TITLE).add_theme_font_override("font", UI.face("title"))
	_close = _make_button("Close", "Закрыть · Esc", Rect2(356,98,168,40), false)
	_close.pressed.connect(_close_sheet)
	_card.add_child(_badge)
	_badge.position = Vector2(48, 150)
	_badge.size = Vector2(36, 36)
	_hero = _label("", Rect2(48, 146, 296, 44), 20, LIGHT)
	heroes.mount(_card, Rect2(94, 146, 250, 44), "home")
	heroes.get_popup().popup_hide.connect(_sync_picker, CONNECT_DEFERRED)
	heroes.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_details = _make_button("Details","Герой и цель · F2",Rect2(356,146,168,44),false)
	_details.pressed.connect(_show_briefing)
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
	_command("map", "Карта", Rect2(48, 456, 136, 48))
	_buttons.map.hide()
	_command("preset_open", "Связка", Rect2(48, 456, 136, 48))
	_buttons.preset_open.hide()
	_buttons.preset_open.tooltip_text = "Сравнить сохранённые наборы и подготовить отправку"
	_command("journal", "Справочник", Rect2(196, 456, 144, 48), false)
	_command("receipt", "Итоги", Rect2(352, 456, 172, 48), false)
	_buttons.receipt.hide()
	_mute = SOUND_TOGGLE.instantiate()
	_mute.name = "Mute"
	_card.add_child(_mute)
	_mute.position = Vector2(48,518)
	_mute.toggled.connect(mute_changed.emit)
	runs.mount(_activity, false)
	var goal := _make_button("GuildGoal","",Rect2(48,382,476,62),false)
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
		_activity.add_child(line)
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
	var practice := _make_button("Practice","",Rect2(760,92,496,66),false, false, _activity)
	_buttons.practice = practice
	practice.hide()
	for i in 3:
		var line := _label("",Rect2(12,2+i*20,472,21),15,MUTED if i == 1 else LIGHT)
		line.reparent(practice,false)
		_practice_lines.append(line)
	practice.button_down.connect(func(): _pressed_practice = _account)
	practice.pressed.connect(_practice_pressed)


func _release_camera() -> void:
	_entrances.dragging = false
	_panorama.release()


func _open_sheet() -> void:
	_release_camera()
	_sheet.show()
	(heroes if heroes.visible and not heroes.disabled else _close).grab_focus()


func _close_sheet() -> void:
	_sheet.hide()
	_menu.grab_focus()


func _return_from_details() -> void:
	(_details if _sheet.visible else _about).grab_focus()


func shortcut_available() -> bool:
	return is_visible_in_tree() and not _busy and not _storage_hold and _side == 0 \
		and _panorama.travel == Panorama.Travel.IDLE and not _sheet.visible and not _ledger.visible \
		and not reports.visible and not heroes.get_popup().visible and not _briefing.visible \
		and focus_behavior_recursive != FOCUS_BEHAVIOR_DISABLED


func _canvas_visibility() -> void:
	if not is_visible_in_tree():
		_ledger.hide()
		_restore_canvas()
	elif _yard_window == null:
		_yard_window = get_window()
		_previous_canvas = _yard_window.content_scale_size
		_previous_aspect = _yard_window.content_scale_aspect
		_yard_window.size_changed.connect(_fit_canvas)
		_fit_canvas()


func _restore_canvas() -> void:
	if _yard_window == null:
		return
	var window := _yard_window
	_yard_window = null
	window.size_changed.disconnect(_fit_canvas)
	window.content_scale_aspect = _previous_aspect
	if window.content_scale_size != _previous_canvas:
		window.content_scale_size = _previous_canvas


func _fit_canvas() -> void:
	if _fitting or not _yard_window: return
	_fitting = true
	# Раскрываем двор до краёв окна. При 125 % сохраняем как минимум
	# 1280 × 720 единиц разметки, а осмотр кадрируем без растягивания.
	_window_zoom = _yard_window.content_scale_factor
	var aspect := Window.CONTENT_SCALE_ASPECT_EXPAND if _side == 0 else _previous_aspect
	if _yard_window.content_scale_aspect != aspect:
		_yard_window.content_scale_aspect = aspect
	var canvas := _previous_canvas.max(Vector2i((Panorama.FRAME * _window_zoom).round()))
	if _yard_window.content_scale_size != canvas:
		_yard_window.content_scale_size = canvas
	var frame := get_viewport().get_visible_rect().size
	_panorama.set_frame(frame)
	_entrances.layout()
	_ledger.layout(_entrances.interface_scale())
	_layout_tools()
	_layout_sheet()
	_fitting = false


func _layout_tools() -> void:
	var factor := _entrances.interface_scale()
	var unit := minf(1.45, factor)
	var side := ceilf(40 * factor)
	var pad := 27.0
	var gap := roundf(12 * unit)
	var frame := _panorama.frame
	var x := frame.x - pad
	for button: Button in [_settings, _menu, _stocks, _lands]:
		x -= side
		button.position = Vector2(x, 31)
		button.size = Vector2.ONE * side
		x -= gap
	_count.add_theme_font_size_override("font_size", roundi(13 * factor))
	_count.size = Vector2(32, 21) * unit
	_count.position = (_menu.get_rect().end - _count.size / 2).round()
	_buttons.saves.position = Vector2(pad, pad)
	_buttons.saves.size = Vector2(54, 64) * unit
	_about.position = Vector2(pad, pad) + Vector2(64, 0) * unit
	_about.size = Vector2(370, 64) * unit
	_title.position = _about.position + Vector2(4, 3) * unit
	_title.size = Vector2(300, 18) * unit
	_title.add_theme_font_size_override("font_size", roundi(10 * unit))
	_guild.position = _about.position + Vector2(3, 19) * unit
	_guild.size = Vector2(363, 42) * unit
	_guild.add_theme_font_size_override("font_size", roundi(28 * unit))
	var name_width := _guild.get_theme_font("font").get_string_size(_guild.text, HORIZONTAL_ALIGNMENT_LEFT,
			-1, _guild.get_theme_font_size("font_size")).x
	_about.size.x = clampf(name_width + 12, 144 * unit, 370 * unit)
	_guild.size.x = _about.size.x - 4 * unit
	_title.size.x = _guild.size.x
	x = frame.x - pad
	for button: Button in [_weather, _place]:
		x -= side
		button.position = Vector2(x, frame.y - pad - side)
		button.size = Vector2.ONE * side
		x -= gap
	_place.tooltip_text = VISTA[_side]
	_weather.tooltip_text = WEATHER[_mode] + " · Сменить погоду"
	_place.accessibility_name = _place.tooltip_text
	_weather.accessibility_name = _weather.tooltip_text
	_info.add_theme_font_size_override("font_size", roundi(16 * unit))
	_info.size = Vector2(minf(x - 34, 660 * unit), 66 * unit)
	_info.position = Vector2(24, frame.y - 12 - _info.size.y)
	var areas: Array[Rect2] = [_buttons.saves.get_rect().merge(_about.get_rect()).grow(8),
			Rect2(_lands.position - Vector2(8,8), Vector2(frame.x - _lands.position.x, side + 34)),
			_place.get_rect().merge(_weather.get_rect()).grow(6)]
	if _info.visible: areas.append(_info.get_rect().grow(4))
	_entrances.reserve(frame, areas)
	queue_redraw()


func _draw() -> void:
	Art.shade(self)


func _label(text: String, area: Rect2, points: int, color: Color, parent: Control = _card) -> Label:
	var node := Label.new()
	parent.add_child(node)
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


func _make_button(id: String, caption: String, area: Rect2, primary: bool, icon := false, parent: Control = _card) -> Button:
	var button := Button.new()
	button.name = id
	parent.add_child(button)
	button.text=caption
	button.position=area.position
	button.size=area.size
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	var inset := 49 if icon else 0
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT if icon else HORIZONTAL_ALIGNMENT_CENTER
	button.clip_text = true
	if icon:
		button.add_theme_stylebox_override("normal", _style(Color.TRANSPARENT, Color.TRANSPARENT, inset))
	GuildUI.button(button, "primary" if primary else "secondary")
	return button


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
				b.draw_texture_rect(icon, Rect2(10, 8, 32, 32), false)
		"map":
			line=PackedVector2Array([Vector2(-11,-7),Vector2(-4,-10),Vector2(4,-7),Vector2(11,-10),Vector2(11,7),Vector2(4,10),Vector2(-4,7),Vector2(-11,10),Vector2(-11,-7)])
			for x in [-4,4]:
				b.draw_line(center+Vector2(x,-7),center+Vector2(x,7),color,1.3,true)
	if line.size()>1:
		for i in line.size():
			line[i]+=center
		b.draw_polyline(line,color,1.7,true)


func reset_focus() -> void:
	_panorama.stop()
	_panorama.zoom(_zoom, true)
	_pressed_goal = {}
	_focus_name = "begin"
	_sheet.hide()
	_ledger.hide()
	_briefing.hide()


func _layout_activity() -> void:
	var count := 0
	for run in runs.buttons:
		if run.visible: count += 1
	_count.text = str(count)
	_count.visible = count > 0
	_menu.accessibility_description = "Герои и отряды"
	if count > 0:
		_menu.accessibility_description += "\n" + _pace_caption(_account)
	if _buttons.receipt.visible:
		_menu.accessibility_description += "\n" + _buttons.receipt.text
		if count == 0:
			_count.text = "!"
			_count.show()
	_layout_sheet()


func _layout_sheet() -> void:
	# Пока нет отрядов, остаётся одна карточка. В высоком окне список
	# располагается под ней, в широком — справа, вместе с итогами.
	var frame := _panorama.frame
	var top := 108.0
	var bottom := frame.y - 112
	var width := 0.0
	var height := 0.0
	runs.position = Vector2.ZERO
	for i in runs.buttons.size():
		if not runs.buttons[i].visible: continue
		height += 70
		width = maxf(width, 496)
		for control: Button in [runs._reviews[i], runs._stop[i]]:
			if control.visible: width = maxf(width, 496 - control.position.x)
	for share in _shares:
		var line := share.get_parent() as Panel
		if not line.visible: continue
		line.position = Vector2(0, height)
		height += 66
		width = maxf(width, 496)
	if _buttons.practice.visible:
		_buttons.practice.position = Vector2(0, height)
		height += 72
		width = maxf(width, 496)
	if reports.visible:
		width = maxf(width, 496)
		height += 304
	var factor := _entrances.interface_scale()
	var stacked := frame.y > 940 and width > 0
	var extent := Vector2(520, 500)
	if stacked:
		extent.y += height + 18
		extent.x = maxf(extent.x, width)
	elif width > 0:
		extent.x += width + 20
		extent.y = maxf(extent.y, height)
	var unit := minf(factor, minf((frame.x - 40) / extent.x, (bottom - top) / extent.y))
	var left := (frame.x - extent.x * unit) / 2
	var origin := Vector2((frame.x - 520 * unit) / 2 if stacked else left, top)
	_card.scale = Vector2.ONE * unit
	_card.position = (origin - Vector2(26,82) * unit).round()
	_activity.scale = _card.scale
	_activity.position = Vector2((frame.x + (width - 992) * unit) / 2, top + 518 * unit).round() if stacked \
			else Vector2(left + (540 + width - 496) * unit, top).round()
	reports.scale = _card.scale
	reports.position = _activity.position + Vector2(0, maxf(0, height - 304) * unit)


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
	if reports.visible and reports.has_rows():
		_sheet.show()
	_show_practice()
	for i in _shares.size():
		_shares[i].get_parent().visible = not reports.visible and not _share_text[i].text.is_empty()
	_layout_sheet()
	_show_entrances()


func _can_look() -> bool:
	return not reports.visible and not _briefing.visible \
			and not _ledger.visible and not _sheet.visible


func _show_entrances() -> void:
	_entrances.visible = _side == 0 and _can_look()
	if not _entrances.visible:
		_release_camera()
		_entrances.cancel_press()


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
		_release_camera()
		_entrances.cancel_press()


func _input(event: InputEvent) -> void:
	# Обе стороны входа проверяем до того, как GUI нового экрана получит щелчок.
	var modal := focus_behavior_recursive == FOCUS_BEHAVIOR_DISABLED
	if _transition_click.consume(event, self, _ledger.visible or modal or reports.visible or _briefing.visible, _sheet.visible):
		get_viewport().set_input_as_handled()
		return
	if modal or not is_visible_in_tree():
		return
	if _ledger.visible:
		_release_camera()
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
		_release_camera()
		return
	if _can_look():
		if event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_release_camera()
		if event is InputEventMouseMotion and _panorama.drag(event):
			_entrances.dragging = true
			_entrances.cancel_press()
			get_viewport().gui_release_focus()
			get_viewport().set_input_as_handled()
			return
		if event is InputEventKey and _panorama.key(event, get_viewport().gui_get_focus_owner() == null):
			_entrances.cancel_press()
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
	if _can_look() and not event.is_command_or_control_pressed() and not event.alt_pressed:
		var key: Key = event.physical_keycode if event.physical_keycode else event.keycode
		match key:
			KEY_0, KEY_KP_0: _center(0.8)
			KEY_HOME: _center(1.0)
			KEY_PLUS, KEY_EQUAL, KEY_KP_ADD: _zoom_to(_target_zoom + 0.1)
			KEY_MINUS, KEY_KP_SUBTRACT: _zoom_to(_target_zoom - 0.1)
			_: key = KEY_NONE
		if key != KEY_NONE:
			_entrances.cancel_press()
			get_viewport().set_input_as_handled()
			return
	if event.keycode == KEY_F2 and not event.echo and not _about.disabled:
		get_viewport().set_input_as_handled()
		_show_briefing()
		return
	if _sheet.visible and event.keycode == KEY_ESCAPE and not event.echo:
		get_viewport().set_input_as_handled()
		_close_sheet()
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
	var rows := [[_buttons.saves, _about, _lands, _stocks, _menu, _settings]]
	rows.append_array(_entrances.rows())
	rows.append([_place, _weather])
	if _sheet.visible:
		rows = [_ledger.bar.buttons(), [_close], [heroes, _details], [_buttons.guild_goal],
			[_buttons.map, _buttons.preset_open, _buttons.journal, _buttons.receipt], [_mute],
			[_buttons.practice]]
		for i in runs.buttons.size():
			rows[i + 2].append_array([runs._reviews[i], runs._stop[i], runs.buttons[i]])
	Navigation.link(rows)
	if _sheet.visible:
		heroes.focus_neighbor_top = heroes.get_path_to(_ledger.strip)
	var owner := get_viewport().gui_get_focus_owner()
	if not owner and event.keycode == KEY_TAB:
		(_close if _sheet.visible else _menu).grab_focus()
		get_viewport().set_input_as_handled()
	elif Navigation.move(owner, event.keycode):
		get_viewport().set_input_as_handled()


func lands_entry() -> Button:
	if _focus_name == "world_lands" and _entrances.tower.is_visible_in_tree():
		return _entrances.tower
	return _ledger.lands


func _request(op: String, from_entrance := false) -> void:
	if _busy:
		return
	if _storage_hold:
		if op not in ["begin", "bag", "saves"]:
			return
		if op == "begin":
			requested.emit("resume_storage")
			return
	# Обе кнопки открывают один слой. Источник нужен только для возврата фокуса.
	_focus_name = "ledger_lands" if op == "world_lands" and not from_entrance else op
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
	_fit_canvas()
	_show_entrances()
	place_changed.emit(_side)


func set_busy(busy: bool) -> void:
	if _panorama.travel in [Panorama.Travel.IN, Panorama.Travel.INSIDE]:
		busy = true
	if busy:
		_release_camera()
		_entrances.cancel_press()
	reports.set_busy(busy or _storage_hold)
	runs.set_busy(busy or _storage_hold)
	_busy = busy
	heroes.disabled = busy or _storage_hold
	_about.disabled = heroes.disabled
	_ledger.set_busy(heroes.disabled)
	_details.disabled = heroes.disabled
	_menu.disabled = busy
	_close.disabled = busy
	for op in _buttons:
		_buttons[op].disabled = busy or (_storage_hold and op not in ["begin", "bag", "saves"])
	for control: Button in [_settings, _place, _weather]:
		control.disabled=busy
	_place.disabled = busy or _storage_hold


func _camera_input(event: InputEvent, source: Control) -> void:
	if _busy or not is_visible_in_tree() or not _can_look() or heroes.get_popup().visible \
			or focus_behavior_recursive == FOCUS_BEHAVIOR_DISABLED:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _panorama.travel == Panorama.Travel.OUT:
			_panorama.stop()
		if source == self:
			get_viewport().gui_release_focus()
		_panorama.press(event.global_position)
		return
	if event is InputEventPanGesture:
		_panorama.pan(event.delta)
	elif event is InputEventMagnifyGesture and event.factor > 0.0:
		_zoom_to(_target_zoom * event.factor, get_global_mouse_position())
	elif event is InputEventMouseButton and event.pressed and event.button_index in [
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var amount: float = event.factor if event.factor > 0.0 else 1.0
		_zoom_to(_target_zoom + (0.1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -0.1) * amount,
				event.global_position)
	else:
		return
	_entrances.cancel_press()
	source.accept_event()


func _gui_input(event: InputEvent) -> void:
	_camera_input(event, self)


func _center(value: float) -> void:
	_panorama.stop()
	_panorama.zoom(_zoom, true)
	_zoom_to(value)


func _zoom_to(value: float, pivot := Vector2.INF) -> void:
	if not _busy and is_visible_in_tree() and is_finite(value):
		if _panorama.travel == Panorama.Travel.OUT:
			_panorama.stop()
		_zoom_pivot = pivot
		_target_zoom = clampf(value, 0.8, 2.0)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var suspended := _busy or not _can_look() or _entrances.dragging
	for light in _tool_lights:
		light.advance(delta, _entrances.reduced_motion, suspended)
	if not _busy and _entrances.advance():
		construction_due.emit()
	if _yard_window != null and (_window_zoom != _yard_window.content_scale_factor \
			or _panorama.frame != get_viewport().get_visible_rect().size):
		_fit_canvas()
	if _panorama.advance(delta):
		requested.emit("bag")
		return
	if _busy or _target_zoom == _zoom:
		return
	_zoom = lerpf(_zoom, _target_zoom, 1.0 - exp(-18.0 * delta))
	if absf(_target_zoom - _zoom) < 0.0001:
		_zoom = _target_zoom
	zoom_changed.emit(_zoom)
	_panorama.zoom(_zoom, false, _zoom_pivot)


func message(text: String, failure := false) -> void:
	_info.text = text
	_info.visible = not text.is_empty()
	_info.tooltip_text = text
	_info.mouse_filter = MOUSE_FILTER_STOP
	_info.add_theme_stylebox_override("normal", UI.box(Color("091516ee"), UI.WARN if failure else UI.BRONZE))
	_info.add_theme_color_override("font_color", UI.WARN if failure else LIGHT)
	if _yard_window: _layout_tools()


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
	_entrances.reduced_motion = data.get("reduced_motion", false) == true
	_guild.text = "Двор гильдии" if data.guild.is_empty() else "«%s»" % data.guild
	_about.accessibility_description = _guild.text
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
	for label: Label in [_hero, _equipment, _membership, _goal, _summary]:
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
	_buttons.begin.accessibility_description = "Вернуться к текущей вылазке" if active else "Подготовить отряд, посмотреть награды и шансы до старта"
	_buttons.map.visible = active
	_buttons.map.tooltip_text = "Отряд, маршруты, добыча и шансы"
	var rows: Array = data.get("reports", [])
	var caption := reports.update_rows(rows, data.get("runs", []))
	_buttons.receipt.text = caption if reports.has_rows() else "Итог вылазки"
	_buttons.receipt.visible = data.last or reports.has_rows()
	_layout_activity()
	_storage_hold = data.get("storage_hold", false) == true
	if _storage_hold and _side:
		_switch_place()
	if _storage_hold:
		_sheet.hide()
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
		_buttons.begin.accessibility_description = "Проверить место в сохранении и продолжить с остановленного шага."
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
	if _focus_name in ["world_lands", "ledger_lands"]: focus = lands_entry()
	if focus_entry and is_visible_in_tree():
		if _sheet.visible and not _sheet.is_ancestor_of(focus):
			focus = heroes if heroes.visible else _close
		if not focus.is_visible_in_tree():
			focus = _buttons.begin if _entrances.visible else _place
		focus.grab_focus()
	if focus_entry:
		message(yard_line)
