extends Control

# Два экземпляра и один набор последствий для выбранного героя.
# До, после, знак и цвет приходят из одного сравнения адаптера.
const Art := preload("res://r02/gear/art.gd")
const Collection := preload("collection.gd")
const ItemUI := preload("res://r02/gear/item_ui.gd")
const Caption := preload("res://r02/gear/find_review.gd").Caption
const TONES := {"gain": Color("80e8bf"), "loss": Color("ff9c89")}
const SHORT := {
	"1 враг без щита": "1 без щита",
	"2 врага, цель без щита": "2 без щита",
	"1 враг со щитом": "1 со щитом",
	"Здоровье на старте": "ОЗ на старте"
}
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
var _divider := 0
var _score := {}
var _plates: Array[StyleBoxFlat] = []


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	for right in [false,true]:
		var plate := StyleBoxFlat.new()
		plate.bg_color = Color("292321" if right else "112833")
		plate.border_color = Color("b18b52" if right else "506e7b")
		plate.set_corner_radius_all(7)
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
	_text("Place",Rect2(0,0,180,42),"Кольцо" if ring else title,22,Art.PAPER,START,true)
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
	# Под номером оставляем место для защиты набора над значком.
	# Даже при выборе руки внизу должны поместиться три сравнения.
	_radius = clampi((_bottom-_top-262)/2,26,60)
	_divider = _top+104+2*_radius
	var lines: Array = Collection.rows(chosen) if affected else chosen.get("comparison",[])
	var metric: String = "Удар без щита и ОЗ" if affected else chosen.get("metric","")
	for i in 2:
		_card(i,metric,lines,stock)
	if not _score.is_empty():
		var ink: Color = TONES.get(_score.tone,Art.PAPER)
		var y := _bottom + 7
		var hint: String = _score.get("hint","")
		var edge := 101 if affected else 130
		var title_score := "Сравнение с учётом комплекта" if affected else "Оценка с бонусами"
		_text("Before",Rect2(0,y,edge,41),_score.before,22,Art.PAPER,MID,true,hint)
		_text("Score",Rect2(edge,y,470-2*edge,26),title_score,16,Art.PAPER,MID,false,hint)
		_text("Delta",Rect2(130,y+26,210,28),_score.delta,19,ink,MID,true,hint)
		_text("After",Rect2(470-edge,y,edge,41),_score.after,22,ink,MID,true,hint)
	queue_redraw()


func _card(index: int, metric: String, lines: Array, stock: bool) -> void:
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
	_text(key+"Title",Rect2(x+10,_top+2,112,26),"В сумке" if right else "Надето",16,
			Art.GOLD if right else Art.SOFT,START)
	_text(key+"Id",Rect2(x+122,_top+2,96,26),short_id,15,Art.SOFT,END,false,number if short_id != number else "")
	var width := WIDTH-18
	if item.is_empty():
		_text(key+"Empty",Rect2(x+9,_divider-58,width,53),"Выберите вещь" if right else "Свободно",18,Art.SOFT)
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
		_text(key+"Name",Rect2(x+9,_divider-61,width,32),title,20,_art.tint(item),MID,true,hint)
		var tag := Collection.tag(item)
		if tag.is_empty() and _items[1-index].has("part"): tag = "Без комплекта"
		if not tag.is_empty(): hint += "\n" + item.get("quality","")
		_text(key+"Quality",Rect2(x+9,_divider-28,width,24),item.get("quality","") if tag.is_empty() else tag,
				15,Art.GOLD if item.has("part") else Art.SOFT,MID,false,hint if not tag.is_empty() else "")
		_text(key+"Stat",Rect2(x+9,_divider+2,width,27),item.get("stat",""),17,Art.PAPER,MID,true)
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
		_text(key+"Extra",Rect2(x+9,_divider+29,width,23),extra,15,Art.SOFT)
	if lines.is_empty() or (right and not stock): return
	_text(key+"Metric",Rect2(x+9,_divider+54,width,23),metric,15,Art.GOLD)
	var gap := (_bottom-_divider-80)/float(mini(lines.size(),3))
	for j in mini(lines.size(),3):
		var row: Dictionary = lines[j]
		var y := _divider+77+floori(j*gap)
		var h := mini(36,floori(gap))
		if lines.size() == 1: y += maxi(0,floori((gap-h)/2))
		var ink: Color = TONES.get(row.get("tone",""),Art.PAPER) if right else Art.PAPER
		var caption: String = row.get("label","")
		var value: String = row.get("after" if right else "before","")
		_text(key+"Label"+str(j),Rect2(x+9,y,116,h),SHORT.get(caption,caption),15,
				ink if right else Art.SOFT,START,false,caption)
		_text(key+"Value"+str(j),Rect2(x+127,y,45 if right else 92,h),value,17,ink,END,true)
		if right:
			_text(key+"Delta"+str(j),Rect2(x+174,y,45,h),row.get("delta",""),16,ink,END,true)


func _draw() -> void:
	for i in _items.size():
		var x := RIGHT if i == 1 else 0
		draw_style_box(_plates[i],Rect2(x,_top,WIDTH,_bottom-_top))
		_art.icon(Vector2(x+WIDTH/2,_top+39+_radius),_slot,_items[i],_radius)
		draw_line(Vector2(x+10,_divider),Vector2(x+WIDTH-10,_divider),RULE)
	if _score.is_empty(): return
	var y := _bottom+7
	draw_rect(Rect2(0,y,size.x,56),Color("142831"))
	for edge in [y,y+56]:
		draw_line(Vector2(0,edge),Vector2(size.x,edge),Color("967749"))
	# Длина полос служит только визуальным ориентиром. Текст и знак
	# остаются точными строками из снимка даже для больших чисел.
	if not _score.before.is_valid_int() or not _score.after.is_valid_int(): return
	var peak := maxf(float(_score.before),float(_score.after))
	if peak <= 0: return
	for i in 2:
		var x := 352 if i else 12
		var part := clampf(float(_score.after if i else _score.before)/peak,0,1)
		draw_rect(Rect2(x,y+42,106,4),RULE)
		draw_rect(Rect2(x,y+42,106*part,4),TONES.get(_score.tone,Art.PAPER) if i else Art.GOLD)
