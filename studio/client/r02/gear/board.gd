extends Control

const ItemUI := preload("res://r02/gear/item_ui.gd")
const Art := preload("res://r02/gear/art.gd")
const SLOTS := ["Оружие", "Нагрудник", "Перчатки", "Сапоги", "Шлем", "Пояс", "Плащ",
	"Амулет", "Вторая рука", "Наручи", "Наплечники", "Брошь", "Кольцо I", "Кольцо II", "Печать", "Реликвия"]
const LEFT := [4,10,1,6,9,2,5,3]
const RIGHT := [7,11,0,8,12,13,14,15]
const SQUAD := preload("res://r02/gear/squad.png")
const SHINE := Color("9ce3c8")
var narrow := false
var text_scale := 1.0
var member := 0
var role := ""
var hero_name := ""
var inventory_size := 0
var has_retry := false
var page_label := ""
var result := ""
const TONES := {"gain": Color("#90e0b7"), "loss": Color("#ffad94")}
const MID := HORIZONTAL_ALIGNMENT_CENTER
const END := HORIZONTAL_ALIGNMENT_RIGHT
const RULE := Color("#40545b")
const HEADERS := ["Сейчас", "После", "Разница"]
const FIELDS := ["label", "before", "after", "delta"]
const COLUMNS := [676, 980, 1094, 1216]
const LIMITS := [216, 76, 100, 108]
const TRIAL_BOX := Rect2(790, 558, 138, 50)

@onready var details: ScrollContainer = $Details
@onready var _art := Art.new(self)
var _heading_font: Font
var _slot := 0
var _count := 0
var _start := 0
var _total := 0
var _worn: Dictionary
var _chosen: Dictionary
var _stock := false
var _lines: Array


func _ready() -> void:
	_heading_font = get_theme_font("font", "Button")


func compare(slot: int, count: int, worn: Dictionary, chosen: Dictionary, stock: bool,
		start: int, total: int) -> void:
	_slot = slot
	_count = count
	_start = start
	_total = total
	_worn = worn
	_chosen = chosen
	_stock = stock
	_lines = chosen.get("comparison", [])
	$Details/Text.text = _full_text()
	details.scroll_vertical = 0
	details.hide()
	queue_redraw()


func shows_trial() -> bool:
	return _stock and _chosen.get("can_trial", false)


func fits() -> bool:
	if _lines.size() > 3 or _art.width(_chosen.get("metric", ""), 17) > LIMITS[0]:
		return false
	for line: Dictionary in _lines:
		for i in FIELDS.size():
			var cell: String = line.get(FIELDS[i], "")
			if "\n" in cell or _art.width(cell, 18 if i == 0 else 21) > LIMITS[i]:
				return false
	for item: Dictionary in [_worn, _chosen]:
		if item.is_empty():
			continue
		if "\n" in _origin(item) or _art.width(item.get("source", ""), 17) > 268:
			return false
		for field in ["effect", "condition", "stat"]:
			var value: String = item.get(field, "")
			if "\n" in value or _art.width(value, 17) > 178:
				return false
	return true


func _origin(item: Dictionary) -> String:
	return "%s · %s" % [item.get("quality", ""), item.get("source", "")]


func _description(title: String, item: Dictionary) -> String:
	if item.is_empty():
		return title + "   ·   Пусто"
	var parts := PackedStringArray(["%s   ·   %s" % [title, ItemUI.title(item)],
		_origin(item)])
	for field in ["stat", "detail", "effect", "condition"]:
		if item.get(field, "") != "":
			parts.append(item[field])
	if item.get("pinned", false):
		parts.append("Закреплено · защита от разбора")
	var protection := Art.set_protection(item)
	if not protection.is_empty():
		parts.append(protection)
	return "\n".join(parts)


func item_descriptions() -> String:
	var current := _description("Сейчас", _worn)
	if _stock:
		return current + "\n\n" + _description("После замены", _chosen)
	return current


func _full_text() -> String:
	var parts := PackedStringArray([item_descriptions()])
	if not _lines.is_empty():
		var table := PackedStringArray([_chosen.get("metric", "")])
		for line: Dictionary in _lines:
			var entry := "%s    %s" % [line.get("label", ""), line.get("before", "")]
			if _stock:
				entry += "   →   %s    (%s)" % [line.get("after", ""), line.get("delta", "")]
			table.append(entry)
		parts.append("\n".join(table))
	return "\n\n".join(parts)


func points(base: int) -> int:
	return roundi(base * text_scale)


