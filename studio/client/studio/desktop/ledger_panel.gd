extends ColorRect

const Ledger := preload("res://studio/desktop/ledger.gd")
const UI := preload("res://studio/design/ui.gd")
const Navigation := preload("res://studio/navigation.gd")
const Bar := preload("resources/strip.gd")
signal land_requested(index: int)

var bar := Bar.new()
var strip := bar.people
var map_button: Button
var lands: Button:
	get: return bar.lands if bar.is_visible_in_tree() or not map_button else map_button
var overview: Button
var amounts := bar.amounts
var _titles := bar.titles
var _rates := bar.rates
var _free := bar.free_count
var _busy := bar.busy_count
var _common := UI.label("Нет постоянного потока", "note")
var _overflow := UI.label("", "note", UI.GOLD)
var _source: Button
var _owner: Button
var _key := ""
var _selector := OptionButton.new()
var _pin := UI.button("Закрепить")
var _hint := Label.new()
var _hint_left := 0.0
var _window_active := true
var _keyboard_hint := false
var _leaving_hover := false
var _pointer := Vector2i(-1, -2)
var _start := Vector2.ZERO
var _panel := Panel.new()
var _title := Label.new()
var body := RichTextLabel.new()
var back := Button.new()
var _ledger: Ledger
var _scale := 1.0


# В галерее полоса открыта сразу и не требует кнопок двора.
func mount(home: Control, sheet: Control = null, shortcut: Button = null, map: Button = null) -> void:
	overview = shortcut
	map_button = map
	if map_button:
		map_button.pressed.connect(_land.bind(-1))
	(sheet if sheet else home).add_child(bar)
	bar.selected.connect(_select)
	bar.land_requested.connect(_land)
	for button: Button in bar.buttons():
		button.focus_entered.connect(_enter_focus.bind(button))
		button.focus_exited.connect(_leave_strip.bind(button))
		button.mouse_entered.connect(_dismiss_hint)
		button.visibility_changed.connect(_cancel_hint)
	bar.add_child(_hint)
	_hint.hide()
	_hint.mouse_filter = MOUSE_FILTER_STOP
	_hint.mouse_force_pass_scroll_events = false
	_hint.z_index = 1
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.max_lines_visible = 12
	var background := UI.box(UI.FIELD, UI.BRONZE)
	background.set_content_margin_all(10)
	_hint.add_theme_stylebox_override("normal", background)
	home.add_child(self)


func _land(index: int) -> void:
	if land_requested.has_connections():
		land_requested.emit(index)
	else:
		# В самостоятельном просмотре без маршрутизатора доступны сведения.
		_select(Ledger.LANDS[index] if index >= 0 and index < Ledger.LANDS.size() else "")


func set_busy(busy: bool) -> void:
	for button: Button in bar.buttons():
		button.disabled = busy
	if overview: overview.disabled = busy
	if map_button: map_button.disabled = busy


func _select(key: String) -> void:
	_key = key
	open()


func _ready() -> void:
	name = "Ledger"
	set_process(false)
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color("030912cd")
	mouse_force_pass_scroll_events = false
	add_child(_panel)
	theme = UI.theme_for()
	_panel.add_theme_stylebox_override("panel", UI.box(UI.PANEL, UI.BRONZE))
	for node: Control in [_title, body, back, _selector, _pin, _common, _overflow]:
		_panel.add_child(node)
	_title.text = "Запасы и люди"
	_title.add_theme_font_override("font", UI.face("title"))
	_title.add_theme_color_override("font_color", UI.TITLE)
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_selector.add_theme_stylebox_override("focus", UI.ring())
	var popup := _selector.get_popup()
	var background := UI.box(UI.FIELD, UI.BRONZE)
	background.set_content_margin_all(UI.TIGHT)
	popup.add_theme_stylebox_override("panel", background)
	popup.add_theme_stylebox_override("hover", UI.box(UI.PANEL, UI.FOCUS))
	popup.add_theme_font_override("font", UI.face("text"))
	popup.add_theme_color_override("font_color", UI.INK)
	popup.add_theme_color_override("font_hover_color", UI.FOCUS)
	_selector.add_item("Все ресурсы")
	for key: String in Ledger.NAMES:
		_selector.add_item(Ledger.NAMES[key])
	_selector.item_selected.connect(_choose)
	_selector.accessibility_name = "Ресурс для просмотра"
	_pin.pressed.connect(_toggle_pin)
	body.focus_mode = FOCUS_ALL
	body.add_theme_constant_override("line_separation", 6)
	body.add_theme_color_override("default_color", UI.INK)
	back.text = "Закрыть · Esc"
	back.theme_type_variation = UI.button_variant("normal")
	back.pressed.connect(close)
	hide()


func _choose(index: int) -> void:
	_key = "" if index == 0 else Ledger.NAMES.keys()[index-1]
	_details(false)


func _toggle_pin() -> void:
	if _key in ["", "gold"]: return
	if _key in bar.pins:
		bar.pins.erase(_key)
	else:
		bar.pins.append(_key)
	bar.arrange()
	_pin_notice()
	_details(true)


