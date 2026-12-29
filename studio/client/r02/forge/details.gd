extends RefCounted

const UI := preload("res://studio/design/ui.gd")
const Finish := preload("res://r02/forge/fittings.gd")
const ItemUI := preload("res://r02/gear/item_ui.gd")
const Art := preload("res://r02/gear/art.gd")
const PAPER := Color("#f5ead6")
const MUTED := Color("#bdcfd1")
const GOLD := Color("#f1c987")
const GAIN := Color("#98e2bf")
const WARNING := Color("#ffb092")
const BAND := Color("#21353f")
const RULE := Color("#384e56")

var _heading: Font


func _init(heading: Font) -> void:
	_heading = heading


static func set_impact(view: Dictionary, changing: bool) -> String:
	var protection := Art.set_protection(view)
	if protection.is_empty():
		return ""
	if changing:
		protection += "\nПосле оплаты вещь %s изменится во всех этих наборах. Копии не будет." % ItemUI.number(view)
	if view.get("current_sets") is String:
		protection += "\n" + str(view.current_sets)
	return protection


func show_item(body: VBoxContainer, view: Dictionary, offer: Dictionary, result: String, alternative: String, summary: String) -> void:
	_clear(body, 1)
	var title: HBoxContainer = body.get_node("Heading")
	_clear(title, 1)
	var heading := VBoxContainer.new()
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_theme_constant_override("separation", 1)
	title.add_child(heading)
	_cell(heading, ItemUI.title(view), 20, PAPER, 1, false, true)
	var traits := _row(heading, 20)
	var tint := Color.from_string(view.get("color", ""), MUTED)
	_cell(traits, view.get("quality", ""), 17, tint, 2)
	if not view.get("property", "").is_empty():
		_cell(traits, view.property, 18, PAPER, 3, true)
	if not result.is_empty():
		var receipt := _row(body, 36)
		_cell(receipt, result, 22, GAIN)
		var balances := PackedStringArray()
		for resource: Array in offer.get("resources", []):
			balances.append("%s %s" % [resource[0], resource[1]])
		if not balances.is_empty():
			_cell(receipt, "  ·  ".join(balances), 18, PAPER, 1, true)
		if not summary.is_empty():
			_cell(body, summary, 16, MUTED)
	_cell(body, view.get("details", ""), 17, MUTED)
	var protection := set_impact(view, result.is_empty() and offer.get("allowed") == true)
	if not protection.is_empty():
		_cell(body, protection, 17, GOLD)
	_line(body)
	_stats(body, offer, true)
	if offer.get("worn") is String: _cell(body, offer.worn, 16, MUTED)
	if not alternative.is_empty():
		_cell(body, alternative, 17, GAIN).name = "AlloyOption"
	if offer.get("progression") is String:
		_cell(body, offer.progression, 17, GOLD)
	if result.is_empty() and not offer.get("consequence", "").is_empty():
		_cell(body, offer["consequence"], 18, MUTED)


func show_training(body: VBoxContainer, choice: Dictionary, item_id: String) -> void:
	_clear(body)
	_cell(_row(body, 44), "Тренировка гильдии", 25, GOLD, 1, false, true)
	_notice(body, choice.effect, PAPER)
	_table(body, ["Ресурс", "Есть", "Цена", "Останется"], choice.resources)
	_notice(body, "Вещь №%s не изменится. На её заточку после оплаты не хватит средств." % item_id, WARNING)
	_notice(body, "Платите один раз. Умения для каждого героя выбираются отдельно.", MUTED)


func show_forecast(body: VBoxContainer, offer: Dictionary, salvage: bool,
		reason: String, error: String, sharpened: bool) -> void:
	_clear(body)
	if not error.is_empty():
		_notice(body, error, WARNING)
	var title := _row(body, 45)
	var shortages: Array = offer.get("shortages", [])
	var heading: String = "Разбор" if salvage else offer.get("heading", "Заточка")
	var next_step := not salvage and offer.has("heading") and (sharpened or shortages.has(true))
	if next_step:
		heading = "Следующая " + heading.to_lower()
	_cell(title, heading, 21 if next_step else 24, GOLD, 3, false, true).name = "ForecastHeading"
	if not salvage:
		_cell(title, offer.get("limit", ""), 14, MUTED, 1, true)
	if salvage:
		if not offer.get("consequence", "").is_empty(): _notice(body, offer.consequence, WARNING)
	else:
		_stats(body, offer, false)
		if offer.get("worn") is String: _cell(_row(body, 38), offer.worn, 14, MUTED)
	if not reason.is_empty() and not shortages.has(true) and error.is_empty():
		_notice(body, reason, WARNING)
	var resources: Array = offer.get("resources", [])
	if not resources.is_empty():
		_line(body)
		var label := _cell(_row(body, 48), "Вы получите" if salvage else "Стоимость", 16, PAPER)
		label.add_theme_font_override("font", UI.face("control"))
		_bill(body, resources, shortages, salvage)
	var note: String = offer.get("note", "")
	if not note.is_empty() and note != reason:
		_notice(body, note, MUTED if not reason.is_empty() else GAIN)


