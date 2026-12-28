extends ColorRect

const Ledger := preload("res://studio/desktop/ledger.gd")
const UI := preload("res://r02/insignia/interface.gd")
const Navigation := preload("res://studio/navigation.gd")
const GOLD := Color("ffda99")

var strip := Button.new()
var amounts := {}
var _titles := {}
var _rates := {}
var _companions := Label.new()
var _free := Label.new()
var _busy := Label.new()
var _common := Label.new()
var _hint := Label.new()
var _hint_left := 0.0
var _window_active := true
var _keyboard_hint := false
var _compact_face := FontVariation.new()
var _pointer := Vector2i(-1, -2)
var _start := Vector2.ZERO
var _panel := Panel.new()
var _title := Label.new()
var body := RichTextLabel.new()
var back := Button.new()
var _ledger: Ledger
var _scale := 1.0
var _split := 312


func mount(home: Control) -> void:
	strip.name = "Stocks"
	strip.position = Vector2(48, 7)
	strip.size = Vector2(476, 84)
	strip.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	UI.button(strip, "secondary")
	_compact_face.base_font = strip.get_theme_font("font")
	_compact_face.spacing_top = -3
	_compact_face.spacing_bottom = -3
	_compact_face.spacing_glyph = -1
	home.add_child(strip)
	for key: String in Ledger.NAMES:
		_titles[key] = Label.new()
		_titles[key].text = Ledger.NAMES[key]
		amounts[key] = Label.new()
		_rates[key] = Label.new()
		for label: Label in [_titles[key], amounts[key], _rates[key]]:
			strip.add_child(label)
			label.mouse_filter = MOUSE_FILTER_IGNORE
	_companions.text = "Спутники"
	_common.text = "Нет постоянного потока"
	for label: Label in [_free, _busy, _companions, _common]:
		strip.add_child(label)
		label.mouse_filter = MOUSE_FILTER_IGNORE
	strip.pressed.connect(open)
	strip.draw.connect(_dividers)
	strip.add_child(_hint)
	_hint.hide()
	_hint.position = Vector2(0, 88)
	_hint.size.x = strip.size.x
	# Подсказка при фокусе закрывает часть двора, в том числе выбор героя.
	_hint.mouse_filter = MOUSE_FILTER_STOP
	_hint.mouse_force_pass_scroll_events = false
	_hint.z_index = 1
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var background := StyleBoxFlat.new()
	background.bg_color = Color("0c1c25")
	background.set_content_margin_all(10)
	_hint.add_theme_stylebox_override("normal", background)
	strip.focus_entered.connect(_enter_focus)
	strip.focus_exited.connect(_leave_strip)
	# При наведении Godot сам показывает tooltip_text.
	strip.mouse_entered.connect(_dismiss_hint)
	strip.visibility_changed.connect(_cancel_hint)
	home.add_child(self)


func _ready() -> void:
	name = "Ledger"
	set_process(false)
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color("030912cd")
	mouse_force_pass_scroll_events = false
	add_child(_panel)
	var box := StyleBoxFlat.new()
	box.bg_color = Color("0c1c25")
	box.border_color = Color("718c94")
	box.set_border_width_all(1)
	box.set_corner_radius_all(8)
	_panel.add_theme_stylebox_override("panel", box)
	for node: Control in [_title, body, back]:
		_panel.add_child(node)
	_title.text = "Запасы и люди"
	UI.label(_title, "title")
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	body.focus_mode = FOCUS_ALL
	body.add_theme_constant_override("line_separation", 6)
	body.add_theme_color_override("default_color", UI.IVORY)
	back.text = "Закрыть · Esc"
	UI.button(back, "secondary")
	back.pressed.connect(close)
	hide()


func layout(factor: float) -> void:
	_pointer.y = -2
	_scale = factor
	_hint.add_theme_font_size_override("font_size", roundi(16 * factor))
	_panel.size = Vector2(minf(1200, 856 * factor), minf(664, 550 * factor)).round()
	_panel.position = ((Vector2(1280, 720) - _panel.size) / 2).round()
	back.add_theme_font_size_override("font_size", roundi(17 * factor))
	back.size = Vector2(168, 46) * factor
	back.position = Vector2(_panel.size.x - back.size.x - 26, 22)
	_title.position = Vector2(30, 22)
	_title.size = Vector2(back.position.x - 48, back.size.y)
	_title.add_theme_font_size_override("font_size", roundi(26 * factor))
	body.position = Vector2(30, back.get_rect().end.y + 20)
	body.size = _panel.size - body.position - Vector2(26, 26)
	body.add_theme_font_size_override("normal_font_size", roundi(19 * factor))
	if _ledger != null:
		_summary()