func _caption(x: float, y: float, text: String, px: int, tint: Color = Art.PAPER,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	_art.caption(x,y,text,points(px),tint,align)


func _heading(x: int, y: int, title: String, px: int, limit: int) -> void:
	px = points(px)
	while px > 17 and _heading_font.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x > limit:
		px -= 1
	if _heading_font.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x > limit:
		title = _fit(title,limit,17)
	draw_string(_heading_font, Vector2(x, y + 2), title, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Art.INK)
	draw_string(_heading_font, Vector2(x, y), title, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Art.PAPER)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("081620"))
	draw_rect(Rect2(0,0,size.x,70),Color("102632"))
	draw_rect(Rect2(337 if narrow else 0,623,size.x-337 if narrow else size.x, size.y-623),Color("0d222e"))
	var bag := Rect2(0,498,333,272) if narrow else Rect2(478,71,297,551)
	draw_rect(bag,Color("0e202e"))
	draw_rect(bag,RULE,false)
	for y in [2,70,size.y-2]:
		draw_line(Vector2(0,y),Vector2(size.x,y),Color("ab8952"))
	draw_line(Vector2(337 if narrow else 0,622),Vector2(size.x,622),RULE)
	if not narrow: _heading(90,47,"Снаряжение",26,198)
	var slice := SQUAD.get_width()/3.0
	var frame := Rect2(60,73,211,422) if narrow else Rect2(101,71,276,552)
	draw_texture_rect_region(SQUAD,frame,Rect2(slice*member,0,slice,SQUAD.get_height()))
	for i in 22:
		var tint := Color(Color("081620"),1.0-i/22.0)
		for x in [frame.position.x+i,frame.end.x-i]:
			draw_line(Vector2(x,71),Vector2(x,frame.end.y),tint)
	if not role.is_empty() and not narrow:
		_caption(239,611,_fit(role,268,16),16,Art.GOLD,MID)
	if not narrow:
		_heading(494,108,"Сумка · %d" % inventory_size,22,142 if has_retry else 267)
	if inventory_size == 0:
		_caption(bag.get_center().x,bag.get_center().y,"Нет подходящих вещей",17,Art.SOFT,MID)
	_caption(bag.get_center().x,745 if narrow else 544,page_label,16,Art.SOFT,MID)
	if details.visible: return
	_card(790,"Надето",_worn)
	_card(1033,"В сумке",_chosen if _stock else {})
	if narrow: draw_set_transform(Vector2(-451,0))
	_heading(792,351,hero_name,20,202)
	if _slot not in [12,13] or not _stock:
		_caption(1258,350,SLOTS[_slot],17,Art.GOLD,END)
	draw_line(Vector2(790,370),Vector2(1260,370),RULE)
	if result.is_empty():
		_table()
	else:
		_caption(792,406,"Подбор применён",20,SHINE)
		_caption(792,440,_fit(result,466,17),17,Art.PAPER)
		_caption(792,474,"Выберите вещь для нового сравнения.",16,Art.SOFT)
	draw_set_transform(Vector2.ZERO)
	if not narrow: _caption(13,675,"Цель",18,Art.GOLD)


func _fit(value: String, limit: float, px: int) -> String:
	return _art.short_name({"name":value.replace("\n"," ")},limit,points(px))


func _card(x: int, heading: String, item: Dictionary) -> void:
	var bag := x > 800
	draw_set_transform(Vector2.ZERO)
	if narrow: x -= 451
	var area := Rect2(x,86,230,226)
	draw_rect(area, Color("2a2923" if bag else "102630"))
	draw_rect(area, Art.GOLD if bag else Color("506e7b"), false)
	_caption(x+12,112,heading,16,Art.GOLD if bag else Art.SOFT)
	if item.is_empty():
		_art.icon(Vector2(x+115,183),_slot,{},34)
		_caption(x+115,253,"Выберите вещь" if bag else "Свободно",17,Art.SOFT,MID)
		return
	var number := ItemUI.number(item)
	var limit := 200.0-_art.width(heading,points(16))
	if _art.width(number,points(15)) > limit:
		number = "№…" + number.right(8)
		while number.length() > 3 and _art.width(number,points(15)) > limit:
			number = "№…" + number.substr(3)
	_caption(x+218,112,number,15,Art.SOFT,END)
	_art.icon(Vector2(x+40,158),_slot,item,29)
	_caption(x+77,151,_art.short_name(item,143,points(18)),18,Art.PAPER)
	_caption(x+77,176,_fit("%s %s" % [item.get("quality",""),item.get("rank","")],145,15),15,_art.tint(item))
	draw_line(Vector2(x+10,197),Vector2(x+220,197),RULE)
	var y := 223
	for field in ["stat","effect","condition"]:
		var value: String = item.get(field,"")
		if not value.is_empty():
			_caption(x+12,y,_fit(value,208,16),16,Art.PAPER if field=="stat" else Art.SOFT)
			y+=24
	var line := Art.set_protection(item,true)
	if item.get("pinned",false): line = "Закреплено" if line.is_empty() else "Закреплено · " + line
	if line.is_empty(): line = item.get("source","")
	_caption(x+12,298,_fit(line,206,14),14,Art.GOLD if item.get("pinned",false) else Art.SOFT)


func _table() -> void:
	if _lines.is_empty():
		_caption(792,411,"Сравнение" if _stock else "Выберите вещь в сумке",18,Art.SOFT)
		return
	_caption(792,393,_fit(_chosen.get("metric",""),184,15),15,Art.SOFT)
	var cols := [1048,1147,1258]
	for j in (3 if _stock else 1):
		_caption(cols[j],393,HEADERS[j],15,Art.SOFT,END)
	for i in mini(_lines.size(),3):
		var line: Dictionary = _lines[i]
		var y := 421+i*31
		_caption(792,y,_fit(line.get("label",""),178,16),16)
		for j in (3 if _stock else 1):
			var color: Color = TONES.get(line.get("tone",""),Art.PAPER) if j==2 else Art.PAPER
			_caption(cols[j],y,_fit(str(line.get(FIELDS[j+1],"")),90,17),17,color,END)
