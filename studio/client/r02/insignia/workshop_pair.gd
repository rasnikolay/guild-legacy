extends Control

const Art := preload("res://r02/gear/art.gd")
const Amount := preload("res://r02/insignia/goal_strip.gd")
const MATERIALS := ["gold", "metal", "alloy"]
const LABELS := ["Учёба", "Каждая заточка", "После трат"]
const UNITS := ["золото", "металл", "сплав"]

var _title := ""
var _groups: Array[PackedStringArray] = []


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	focus_mode = FOCUS_NONE
	size = Vector2(638, 56)
	hide()


# The host checks the active item and campaign. Only a common price can
# be shown per piece, and only a common reward can describe either road.
func present(plan: Dictionary) -> void:
	hide()
	_title = ""
	_groups.clear()
	accessibility_description = ""
	if (plan.get("pair") != "guard" or not plan.get("parts") is Array or plan.parts.size() != 2
			or not plan.get("study") is Dictionary or plan.study.get("id") != "pair_study"
			or not plan.get("routes") is Array or plan.routes.size() != 2):
		return
	for key in ["campaign_id", "revision", "hero_id", "item_id"]:
		if not plan.get(key) is String or plan[key].is_empty():
			return
	if Amount._amount(plan, "preset") not in [0, 1]:
		return
	var ids := PackedStringArray()
	var price := PackedStringArray()
	for part in plan.parts:
		var id := Amount._credited(part, "item_id")
		if (id.is_empty() or id == "0" or id in ids or id == plan.get("item_id")
				or Amount._amount(part, "level") != 0):
			return
		ids.append(id)
		var cost := _cost(part, MATERIALS)
		if cost.is_empty() or (not price.is_empty() and cost != price):
			return
		price = cost
	var study := _cost(plan.study, ["gold", "metal"])
	if study.is_empty():
		return
	var reward := -1
	var roads: Array[int] = []
	for route in plan.routes:
		var gold := Amount._amount(route, "gold")
		var road := Amount._amount(route, "route_id")
		if (road < 0 or road in roads or Amount._amount(route, "difficulty") < 0
				or Amount._amount(route, "grant_version") < 0 or gold <= 0
				or (reward >= 0 and gold != reward)):
			return
		roads.append(road)
		reward = gold
	var left := PackedStringArray()
	for kind in MATERIALS:
		var value := Amount._credited(plan.get("remaining"), kind)
		if (value.is_empty() or Amount._credited(plan.get("after_win"), kind).is_empty()
				or Amount._credited(plan.get("after_study"), kind).is_empty()):
			return
		left.append(value)
	_title = "Связка «Защита» · №%s и №%s · при победе +%d золота" % [ids[0], ids[1], reward]
	_groups = [study, price, left]
	var art := Art.new(self)
	if size.x < 638 or size.y < 56 or art.width(_title, 19) > 592 or not _layout(art, false):
		_groups.clear()
		_title = ""
		return
	var lines := PackedStringArray([_title])
	for i in 3:
		var amounts := PackedStringArray()
		for j in _groups[i].size():
			amounts.append(UNITS[j] + " " + _groups[i][j])
		lines.append(LABELS[i] + " · " + ", ".join(amounts))
	accessibility_description = "\n".join(lines)
	queue_redraw()
	show()


static func _cost(row: Dictionary, keys: Array) -> PackedStringArray:
	var values := PackedStringArray()
	for key in keys:
		var value := Amount._amount(row, key)
		if value <= 0:
			return PackedStringArray()
		values.append(str(value))
	return values


func _layout(art: Art, paint: bool) -> bool:
	var x := 8.0
	for i in 3:
		if paint:
			art.caption(x, 48, LABELS[i], 17, Art.SOFT)
		x += art.width(LABELS[i], 17) + 5
		for j in _groups[i].size():
			var value: String = _groups[i][j]
			if paint:
				art.caption(x, 48, value, 18, Art.PAPER if i == 2 else Art.GOLD)
			x += art.width(value, 18) + 1
			if paint:
				draw_texture_rect(Art.material(MATERIALS[j]), Rect2(x, 31, 20, 20), false)
			x += 24
		x += 12
	return x - 16 <= 630


func _draw() -> void:
	if _groups.is_empty():
		return
	var art := Art.new(self)
	draw_rect(Rect2(0, 0, 638, 56), Color("#0c1921"))
	draw_texture_rect(Art.material("guard"), Rect2(7, 2, 24, 24), false)
	art.caption(36, 21, _title, 19, Art.PAPER)
	_layout(art, true)