func layout(factor: float) -> void:
	_pointer.y = -2
	_scale = factor
	bar.unit = minf(factor, get_window().content_scale_factor / get_viewport().get_final_transform().get_scale().x)
	bar.size = Vector2(1280, 88)
	bar.arrange()
	_hint.add_theme_font_size_override("font_size", roundi(16 * factor))
	_panel.size = Vector2(minf(1200, 856 * factor), minf(664, 550 * factor)).round()
	_panel.position = ((size - _panel.size) / 2).round()
	back.add_theme_font_size_override("font_size", roundi(17 * factor))
	back.size = Vector2(168, 46) * factor
	back.position = Vector2(_panel.size.x - back.size.x - 26, 22)
	_title.position = Vector2(30, 22)
	_title.size = Vector2(back.position.x - 48, back.size.y)
	_title.add_theme_font_size_override("font_size", roundi(26 * factor))
	var y := back.get_rect().end.y + 12
	# У PopupMenu отдельная тема. Высота пункта равна высоте шрифта
	# плюс v_separation, а длинный список прокручивается самим Godot.
	var points := ceili(UI.TYPE.control.x * factor)
	_selector.add_theme_font_size_override("font_size", points)
	var popup := _selector.get_popup()
	popup.add_theme_font_size_override("font_size", points)
	popup.add_theme_constant_override("v_separation", ceili(UI.HIT * factor - UI.face("text").get_height(points)))
	_selector.position = Vector2(30, y)
	_selector.size = Vector2(229, 42) * factor
	_pin.position = Vector2(_selector.get_rect().end.x + 12, y)
	_pin.add_theme_font_size_override("font_size", roundi(16 * factor))
	_pin.size = Vector2(158, 42) * factor
	for note in [_common, _overflow]:
		note.add_theme_font_size_override("font_size", roundi(15 * factor))
		note.position = Vector2(_pin.get_rect().end.x + 16, y)
		note.size = Vector2(_panel.size.x - note.position.x - 16, _pin.size.y)
	if _ledger != null: _pin_notice()
	body.position = Vector2(30, _pin.get_rect().end.y + 16)
	body.size = _panel.size - body.position - Vector2(26, 26)
	body.add_theme_font_size_override("normal_font_size", roundi(19 * factor))
	_update_hint()


func _update_hint() -> void:
	if _owner == null: return
	_hint.text = _owner.tooltip_text
	var width := minf(920, 540 * _scale)
	_hint.position = Vector2(clampf(_owner.get_global_rect().position.x, 16, 1264-width), 92)
	_hint.size = Vector2(width, 0)
	_focus_hint()


func _enter_focus(button: Button) -> void:
	_owner = button
	_keyboard_hint = not button.is_hovered() and not _leaving_hover
	if _keyboard_hint:
		_hide_tooltip(get_viewport().gui_get_hovered_control())
	_update_hint()


func _dismiss_hint() -> void:
	_keyboard_hint = false
	_cancel_hint()


func _leave_strip(button: Button) -> void:
	_dismiss_hint()
	if not is_inside_tree() or not button.is_visible_in_tree() or get_viewport().gui_get_hovered_control() != button:
		return
	_leaving_hover = true
	_cancel_mouse_hint(button)
	set_deferred("_leaving_hover", false)


func _hide_tooltip(control: Control) -> void:
	if not control or not bar.get_parent().is_ancestor_of(control):
		return
	for child in control.get_children(true):
		if child is PopupPanel and child.theme_type_variation == &"TooltipPanel":
			child.hide()


func _cancel_mouse_hint(button: Button) -> void:
	_hide_tooltip(button)
	# Скрытие одного окна не отменяет ещё не истёкший таймер Godot.
	button.hide()
	button.show()


func _cancel_other_hover() -> void:
	# Указатель может оставаться над другой ячейкой, даже когда фокус
	# уже у входа в здание. У такой ячейки не будет сигнала focus_exited.
	var hovered := get_viewport().gui_get_hovered_control() as Button
	if hovered and hovered.get_parent() == bar and not hovered.has_focus():
		_cancel_mouse_hint(hovered)


func _input(event: InputEvent) -> void:
	if visible or not bar.is_visible_in_tree():
		return
	if event is InputEventMouseMotion and _keyboard_hint:
		# На самой подсказке можно задержаться, не открывая кнопку под ней.
		if not _hint.visible or not _hint.get_global_rect().has_point(event.position):
			_dismiss_hint()
		return
	if not event is InputEventKey or not event.pressed:
		return
	_cancel_other_hover()
	if event.keycode != KEY_ESCAPE:
		return
	if _owner and _owner.has_focus() and (_hint.visible or is_processing()):
		_dismiss_hint()
		get_viewport().set_input_as_handled()


func _can_hint() -> bool:
	return _keyboard_hint and _window_active and _owner and _owner.is_visible_in_tree() and _owner.has_focus() \
			and not _owner.disabled and not visible and not _owner.tooltip_text.is_empty()


