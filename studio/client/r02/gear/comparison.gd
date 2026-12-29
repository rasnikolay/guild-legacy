extends Control

# Два экземпляра и один набор последствий для выбранного героя.
# До, после, знак и цвет приходят из одного сравнения адаптера.
const Art := preload("res://r02/gear/art.gd")
const Collection := preload("collection.gd")
const ItemUI := preload("res://r02/gear/item_ui.gd")
const Caption := preload("res://r02/gear/find_review.gd").Caption
const TONES := {"gain": Color("80e8bf"), "loss": Color("ff9c89")}
const UI := preload("res://studio/design/ui.gd")
const WIDTH := 228
const GAP := 14
const RIGHT := WIDTH + GAP
const MID := HORIZONTAL_ALIGNMENT_CENTER
const END := HORIZONTAL_ALIGNMENT_RIGHT
const START := HORIZONTAL_ALIGNMENT_LEFT
const RULE := Color("465960")

@onready var _art := Art.new(self)
var _labels := {}
var _slot := 0
var _items: Array[Dictionary] = []
var _zoom := 1.0
var _top := 0
var _bottom := 0
var _radius := 0
var _cards_end := 0
var _icons_y := 0
var _rows: Array[Rect2] = []
var _score := {}
var _plates: Array[StyleBoxFlat] = []


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	for right in [false,true]:
		var plate := StyleBoxFlat.new()
		plate.bg_color = Color("252826" if right else "10232e")
		plate.border_color = UI.BRONZE if right else UI.RULE
		plate.set_corner_radius_all(5)
		plate.corner_radius_top_left = 16
		plate.corner_radius_bottom_right = 16
		plate.set_border_width_all(1)
		_plates.append(plate)


static func rating(item: Dictionary) -> Dictionary:
	var score: Variant = item.get("score")
	if score is Dictionary:
		for key in ["before","after","delta","tone"]:
			if not score.get(key) is String or score[key].is_empty(): return {}
		return score
	return {}


func _text(key: String, box: Rect2, value: String, base: int, color: Color,
		align := MID, bold := false, hint := "") -> void:
	if value.is_empty(): return
	if not _labels.has(key):
		var node := Caption.new()
		node.name = key
		node.clip_text = true
		node.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		add_child(node)
		_labels[key] = node
	var label: Label = _labels[key]
	var font := get_theme_font("font","Button") if bold else get_theme_default_font()
	if key in ["WornName","BagName","Place"]: font = UI.face("item")
	var px := roundi(base * _zoom)
	while px > 15 and (font.get_height(px) > box.size.y or font.get_string_size(value,START,-1,px).x > box.size.x):
		px -= 1
	label.add_theme_font_override("font",font)
	label.add_theme_font_size_override("font_size",px)
	label.add_theme_color_override("font_color",color)
	label.text = value
	label.horizontal_alignment = align
	label.position = box.position
	label.size = box.size
	if hint.is_empty() and font.get_string_size(value,START,-1,px).x > box.size.x:
		hint = value
	label.tooltip_text = hint
	label.mouse_filter = MOUSE_FILTER_IGNORE if hint.is_empty() else MOUSE_FILTER_PASS
	label.show()