func _dividers() -> void:
	strip.draw_line(Vector2(_split, 10), Vector2(_split, 74), Color("73949a"), 1)
	strip.draw_polyline(PackedVector2Array([Vector2(454, 35), Vector2(462, 42),
		Vector2(454, 49)]), GOLD, 2, true)


func _cell(label: Label, area: Rect2, points: int, color: Color) -> void:
	# В узком окне оставляем кегль, уменьшая свободное поле над и под строкой.
	if points >= 23:
		label.add_theme_font_override("font", _compact_face)
	else:
		label.remove_theme_font_override("font")
	label.clip_text = true
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", color)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.position = area.position
	label.size = area.size


static func _width(label: Label, text: String) -> float:
	var size := label.get_theme_font_size("font_size")
	return label.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


static func _fits(label: Label, text: String) -> bool:
	return _width(label, text) <= label.size.x


# Сокращаем только видимую строку. В том числе для u64 выше 2^53
# порядок и первые цифры берутся из исходной десятичной записи.
static func _compact(label: Label, raw: String, suffix := "") -> String:
	var full := Ledger.exact(raw) + suffix
	if _fits(label, full):
		return full
	var digits := raw.trim_prefix("+").trim_prefix("-")
	var sign := raw.left(raw.length() - digits.length())
	@warning_ignore("integer_division")
	var rank := (digits.length() - 1) / 3
	var units := ["", " тыс", " млн", " млрд", " трлн"]
	if rank < units.size():
		var cut := digits.length() - rank * 3
		for places in [2, 1, 0]:
			var fraction := digits.substr(cut, places).rstrip("0")
			var approx := "≈" + sign + digits.left(cut) + ("," + fraction if fraction else "")
			var text: String = approx + units[rank] + suffix
			if _fits(label, text):
				return text
	var exponent := ""
	for digit in str(digits.length() - 1):
		exponent += "⁰¹²³⁴⁵⁶⁷⁸⁹"[int(digit)]
	var mantissa := digits[0]
	if digits.length() > 1 and digits[1] != "0":
		mantissa += "," + digits[1]
	var brief := "≈%s%s·10%s%s" % [sign, mantissa, exponent, suffix]
	while not _fits(label, brief) and label.get_theme_font_size("font_size") > 15:
		label.add_theme_font_size_override("font_size", label.get_theme_font_size("font_size") - 1)
	if not _fits(label, brief):
		return "≈%s%se%d%s" % [sign, mantissa, digits.length() - 1, suffix]
	return brief


