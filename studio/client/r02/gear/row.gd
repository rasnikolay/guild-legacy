extends Button

const ItemUI := preload("res://r02/gear/item_ui.gd")
const Art := preload("res://r02/gear/art.gd")

var _slot: int
var _title: String
var _item: Dictionary
var _marked: bool


func configure(slot: int, title: String, item: Dictionary, marked: bool) -> void:
	_slot = slot
	_title = title
	_item = item
	_marked = marked
	tooltip_text = title if item.is_empty() else "%s  %s  %s\n%s · %s" % [
		item.get("name", ""), item.get("rank", ""), ItemUI.number(item), item.get("quality", ""), item.get("stat", "")]
	if item.get("pinned", false):
		tooltip_text += "\nЗакреплено · защита от разбора"
	var protection := Art.set_protection(item)
	if not protection.is_empty():
		tooltip_text += "\n" + protection
	accessibility_name = tooltip_text
	queue_redraw()


func _draw() -> void:
	var art := Art.new(self)
	if _marked:
		draw_rect(Rect2(3, 4, 4, size.y - 8), Art.GOLD)
	var worn := not _title.is_empty()
	art.icon(Vector2(43, 48), _slot, _item, 28 if worn else 31)
	if _item.get("pinned", false):
		draw_circle(Vector2(65, 24), 12, Art.INK)
		art.pin(Vector2(65, 24))
	var end := size.x - 15
	var rank: String = _item.get("rank", "")
	var font_size := 17 if worn else 18
	var baseline := 55 if worn else 28
	var limit := end - 87 - art.width(rank)
	art.caption(80, baseline, art.short_name(_item, limit, font_size), font_size,
		art.tint(_item) if worn else Art.PAPER)
	art.caption(end, baseline, rank, 18, Art.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	if worn:
		art.caption(80, 29, _title, 18)
	else:
		var quality: String = _item.get("quality", "")
		var stat: String = _item.get("stat", "")
		var space := end - 80 - art.width(quality, 17) - 6
		art.caption(80, 54, quality, 17, art.tint(_item))
		if art.width(stat, 17) <= space:
			art.caption(end, 54, stat, 17, Art.SOFT, HORIZONTAL_ALIGNMENT_RIGHT)
		else:
			art.caption(end, 54, "Подробнее", 15, Art.SOFT, HORIZONTAL_ALIGNMENT_RIGHT)

	var number := ItemUI.number(_item)
	var sets: Array = _item.get("protected_by", [])
	if not sets.is_empty():
		number += " · наборов %d" % sets.size()
	if art.width(number, 15) > end - 80:
		number = ItemUI.number(_item)
	if art.width(number, 15) > end - 80:
		number = "№…" + number.right(8)
	art.caption(80, 79, number, 15, Art.GOLD if not sets.is_empty() else Art.SOFT)
