extends Control

# The host resolves the selected hero, preset and item before passing one
# Review. Never combine choices or infer a slot from the order of the rows.
const Art := preload("res://r02/gear/art.gd")
const Amount := preload("res://r02/insignia/goal_strip.gd")
const MATERIALS := ["gold", "metal", "alloy"]
const UNITS := ["золото", "металл", "сплав"]
const MINT := Color("#a8e7cb")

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
	if _width(art, cost, 20) > 184 or _width(art, left, 20) > 214:
		return false
	if choice.has("slot"):
		var slot := Amount._amount(choice, "slot")
		if slot not in [1, 3]:
			return false
		_slot = slot
	_cost = cost
	_left = left
	accessibility_description = "Заточка №%s · цена %s. После этой заточки останется %s." % [
		id, _describe(cost), _describe(left)]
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
	if _slot >= 0:
		art.icon(Vector2(34, 34), _slot, {"slot":_slot}, 26)
	else:
		draw_texture_rect(Art.material("sharpen"), Rect2(14, 14, 40, 40), false)
	art.caption(76, 23, "Цена заточки", 18, Art.PAPER)
	_amounts(art, _cost, 76, 53, 20, Art.GOLD)
	draw_line(Vector2(268, 9), Vector2(268, 59), Color("#53686d"))
	art.caption(278, 23, "После этой заточки", 18, Art.PAPER)
	_amounts(art, _left, 278, 53, 20, MINT)
