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
var _panel := Panel.new()
var _title := Label.new()
var body := RichTextLabel.new()
var back := Button.new()
var _ledger: Ledger
var _scale := 1.0


func mount(home: Control) -> void:
	strip.name = "Stocks"
	strip.position = Vector2(48, 7)
	strip.size = Vector2(476, 84)
	strip.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	UI.button(strip, "secondary")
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
	home.add_child(self)


func _ready() -> void:
	name = "Ledger"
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
	_scale = factor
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
	strip.draw_line(Vector2(312, 10), Vector2(312, 74), Color("73949a"), 1)
	strip.draw_polyline(PackedVector2Array([Vector2(454, 35), Vector2(462, 42),
		Vector2(454, 49)]), GOLD, 2, true)


func _cell(label: Label, area: Rect2, points: int, color: Color) -> void:
	label.clip_text = true
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", color)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.position = area.position
	label.size = area.size


static func _fits(label: Label, text: String) -> bool:
	var size := label.get_theme_font_size("font_size")
	return label.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= label.size.x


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
	var w := floorf(308.0 / keys.size())
	var note := mini(20, roundi(15 * _scale))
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
	for key: String in keys:
		_rates[key].visible = not no_flow
	_cell(_common, Rect2(4, 57, 304, 24), note, UI.MUTED)
	_common.visible = no_flow
	_cell(_companions, Rect2(316, 3, 134, 24), note, UI.MUTED)
	_cell(_free, Rect2(316, 27, 134, 27), mini(21, roundi(17 * _scale)), GOLD)
	_cell(_busy, Rect2(316, 54, 134, 27), mini(21, roundi(17 * _scale)), UI.IVORY)
	_free.text = "Свободно " + (str(_ledger.free) if _ledger.counted else "—")
	_busy.text = "Занято " + (str(_ledger.busy) if _ledger.counted else "—")
	hints.append("Спутники · " + _ledger.count_text())
	strip.tooltip_text = "\n".join(hints) + "\nПоказать подробности"
	strip.accessibility_name = "Запасы и люди. " + strip.tooltip_text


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
	show()
	_details(false)
	Navigation.link([[back], [body]])
	back.grab_focus()


func close() -> void:
	hide()
	strip.grab_focus()


func handle(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed:
		return
	if event.keycode == KEY_ESCAPE:
		close()
	elif not Navigation.details(event, back, body):
		return
	get_viewport().set_input_as_handled()