func _stats(body: VBoxContainer, offer: Dictionary, full: bool) -> void:
	var stats: Array = offer.get("stats", [])
	if offer.get("context") == "Если надеть":
		_cell(_row(body, 28), offer.context, 16, GOLD)
	for stat: Array in stats:
		if not full:
			if stat[0] == "Ступень" and str(offer.get("heading", "")).ends_with(stat[2]): continue
			if stat[0] == "Атака от вещи" and ["Обычный удар", stat[1], stat[2]] in stats: continue
		var line := _row(body, 36)
		_cell(line, stat[0], 16, MUTED, 4)
		_cell(line, stat[1], 18, PAPER, 2, true).add_theme_font_override("font", UI.face("control"))
		_cell(line, "→", 16, MUTED, 1, true)
		var tone := MUTED if offer.get("shortages", []).has(true) else GAIN
		_cell(line, stat[2], 20, tone, 2, true).add_theme_font_override("font", UI.face("control"))


func _bill(body: VBoxContainer, rows: Array, shortages: Array, salvage: bool) -> void:
	for row: Array in rows:
		if row[1].length() > 8 or row[2].length() > 8 or row[3].length() > 13 or Finish.texture(row[0]) == null:
			_table(body, ["Ресурс", "Есть", "Выход" if salvage else "Цена", "Итог"], rows, shortages)
			return
	var bill := _row(body, 58)
	for i in rows.size():
		var values: Array = rows[i]
		var missing: bool = i < shortages.size() and shortages[i]
		if i: bill.add_child(UI.rule(true))
		var group := UI.column(2)
		group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bill.add_child(group)
		var price := UI.row(7)
		price.alignment = BoxContainer.ALIGNMENT_CENTER
		group.add_child(price)
		var icon := TextureRect.new()
		icon.texture = Finish.texture(values[0])
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size = Vector2(30,30)
		price.add_child(icon)
		var amount := UI.label(values[2], "number", UI.TITLE)
		amount.accessibility_name = values[0] + " · " + values[2]
		amount.add_theme_font_override("font", UI.face("control"))
		amount.add_theme_font_size_override("font_size", 24)
		price.add_child(amount)
		var caption: String = values[3] if missing else ("Станет " if salvage else "Останется ") + values[3]
		var rest := _cell(group, caption, 14, WARNING if missing else MUTED)
		rest.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		group.tooltip_text = values[0] + " · в запасе " + values[1]


static func fit(body: Control, compact: bool, comparison := false) -> void:
	for row: HBoxContainer in body.find_children("*", "HBoxContainer", true, false):
		if not row.has_meta("line_height"): continue
		var height: int = row.get_meta("line_height")
		var minimum := 48 if height == 58 else (28 if height >= 44 else 22)
		var line := minimum if compact else height
		# Уплотняем только отступы. Текст и значки сохраняют свой минимум.
		if comparison and height != 58:
			line = 20 if compact else roundi(height * 0.8)
		row.custom_minimum_size.y = line
	for label: Label in body.find_children("*", "Label", true, false):
		if not label.has_meta("points"): continue
		var points: int = label.get_meta("points")
		label.add_theme_constant_override("line_spacing", 1 if compact else 3)
		var cap := 16 if label.name == "ForecastHeading" and points == 21 else 18
		label.add_theme_font_size_override(&"font_size", clampi(points, 14, cap) if compact else points)


func _clear(body: Container, keep := 0) -> void:
	while body.get_child_count() > keep:
		var old := body.get_child(keep)
		body.remove_child(old)
		old.queue_free()


func _row(body: Container, height: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.set_meta("line_height", height)
	row.add_theme_constant_override(&"separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(row)
	return row


func _cell(parent: Container, value: String, points: int, tint: Color,
		weight := 1, right := false, heading := false) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if right:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_stretch_ratio = weight
	label.set_meta("points", points)
	label.add_theme_color_override(&"font_color", tint)
	if heading:
		label.add_theme_font_override(&"font", _heading)
	parent.add_child(label)
	return label


func _line(body: VBoxContainer) -> void:
	var line := ColorRect.new()
	line.custom_minimum_size.y = 1
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.color = RULE
	body.add_child(line)


func _notice(body: VBoxContainer, message: String, tint: Color) -> void:
	var row := _row(body, 46)
	_cell(row, message, 17, tint)


func _table(body: VBoxContainer, headers: Array, rows: Array, shortages: Array = []) -> void:
	var costs := headers.size() == 4
	var weights := [26, 18, 19, 37] if costs else [55, 20, 25]
	var stacked := false
	for values: Array in rows:
		for index in range(1, headers.size()):
			var value: String = values[index]
			var capacity := 13 if costs and index == 3 else 8
			if value.length() > capacity:
				stacked = true
	if not stacked:
		var panel := PanelContainer.new()
		var style := StyleBoxFlat.new()
		style.bg_color = BAND
		style.expand_margin_left = 12.0
		style.expand_margin_right = 12.0
		panel.add_theme_stylebox_override(&"panel", style)
		body.add_child(panel)
		var header := _row(panel, 38)
		for index in headers.size():
			_cell(header, headers[index], 17, MUTED, weights[index], index > 0)
	elif not costs:
		_notice(body, headers[0], MUTED)
	for n in rows.size():
		var values: Array = rows[n]
		var row := _row(body, 36)
		_cell(row, values[0], 19, PAPER, weights[0])
		for index in range(1, headers.size()):
			if stacked:
				row = _row(body, 34)
				_cell(row, headers[index], 17, MUTED, 1)
			var tint := PAPER
			if costs and index == 3 and n < shortages.size() and shortages[n]:
				tint = WARNING
			elif costs and index == 2:
				tint = GOLD
			elif not costs and index == 2:
				tint = MUTED if shortages.has(true) else GAIN
			var points := 18 if tint == WARNING else 21
			_cell(row, values[index], points, tint, 2 if stacked else weights[index], true)
		_line(body)
