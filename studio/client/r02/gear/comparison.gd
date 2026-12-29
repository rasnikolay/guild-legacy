extends Control

# Два экземпляра и один набор последствий для выбранного героя.
# Прогноз героя приходит из адаптера. На самих карточках сравниваем
# только одноимённые свойства предметов из того же снимка.
const Art := preload("res://r02/gear/art.gd")
const Collection := preload("collection.gd")
const ItemUI := preload("res://r02/gear/item_ui.gd")
const Caption := preload("res://r02/gear/find_review.gd").Caption
const Finish := preload("finish.gd")
const TONES := {"gain": Finish.MINT, "loss": Finish.CORAL}
const UI := preload("res://studio/design/ui.gd")
const WIDTH := 228
const GAP := 14
const RIGHT := WIDTH + GAP
const SCORE_COLUMN := 112
const SCORE_HEIGHT := 54
const CHANGE_TIME := 0.17
const MID := HORIZONTAL_ALIGNMENT_CENTER
const END := HORIZONTAL_ALIGNMENT_RIGHT
const START := HORIZONTAL_ALIGNMENT_LEFT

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
var _properties: Array[Dictionary] = []
var _rows_y := 0
var _pitch := 0
var _footnote := false
var _score := {}
var _show_score := false
var _choice := Control.new()
var _choice_art: Art
var _choice_id := ""
var _phase := 1.0
var reduced_motion := false:
	set(value):
		reduced_motion = value
		if value: _settle()


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_process(false)
	# Только знак и свет на правой полосе. Подписи, рамки и надетая вещь
	# остаются на месте и не перерисовываются на каждом шаге перехода.
	_choice.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_choice, false, Node.INTERNAL_MODE_FRONT)
	_choice.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_choice_art = Art.new(_choice)
	_choice.draw.connect(_draw_choice)
	visibility_changed.connect(_settle)


func _update_choice() -> void:
	# У двух одноимённых экземпляров могут совпасть все свойства, кроме id.
	var id: String = _items[1].get("id", "")
	if id != _choice_id:
		var swap := not id.is_empty() and not _choice_id.is_empty()
		_choice_id = id
		_pose(0.0 if swap and not reduced_motion and is_visible_in_tree() else 1.0)
	else:
		_choice.queue_redraw()


func _pose(phase: float) -> void:
	_phase = phase
	_choice.self_modulate.a = lerpf(0.56, 1.0, smoothstep(0.0, 1.0, phase))
	_choice.queue_redraw()
	set_process(phase < 1.0)


func _settle() -> void:
	if _phase < 1.0: _pose(1.0)


func _process(delta: float) -> void:
	_pose(minf(1.0, _phase + delta / CHANGE_TIME))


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
	_collect_properties()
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
	_show_score = not _score.is_empty() and (affected or not _on_cards(_score))
	_bottom = int(size.y) - (SCORE_HEIGHT if _show_score else 0) - footer
	var lines: Array = Collection.rows(chosen) if affected else chosen.get("comparison",[])
	var metric: String = "Удар без щита и ОЗ" if affected else chosen.get("metric","")
	_effects(metric,lines,stock,affected)
	_arrange_cards()
	for i in 2:
		_card(i)
		for j in _properties.size(): _property(i,j)
	if _show_score:
		var hint: String = _score.get("hint","")
		var title_score := "С учётом комплекта" if affected else "Оценка с бонусами"
		var ink: Color = TONES.get(_score.tone,Art.PAPER)
		_text("Before",Rect2(0,_bottom,112,40),_score.before,24,Art.PAPER,MID,true,hint)
		_text("Score",Rect2(112,_bottom,246,24),title_score,17,Art.PAPER,MID,true,hint)
		_text("Delta",Rect2(112,_bottom+24,246,26),_score.delta,22,ink,MID,true,hint)
		_text("After",Rect2(358,_bottom,112,40),_score.after,24,ink,MID,true,hint)
	_update_choice()
	queue_redraw()


# Условие входит в ключ. Например, прибавки урона по щиту и по группе
# остаются разными строками, даже если на вещах написано одно число.
func _collect_properties() -> void:
	_properties.clear()
	var positions := {}
	for field in ["stat","effect"]:
		for side in 2:
			var item := _items[side]
			var raw: String = item.get(field,"")
			if raw.is_empty(): continue
			var parts := raw.rsplit(" +",true,1)
			var numeric := parts.size() == 2 and parts[1].is_valid_int() and parts[0] in ["Атака","Здоровье","Урон"]
			var title := parts[0] if numeric else raw
			var condition: String = item.get("condition","") if field == "effect" else ""
			var key := [field,title,condition]
			if not positions.has(key):
				positions[key] = _properties.size()
				_properties.append({"title":title,"condition":condition,"numbers":[null,null],"raw":["",""],"numeric":numeric})
			var row := _properties[int(positions[key])]
			row.raw[side] = raw
			if numeric: row.numbers[side] = int(parts[1])


