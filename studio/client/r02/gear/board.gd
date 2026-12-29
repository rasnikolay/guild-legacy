extends Control

const ItemUI := preload("res://r02/gear/item_ui.gd")
const Art := preload("res://r02/gear/art.gd")
const Comparison := preload("res://r02/gear/comparison.gd")
const SLOTS := ItemUI.SLOTS
const Collection := preload("collection.gd")
const LEFT := [4,10,1,6,9,2,5,3]
const RIGHT := [7,11,0,8,12,13,14,15]
const UI := preload("res://studio/design/ui.gd")

# У портрета в развитии фон тянется до края окна. Между ячейками
# плавно гасим его у краёв, чтобы не осталось прямоугольного шва.
class Face extends "res://r02/progress/personal_art.gd":
	func _draw() -> void:
		super()
		var shade := Color(SHADE,0)
		var edge := size.x*0.075
		for x in [0.0,size.x]:
			var end: float = edge if x == 0 else size.x-edge
			draw_polygon(PackedVector2Array([Vector2(x,0),Vector2(end,0),Vector2(end,size.y),Vector2(x,size.y)]),
				PackedColorArray([SHADE,shade,shade,SHADE]))
		draw_polygon(PackedVector2Array([Vector2.ZERO,Vector2(size.x,0),Vector2(size.x,edge),Vector2(0,edge)]),
			PackedColorArray([SHADE,SHADE,shade,shade]))


# У известных героев тот же портрет, что в развитии. При отсутствии
# миниатюры используем собственную фигуру двора с надетыми вещами.
class DressingRoom extends "res://r02/progress/portrait.gd":
	var face := Face.new()

	func _init() -> void:
		super(true,false,true)
		add_child(face)
		move_child(face,0)
		_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_name.add_theme_font_override("font",UI.face("title"))
		_rank.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_rank.add_theme_color_override("font_color",GOLD)

	func arrange(small: bool, zoom: float) -> void:
		position = Vector2(0,70)
		size = Vector2(331,700) if small else Vector2(470,650)
		face.position = Vector2(66,120) if small else Vector2(78,66)
		face.size = Vector2(199,288) if small else Vector2(314,414)
		var frame: Control = _figure.get_parent()
		frame.position = Vector2.ZERO
		frame.size = size
		_figure.position = Vector2(145,311) if small else Vector2(220,350)
		_figure.scale = Vector2.ONE * (1.85 if small else 3.05)
		_name.position = Vector2(face.position.x,303 if small else 372)
		_name.size = Vector2(face.size.x,35 if small else 48)
		_name.add_theme_font_size_override("font_size",roundi((23 if small else 32)*zoom))
		_rank.position = Vector2(face.position.x,_name.position.y+_name.size.y)
		_rank.size = Vector2(_name.size.x,28)
		_rank.add_theme_font_size_override("font_size",roundi(17*zoom))
		queue_redraw()

	func update_hero(account: Dictionary, id: String, role: String, still: bool) -> void:
		process_mode = PROCESS_MODE_DISABLED if still else PROCESS_MODE_INHERIT
		present(account,id)
		face.present(id if visible else "",_name.text)
		_figure.get_parent().visible = face.portrait == null
		_rank.text = role
		if visible and not role.is_empty(): accessibility_name += " · " + role

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO,size),Face.SHADE)
		if face.portrait == null and not _figure.visible:
			var side := face.size.x*0.68
			var center := face.position+Vector2.ONE*face.size.x/2
			draw_texture_rect(Company.PORTRAITS[Company.TONES.find(_tone)],
				Rect2(center-Vector2.ONE*side/2,Vector2.ONE*side),false)


var portrait := DressingRoom.new()
const SHINE := Color("9ce3c8")
var collection := {}
var narrow := false
var inventory_tab := false
var text_scale := 1.0
var solo := true
var member := 0
var role := ""
var hero_name := ""
var inventory_size := 0
var has_retry := false
var page_label := ""
var result := ""
var pair := Comparison.new()
const MID := HORIZONTAL_ALIGNMENT_CENTER
var paged := false
var hint := ""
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
	_heading_font = UI.face("page")
	add_child(portrait)
	add_child(pair)


func refresh_pair() -> void:
	pair.visible = not inventory_tab and not details.visible and result.is_empty()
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
	draw_rect(Rect2(Vector2.ZERO,size),UI.DARK)
	draw_rect(Rect2(0,0,size.x,70),UI.PANEL)
	if not narrow or inventory_tab:
		draw_rect(Rect2(331,70,489,700) if narrow else Rect2(470,70,294,650),Color("0e252c"))
	if narrow and solo:
		_heading(76,45,"Снаряжение",25,186)
	if not narrow:
		_heading(82,46,"Снаряжение",31,204)
		_heading(482,107,"Сумка" if has_retry else "Сумка · %d" % inventory_size,24,66 if has_retry else 148)
	draw_line(Vector2(0,70),Vector2(size.x,70),UI.BRONZE)
	if inventory_tab:
		_heading(345,158,"Вещи · %d" % inventory_size,24,222)
	if not narrow or inventory_tab:
		var center := 574 if narrow else 617
		if inventory_size == 0:
			_caption(center,462 if narrow else 397,"Нет подходящих вещей",17,Art.SOFT,MID)
		elif paged:
			_caption(center,667 if narrow else 599,page_label,16,Art.SOFT,MID)
		if inventory_tab and inventory_size > 0:
			_caption(center,725,"Выберите вещь для сравнения",17,Art.SOFT,MID)
		elif not paged and not hint.is_empty():
			_caption(center,599,hint,15,Art.SOFT,MID)
	if not result.is_empty() and not details.visible and not inventory_tab:
		var x := 339 if narrow else 778
		_caption(x,241,"Подбор применён",20,SHINE)
		_caption(x,278,_fit(result,466,17),17,Art.PAPER)
		_caption(x,318,"Выберите вещь для нового сравнения.",16,Art.SOFT)


func _fit(value: String, limit: float, px: int) -> String:
	return _art.short_name({"name":value.replace("\n"," ")},limit,points(px))
