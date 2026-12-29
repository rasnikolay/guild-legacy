extends Button

const Collection := preload("collection.gd")
const ItemUI := preload("res://r02/gear/item_ui.gd")
const Art := preload("res://r02/gear/art.gd")

const UI := preload("res://studio/design/ui.gd")
const SHORT := {8:"Втор. рука",10:"Плечи"}
var _frame := UI.box(UI.FIELD,UI.RULE)
var _slot: int
var _title: String
var _item: Dictionary
var _marked: bool
var _numbered := false


func _init() -> void:
	for state in UI.STATES: add_theme_stylebox_override(state,StyleBoxEmpty.new())
	add_theme_stylebox_override("focus",UI.ring())


static func item_name(item: Dictionary) -> String:
	var title: String = item.get("short","")
	return item.get("name","") if title.is_empty() else title


func configure(slot: int, title: String, item: Dictionary, marked: bool, numbered := false) -> void:
	_slot = slot
	_title = title
	_item = item
	_marked = marked
	_numbered = numbered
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


func _make_custom_tooltip(for_text: String) -> Object:
	if for_text.length() < 45: return null
	return ItemUI.Action.hint(for_text,get_viewport_rect().size.x)


func caption(art: Art) -> String:
	if not _title.is_empty():
		return SHORT.get(_slot,_title) if art.width(_title,12) > size.x-8 else _title
	if not _numbered: return art.short_name(_item,size.x,15)
	var number := ItemUI.number(_item)
	if art.width(number,13) > size.x-24: number = "№…" + number.right(4)
	var room := size.x-art.width(" "+number,13)
	if room < 18: return number
	return art.short_name(_item,room,13)+" "+number


func _draw() -> void:
	var art := Art.new(self)
	var worn := not _title.is_empty()
	var labeled := size.y >= 60
	var side := (48.0 if size.y >= 76 else 40.0) if worn else minf(size.x,size.y)
	var center := Vector2(size.x/2,side/2+3 if labeled else size.y/2)
	var hot := is_hovered() and not disabled
	_frame.bg_color = Color("24404d") if hot else (Color("343129") if _marked else Color("091b27"))
	_frame.border_color = UI.FOCUS if hot else UI.GOLD if _marked else (
		Color("35505c") if _item.is_empty() else art.tint(_item))
	_frame.set_border_width_all(2 if _marked else 1)
	_frame.set_corner_radius_all(4)
	_frame.corner_radius_top_left = 12
	_frame.corner_radius_bottom_right = 12
	draw_style_box(_frame,Rect2(center-Vector2.ONE*side/2,Vector2.ONE*side))
	art.tile(center,_slot,_item,side/2-2)
	if labeled:
		var title := caption(art)
		var px := 14 if worn else 15
		while px > 12 and art.width(title,px) > size.x-(5 if worn else 0): px -= 1
		art.caption(center.x,size.y-5,title,px,UI.GOLD if _marked else UI.INK,HORIZONTAL_ALIGNMENT_CENTER)
	elif _numbered and not art._guarded(_item) and Art.set_protection(_item).is_empty():
		# В квадратной ячейке свободный угол остаётся за значком защиты.
		var number := ItemUI.number(_item)
		if art.width(number,12) <= 27:
			draw_string_outline(get_theme_default_font(),Vector2(5,16),number,HORIZONTAL_ALIGNMENT_LEFT,-1,12,3,UI.DARK)
			art.caption(5,16,number,12,UI.GOLD if _marked else UI.INK)
