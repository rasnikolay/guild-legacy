extends RefCounted

# Проценты принадлежат этапу, а экземпляры — только последнему итогу.
const Collection := preload("res://r02/gear/collection.gd")
const UI := preload("skin.gd")
const PAGE := 5


# Сравниваем только доступные источники. Сила экземпляра и рука для кольца
# меняются без открытия нового вида вещи.
static func _kind(row: Dictionary) -> String:
	var item: Dictionary=row.get("item",{})
	var part: Variant=item.get("part")
	if part is Dictionary and part.has("code"): return "part/%d"%int(part.code)
	if not item.has("kind"): return ""
	return "/".join([item.kind,item.get("quality",""),item.get("effective_trait",""),item.get("shape","")])


static func newly_available(road: Dictionary, stage: int) -> Array[int]:
	var result: Array[int]=[]
	if stage!=int(road.get("goal",0)) or stage<1 or stage>road.get("entries",[]).size(): return result
	var rows: Array=road.entries[stage-1].get("drops",[])
	if rows.is_empty(): return result
	var previous := {"":true}
	for i in stage-1:
		for row in road.entries[i].get("drops",[]):
			previous[_kind(row)]=true
	for i in rows.size():
		if not previous.has(_kind(rows[i])): result.append(i)
	return result


static func mark(button: Button) -> void:
	var badge := Control.new()
	badge.name="NewItem"
	badge.mouse_filter=Control.MOUSE_FILTER_IGNORE
	badge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	badge.position+=Vector2(-13,10)
	button.add_child(badge)
	badge.draw.connect(func():
		badge.draw_circle(Vector2.ZERO,11,UI.DARK,true,-1,true)
		badge.draw_circle(Vector2.ZERO,9,UI.GOLD,true,-1,true)
		for dir in [Vector2.RIGHT,Vector2.DOWN]:
			badge.draw_line(-dir*5,dir*5,UI.DARK,2.4,true))
	button.accessibility_name=(button.accessibility_name if not button.accessibility_name.is_empty() else button.text)+" · Новая добыча"


static func forecast(modal: Control, rows: Array, source: Button, board: Control, stage: String, cleared: bool, fresh: Array[int]=[]) -> void:
	var marked := rows.filter(func(row): return row.get("item",{}).has("part")).size()
	modal.open_panel("Награды  ·  "+stage,source,board,298+rows.size()*56+marked*24)
	var sheet: Panel = modal.sheet
	var repeats := rows.all(func(row): return row.first_pct==0)
	var intro := "Первый приз получен. На повторах шансы независимы." if cleared \
		else "За первую победу гарантирована одна вещь. На повторах шансы независимы."
	if repeats:
		intro = "Только на повторах. Шанс проверяется за каждую победу."
		if marked==2 and rows.size()==2:
			intro = "Только на повторах. Шансы двух частей независимы."
	UI.text(sheet,Rect2(32,99,560,42),intro,16,UI.INK,false,false,true).name="Intro"
	UI.text(sheet,Rect2(32,154,318,28),"Вещь" if fresh.is_empty() else "+   Новая добыча",16,UI.MUTED if fresh.is_empty() else UI.GOLD)
	for i in 2:
		var active := (i==1)==cleared
		UI.text(sheet,Rect2(351+121*i,154,120,28),"Повтор" if i else "Впервые",16,UI.GOLD if active else UI.MUTED,true)
	var y := 189
	for i in rows.size():
		var row: Dictionary = rows[i]
		var tag := Collection.tag(row.get("item",{}))
		var h := 56 if tag.is_empty() else 80
		UI.line(sheet,Rect2(32,y,560,1))
		var icon: Button=modal.card.icon(sheet,"Icon%d"%i,Vector2(32,y+(h-44)/2),row)
		if icon and i in fresh: mark(icon)
		var inset := 52 if icon else 0
		UI.text(sheet,Rect2(32+inset,y+4,318-inset,48),row.title,16,UI.TITLE,false,false,true).name="Title%d"%i
		if not tag.is_empty():
			UI.text(sheet,Rect2(32+inset,y+52,318-inset,24),tag,16,UI.GOLD).name="Part%d"%i
		for j in 2:
			var pct := int(row.repeat_pct if j else row.first_pct)
			var color := UI.GOLD if (j==1)==cleared else UI.MUTED
			UI.text(sheet,Rect2(351+121*j,y+4,120,h-8),"%d %%"%pct,18,color,true).name="Odds%d_%d"%[i,j]
		y+=h
	var bottom := y
	UI.line(sheet,Rect2(32,bottom,560,1))
	UI.text(sheet,Rect2(32,bottom+9,560,66),
		"В серии ×5 одна часть может выпасть несколько раз. Для бонуса нужны разные части на одном герое." if repeats
		else "0 % в столбце «Впервые» — только на повторах. В серии ×5 за каждую победу можно получить несколько вещей или ни одной.",
		16,UI.MUTED,false,false,true)
	modal.seal("Close")