func _summary() -> void:
	var keys := _ledger.stocks.keys()
	# Сначала оставляем место полным счётчикам, затем делим остаток между запасами.
	var points := mini(25, roundi(17 * _scale))
	_cell(_free, Rect2(314, 27, 140, 27), points, GOLD)
	_cell(_busy, Rect2(314, 54, 140, 27), points, UI.IVORY)
	_free.text = "Свободно " + (str(_ledger.free) if _ledger.counted else "—")
	_busy.text = "Занято " + (str(_ledger.busy) if _ledger.counted else "—")
	var width := maxi(140, ceili(maxf(_width(_free, _free.text), _width(_busy, _busy.text))) + 2)
	_split = 452 - width
	strip.queue_redraw()
	for label: Label in [_free, _busy]:
		label.position.x = _split + 2
		label.size.x = width
	var w := floorf((_split - 4.0) / keys.size())
	var note := mini(25, roundi(15 * _scale))
	var font := mini(25, roundi(22 * _scale))
	var hints := PackedStringArray()
	var no_flow := true
	for key: String in Ledger.NAMES:
		for label: Label in [_titles[key], amounts[key], _rates[key]]:
			label.visible = key in keys
		if key not in keys:
			continue
		var x := 3 + keys.find(key) * w
		_cell(_titles[key], Rect2(x, 3, w, 24), note, UI.MUTED)
		_cell(amounts[key], Rect2(x, 27, w, 30), font, GOLD)
		amounts[key].text = _compact(amounts[key], _ledger.stocks[key])
		var rate: Dictionary = _ledger.rates[key]
		_cell(_rates[key], Rect2(x, 57, w, 24), note, UI.MUTED)
		if rate.is_empty() or rate.sources.is_empty():
			_rates[key].text = "—" if rate.is_empty() else "0/мин"
		else:
			_rates[key].text = _compact(_rates[key], rate.net, "/мин")
		no_flow = no_flow and not rate.is_empty() and rate.sources.is_empty()
		hints.append("%s  %s · %s" % [Ledger.NAMES[key], Ledger.exact(_ledger.stocks[key]), _ledger.rate_text(key)])
		for source: String in rate.get("sources", []):
			hints.append("   " + source)
	for key: String in keys:
		_rates[key].visible = not no_flow
	_cell(_common, Rect2(4, 57, _split - 8, 24), note, UI.MUTED)
	_common.visible = no_flow
	_cell(_companions, Rect2(_split + 2, 3, width, 24), note, UI.MUTED)
	hints.append("Спутники · " + _ledger.count_text())
	strip.tooltip_text = "\n".join(hints) + "\nПоказать подробности"
	strip.accessibility_name = "Запасы и люди. " + strip.tooltip_text
	_hint.text = "\n".join(hints)
	_hint.max_lines_visible = 12
	_hint.size.y = 0
	_focus_hint()


func _enter_focus() -> void:
	_keyboard_hint = not strip.is_hovered()
	_focus_hint()


func _dismiss_hint() -> void:
	_keyboard_hint = false
	_cancel_hint()


func _leave_strip() -> void:
	_dismiss_hint()
	if not is_inside_tree() or not strip.is_visible_in_tree() or get_viewport().gui_get_hovered_control() != strip:
		return
	# Неподвижная мышь оставляет штатную подсказку активной при Tab и Enter.
	# Закрываем её сразу и сбрасываем ещё не истёкшее ожидание Godot.
	for child in strip.get_children(true):
		if child is PopupPanel:
			child.hide()
	strip.hide()
	strip.show()


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.keycode != KEY_ESCAPE:
		return
	if strip.has_focus() and (_hint.visible or is_processing()):
		_dismiss_hint()
		get_viewport().set_input_as_handled()


func _can_hint() -> bool:
	return _keyboard_hint and _window_active and strip.is_visible_in_tree() and strip.has_focus() \
			and not strip.disabled and not visible and not _common.visible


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
		_hint.show()


func _cancel_hint() -> void:
	set_process(false)
	_hint.hide()


func present(home: Dictionary) -> void:
	_ledger = Ledger.new(home)
	_summary()
	if visible:
		_details(true)


func _section(caption: String) -> void:
	body.push_color(GOLD)
	body.add_text(caption)
	body.pop()


func _details(refresh: bool) -> void:
	var offset := body.get_v_scroll_bar().value if refresh else 0.0
	body.clear()
	for key: String in _ledger.stocks:
		_section(Ledger.NAMES[key] + "  " + Ledger.exact(_ledger.stocks[key]))
		if not _common.visible:
			body.add_text("    ·    " + _ledger.rate_text(key))
		body.add_text("\n")
		var sources: Array = _ledger.rates[key].get("sources", [])
		for source: String in sources:
			body.add_text("     " + source + "\n")
	if _common.visible:
		body.add_text(_common.text + "\n")
	body.add_text("\n")
	if not _ledger.founder_line.is_empty():
		_section("Основатель    ·    ")
		body.add_text(_ledger.founder_line + "\n")
	_section("Спутники    ·    " + _ledger.count_text())
	for person in _ledger.people:
		body.add_text("\n" + person)
	if not _ledger.series.is_empty():
		body.add_text("\n\n")
		_section("Уже зачислено за серии")
		for row in _ledger.series:
			body.add_text("\n" + row)
	body.get_v_scroll_bar().value = offset


func open() -> void:
	if strip.disabled or _ledger == null:
		return
	_leave_strip()
	_pointer.y = -2
	show()
	_details(false)
	Navigation.link([[back], [body]])
	back.grab_focus()


func close() -> void:
	hide()
	strip.grab_focus()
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
	elif not Navigation.details(event, back, body):
		return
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
