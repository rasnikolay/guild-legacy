extends RefCounted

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


func show_item(body: VBoxContainer, view: Dictionary, offer: Dictionary, result: String, alternative: String) -> void:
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
		_cell(receipt, result, 22, GAIN).name = "SharpenResult"
		var balances := PackedStringArray()
		for resource: Array in offer.get("resources", []):
			balances.append("%s %s" % [resource[0], resource[1]])
		if not balances.is_empty():
			_cell(receipt, "  ·  ".join(balances), 18, PAPER, 1, true)
	_cell(body, view.get("details", ""), 17, MUTED)
	var protection := set_impact(view, result.is_empty() and offer.get("allowed") == true)
	if not protection.is_empty():
		_cell(body, protection, 17, GOLD)
	_line(body)
	if not alternative.is_empty():
		_cell(body, alternative, 17, GAIN).name = "AlloyOption"
	if offer.get("training") is Dictionary:
		_cell(body, offer.training.summary, 19, GOLD)
		_cell(body, offer.training.effect, 17, PAPER)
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
	var title := _row(body, 44)
	var shortages: Array = offer.get("shortages", [])
	var heading: String = "Разбор" if salvage else offer.get("heading", "Заточка")
	var next_step := not salvage and offer.has("heading") and (sharpened or shortages.has(true))
	if next_step:
		heading = "Следующая " + heading.to_lower()
	_cell(title, heading, 22 if next_step else 26, PAPER, 5, false, true).name = "ForecastHeading"
	if not salvage:
		_cell(title, offer.get("limit", ""), 17, GOLD, 2, true)
	var stats: Array = offer.get("stats", [])
	if salvage and not offer.get("consequence", "").is_empty():
		_notice(body, offer["consequence"], WARNING)
	elif not stats.is_empty():
		if offer.get("worn") is String:
			_cell(body, offer.worn, 17, MUTED)
		_table(body, [offer.get("context", ""), "До", "После"], stats, shortages)
	if not reason.is_empty() and not shortages.has(true):
		_notice(body, reason, WARNING)
	var resources: Array = offer.get("resources", [])
	if not resources.is_empty():
		var caption := _row(body, 44)
		var cost := "Цена следующей заточки" if next_step else "Цена заточки"
		_cell(caption, "Вы получите" if salvage else cost, 22, PAPER, 1, false, true)
		var headers := ["Ресурс", "Было", "Выход", "Станет"] if salvage else [
			"Ресурс", "Есть", "Цена", "Итог" if shortages.has(true) else "Останется"
		]
		_table(body, headers, resources, shortages)
	var note: String = offer.get("note", "")
	if not note.is_empty():
		_notice(body, note, MUTED if not reason.is_empty() else GAIN)


static func fit(body: Control, compact: bool) -> void:
	for row: HBoxContainer in body.find_children("*", "HBoxContainer", true, false):
		if not row.has_meta("line_height"): continue
		var height: int = row.get_meta("line_height")
		row.custom_minimum_size.y = (24 if height >= 44 else 20) if compact else height
	for label: Label in body.find_children("*", "Label", true, false):
		var points: int = label.get_meta("points", 17)
		label.add_theme_constant_override("line_spacing", 1 if compact else 3)
		label.add_theme_font_size_override(&"font_size", clampi(points - 2, 15, 18) if compact else points)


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