func _arrange_cards() -> void:
	var room := _cards_end - _top
	# Расстояние между строками не зависит от числа свободных мест.
	_pitch = 30 if room >= 215 else 24
	var rows := _pitch * _properties.size()
	_footnote = room-rows >= 120
	var front := room-rows-(34 if _footnote else 8)
	_stacked = front >= 172
	if _stacked:
		_radius = mini(58,(front-108)/2)
		_icons_y = _top+39+_radius
		_rows_y = _icons_y+_radius+69
	else:
		_radius = clampi((front-40)/2,16,34)
		_icons_y = _top+28+maxi(24,_radius)
		_rows_y = _top+maxi(77,32+2*_radius)


static func _signed(amount: int) -> String:
	return ("%+d"%amount).replace("-","−") if amount != 0 else "0"


func _property(side: int, index: int) -> void:
	var row := _properties[index]
	var x := RIGHT if side else 0
	var key := ("Bag" if side else "Worn") + "Stat" + (str(index) if index else "")
	var title: String = row.title
	if not row.condition.is_empty():
		title = {"Живы 2+ врага":"Урон · 2+", "У цели есть щит":"Урон · щит"}.get(row.condition,row.condition)
	var amount: Variant = row.numbers[side]
	var value := "—" if amount == null else "+"+str(amount)
	var ink := Art.SOFT
	var spoken: String = ("В сумке, " if side else "Надето, ") + (
			row.title + ", нет" if row.raw[side].is_empty() else row.raw[side])
	if row.numeric and not _items[0].is_empty() and not _items[1].is_empty() and not _items[1].get("comparison_changed",false):
		var old := int(row.numbers[0]) if row.numbers[0] != null else 0
		var next := int(row.numbers[1]) if row.numbers[1] != null else 0
		if old != next:
			var higher := next > old if side else old > next
			ink = TONES.gain if higher else TONES.loss
			if amount != null: value += " ↑" if higher else " ↓"
			spoken += ", больше" if higher else ", меньше"
			if side:
				value += " " + _signed(next-old)
				spoken += ", изменение " + _signed(next-old)
	var hint: String = row.condition
	if not hint.is_empty(): spoken += ", " + hint
	var y := _rows_y+_pitch*index
	var width := WIDTH-24
	var digits := 96 if side else 74
	if not row.numeric and not row.raw[side].is_empty():
		value = ""
		digits = 0
	_text(key,Rect2(x+12,y,width-digits,_pitch),title,17,ink,START,false,hint)
	_labels[key].accessibility_name = spoken
	_text(key+"Amount",Rect2(x+12+width-digits,y,digits,_pitch),value,18,ink,END,true,hint)


func _on_cards(row: Dictionary) -> bool:
	if _properties.is_empty() or _items[1].get("comparison_changed",false): return false
	var values: Array = _properties[0].numbers
	if values.has(null): return false
	return row.get("before") == str(values[0]) and row.get("after") == str(values[1]) and row.get("delta") == _signed(values[1]-values[0])


# Один итог только для разных условий одной и той же характеристики.
# Не сворачиваем урон и здоровье комплекта даже при совпадении чисел.
static func same_result(lines: Array) -> bool:
	if lines.size() < 2: return false
	for row: Dictionary in lines:
		for key in ["before","after","delta","tone"]:
			if row.get(key) != lines[0].get(key): return false
	return true


