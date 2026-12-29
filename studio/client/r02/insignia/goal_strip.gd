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
var _bar_start := 0.0
var _bar_end := 0.0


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
	if amount.length() > 1 and amount.begins_with("0"):
		return ""
	for code in amount.to_utf8_buffer():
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
		var raw: Variant = focus.have.get(key) if focus.get("have") is Dictionary else null
		# JSON may already have rounded the upper digits of a u64 balance.
		var surplus: bool = raw is float and is_finite(raw) and raw > 9007199254740991 and price <= 9007199254740991
		if surplus and left == 0:
			stock = price
		if left < 0 or left > price or stock < 0 or left != maxi(price - stock, 0):
			return false
		var future := _amount(after, key)
		var gain := _amount(payout, key)
		if future > left or (gain >= 0 and future != maxi(0, left - gain)):
			future = -1
		var paid := _credited(focus.get("contribution"), key)
		var name_text: String = MATERIALS[key]
		var amount := "не менее %d" % price if surplus else str(stock)
		var line := "%s · в казне %s из %d · осталось добыть %d" % [name_text, amount, price, left]
		if future >= 0:
			line += " · после победы останется добыть %d" % future
		if not paid.is_empty():
			line += " · подтверждённый вклад %s" % paid
		lines.append(line)
		rows.append({"kind":key, "price":price, "stock":stock, "surplus":surplus, "left":left,
				"future":future, "paid":paid})
	if rows.is_empty() or not (_fit(rows, false) or _fit(rows, true)):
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


func _fit(rows: Array[Dictionary], short: bool) -> bool:
	var font := get_theme_default_font()
	var stock_width := 0.0
	var result_width := 0.0
	var credit_width := 0.0
	for row in rows:
		var material: String = MATERIALS[row.kind]
		row.balance = "%s %d/%d" % [material, row.stock, row.price]
		if row.surplus or (short and row.stock > row.price):
			row.balance = "%s ≥ %d" % [material, row.price]
		row.need = "Ещё %d" % row.left if row.left > 0 else "Хватает"
		if row.future >= 0 and row.left > 0:
			row.need += " → %d при победе" % row.future
		row.credit = ""
		if not row.paid.is_empty():
			row.credit = "Вклад " + str(row.paid)
			if short and row.paid.length() > 6:
				row.credit = "Есть вклад"
		stock_width = maxf(stock_width, font.get_string_size(row.balance,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x)
		result_width = maxf(result_width, font.get_string_size(row.need,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x)
		credit_width = maxf(credit_width, font.get_string_size(row.credit,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x)
	_bar_start = ceilf(218 + stock_width + 12)
	_bar_end = floorf(size.x - 22 - result_width - credit_width - (14 if credit_width > 0 else 0))
	return _bar_end - _bar_start >= 60


func _row(row: Dictionary, y: int) -> void:
	var font := get_theme_default_font()
	draw_string(font, Vector2(218,y+6), row.balance, HORIZONTAL_ALIGNMENT_LEFT,-1,17,PAPER)
	draw_string(font, Vector2(_bar_end+12,y+6), row.need, HORIZONTAL_ALIGNMENT_LEFT,-1,17,LIGHT)
	if not row.credit.is_empty():
		draw_string(font,Vector2(218,y+6),row.credit,HORIZONTAL_ALIGNMENT_RIGHT,size.x-228,17,CREDIT)
	# The solid segment only reflects the treasury, never the tracked income.
	var span := _bar_end - _bar_start
	var filled := floorf(span * float(row.price - row.left) / row.price)
	if row.left > 0:
		filled = minf(filled, span - 1)
	draw_rect(Rect2(_bar_start-1,y-7,span+2,14), Color("73929b"))
	draw_rect(Rect2(_bar_start,y-6,span,12), INK)
	if filled > 0:
		draw_rect(Rect2(_bar_start,y-6,filled,12), CREDIT)
		draw_line(Vector2(_bar_start,y-4),Vector2(_bar_start+filled,y-4),PAPER,1)
	if row.future < 0 or row.future >= row.left:
		return
	var end := _bar_start + floorf(span * float(row.price - row.future) / row.price)
	if row.future > 0:
		end = minf(end, _bar_end - 1)
	var start := _bar_start + filled
	if end <= start:
		return
	# Clip the first and last strokes to the conditional portion.
	var x := start - 4
	while x < end:
		var a := maxf(start, x)
		var b := minf(end, x+5)
		draw_line(Vector2(a,y+5-2*(a-x)),Vector2(b,y+5-2*(b-x)),LIGHT,1.8,true)
		x += 6
