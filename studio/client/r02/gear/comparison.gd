extends Control

# Два экземпляра и один набор последствий для выбранного героя.
# Прогноз героя приходит из адаптера. На самих карточках сравниваем
# только одноимённые свойства предметов из того же снимка.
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
const PersonalArt := preload("res://r02/progress/personal_art.gd")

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
var _stacked := false
var _condition_height := 0
var _stats: Array[int] = []
var _effects_pair: Array[int] = []
var _score := {}
var _plates: Array[StyleBoxFlat] = []


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	for right in [false,true]:
		var plate := StyleBoxFlat.new()
		plate.bg_color = Color("252920" if right else "0f282e")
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
	_stats = _pair("stat")
	_effects_pair = _pair("effect")
	var ring := stock and slot in [12,13]
	_text("Place",Rect2(0,0,171,44),"Кольцо" if ring else title,26,Art.PAPER,START,true)
	_top = 106 if ring else 58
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
	var show_score := not _score.is_empty() and (affected or not _on_cards(_score))
	_bottom = int(size.y) - (54 if show_score else 0) - footer
	var lines: Array = Collection.rows(chosen) if affected else chosen.get("comparison",[])
	var metric: String = "Удар без щита и ОЗ" if affected else chosen.get("metric","")
	_effects(metric,lines,stock,affected)
	var room := _cards_end-_top
	_condition_height = 24 if room >= 180 and (not worn.get("condition","").is_empty()
			or not _items[1].get("condition","").is_empty()) else 0
	room -= _condition_height
	_stacked = room >= 240
	if _stacked:
		_radius = mini(94,(room-162)/2)
		_icons_y = _top+32+(room-162)/2
	else:
		_radius = clampi((room-100)/2,22,38)
		_icons_y = _top+31+(room-86)/2
	for i in 2:
		_card(i)
	if show_score:
		var hint: String = _score.get("hint","")
		var title_score := "С учётом комплекта" if affected else "Оценка с бонусами"
		_text("Score",Rect2(6,_bottom,210,48),title_score,18,Art.SOFT,START,false,hint)
		_values(_score,-1,_bottom,48,true,hint)
	queue_redraw()


# У карточки адаптера есть только готовые строки вида «Атака +5».
# Не выводим направление из редкости, оценки или прогноза всего героя.
func _pair(field: String) -> Array[int]:
	if _items[1].get("comparison_changed",false): return []
	if field == "effect" and _items[0].get("condition","") != _items[1].get("condition",""): return []
	var values: Array[int] = []
	var title := ""
	for item in _items:
		var parts: PackedStringArray = item.get(field,"").rsplit(" +",true,1)
		if parts.size() != 2 or not parts[1].is_valid_int(): return []
		if parts[0] not in ["Атака","Здоровье","Урон"] or (not title.is_empty() and parts[0] != title): return []
		title = parts[0]
		values.append(int(parts[1]))
	return values


func _property(key: String, box: Rect2, index: int, field: String, numbers: Array[int], align: int) -> void:
	var item := _items[index]
	var value: String = item.get(field,"")
	if value.is_empty(): return
	var main := field == "stat"
	var condition: String = "" if main else item.get("condition","")
	var ink := Art.PAPER if main else Art.SOFT
	var spoken := ("Надето, " if index == 0 else "В сумке, ") + value
	if not numbers.is_empty() and numbers[0] != numbers[1]:
		var higher := numbers[index] > numbers[1-index]
		ink = TONES.gain if higher else TONES.loss
		value += " ↑" if higher else " ↓"
		spoken += ", больше" if higher else ", меньше"
		if index == 1:
			var delta := ("%+d" % (numbers[1]-numbers[0])).replace("-","−")
			value += " " + delta
			spoken += ", изменение " + delta
	if not condition.is_empty():
		spoken += ", " + condition
		if _condition_height > 0:
			_text(key+"Condition",Rect2(box.position.x,box.end.y,box.size.x,23),condition,15,Art.SOFT,align)
		else:
			value += " · " + condition
	_text(key,box,value,20 if main else 17,ink,align,main or not numbers.is_empty())
	_labels[key].accessibility_name = spoken


func _on_cards(row: Dictionary) -> bool:
	if _stats.is_empty(): return false
	var diff := _stats[1]-_stats[0]
	var delta := ("%+d"%diff).replace("-","−") if diff != 0 else "0"
	return row.get("before") == str(_stats[0]) and row.get("after") == str(_stats[1]) and row.get("delta") == delta


