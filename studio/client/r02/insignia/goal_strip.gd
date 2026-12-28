extends Control
## Только актуальная цель из того же ответа, что и осматриваемый путь.
## Вклад уже учтён казной. Его не добавляем ни к запасу, ни к прогнозу.
const Ledger := preload("res://r02/insignia/ledger.gd")
const MATERIALS := {"gold":"Золото", "metal":"Металл"}
const PAPER := Color("fff0d4")
const LIGHT := Color("ffdb8d")
const CREDIT := Color("a8e7cb")
const INK := Color("0b1923")
var _title := Label.new()
var _rows: Array[Dictionary] = []


func _init() -> void:
	size = Vector2(792,58)
	mouse_filter = MOUSE_FILTER_IGNORE
	clip_contents = true
	_title.position = Vector2(8,2)
	_title.size = Vector2(166,54)
	_title.mouse_filter = MOUSE_FILTER_IGNORE
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title.max_lines_visible = 2
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title.add_theme_font_size_override("font_size",17)
	_title.add_theme_color_override("font_color",LIGHT)
	add_child(_title)
	hide()


static func _amount(data: Variant, key: String) -> int:
	if not data is Dictionary:
		return -1
	var value: Variant = data.get(key)
	if value is int and value >= 0:
		return value
	if value is float and value >= 0 and value <= 9007199254740991 and floorf(value) == value:
		return int(value)
	return -1


static func _credited(data: Variant, key: String) -> String:
	# Totals can exceed signed 64-bit range. Never parse them as floats.
	if not data is Dictionary:
		return ""
	var amount: Variant = data.get(key)
	if not amount is String or amount.is_empty() or amount.length() > 39:
		return ""
	for code in amount.to_ascii_buffer():
		if code < 48 or code > 57:
			return ""
	return amount


func present(focus: Dictionary, route: Dictionary = {}) -> bool:
	hide()
	_rows.clear()
	_title.text = ""
	accessibility_description = ""
	if size.x < 752 or size.y < 58 or focus.get("selected") == true:
		return false
	if not focus.get("id") is String or focus.id.is_empty():
		return false
	if not focus.get("title") is String or focus.title.strip_edges().is_empty():
		return false
	var payout: Variant = route.get("payout") if route.get("unlocked") == true else null
	var after: Variant = payout.get("missing_after") if payout is Dictionary else null
	var rows: Array[Dictionary] = []
	var lines := PackedStringArray(["Цель · " + str(focus.title)])
	for key: String in MATERIALS:
		var price := _amount(focus.get("cost"), key)
		if price < 0:
			return false
		if price == 0:
			continue
		var stock := _amount(focus.get("have"), key)
		var left := _amount(focus.get("missing"), key)
		if left < 0 or left > price or stock < 0 or left != maxi(price - stock, 0):
			return false
		var future := _amount(after, key)
		if future > left:
			future = -1
		var paid := _credited(focus.get("contribution"), key)
		var name_text: String = MATERIALS[key]
		var line := "%s · в казне %d из %d · осталось добыть %d" % [name_text, stock, price, left]
		if future >= 0:
			line += " · после победы останется добыть %d" % future
		if not paid.is_empty():
			line += " · подтверждённый вклад %s" % paid
		lines.append(line)
		rows.append({"kind":key, "price":price, "stock":stock, "left":left,
				"future":future, "paid":paid})
	if rows.is_empty():
		return false
	_rows = rows
	_title.text = focus.title
	accessibility_description = "\n".join(lines)
	queue_redraw()
	show()
	return true


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size), INK)
	draw_line(Vector2(179,5),Vector2(179,53),Color("6d7f7e"),1)
	for i in _rows.size():
		var row := _rows[i]
		var y := 29 if _rows.size() == 1 else 15 + i * 28
		Ledger.mark(self,Vector2(199,y),row.kind,false)
		_row(row,y)


func _row(row: Dictionary, y: int) -> void:
	var font := get_theme_default_font()
	var stock := "%s %d/%d" % [MATERIALS[row.kind],row.stock,row.price]
	var need := "Нужно %d" % row.left if row.left > 0 else "Хватает"
	if row.future >= 0 and row.left > 0:
		need += " · при победе %d" % row.future
	var credit := "Вклад %s" % row.paid if not row.paid.is_empty() else ""
	var width := size.x - 228
	var line := "   ".join(PackedStringArray([stock,need,credit])).strip_edges()
	if font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x > width:
		# Do not clip a number in the middle or imply that stock is a grant.
		if row.stock > row.price:
			stock = "%s ≥ %d" % [MATERIALS[row.kind],row.price]
		if not credit.is_empty():
			credit = "Есть вклад" if row.paid != "0" else "Вклад 0"
	var pos := Vector2(218,y+6)
	draw_string(font,pos,stock,HORIZONTAL_ALIGNMENT_LEFT,-1,17,PAPER)
	pos.x += font.get_string_size(stock,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x + 14
	draw_string(font,pos,need,HORIZONTAL_ALIGNMENT_LEFT,-1,17,LIGHT)
	if not credit.is_empty():
		draw_string(font,Vector2(218,y+6),credit,HORIZONTAL_ALIGNMENT_RIGHT,width,17,CREDIT)
