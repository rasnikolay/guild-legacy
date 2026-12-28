extends Control

const Knight := preload("res://r02/field/knight/actor.gd")
const Company := preload("res://r02/insignia/company.gd")
const Badge := preload("res://r02/insignia/role.gd")
const Interface := preload("res://r02/insignia/interface.gd")
const INK := Color("0d1d27")
const GOLD := Color("e6bd77")
var _figure := Knight.new()
var _badge := Badge.new()
var _name := Label.new()
var _rank := Label.new()
var _role := Label.new()
var _current := Label.new()
var _branch := Label.new()
var _tone := GOLD
var _trying := false
var _compact := false
var _practice := false
var _live := false


func _init(compact := false, practice := false, live := false) -> void:
	_compact = compact
	_live = compact and live
	_practice = practice and not compact
	size = Vector2(476 if _practice else 340,292 if compact else 450)
	clip_contents = true
	mouse_filter = MOUSE_FILTER_IGNORE
	var framing := Control.new()
	framing.position = Vector2(6,6)
	framing.size = Vector2(size.x-12,280)
	framing.clip_contents = true
	framing.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(framing)
	framing.add_child(_figure)
	# В тесной рамке оставляем место справа под остриё и снизу под гарду.
	_figure.position = Vector2(184,250) if _practice else Vector2(90,378)
	_figure.scale = Vector2.ONE * (2.76 if _practice else 4.4)
	_figure.tailored = true
	if _live:
		_figure.position = Vector2(138,222)
		_figure.scale = Vector2.ONE * 2.26
		var shadow := preload("res://r02/insignia/idle.gd").new(_figure)
		framing.add_child(shadow)
		framing.move_child(shadow,0)
	_badge.position = Vector2(14,375)
	_badge.size = Vector2(62,62)
	add_child(_badge)
	_caption(_name, Rect2(18,293,size.x-36,36), "title")
	_caption(_rank, Rect2(18,331,size.x-36,26), "body")
	_caption(_current, Rect2(84,378,244,23), "note")
	_caption(_role, Rect2(84,402,244,34), "title")
	_caption(_branch, Rect2(size.x-182,12,168,26), "note")
	_branch.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_branch.add_theme_color_override("font_color", Interface.IVORY)
	hide()


func _caption(node: Label, box: Rect2, kind: String) -> void:
	Interface.label(node,kind)
	node.position = box.position
	node.size = box.size
	node.clip_text = true
	node.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	node.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(node)


static func display_name(person: Dictionary, roster: Array) -> String:
	var title: String = person.get("name","")
	for other in roster:
		if other.get("id") != person.id and other.get("name") == title:
			return "№%s · %s" % [person.id,title]
	return title


