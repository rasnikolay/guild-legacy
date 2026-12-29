extends Button

const Collection := preload("collection.gd")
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
	if item.has("part"): tooltip_text += "\n" + Collection.source(item) + "\n" + Collection.condition(item)
	if item.get("pinned", false):
		tooltip_text += "\nЗакреплено · защита от разбора"
	var protection := Art.set_protection(item)
	if not protection.is_empty():
		tooltip_text += "\n" + protection
	if not title.is_empty() and not item.is_empty():
		tooltip_text += "\n" + title
	accessibility_name = tooltip_text
	queue_redraw()


func _draw() -> void:
	var art := Art.new(self)
	var worn := not _title.is_empty()
	var labeled := worn and size.y >= 60
	var center := Vector2(size.x/2, (size.y-17 if labeled else size.y)/2)
	art.icon(center, _slot, _item, minf(center.y-2, size.x/2-3))
	if _marked:
		draw_rect(Rect2(3,3,size.x-6,size.y-6), Art.GOLD, false, 1.5)
	if labeled:
		art.caption(center.x, size.y-5, art.short_name({"name":_title},size.x-7,13),13,
			Art.PAPER if not _item.is_empty() else Art.SOFT,HORIZONTAL_ALIGNMENT_CENTER)
