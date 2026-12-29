extends Control

const Art := preload("res://r02/gear/art.gd")
const Marks := preload("res://r02/insignia/marks.gd")
const CAPTIONS := ["Сейчас", "После подтверждения"]

var _ids := PackedStringArray()
var _titles := PackedStringArray()


func _init() -> void:
	size = Vector2(594, 64)
	mouse_filter = MOUSE_FILTER_IGNORE
	focus_mode = FOCUS_NONE
	hide()


# The host supplies the current fitting only while its pair button is hidden.
# Identical equipment and skills can still change the effective pair.
func present(offer: Dictionary, exchange := false) -> bool:
	hide()
	_ids.clear()
	_titles.clear()
	accessibility_name = ""
	accessibility_description = ""
	if not exchange and (offer.get("save") != false or offer.get("replacement", false) != false):
		return false
	if size.x < 594 or size.y < 64:
		return false
	var art := Art.new(self)
	var sides: Array = [offer.get("pair_before"), offer.get("pair_after")]
	for i in 2:
		var side: Variant = sides[i]
		if not side is Dictionary or side.get("id") not in ["guard", "tempo", "none"]:
			return false
		for key in ["title", "effect"]:
			if not side.get(key) is String or side[key].strip_edges().is_empty():
				return false
		if "\n" in side.title or "\r" in side.title or art.width(side.title, 22) > 208:
			return false
		if art.width(CAPTIONS[i], 17) > 208:
			return false
	# In an exchange the unchanged participant supplies the other half
	# of the comparison. A standalone fitting still hides equal pairs.
	var unchanged: bool = sides[0].id == sides[1].id
	if unchanged and (not exchange or sides[0] != sides[1]):
		return false
	var lines := PackedStringArray()
	for i in 2:
		var side: Dictionary = sides[i]
		_ids.append(side.id)
		_titles.append(side.title)
		lines.append("%s · %s. %s" % [CAPTIONS[i], side.title, side.effect])
	accessibility_name = "Связка без изменений" if unchanged else "Смена связки"
	accessibility_description = "\n".join(lines)
	show()
	queue_redraw()
	return true


func _draw() -> void:
	if _ids.is_empty():
		return
	var art := Art.new(self)
	draw_rect(Rect2(0, 0, 594, 64), Art.INK)
	for i in 2:
		var x := 8 + 300 * i
		var seal := Rect2(x, 8, 48, 48)
		if i == 0:
			draw_rect(seal, Art.SLATE)
			draw_rect(seal, Art.GOLD, false, 2)
		else:
			for corner: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN, Vector2.ONE]:
				var at: Vector2 = seal.position + seal.size * corner
				var inward: Vector2 = Vector2.ONE - 2.0 * corner
				draw_line(at, at + Vector2(13 * inward.x, 0), Art.GOLD, 2)
				draw_line(at, at + Vector2(0, 13 * inward.y), Art.GOLD, 2)
		var icon := Marks.texture(_ids[i])
		if icon != null:
			draw_texture_rect(icon, seal.grow(-3), false)
		else:
			draw_line(seal.get_center() - Vector2(10, 0), seal.get_center() + Vector2(10, 0), Art.PAPER, 3)
		var caption: String = "Без изменений" if i == 1 and _ids[0] == _ids[1] else CAPTIONS[i]
		art.caption(x + 60, 23, caption, 17, Art.SOFT)
		art.caption(x + 60, 50, _titles[i], 22)
	draw_polyline(PackedVector2Array([Vector2(285, 23), Vector2(294, 32), Vector2(285, 41)]), Art.GOLD, 3, true)