# Один итог только для разных условий одной и той же характеристики.
# Не сворачиваем урон и здоровье комплекта даже при совпадении чисел.
static func _same_result(lines: Array) -> bool:
	if lines.size() < 2: return false
	for row: Dictionary in lines:
		for key in ["before","after","delta","tone"]:
			if row.get(key) != lines[0].get(key): return false
	return true


func _effects(metric: String, lines: Array, stock: bool, affected: bool) -> void:
	_cards_end = mini(_top+412,_bottom-12)
	if lines.is_empty(): return
	var same := not affected and not metric.is_empty() and _same_result(lines)
	if not affected and (same or lines.size() == 1) and _on_cards(lines[0]): return
	var count := 1 if same else mini(lines.size(),3)
	var header := not same and not metric.is_empty()
	var cells := count + (1 if header else 0)
	var height := clampi((_bottom-_top-210)/cells,26,56 if same else 38)
	_cards_end = mini(_top+350,_bottom-height*cells-14)
	var y := _cards_end+14
	if header:
		_text("Metric",Rect2(6,y,452,height),metric,18,Art.GOLD,START,true)
		y += height
	for j in count:
		var row: Dictionary = lines[j]
		var caption: String = metric if same else row.get("label","")
		var hint := ""
		if same:
			var conditions := PackedStringArray()
			for line: Dictionary in lines: conditions.append(line.label)
			hint = "\n".join(conditions)
		_text("Label"+str(j),Rect2(6,y,210,height),caption,18 if same else 16,UI.INK,START,same,hint)
		_values(row,j,y,height,stock,hint)
		y += height


func _values(row: Dictionary, index: int, y: int, height: int, stock: bool, hint: String) -> void:
	var score := index < 0
	var px := 23 if height >= 44 else 18
	var before := "Before" if score else "WornValue"+str(index)
	_text(before,Rect2(220,y,64,height),row.get("before",""),px,Art.PAPER,MID,true,hint)
	if not stock: return
	var ink: Color = TONES.get(row.get("tone",""),Art.PAPER)
	_text("Arrow"+str(index),Rect2(284,y,32,height),"→",20,Art.SOFT,MID,false,hint)
	_text("After" if score else "BagValue"+str(index),Rect2(316,y,66,height),row.get("after",""),px,ink,MID,true,hint)
	_text("Delta" if score else "BagDelta"+str(index),Rect2(386,y,78,height),row.get("delta",""),px-1,ink,END,true,hint)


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
		var start := 12 if _stacked else 18+2*_radius
		var text_width := width if _stacked else WIDTH-start-8
		var align := MID if _stacked else START
		var name_y := _cards_end-130-_condition_height if _stacked else _icons_y-27
		var name_height := 36 if _stacked else 29
		_text(key+"Name",Rect2(x+start,name_y,text_width,name_height),title,26,UI.TITLE,align,true,hint)
		var tag := Collection.tag(item)
		if tag.is_empty() and _items[1-index].has("part"): tag = "Без комплекта"
		if not tag.is_empty(): hint += "\n" + item.get("quality","")
		_text(key+"Quality",Rect2(x+start,name_y+name_height,text_width,24),item.get("quality","") if tag.is_empty() else tag,
				16,Art.GOLD if item.has("part") else _art.tint(item),align,false,hint if not tag.is_empty() else "")
		var bottom := _cards_end-_condition_height
		var stat := Rect2(x+12,bottom-(64 if _stacked else 55),width,30 if _stacked else 27)
		_property(key+"Stat",stat,index,"stat",_stats,align)
		var info := Rect2(x+12,bottom-(34 if _stacked else 28),width,23)
		if not item.get("effect","").is_empty():
			_property(key+"Extra",info,index,"effect",_effects_pair,align)
			return
		var extra: String = item.get("condition","")
		if extra.is_empty() and item.has("part"):
			var place := Collection.repeat_stage(item.part)
			extra = item.get("quality","")
			if not place.is_empty(): extra += " · повтор " + place
		if extra.is_empty():
			extra = protection
			if extra.is_empty(): extra = item.get("source","")
		_text(key+"Extra",info,extra,15,Art.SOFT,align)
		if not extra.is_empty(): _labels[key+"Extra"].accessibility_name = extra


func _draw() -> void:
	for i in _items.size():
		var x := RIGHT if i == 1 else 0
		draw_style_box(_plates[i],Rect2(x,_top,WIDTH,_cards_end-_top))
		var center := x+WIDTH/2 if _stacked or _items[i].is_empty() else x+10+_radius
		var at := Vector2(center,_icons_y)
		if _stacked:
			var color := Color("ffcb6b36") if i else Color("75e6de40")
			PersonalArt.glow(self,at,_radius*1.22,color)
		_art.tile(at,_slot,_items[i],_radius,false)