func present(slot: int, title: String, worn: Dictionary, chosen: Dictionary, stock: bool, zoom: float, collection := {}) -> void:
	_slot = slot
	_zoom = zoom
	_items = [worn,chosen if stock else {}]
	for label: Label in _labels.values(): label.hide()
	var ring := stock and slot in [12,13]
	_text("Place",Rect2(0,0,180,42),"Кольцо" if ring else title,26,Art.PAPER,START,true)
	_top = 100 if ring else 50
	_score = rating(chosen) if stock else {}
	var change := Collection.change(chosen) if stock else ""
	var affected := not change.is_empty()
	var entry := Collection.result(chosen) if stock else Collection.family(collection,int(worn.get("part",{}).get("family",-1)))
	if not stock: change = Collection.progress(entry)
	var status := Collection.effects(entry,chosen if stock else worn,true)
	var footer := 0
	if not change.is_empty():
		var ink := Art.GOLD
		if affected:
			var swap: Dictionary = chosen.collection_change
			var effect := Collection.bonus(swap.after.bonus,swap.before.bonus)
			if not effect.is_empty(): ink = TONES.loss if effect.begins_with("−") else TONES.gain
		var split := get_theme_default_font().get_string_size(status,START,-1,15).x>size.x
		var lines := status.split("   ·   ") if split else PackedStringArray([status])
		footer = 27+23*lines.size() if not status.is_empty() else 32
		_text("Collection",Rect2(0,size.y-footer+1,size.x,26),change,17,ink,MID,true)
		for i in lines.size():
			_text("Threshold" if i==0 else "NextThreshold",Rect2(0,size.y-23*(lines.size()-i),size.x,23),lines[i],16,Art.PAPER)
	_bottom = int(size.y) - (64 if not _score.is_empty() else 0) - footer
	var lines: Array = Collection.rows(chosen) if affected else chosen.get("comparison",[])
	var metric: String = "Удар без щита и ОЗ" if affected else chosen.get("metric","")
	_table(metric,lines,stock)
	_radius = clampi((_cards_end-_top-100)/2,22,33)
	_icons_y = _top+31+(_cards_end-_top-86)/2
	for i in 2:
		_card(i)
	if not _score.is_empty():
		var ink: Color = TONES.get(_score.tone,Art.PAPER)
		var y := _bottom + 7
		var hint: String = _score.get("hint","")
		var title_score := "С учётом комплекта" if affected else "Оценка с бонусами"
		_text("Score",Rect2(10,y,204,51),title_score,17,Art.PAPER,START,true,hint)
		_text("Before",Rect2(218,y,68,39),_score.before,22,Art.PAPER,MID,true,hint)
		_text("After",Rect2(292,y,76,39),_score.after,22,ink,MID,true,hint)
		_text("Delta",Rect2(374,y,88,51),_score.delta,21,ink,END,true,hint)
	queue_redraw()


func _table(metric: String, lines: Array, stock: bool) -> void:
	_rows.clear()
	_cards_end = mini(_top+234,_bottom)
	if lines.is_empty(): return
	# Сохраняем место для выбора руки и двух строк порогов комплекта.
	var count := mini(lines.size(),3)
	var height := clampi((_bottom-_top-142)/(count+1),21,43)
	_cards_end = mini(_top+234,_bottom-height*(count+1)-4)
	var y := _cards_end+4
	_text("Metric",Rect2(10,y,204,height),metric,17,UI.GOLD,START,true)
	_text("Current",Rect2(218,y,68,height),"Было" if stock else "Сейчас",16,Art.SOFT)
	if stock:
		_text("Result",Rect2(292,y,76,height),"Стало",16,Art.SOFT)
		_text("Change",Rect2(374,y,88,height),"Разница",16,Art.SOFT,END)
	for j in count:
		var row: Dictionary = lines[j]
		y += height
		_rows.append(Rect2(0,y,size.x,height))
		_text("Label"+str(j),Rect2(10,y,204,height),row.get("label",""),16,UI.INK,START)
		_text("WornValue"+str(j),Rect2(218,y,68,height),row.get("before",""),18,Art.PAPER,MID,true)
		if stock:
			var ink: Color = TONES.get(row.get("tone",""),Art.PAPER)
			_text("BagValue"+str(j),Rect2(292,y,76,height),row.get("after",""),18,ink,MID,true)
			_text("BagDelta"+str(j),Rect2(374,y,88,height),row.get("delta",""),18,ink,END,true)