func _focus_hint() -> void:
	if not _can_hint():
		_cancel_hint()
	# Обновление запасов под тем же фокусом не начинает ожидание заново.
	elif not _hint.visible and not is_processing():
		_hint_left = -1.0
		set_process(true)


func _process(delta: float) -> void:
	# Первый кадр включает время до входа на плашку. Показываем после
	# последнего полного интервала, как в карточке свойств.
	if not _can_hint():
		_cancel_hint()
	elif _hint_left < 0.0:
		_hint_left = ProjectSettings.get_setting("gui/timers/tooltip_delay_sec")
	elif _hint_left > 0.0:
		_hint_left = maxf(0.0, _hint_left - delta)
	else:
		set_process(false)
		# У вывески под неподвижной мышью мог истечь свой таймер.
		_hide_tooltip(get_viewport().gui_get_hovered_control())
		_hint.show()


func _cancel_hint() -> void:
	set_process(false)
	_hint.hide()


func present(home: Dictionary) -> void:
	_ledger = Ledger.new(home)
	bar.update_data(_ledger)
	_pin_notice()
	_update_hint()
	if visible:
		_details(true)


func _pin_notice() -> void:
	_overflow.visible = bar.pins.size() > bar.pin_slots
	_overflow.text = "Вверху последние %d из %d.\nОстальные — в списке." % [bar.pin_slots, bar.pins.size()]
	bar.all.tooltip_text = _overflow.text if _overflow.visible else ""
	_common.visible = not _overflow.visible and _ledger.rates.values().all(func(rate):
		return rate.get("net") == "0" and rate.get("sources") == [])


func _section(caption: String) -> void:
	body.push_color(UI.GOLD)
	body.add_text(caption)
	body.pop()


func _details(refresh: bool) -> void:
	var offset := body.get_v_scroll_bar().value if refresh else 0.0
	body.clear()
	_selector.select(Ledger.NAMES.keys().find(_key)+1)
	_pin.disabled = _key in ["", "gold"]
	_pin.text = "Открепить" if _key in bar.pins else ("Закреплено" if _key == "gold" else "Закрепить")
	var keys := bar.order()
	if not _key.is_empty():
		keys.erase(_key)
		keys.push_front(_key)
	for key: String in keys:
		_section(Ledger.NAMES[key] + "  " + Ledger.exact(_ledger.stocks.get(key, "")))
		if key in _ledger.stocks and (not _common.visible or key in _ledger.plots):
			body.add_text("    ·    " + _ledger.rate_text(key))
		var note := _ledger.description(key)
		if not note.is_empty():
			body.add_text("    ·    " + note)
		body.add_text("\n")
	body.add_text("\n")
	if not _ledger.founder_line.is_empty():
		_section("Основатель    ·    ")
		body.add_text(_ledger.founder_line + "\n")
	_section("Спутники    ·    " + _ledger.count_text())
	if not bar.guard_count.text.is_empty():
		body.add_text(" · " + bar.guard_count.text)
	for person in _ledger.people:
		body.add_text("\n" + person)
	if not _ledger.series.is_empty():
		body.add_text("\n\n")
		_section("Уже зачислено за серии")
		for row in _ledger.series:
			body.add_text("\n" + row)
	body.get_v_scroll_bar().value = offset


func open_overview() -> void:
	_select("")


func open() -> void:
	if strip.disabled or _ledger == null:
		return
	_source = get_viewport().gui_get_focus_owner() as Button
	if not _source or not bar.is_ancestor_of(_source):
		_source = strip if bar.is_visible_in_tree() else overview
	_cancel_other_hover()
	_leave_strip(_source)
	_pointer.y = -2
	show()
	_details(false)
	Navigation.link([[back], [body], [_selector, _pin]])
	back.grab_focus()


func close() -> void:
	hide()
	(_source if _source and _source.visible else bar.all).grab_focus()
	# Возврат к кнопке после чтения не означает новый запрос подсказки.
	_dismiss_hint()


func handle(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_edge(Vector2i(event.device, -1), event.position, event.pressed, event.canceled)
		else:
			_pointer.y = -2
	elif event is InputEventScreenTouch:
		_edge(Vector2i(event.device, event.index), event.position, event.pressed, event.canceled)
	elif event is InputEventMouseMotion or event is InputEventScreenDrag or event is InputEventGesture:
		_pointer.y = -2
	if not event is InputEventKey or not event.pressed:
		return
	_pointer.y = -2
	if event.keycode == KEY_ESCAPE:
		close()
	else:
		Navigation.link([[back], [body], [_selector, _pin]])
		if not Navigation.details(event, back, body): return
	get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_pointer.y = -2
		_window_active = false
		_cancel_hint()
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_window_active = true
		if is_node_ready():
			_focus_hint()


func _edge(pointer: Vector2i, point: Vector2, down: bool, canceled: bool) -> void:
	var outside := not _panel.get_global_rect().has_point(point)
	var dismiss := not down and not canceled and outside and _pointer == pointer and point == _start
	if down and outside and not canceled and _pointer.y == -2:
		_pointer = pointer
		_start = point
	else:
		_pointer.y = -2
	if dismiss:
		get_viewport().set_input_as_handled()
		close()