static func choices(page: Control, index: int, initial: bool) -> void:
	var modal = page.modal
	var items: Array = page.receipt.loot
	var start := (index/PAGE)*PAGE
	var end := mini(items.size(),start+PAGE)
	var title: String = "Находки  ·  "+page._number(int(page.receipt.last.stage))
	var many := items.size()>PAGE
	var h := 181+mini(items.size(),PAGE)*56+(76 if many else 0)
	if initial:
		modal.open_panel(title,page.labels.get_node("Loot"),page.board,h)
	else:
		modal.reset(title,h)
	var sheet: Panel = modal.sheet
	UI.text(sheet,Rect2(32,95,560,52),"Выберите вещь для сравнения со снаряжением основателя.",
		16,UI.MUTED,false,false,true).name="Hint"
	for i in range(start,end):
		var row: Dictionary = items[i]
		var desc := "№%s  ·  %s"%[row.item_id,row.title]
		var win := "Победа №%d"%row.win
		var y := 154+56*(i-start)
		var icon: Button=modal.card.icon(sheet,"Icon%d"%i,Vector2(32,y+3),row)
		var inset := 52 if icon else 0
		var b := UI.button(sheet,"Item%d"%i,Rect2(32+inset,y,560-inset,50),"",page.inspect_reward.bind(i))
		var item: Dictionary=row.get("item",{})
		var tag := Collection.tag(item)
		if not tag.is_empty(): desc+="  ·  "+tag
		var stat: String=item.get("stat","")
		var detail: String=item.get("property","")
		if not detail.is_empty(): stat+="  ·  "+detail
		b.tooltip_text=desc+"  ·  "+win
		if not stat.is_empty(): b.tooltip_text+="\n"+stat
		b.accessibility_name=b.tooltip_text
		# У номера победы до десяти цифр. Оставляем ему одну полную строку,
		# а у названия сохраняем перенос и зазор до номера.
		var description := UI.text(b,Rect2(14,1,396-inset,48),desc,16,UI.TITLE,false,false,true)
		var count := UI.text(b,Rect2(0,1,144,48),win,15,UI.GOLD,true)
		var font := count.get_theme_font("font")
		var measured := font.get_string_size(win,HORIZONTAL_ALIGNMENT_LEFT,-1,count.get_theme_font_size("font_size"))
		count.size.x=maxf(144,ceilf(measured.x)+8)
		count.position.x=b.size.x-5-count.size.x
		description.size.x=count.position.x-15
		if not stat.is_empty() and description.get_line_count()==1:
			description.size.y=24
			UI.text(b,Rect2(14,25,description.size.x,24),stat,15,UI.GOOD).name="Stat"
	if many:
		var y := h-75
		UI.button(sheet,"Previous",Rect2(32,y,159,46),"‹  Назад",choices.bind(page,maxi(0,start-PAGE),false)).disabled=start==0
		UI.text(sheet,Rect2(194,y,236,46),"%d–%d из %d"%[start+1,end,items.size()],16,UI.INK,true)
		UI.button(sheet,"Next",Rect2(433,y,159,46),"Дальше  ›",choices.bind(page,end,false)).disabled=end==items.size()
	modal.seal("Item%d"%index)