func _card(index: int) -> void:
	var right := index == 1
	var x := RIGHT if right else 0
	var key := "Bag" if right else "Worn"
	var item := _items[index]
	var number := ItemUI.number(item)
	var short_id := number
	if _art.width(number,15) > 96:
		# У двух соседних длинных номеров обычно различается конец.
		short_id = "№…" + number.right(7)
		while short_id.length() > 3 and _art.width(short_id,15) > 96:
			short_id = "№…" + short_id.substr(3)
	_text(key+"Title",Rect2(x+13,_top+4,102,24),"В сумке" if right else "Надето",16,
			Art.GOLD if right else Art.SOFT,START)
	_text(key+"Id",Rect2(x+120,_top+4,96,24),short_id,15,Art.SOFT,END,false,number if short_id != number else "")
	var width := WIDTH-24
	if item.is_empty():
		_text(key+"Empty",Rect2(x+12,_cards_end-55,width,53),"Выберите вещь" if right else "Свободно",18,Art.SOFT)
	else:
		var title: String = item.get("short","")
		if title.is_empty(): title = item.get("name","")
		var rank: String = item.get("rank","")
		if not rank.is_empty() and rank != "+0": title += " " + rank
		var hint := ItemUI.title(item)
		if item.has("part"): hint += "\n" + Collection.source(item) + "\n" + Collection.condition(item)
		if item.get("pinned",false): hint += "\nЗакреплено"
		var protection := Art.set_protection(item,true)
		if not protection.is_empty(): hint += "\n" + protection
		var start := 18+2*_radius
		var text_width := WIDTH-start-8
		_text(key+"Name",Rect2(x+start,_icons_y-27,text_width,29),title,22,UI.TITLE,START,true,hint)
		var tag := Collection.tag(item)
		if tag.is_empty() and _items[1-index].has("part"): tag = "Без комплекта"
		if not tag.is_empty(): hint += "\n" + item.get("quality","")
		_text(key+"Quality",Rect2(x+start,_icons_y+2,text_width,24),item.get("quality","") if tag.is_empty() else tag,
				15,Art.GOLD if item.has("part") else _art.tint(item),START,false,hint if not tag.is_empty() else "")
		_text(key+"Stat",Rect2(x+12,_cards_end-55,width,27),item.get("stat",""),18,Art.PAPER,START,true)
		var extra: String = item.get("effect","")
		if not item.get("condition","").is_empty():
			extra = (extra+" · " if not extra.is_empty() else "") + item.condition
		if extra.is_empty() and item.has("part"):
			var place := Collection.repeat_stage(item.part)
			extra = item.get("quality","")
			if not place.is_empty(): extra += " · повтор " + place
		if extra.is_empty():
			extra = protection
			if extra.is_empty(): extra = item.get("source","")
		_text(key+"Extra",Rect2(x+12,_cards_end-28,width,23),extra,15,Art.SOFT,START)


func _draw() -> void:
	for i in _items.size():
		var x := RIGHT if i == 1 else 0
		draw_style_box(_plates[i],Rect2(x,_top,WIDTH,_cards_end-_top))
		var center := x+WIDTH/2 if _items[i].is_empty() else x+10+_radius
		_art.tile(Vector2(center,_icons_y),_slot,_items[i],_radius,false)
	for i in _rows.size():
		if i % 2 == 0: draw_rect(_rows[i],Color("0e202a"))
	if _score.is_empty(): return
	var y := _bottom+7
	draw_rect(Rect2(0,y,size.x,56),Color("18313a"))
	# Длина полос служит только визуальным ориентиром. Текст и знак
	# остаются точными строками из снимка даже для больших чисел.
	if not _score.before.is_valid_int() or not _score.after.is_valid_int(): return
	var peak := maxf(float(_score.before),float(_score.after))
	if peak <= 0: return
	for i in 2:
		var x := 302 if i else 224
		var part := clampf(float(_score.after if i else _score.before)/peak,0,1)
		draw_rect(Rect2(x,y+42,56,4),RULE)
		draw_rect(Rect2(x,y+42,56*part,4),TONES.get(_score.tone,Art.PAPER) if i else Art.GOLD)
