extends Control

const ItemUI := preload("res://r02/gear/item_ui.gd")
const Art := preload("res://r02/gear/art.gd")
const Comparison := preload("res://r02/gear/comparison.gd")
const SLOTS := ItemUI.SLOTS
const Collection := preload("collection.gd")
const LEFT := [4,10,1,6,9,2,5,3]
const RIGHT := [7,11,0,8,12,13,14,15]
const SQUAD := preload("res://r02/gear/squad.png")
const SHINE := Color("9ce3c8")
var collection := {}
var narrow := false
var text_scale := 1.0
var member := 0
var role := ""
var hero_name := ""
var inventory_size := 0
var has_retry := false
var page_label := ""
var result := ""
var pair := Comparison.new()
const MID := HORIZONTAL_ALIGNMENT_CENTER
const RULE := Color("#40545b")
const TRIAL_BOX := Rect2(966,76,137,42)
const FIELDS := ["label", "before", "after", "delta"]
const LIMITS := [216, 76, 100, 108]


@onready var details: ScrollContainer = $Details
@onready var _art := Art.new(self)
var _heading_font: Font
var _slot := 0
var _worn: Dictionary
var _chosen: Dictionary
var _stock := false
var _lines: Array


func _ready() -> void:
	_heading_font = get_theme_font("font", "Button")
	add_child(pair)


func refresh_pair() -> void:
	pair.visible = not details.visible and result.is_empty()
	if pair.visible:
		pair.present(_slot,SLOTS[_slot],_worn,_chosen,_stock,text_scale,collection)
	queue_redraw()


func compare(slot: int, worn: Dictionary, chosen: Dictionary, stock: bool) -> void:
	_slot = slot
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
		if "\n" in _origin(item) or (not item.has("part") and _art.width(item.get("source", ""), 17) > 268):
			return false
		for field in ["effect", "condition", "stat"]:
			var value: String = item.get(field, "")
			if "\n" in value or _art.width(value, 17) > 178:
				return false
	return true


func _origin(item: Dictionary) -> String:
	var source := Collection.source(item)
	if source.is_empty(): source = item.get("source","")
	return "%s · %s" % [item.get("quality", ""), source]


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
	var parts := PackedStringArray([_description("Сейчас", _worn)])
	if _stock:
		parts.append(_description("После замены", _chosen))
		# Источники надетых семейств уже перечислены в сводке героя.
		var first := Collection.family(collection,Collection.affected(_chosen)).is_empty()
		var change := Collection.describe_change(_chosen,first)
		if not change.is_empty():
			parts.append(change + "\n" + Collection.totals(_chosen))
	var summary := Collection.summary(collection,_chosen)
	if not summary.is_empty(): parts.append("На герое\n" + summary)
	if _chosen.has("part") and not _chosen.has("collection_change") and Collection.family(collection,int(_chosen.part.family)).is_empty():
		parts.append(Collection.condition(_chosen))
	return "\n\n".join(parts)


func _full_text() -> String:
	var parts := PackedStringArray([item_descriptions()])
	if not _lines.is_empty() and not (_stock and _chosen.has("collection_change")):
		var table := PackedStringArray([_chosen.get("metric", "")])
		for line: Dictionary in _lines:
			var entry := "%s    %s" % [line.get("label", ""), line.get("before", "")]
			if _stock:
				entry += "   ·   после %s    (%s)" % [line.get("after", ""), line.get("delta", "")]
			table.append(entry)
		parts.append("\n".join(table))
	return "\n\n".join(parts) + score_details()


func score_details() -> String:
	var score := Comparison.rating(_chosen) if _stock else {}
	if score.is_empty(): return ""
	var title := "Сравнение с учётом комплекта" if _chosen.has("collection_change") else "Оценка с бонусами"
	var line := "%s   %s   ·   после %s   (%s)" % [title,score.before,score.after,score.delta]
	return "\n\n" + line + "\n" + score.get("hint","")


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
	var bag := Rect2(0,498,333,272) if narrow else Rect2(405,71,355,647)
	draw_rect(bag,Color("0e2531"))
	draw_rect(bag,RULE,false)
	for y in [2,70,size.y-2]:
		draw_line(Vector2(0,y),Vector2(size.x,y),Color("ab8952"))
	if not narrow: _heading(90,47,"Снаряжение",26,198)
	var slice := SQUAD.get_width()/3.0
	var frame := Rect2(60,73,211,422) if narrow else Rect2(72,73,263,526)
	draw_texture_rect_region(SQUAD,frame,Rect2(slice*member,0,slice,SQUAD.get_height()))
	for i in 22:
		var tint := Color(Color("081620"),1.0-i/22.0)
		for x in [frame.position.x+i,frame.end.x-i]:
			draw_line(Vector2(x,71),Vector2(x,frame.end.y),tint)
	if not narrow:
		_caption(203,613,_fit(role if not role.is_empty() else hero_name,206,17),17,Art.GOLD,MID)
		_heading(422,105,"Сумка · %d" % inventory_size,21,88 if has_retry else 202)
	if inventory_size == 0:
		_caption(bag.get_center().x,bag.get_center().y,"Нет подходящих вещей",17,Art.SOFT,MID)
	_caption(bag.get_center().x,745 if narrow else 604,page_label,16,Art.SOFT,MID)
	if not result.is_empty() and not details.visible:
		var x := 339 if narrow else 778
		_caption(x,241,"Подбор применён",20,SHINE)
		_caption(x,278,_fit(result,466,17),17,Art.PAPER)
		_caption(x,318,"Выберите вещь для нового сравнения.",16,Art.SOFT)


func _fit(value: String, limit: float, px: int) -> String:
	return _art.short_name({"name":value.replace("\n"," ")},limit,points(px))