func _effects(metric: String, lines: Array, stock: bool, affected: bool) -> void:
	_cards_end = _bottom-10
	if lines.is_empty(): return
	var same := not affected and not metric.is_empty() and same_result(lines)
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
	var px := 23 if height >= 44 else 18
	_text("WornValue"+str(index),Rect2(220,y,64,height),row.get("before",""),px,Art.PAPER,MID,true,hint)
	if not stock: return
	var ink: Color = TONES.get(row.get("tone",""),Art.PAPER)
	_text("Arrow"+str(index),Rect2(284,y,32,height),"→",20,Art.SOFT,MID,false,hint)
	_text("BagValue"+str(index),Rect2(316,y,66,height),row.get("after",""),px,ink,MID,true,hint)
	_text("BagDelta"+str(index),Rect2(386,y,78,height),row.get("delta",""),px-1,ink,END,true,hint)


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
	var long_id := _art.width(short_id, 15) > 58
	var id_width := 96 if long_id else 58
	# Даже при коротком номере оставляем между подписями свободный зазор.
	var padding := 12 if long_id else 9 + id_width + 4
	var label := 102 if long_id else WIDTH - 2 * padding
	_text(key+"Title",Rect2(x+padding,_top+4,label,24),"В сумке" if right else "Надето",16,
			Finish.GOLD if right else Art.SOFT,START if long_id else MID)
	_text(key+"Id",Rect2(x + WIDTH - 9 - id_width, _top + 4, id_width, 24),
			short_id,15,Art.SOFT,END,false,number if short_id != number else "")
	var width := WIDTH-24
	var start := 12 if _stacked else 18+2*_radius
	var text_width := width if _stacked else WIDTH-start-8
	var align := MID if _stacked else START
	var name_y := _icons_y+_radius+5 if _stacked else _icons_y-24
	var name_height := 32 if _stacked else 25
	if item.is_empty():
		_text(key+"Empty",Rect2(x+start,name_y,text_width,name_height),"Выберите вещь" if right else "Свободно",18,Art.SOFT,align)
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
		_text(key+"Name",Rect2(x+start,name_y,text_width,name_height),title,27,_art.tint(item) if item.has("color") else UI.TITLE,align,true,hint)
		var tag := Collection.tag(item)
		if tag.is_empty() and _items[1-index].has("part"): tag = "Без комплекта"
		if not tag.is_empty(): hint += "\n" + item.get("quality","")
		_text(key+"Quality",Rect2(x+start,name_y+name_height,text_width,24),item.get("quality","") if tag.is_empty() else tag,
				16,Art.GOLD if item.has("part") else Art.SOFT,align,false,hint if not tag.is_empty() else "")
		if not _footnote: return
		var info := Rect2(x+12,maxi(_cards_end-30,_rows_y+_properties.size()*_pitch+3),width,23)
		var extra := ""
		if item.has("part"):
			var place := Collection.repeat_stage(item.part)
			extra = item.get("quality","")
			if not place.is_empty(): extra += " · повтор " + place
		if extra.is_empty():
			extra = protection
			if extra.is_empty(): extra = item.get("source","")
		_text(key+"Extra",info,extra,15,Art.PAPER,MID)
		if not extra.is_empty(): _labels[key+"Extra"].accessibility_name = extra


func _icon_at(x: int) -> Vector2:
	return Vector2(x+WIDTH/2 if _stacked else x+10+_radius, _icons_y)


# Та же шкала, что в Finish.score_base. Длина с первого кадра соответствует
# новой оценке. Меняется только освещение внутри уже заполненного отрезка.
func _score_span() -> float:
	if not _show_score or not _score.before.is_valid_int() or not _score.after.is_valid_int(): return 0.0
	var before := int(_score.before)
	var after := int(_score.after)
	if before < 0 or after <= 0: return 0.0
	return float(SCORE_COLUMN - 16) * after / maxi(before, after)


func _score_light(u: float) -> Color:
	var light := smoothstep(u * 0.5, u * 0.5 + 0.5, _phase)
	var shade := Color(0.06, 0.12, 0.15, 0.68 * (1.0 - light))
	return shade.lerp(Color(1.0, 0.98, 0.88, 0.24), 4.0 * light * (1.0 - light))


func _draw_choice() -> void:
	if _items.size() < 2: return
	_choice_art.light = 4.0 * _phase * (1.0 - _phase)
	_choice_art.showpiece(_icon_at(RIGHT), _slot, _items[1], _radius-4 if _stacked else _radius)
	if _phase >= 1.0: return
	var span := _score_span()
	if span <= 0.0: return
	var start := Vector2(size.x - SCORE_COLUMN + 8, _bottom + SCORE_HEIGHT - 11)
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	for i in 9:
		var u := i / 8.0
		points.append(start + Vector2.RIGHT * span * u)
		colors.append(_score_light(u))
	_choice.draw_polyline_colors(points, colors, 4.0, true)


func _draw() -> void:
	if _show_score:
		Finish.score_base(self,Rect2(0,_bottom,size.x,SCORE_HEIGHT),_score,TONES.get(_score.tone,Art.PAPER),SCORE_COLUMN)
	for i in _items.size():
		var x := RIGHT if i == 1 else 0
		Finish.plate(self,Rect2(x,_top,WIDTH,_cards_end-_top),i == 1 and not _items[i].is_empty())
		var at := _icon_at(x)
		if _stacked:
			var tint := _art.tint(_items[i]) if not _items[i].is_empty() else UI.RULE
			Finish.socket(self,at,_radius,tint,_items[i].is_empty())
		if _footnote and _cards_end-36 > _rows_y+_properties.size()*_pitch:
			draw_line(Vector2(x+12,_cards_end-36),Vector2(x+WIDTH-12,_cards_end-36),UI.RULE)
		if _stacked or _footnote:
			draw_line(Vector2(x+12,_rows_y-4),Vector2(x+WIDTH-12,_rows_y-4),UI.RULE)
		if i == 0:
			_art.showpiece(at,_slot,_items[i],_radius-4 if _stacked else _radius)
