extends Control

const Art := preload("res://r02/gear/art.gd")
const Marks := preload("res://r02/insignia/marks.gd")
const Amount := preload("res://r02/insignia/goal_strip.gd")

var _shares := PackedInt32Array()


func _init() -> void:
	size = Vector2(176, 76)
	mouse_filter = MOUSE_FILTER_IGNORE
	focus_mode = FOCUS_NONE
	hide()


# The sheet checks the dispatch mode. Keep neither the route nor a goal key
# when its selection changes. Both shares come from the same reward table.
func present(route: Dictionary, index := -1) -> bool:
	hide()
	_shares.clear()
	accessibility_description = ""
	var pay: Variant = route.get("payout")
	if not pay is Dictionary or pay.get("check_salvage") != true:
		return false
	var left: Variant = pay.get("missing_after")
	if Amount._amount(left, "gold") != 0 or Amount._amount(left, "metal") != 1:
		return false
	var rows: Variant = route.get("loot")
	if not rows is Array or rows.size() != 2 or index not in [0, 1]:
		return false
	for row: Variant in rows:
		if not row is Dictionary:
			return false
		for field in ["goal_key", "goal_name"]:
			if not row.get(field) is String or row[field].strip_edges().is_empty():
				return false
	var target: Dictionary = rows[index]
	var other: Dictionary = rows[1 - index]
	if target.goal_key == other.goal_key or target.goal_name == other.goal_name:
		return false
	var wanted := Amount._amount(target, "percent")
	var alternate := Amount._amount(other, "percent")
	if wanted <= 0 or wanted >= 100 or alternate <= 0 or alternate >= 100 or wanted + alternate != 100:
		return false
	_shares = PackedInt32Array([wanted, alternate])
	accessibility_description = "При победе вы получите одну вещь. Цель · %s · %d%%. Другая вещь · %s · %d%%." % [
		target.goal_name, wanted, other.goal_name, alternate]
	show()
	queue_redraw()
	return true


func _draw() -> void:
	if _shares.is_empty():
		return
	var art := Art.new(self)
	draw_texture_rect(Marks.texture("focus"), Rect2(16, 0, 22, 22), false)
	art.caption(44, 17, "При победе", 17)
	for i in 2:
		var x := 44 + 88 * i
		art.caption(x, 38, "Цель" if i == 0 else "Другая", 16, Art.SOFT, HORIZONTAL_ALIGNMENT_CENTER)
		art.caption(x, 60, "%d%%" % _shares[i], 20, Art.PAPER, HORIZONTAL_ALIGNMENT_CENTER)
	draw_line(Vector2(88, 27), Vector2(88, 60), Art.STEEL, 1)
	# One pool. The solid and hollow spans share a boundary even at 50/50.
	var boundary := 4 + roundi(168.0 * _shares[0] / 100.0)
	draw_rect(Rect2(4, 66, boundary - 4, 8), Art.GOLD)
	draw_rect(Rect2(boundary, 66, 172 - boundary, 8), Art.SOFT, false, 1)
