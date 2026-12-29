extends Control

# The host resolves the selected hero, preset and item before passing one
# Review. Never combine choices or infer a slot from the order of the rows.
const Art := preload("res://r02/gear/art.gd")
const Amount := preload("res://r02/insignia/goal_strip.gd")
const MATERIALS := ["gold", "metal", "alloy"]
const UNITS := ["золото", "металл", "сплав"]
const MINT := Color("#a8e7cb")

var _gap := PackedStringArray()
var _goal := ""
var _wide := false
var _slot := -1
var _cost := PackedStringArray()
var _left := PackedStringArray()


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	focus_mode = FOCUS_NONE
	size = Vector2(776, 68)
	hide()


func present(choice: Dictionary) -> bool:
	hide()
	_gap.clear()
	_goal = ""
	_wide = false
	_slot = -1
	_cost.clear()
	_left.clear()
	accessibility_description = ""
	var id := Amount._credited(choice, "item_id")
	if id.is_empty() or id == "0" or size.x < 776 or size.y < 68:
		return false
	var cost := PackedStringArray()
	var left := PackedStringArray()
	for key in MATERIALS:
		var price := Amount._amount(choice, key)
		var remaining := Amount._credited(choice.get("remaining"), key)
		if price <= 0 or remaining.is_empty():
			return false
		cost.append(str(price))
		left.append(remaining)
	var art := Art.new(self)
	# Large balances get a whole line. Never round a wire string or trim digits.
	_wide = _width(art, left, 20) > 214
	if _width(art, cost, 20) > 184 or (_wide and _width(art, left, 17) > 660):
		return false
	if choice.has("slot"):
		var slot := Amount._amount(choice, "slot")
		if slot not in [1, 3]:
			return false
		_slot = slot
	var description: String = "Заточка №%s · цена %s. После этой заточки останется %s." % [
		id, _describe(cost), _describe(left)]
	var focus: Variant = choice.get("focus")
	if focus is Dictionary and focus.get("id") is String and not focus.id.is_empty():
		var gold := Amount._amount(focus, "missing_gold")
		var metal := Amount._amount(focus, "missing_metal")
		if gold >= 0 and metal >= 0:
			var gap := PackedStringArray([str(gold), str(metal)])
			if _width(art, gap, 20) > 250:
				return false
			_gap = gap
			_goal = "До цели гильдии"
			var title: Variant = choice.get("focus_title")
			if title is String and not title.strip_edges().is_empty() and not title.contains("\n"):
				_goal = "До цели «%s»" % title.strip_edges()
			if gold == 0 and metal == 0:
				description += " %s после заточки средств хватает." % _goal
			else:
				description += " %s после заточки не хватает · %s." % [_goal, _describe(_gap)]
			if art.width(_goal, 18) > 250 or _wide:
				_goal = "До цели гильдии"
	_cost = cost
	_left = left
	accessibility_description = description
	queue_redraw()
	show()
	return true


static func _describe(values: PackedStringArray) -> String:
	var words := PackedStringArray()
	for i in values.size():
		words.append(UNITS[i] + " " + values[i])
	return ", ".join(words)


static func _width(art: Art, values: PackedStringArray, px: int) -> float:
	var width := 0.0
	for value in values:
		width += art.width(value, px) + 36
	return width - 8


func _amounts(art: Art, values: PackedStringArray, x: float, y: float, px: int, tint: Color) -> void:
	for i in values.size():
		draw_texture_rect(Art.material(MATERIALS[i]), Rect2(x, y - 19, 24, 24), false)
		art.caption(x + 28, y, values[i], px, tint)
		x += 36 + art.width(values[i], px)


func _draw() -> void:
	if _cost.is_empty():
		return
	var art := Art.new(self)
	draw_rect(Rect2(0, 0, 776, 68), Color("#0c1921"))
	if _wide:
		art.caption(10, 24, "Цена", 18, Art.PAPER)
		_amounts(art, _cost, 76, 24, 20, Art.GOLD)
		if not _gap.is_empty():
			art.caption(278, 24, _goal, 18, Art.PAPER)
			_amounts(art, _gap, 516, 24, 20, Art.GOLD)
		art.caption(10, 56, "Останется", 17, Art.PAPER)
		_amounts(art, _left, 106, 56, 17, MINT)
		return
	if _slot >= 0:
		art.icon(Vector2(34, 34), _slot, {"slot":_slot}, 26)
	else:
		draw_texture_rect(Art.material("sharpen"), Rect2(14, 14, 40, 40), false)
	art.caption(76, 23, "Цена заточки", 18, Art.PAPER)
	_amounts(art, _cost, 76, 53, 20, Art.GOLD)
	draw_line(Vector2(268, 9), Vector2(268, 59), Color("#53686d"))
	art.caption(278, 23, "Останется", 18, Art.PAPER)
	_amounts(art, _left, 278, 53, 20, MINT)
	if not _gap.is_empty():
		draw_line(Vector2(504, 9), Vector2(504, 59), Color("#53686d"))
		art.caption(516, 23, _goal, 18, Art.PAPER)
		_amounts(art, _gap, 516, 53, 20, Art.GOLD)