func present(account: Dictionary, hero_id: String, role_after: Variant = null, branch := "") -> void:
	hide()
	_badge.present(null)
	_figure.hide()
	_trying = false
	for caption: Label in [_name,_rank,_current,_role,_branch]:
		caption.text = ""
	accessibility_name = ""
	if hero_id.is_empty() or ((_live or not _compact) and account.get("hero_id") != hero_id):
		return
	var person := {}
	var ids: Array[String] = []
	for row in account.get("heroes",[]):
		if not row.get("id") is String or row.id in ids:
			return
		ids.append(row.id)
		if row.id == hero_id:
			person = row
	if person.is_empty():
		return
	var emblem: int = Company.palette(ids)[hero_id]
	_tone = Company.TONES[emblem]
	var yard: Variant = account.get("yard")
	var worn: Variant = null
	if yard is Dictionary and yard.get("heroes") is Array:
		for member in yard.get("heroes",[]):
			if not member is Dictionary or member.get("hero_id") != hero_id:
				continue
			if worn != null or not member.get("equipment") is Dictionary:
				worn = null
				break
			worn = member.equipment
	if worn is Dictionary:
		_figure.wear_snapshot(worn)
		_figure.identify(emblem,false)
		_figure.pose("idle",0.0,Vector2(2,-1))
		_figure.show()
	_name.text = display_name(person,account.heroes)
	if _compact:
		accessibility_name = _name.text
		show()
		queue_redraw()
		return
	# Два разных длинных имени могут начинаться одинаково. Номер остаётся
	# видимым и при обрезке, полное имя сохраняется для чтения с экрана.
	var full_name := _name.text
	var font := _name.get_theme_font("font")
	var px := _name.get_theme_font_size("font_size")
	if full_name == person.get("name") and font.get_string_size(full_name,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x > _name.size.x:
		_name.text = "№%s · %s" % [hero_id,full_name]
	var role: Dictionary = person.role if person.get("role") is Dictionary else {}
	var rank: String = role.get("guild_role","")
	_rank.text = "Уровень %s" % person.get("level","—")
	if not rank.is_empty():
		_rank.text += "   ·   " + rank
	var current: String = role.get("title","")
	_trying = role_after is Dictionary and Badge.ROLES.has(role_after.get("id")) \
		and role_after.get("title") == Badge.ROLES[role_after.id] and person.get("busy_reason") == ""
	_badge.present(role_after.id if _trying else role.get("id"))
	_current.text = ("Примерка" if current.is_empty() else "Примерка · сейчас " + current) if _trying else "Боевая роль"
	_role.text = role_after.title if _trying else current
	if _trying:
		_role.add_theme_color_override("font_color",GOLD)
	else:
		_role.add_theme_color_override("font_color",Interface.IVORY)
	if _role.text.is_empty():
		_current.text = ""
	if not branch.is_empty():
		_branch.text = "Ветвь · " + branch
	accessibility_name = " · ".join([_name.text,_rank.text,_current.text,
		("Примерка · " if _trying else "") + _role.text])
	if not _branch.text.is_empty():
		accessibility_name += ". " + _branch.text
	show()
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),INK)
	draw_rect(Rect2(Vector2.ONE,size - Vector2(2,2)),Color("536b73"),false,2)
	if _live and _figure.visible:
		draw_texture_rect(preload("res://r02/insignia/entrance.png"),Rect2(6,6,328,280),false)
	elif _practice:
		draw_texture_rect(preload("res://r02/progress/practice.png"),Rect2(6,6,464,280),false)
		if _figure.visible:
			_figure.cast_on(self,Vector2(190,256),Vector2(0.52,0.07),0.18,0.0)
	else:
		_medallion()
	if not _figure.visible:
		draw_texture_rect(Company.PORTRAITS[Company.TONES.find(_tone)],Rect2(size.x/2-96,48,192,192),false)
	draw_line(Vector2(6,286),Vector2(size.x-6,286),_tone,3)
	if _compact:
		return
	if not _branch.text.is_empty():
		draw_rect(_branch.get_rect(),INK)
		draw_line(Vector2(size.x-182,38),Vector2(size.x-14,38),_tone,1)
	draw_line(Vector2(18,367),Vector2(size.x-18,367),Color(_tone,0.58),1)
	if _trying:
		draw_rect(Rect2(7,369,size.x-14,75),Color("a96d2633"))
		draw_line(Vector2(7,369),Vector2(7,444),GOLD,3)


func _medallion() -> void:
	draw_polygon(PackedVector2Array([Vector2(6,6),Vector2(334,6),Vector2(334,286),Vector2(6,286)]),
		PackedColorArray([Color("10202e"),Color("465861"),Color("957652"),Color("132634")]))
	var hub := Vector2(160,144)
	for i in 12:
		draw_circle(hub,131-9*i,Color(_tone,0.042))
	for radius in [118,127]:
		draw_arc(hub,radius,0,TAU,64,Color(_tone,0.52),1.5,true)
	for i in 24:
		var ray := Vector2.from_angle(i*TAU/24)
		draw_line(hub + ray*118,hub + ray*127,_tone,3 if i%6 == 0 else 1,true)
	for i in 4:
		var x := 238 + 22*i
		draw_colored_polygon(PackedVector2Array([Vector2(x,6),Vector2(x+12,6),
			Vector2(x-105,286),Vector2(x-143,286)]),Color("fff5d911"))
