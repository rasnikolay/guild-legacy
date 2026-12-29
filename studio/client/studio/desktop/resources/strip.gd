extends Control

const UI := preload("res://studio/design/ui.gd")
const Ledger := preload("../ledger.gd")
const Icons := preload("icons.gd")
const SHORT := {"silver_ore":"Сер. руда", "gold_ore":"Зол. руда"}
signal selected(key: String)
signal land_requested(index: int)

var people := UI.button("", "plain")
var free_count := UI.label("", "note", UI.GOOD)
var busy_count := UI.label("", "note", UI.INK)
var guard_count := UI.label("", "note", UI.GOLD)
var all := UI.button("Все ресурсы")
var lands := UI.button("Земли")
var cells := {}
var titles := {}
var amounts := {}
var rates := {}
var icons := {}
var planned := {}
var pins: Array[String] = []
var pin_slots := Ledger.NAMES.size() - 1
var data: Ledger
var unit := 1.0
var _people_sign: TextureRect


func _init() -> void:
	custom_minimum_size.y = 88
	size_flags_horizontal = SIZE_EXPAND_FILL
	mouse_force_pass_scroll_events = false
	people.name = "Stocks"
	add_child(people)
	_people_sign = Icons.icon("people")
	add_child(_people_sign)
	people.add_child(free_count)
	people.add_child(busy_count)
	people.add_child(guard_count)
	people.pressed.connect(selected.emit.bind(""))
	for key: String in Ledger.NAMES:
		var button := UI.button("", "plain")
		button.name = key
		add_child(button)
		cells[key] = button
		button.pressed.connect(_choose.bind(key))
		icons[key] = Icons.icon(key)
		button.add_child(icons[key])
		titles[key] = UI.label(SHORT.get(key, Ledger.NAMES[key]), "note")
		amounts[key] = UI.label("", "amount", UI.TITLE)
		planned[key] = UI.label("—", "number", UI.MUTED)
		rates[key] = UI.label("", "note")
		for item: Label in [titles[key], amounts[key], planned[key], rates[key]]:
			button.add_child(item)
	add_child(lands)
	add_child(all)
	all.pressed.connect(selected.emit.bind(""))
	lands.pressed.connect(land_requested.emit.bind(-1))
	lands.tooltip_text = "Карта земель"
	resized.connect(arrange)


func _choose(key: String) -> void:
	var plot: Dictionary = data.plots.get(key, {})
	if plot.has("index") and land_requested.has_connections():
		land_requested.emit(int(plot.index))
	else:
		selected.emit(key)


func order() -> Array:
	var result := ["gold"]
	# Когда все закрепления не помещаются, сразу показываем последние.
	# При расширении восстанавливаем порядок без изменения самого списка.
	var hidden := maxi(0, pins.size() - pin_slots)
	result.append_array(pins.slice(hidden))
	result.append_array(pins.slice(0, hidden))
	for key: String in Ledger.NAMES:
		if key not in result: result.append(key)
	return result


func buttons() -> Array:
	var row := [people]
	for key: String in order():
		row.append(cells[key])
	return row + [lands, all]


func present(home: Dictionary) -> void:
	update_data(Ledger.new(home))


func update_data(view: Ledger) -> void:
	data = view
	free_count.text = "Свободно " + (str(data.free) if data.counted else "—")
	busy_count.text = "Занято " + (str(data.busy) if data.counted else "—")
	guard_count.text = data.guard_count()
	var hints := PackedStringArray()
	for key: String in Ledger.NAMES:
		amounts[key].visible = data.stocks.has(key)
		planned[key].visible = not amounts[key].visible
		var text := data.hint(key)
		var button: Button = cells[key]
		button.tooltip_text = text
		button.accessibility_name = text
		if key in ["gold","metal","alloy"] and key in data.stocks:
			hints.append(text)
	hints.append("Спутники · " + data.count_text())
	if not guard_count.text.is_empty(): hints.append(guard_count.text)
	people.tooltip_text = "\n".join(hints) + "\nПоказать подробности"
	people.accessibility_name = "Запасы и люди. " + people.tooltip_text
	arrange()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(UI.FIELD, 0.97))
	draw_line(Vector2(0, size.y-1), Vector2(size.x, size.y-1), UI.BRONZE)
	for cell: Button in cells.values():
		if not cell.visible: continue
		var x := cell.position.x - 3
		draw_line(Vector2(x, 16), Vector2(x, size.y-16), UI.RULE)
		if String(cell.name) in pins:
			draw_line(Vector2(x+8, 2), Vector2(x+cell.size.x-2, 2), UI.GOLD, 2)


