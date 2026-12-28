extends Panel

const Opening := preload("res://r02/insignia/opening.gd")
var button := Button.new()
var item_id := ""
var _price := Label.new()
var _single := Opening.new()
var _group := Label.new()
var _strike := Label.new()


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#18303a")
	add_theme_stylebox_override("panel", style)
	_place(_price, Rect2(16, 6, 350, 104))
	_place(_single, Rect2(380, 6, 560, 66))
	_place(_group, Rect2(380, 6, 560, 66))
	_place(_strike, Rect2(380, 76, 560, 32))
	_place(button, Rect2(956, 32, 228, 52))
	button.text = "Открыть кузницу"
	button.add_theme_font_size_override("font_size", 17)
	_price.add_theme_color_override("font_color", Color("#ffda99"))
	_strike.add_theme_color_override("font_color", Color("#bdcfd2"))
	reset()


func _place(node: Control, rect: Rect2) -> void:
	add_child(node)
	node.position = rect.position
	node.size = rect.size
	if node is Label:
		node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		node.add_theme_font_size_override("font_size", 16)


func reset() -> void:
	hide()
	item_id = ""
	button.hide()
	_single.present({})
	_group.text = ""
	_price.text = ""
	_strike.text = ""


func present(offer: Variant, room: int, enabled: bool) -> void:
	reset()
	if not offer is Dictionary or not offer.get("item_id") is String or offer.item_id.is_empty():
		return
	if not offer.get("before") is Dictionary or not offer.get("after") is Dictionary:
		return
	if not offer.has_all(["level", "next_level", "gold", "metal", "affordable", "missing_gold", "missing_metal"]):
		return
	if not offer.before.has_all(["opening", "shielded"]) or not offer.after.has_all(["opening", "shielded"]):
		return
	if not _valid(offer.before.opening, room) or not _valid(offer.after.opening, room):
		return
	var a: Dictionary = offer.before.opening
	var b: Dictionary = offer.after.opening
	if a.remaining.size() != b.remaining.size():
		return
	var values := PackedStringArray()
	for i in a.remaining.size():
		var old: Dictionary = a.remaining[i]
		var new_row: Dictionary = b.remaining[i]
		if old.id != new_row.id:
			return
		values.append("№%d  %d→%d" % [old.id, old.hp, new_row.hp])
	_group.visible = values.size() > 1
	if _group.visible:
		_group.text = "Прогноз после залпа · зал %d · щит %d → %d\nЗдоровье  %s" % [
			room, a.shield, b.shield, "   ".join(values)]
	elif not _single.present(a, b):
		return
	_strike.text = "Обычный удар по цели со щитом · %d → %d" % [offer.before.shielded, offer.after.shielded]
	item_id = offer.item_id
	_price.text = "Надетый клинок №%s · +%d → +%d\nЦена · %d золота, %d металла" % [
		item_id, offer.level, offer.next_level, offer.gold, offer.metal]
	if not offer.affordable:
		_price.text += "\nНе хватает · %d золота, %d металла" % [offer.missing_gold, offer.missing_metal]
	button.visible = enabled
	show()


static func _valid(opening: Variant, room: int) -> bool:
	if not opening is Dictionary or opening.get("room") != room or not opening.get("remaining") is Array:
		return false
	var seen := []
	var shield := 0
	for row in opening.remaining:
		if not row is Dictionary or not row.has_all(["id", "hp", "shield"]) or row.id in seen:
			return false
		if row.hp < 0 or row.shield < 0:
			return false
		seen.append(row.id)
		shield += int(row.shield)
	return not seen.is_empty() and seen.size() <= 5 and opening.get("shield") == shield
