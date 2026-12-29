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
var _halo := StyleBoxFlat.new()
var _heat := 0.0
var reduced_motion := false:
	set(value):
		reduced_motion = value
		if value:
			_refresh_hover()


func _init() -> void:
	for state in UI.STATES: add_theme_stylebox_override(state,StyleBoxEmpty.new())
	add_theme_stylebox_override("focus",UI.ring())
	_halo.set_corner_radius_all(4)
	_halo.corner_radius_top_left = 12
	_halo.corner_radius_bottom_right = 12
	_halo.set_border_width_all(2)
	_halo.draw_center = false
	set_process(false)
	mouse_entered.connect(_refresh_hover)
	mouse_exited.connect(_refresh_hover)
	visibility_changed.connect(_refresh_hover)


func _refresh_hover() -> void:
	if not is_visible_in_tree() or disabled or reduced_motion:
		_heat = 1.0 if is_visible_in_tree() and is_hovered() and not disabled else 0.0
		set_process(false)
		queue_redraw()
	else:
		set_process(true)


func _process(delta: float) -> void:
	var target := 1.0 if is_hovered() and not disabled else 0.0
	_heat = move_toward(_heat,target,delta/0.14)
	if _heat == target:
		set_process(false)
	queue_redraw()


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
	# На обод, название и усиление зарезервированы разные места.
	var side := minf(size.x-8, size.y-24) if labeled else minf(size.x,size.y)
	if worn: side = minf(side,50)
	var center := Vector2(roundf(size.x/2),side/2+4 if labeled else size.y/2)
	var hot := smoothstep(0.0,1.0,_heat) if not disabled else 0.0
	var rect := Rect2(center-Vector2.ONE*side/2,Vector2.ONE*side)
	var tone := Color("35505c") if _item.is_empty() else art.tint(_item)
	var fill := Color("0d202b") if _item.is_empty() else Color("09131f")
	_frame.bg_color = fill.lerp(Color("273d47"),0.48*hot)
	_frame.border_color = tone.lerp(UI.FOCUS,hot*0.6)
	_frame.set_border_width_all(1 if _item.is_empty() else 2)
	_frame.set_corner_radius_all(3)
	_frame.corner_radius_top_left = 4
	_frame.corner_radius_bottom_right = 10
	_frame.shadow_color = Color("02090f8a")
	_frame.shadow_size = 0 if _item.is_empty() else 3
	if _marked or hot > 0.0:
		var strength := 1.0 if _marked else hot*0.67
		_halo.border_color = Color(UI.GOLD,strength)
		_halo.shadow_size = 5
		_halo.shadow_color = Color(UI.GOLD,strength*0.2)
		draw_style_box(_halo,rect.grow(3))
	draw_style_box(_frame,rect)
	if not _item.is_empty():
		preload("res://r02/progress/personal_art.gd").glow(self,center,side*0.49,Color(tone,0.18+0.07*hot))
	art.light = hot
	art.tile(center,_slot,_item,side/2-2)
	if labeled:
		var title := caption(art)
		var px := 14 if worn or _numbered else 15
		while px > 12 and art.width(title,px) > size.x-(5 if worn else 0): px -= 1
		var font := get_theme_font("font","Button")
		while px > 12 and font.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x > size.x-2: px -= 1
		var ink := UI.GOLD if _marked else UI.TITLE
		var at := Vector2(0,size.y-4)
		draw_string_outline(font,at,title,HORIZONTAL_ALIGNMENT_CENTER,size.x,px,3,UI.DARK)
		draw_string(font,at,title,HORIZONTAL_ALIGNMENT_CENTER,size.x,px,ink)
	elif _numbered and not art._guarded(_item) and Art.set_protection(_item).is_empty():
		# В квадратной ячейке свободный угол остаётся за значком защиты.
		var number := ItemUI.number(_item)
		if art.width(number,12) <= 27:
			draw_string_outline(get_theme_default_font(),Vector2(5,16),number,HORIZONTAL_ALIGNMENT_LEFT,-1,12,3,UI.DARK)
			art.caption(5,16,number,12,UI.GOLD if _marked else UI.INK)