func arrange() -> void:
	if data == null or size.x < 400: return
	var edge := 8
	var height := size.y - edge * 2
	var compact := unit > 1.35
	var font := ceili(14 * unit)
	guard_count.visible = not guard_count.text.is_empty() and not compact
	var labels := [free_count, busy_count]
	if guard_count.visible: labels.append(guard_count)
	var left := 0.0
	for label: Label in labels:
		label.clip_text = true
		label.add_theme_font_size_override("font_size", font)
		left = maxf(left, ceilf(_width(label, label.text)))
	left += roundi(48*unit)
	people.position = Vector2(edge, edge)
	people.size = Vector2(left, height)
	_people_sign.size = Vector2.ONE * roundi(28 * unit)
	_people_sign.position = people.position + Vector2(4, (height - _people_sign.size.y)/2).round()
	var x := roundi(38 * unit)
	var line := maxi(20, roundi(minf(height/labels.size(), 22*unit)))
	for i in labels.size():
		var label: Label = labels[i]
		label.position = Vector2(x, roundf((height - line*labels.size())/2) + i*line)
		label.size = Vector2(left-x, line)
	var right := size.x - edge
	for action: Button in [all, lands]:
		action.add_theme_font_size_override("font_size", roundi(16*unit))
		action.size = Vector2(ceilf(action.get_combined_minimum_size().x + 18*unit), minf(height, ceilf(UI.ACTION*unit)))
		right -= action.size.x
		action.position = Vector2(right, roundf((size.y - action.size.y)/2))
		right -= 8
	var start := people.get_rect().end.x + 6
	var space := right - start
	# При 125 % на холсте 1280 оставляем место восьми ячейкам.
	var minimum := 116 if compact else (81 if unit > 1.15 else 87)
	var slots := clampi(floori(space / (minimum * unit)), 1, Ledger.NAMES.size())
	pin_slots = slots - 1
	var keys := order()
	# Оставляем запас для двух строк и значка, когда холст сжат до 740.
	var width := space / slots
	for i in keys.size():
		var key: String = keys[i]
		var b: Button = cells[key]
		if i >= slots and b.has_focus(): all.grab_focus()
		b.visible = i < slots
		if not b.visible: continue
		b.position = Vector2(roundf(start + i * width), edge)
		b.size = Vector2(floorf(width - 6), height)
		_layout_cell(key, b.size, compact, font)
	queue_redraw()


func _layout_cell(key: String, area: Vector2, compact: bool, note: int) -> void:
	var known := data.stocks.has(key)
	var icon: TextureRect = icons[key]
	var title: Label = titles[key]
	var rate: Label = rates[key]
	var value: Label = amounts[key] if known else planned[key]
	var side := 32 if compact else mini(28, roundi(28*unit))
	var col := side + 4
	var width := int(area.x)
	var mid := int(area.y / 2)
	_place(title, Rect2(col if compact else 0, 0, width - col if compact else width, mid if compact else 22), note)
	icon.size = Vector2.ONE * side
	var raw: String = data.stocks.get(key, "")
	var flow: Dictionary = data.rates.get(key, {})
	var net: String = flow.get("net", "")
	var status := "Закрыто" if key == "alloy" else "В планах"
	rate.visible = not known or net not in ["", "0"]
	if compact:
		icon.position = Vector2(1, mid - side/2.0)
		var share: float = width - col
		if rate.visible: share = floorf(share * (0.45 if known else 0.26))
		_place(value, Rect2(col, mid, share, mid), roundi(17 * unit))
		_place(rate, Rect2(col+share, mid, width-col-share, mid), note)
	else:
		var y := 0 if rate.visible else 10
		title.position.y = y
		_place(value, Rect2(col, mid-14+y, width-col, 28), mini(23, roundi(21 * unit)))
		_place(rate, Rect2(0, area.y-22, width, 22), note)
		# У большого запаса отдаём числу всю строку, знак уменьшаем и ставим у названия.
		if not _fits(value, Ledger.exact(raw)) and _width(title, title.text) + 22 <= width:
			side = 18
			col = side + 4
			icon.size = Vector2.ONE * side
			title.position.x = col
			title.size.x = width-col
			value.position.x = 0
			value.size.x = width
	value.text = _compact(value, raw)
	if not compact:
		var next := title if value.position.x == 0 else value
		var span := minf(next.size.x, _width(next, next.text))
		icon.position = Vector2(roundf((width-col-span)/2), next.get_rect().get_center().y - side/2.0)
		next.position.x = icon.position.x + col
		next.size.x = span
	rate.text = status if not known else (_compact(rate, net, "/мин") if rate.visible else "")
	var tone := UI.MUTED if net in ["", "0"] else (UI.WARN if net.begins_with("-") else UI.GOOD)
	rate.add_theme_color_override("font_color", tone)


func _place(label: Label, rect: Rect2, points: int) -> void:
	label.clip_text = true
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", points)
	label.position = rect.position
	label.size = rect.size


static func _width(label: Label, text: String) -> float:
	var size := label.get_theme_font_size("font_size")
	return label.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


static func _fits(label: Label, text: String) -> bool:
	return _width(label, text) <= label.size.x


# Сокращаем только видимую строку. В том числе для u64 выше 2^53
# порядок и первые цифры берутся из исходной десятичной записи.
static func _compact(label: Label, raw: String, suffix := "") -> String:
	var full := Ledger.exact(raw) + suffix
	if raw.is_empty() or _fits(label, full):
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
	# Прежде чем уменьшать кегль, убираем дробную часть и сокращаем запись степени.
	var exponent := digits.length() - 1
	if digits.length() > 1:
		var decimal := "≈%s%s,%se%d%s" % [sign, digits[0], digits[1], exponent, suffix]
		if _fits(label, decimal): return decimal
	var short := "≈%s%se%d%s" % [sign, digits[0], exponent, suffix]
	for points in range(label.get_theme_font_size("font_size"), 13, -1):
		label.add_theme_font_size_override("font_size", points)
		if _fits(label, short): return short
	return sign + "…" + suffix
