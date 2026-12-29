extends "res://verification/collection_view.gd"

# Условные снимки. Вторая семья учитывается в общих цифрах героя,
# но не должна прибавлять свои очки к выбранному комплекту.
const TWO := {"single":9,"group":0,"health":0}
const FOUR := {"single":0,"group":0,"health":7}
const SIX := {"single":0,"group":5,"health":2}
const EIGHT := {"single":8,"group":3,"health":0}
const STEPS := [TWO,FOUR,SIX,EIGHT]


func _piece(i: int) -> Dictionary:
	return {"code":10+i,"index":i,"family":1,"name":"Образец","stage":81+i if i<=4 else 128+(i-5)/2,
		"slot":[8,9,10,1,7,12,0,4][i-1]}


func _state(n: int, limit := 4) -> Dictionary:
	var active := {"single":17 if n==8 else (9 if n>=2 else 0),
		"group":8 if n==8 else (5 if n>=6 else 0),"health":9 if n>=6 else (7 if n>=4 else 0)}
	var entry := {"family":1,"name":"Образец","count":n,"bonus":active,"worn":[],"missing":[]}
	if limit>4: entry.max_threshold=limit
	for i in range(1,limit+1):
		var part := _piece(i)
		if i<=n: entry.worn.append(part)
		else:
			part.merge({"first_pct":0,"repeat_pct":11+i})
			entry.missing.append(part)
	if n<limit:
		entry.next_threshold = 2*(n/2+1)
		entry.next_bonus = STEPS[n/2]
	var total := {"single":active.single,"group":active.group,"health":active.health+13}
	return JSON.parse_string(JSON.stringify({"families":[entry] if n>0 else [],"bonus":total,
		"stats":{"single":10+total.single,"group":16+total.group,"health":36+total.health}}))


func _sample(n: int, limit := 4) -> Dictionary:
	var item := _fixture()
	item.thresholds=[]
	for i in limit/2: item.thresholds.append({"count":2*(i+1),"bonus":STEPS[i]})
	item.part = _piece(n)
	item.name = Collection.SLOTS[item.part.slot]
	item.slot = item.part.slot
	item.collection_change = {"before":_state(n-1,limit),"after":_state(n,limit)}
	return item


func _effects(n: int) -> bool:
	var view := _state(n)
	var text := Collection.summary(view)
	if not _check(text.contains("Образец %d/4"%n) and "+13" not in text and "+20" not in text,
			"итог другого комплекта не входит в эту семью"): return false
	if not _check(text.contains("Действует")== (n>=2) and text.contains("За 2 части")== (n==1)
			and text.contains("За 4 части")== (n==2 or n==3) and text.contains("+7")== (n>=2),
			"действующие и следующие прибавки · %d"%n): return false
	if n<4:
		var entry: Dictionary = view.families[0]
		entry.missing.pop_back()
		var limited := Collection.summary(view)
		if not _check("III–5" not in limited and "15 %" not in limited and limited.contains("%d/4"%n),
				"не выводить отсутствующий источник, не менять размер комплекта"): return false
		for part in entry.missing:
			if not _check(Collection.stage(part) in limited and "%d %%"%part.repeat_pct in limited,
					"каждый открытый источник со своим шансом"): return false
	return true


func _compare(n: int) -> bool:
	var item := _sample(n)
	var pair = gear._board.pair
	var swap: Dictionary = item.collection_change
	var old := _card("54",item.slot,"1")
	pair.present(item.slot,item.name,old,item,true,gear._board.text_scale,swap.before)
	var status: String = pair.get_node("Threshold").text
	if not _check(status.contains("Действует")== (n>=2) and status.contains("За 4 части")== (n in [2,3])
			and pair.get_node("Collection").text.contains("%d/4"%n),
			"состояние после надевания · %d"%n): return false
	if not _fits(pair): return false
	if n==4:
		if not _check("+7" in pair.get_node("Collection").text and "За 4" not in status,
				"последнее усиление срабатывает один раз"): return false
		old.collection_change = {"before":swap.after,"after":swap.before}
		pair.present(item.slot,item.name,item,old,true,gear._board.text_scale,swap.after)
		if not _check("−7" in pair.get_node("Collection").text and "3/4" in pair.get_node("Collection").text
				and "+9" in pair.get_node("Threshold").text and "За 4" in pair.get_node("Threshold").text,
				"снятие оставляет первый бонус и возвращает следующую цель"): return false
	item.collection_change = {"before":swap.after,"after":swap.after}
	pair.present(item.slot,item.name,item,item,true,gear._board.text_scale,swap.after)
	if not _check("та же часть" in pair.get_node("Collection").text and "+" not in pair.get_node("Collection").text,
			"дубль не меняет счётчик"): return false
	pair.present(item.slot,item.name,item,{},false,gear._board.text_scale,swap.after)
	return _fits(pair) and _check(pair.get_node("Threshold").text==status,"эффект на герое совпадает с примеркой")


func _extended(limit: int) -> bool:
	var pair = gear._board.pair
	for n in range(5,limit+1):
		var item := _sample(n,limit)
		var swap: Dictionary = item.collection_change
		var summary := Collection.summary(swap.after)
		var entry := Collection.result(item)
		var old := _card("54",item.slot,"1")
		pair.present(item.slot,item.name,old,item,true,gear._board.text_scale,swap.before)
		if not _fits(pair): return false
		if not _check("Кольцо" in summary and "Кольцо I" not in summary,
				"рекомендуемая позиция не определяет руку для кольца"): return false
		if not _check("%d/%d"%[n,limit] in pair.get_node("Collection").text
				and Collection.bonus(entry.bonus) in summary and "Надето · 1 · Вторая рука" in summary
				and ("За 6 частей" in summary)==(n==5) and ("За 8 частей" in summary)==(n>=6 and n<limit)
				and ("За 8 частей" in Collection.condition(item))==(limit==8),
				"состав, текущая и следующая прибавка · %d/%d"%[n,limit]): return false
		if n%2==0:
			old.collection_change = {"before":swap.after,"after":swap.before}
			pair.present(item.slot,item.name,item,old,true,gear._board.text_scale,swap.after)
			if not _fits(pair) or not _check("−" in pair.get_node("Collection").text
					and "За %d частей"%n in Collection.effects(Collection.result(old)),"возврат ниже порога"): return false
		item.collection_change={"before":swap.after,"after":swap.after}
		if not _check("та же часть" in Collection.change(item),"дубль не открывает новую ступень"): return false
	return true


func _first_chance() -> bool:
	var previous := root.content_scale_size
	var width := clampi(root.size.x,740,1280)
	var factor := maxf(1.0,maxf(740.0/width,0.8)*root.content_scale_factor)
	root.content_scale_size = Vector2i(width*factor,720*factor)
	var page := Preview.new()
	root.add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.view.collection = _state(1)
	var board := Control.new()
	var source := Button.new()
	var modal := preload("res://studio/chapters/dialog.gd").new()
	page.add_child(board)
	board.add_child(source)
	page.add_child(modal)
	var item := _sample(1)
	item.kind = item.name
	item.power = 1
	var row := {"title":item.name+" · "+item.stat,"first_pct":0,"repeat_pct":17,"item":item}
	Rewards.forecast(modal,[row],source,board,"III–2",false)
	_key(KEY_TAB)
	_key(KEY_ENTER)
	await process_frame
	if not _check(modal.card.pinned and "Только на повторах" in modal.sheet.get_node("Intro").text
			and "17 %" in modal.card.get_node("Odds").text,"одна строка без гарантии за первую победу"): return false
	var text: String = modal.card.get_node("Condition").text
	if not _check("уже надета" in text and "III–3" in text and "III–4" in text and "III–5" in text,
			"карточка отмечает надетую часть и три доступных источника"): return false
	if not _fits(modal.sheet) or not _fits(modal.card): return false
	_key(KEY_ESCAPE)
	if not _check(modal.sheet.get_node("Icon0").has_focus(),"фокус обратно на значок"): return false
	_key(KEY_ESCAPE)
	if not _check(not modal.visible and source.has_focus(),"фокус обратно на источник"): return false
	page.view.collection = _state(1,8)
	page.view.cleared = 128
	var rows := []
	for i in 2:
		item = _sample(5+i,8)
		item.kind = item.name
		item.power = 1
		rows.append({"title":item.name,"item":item,"first_pct":0,"repeat_pct":16+i})
	Rewards.forecast(modal,rows,source,board,"IV–8",true)
	await process_frame
	if not _fits(modal.sheet) or not _check("независимы" in modal.sheet.get_node("Intro").text,
			"независимые броски на одном этапе"): return false
	for i in 2:
		modal.sheet.get_node("Icon%d"%i).pressed.emit()
		await process_frame
		var condition: String = modal.card.get_node("Condition").text
		if not _fits(modal.card) or not _check(modal.sheet.get_node("Odds%d_1"%i).text=="%d %%"%(16+i)
				and "%d %%"%(16+i) in modal.card.get_node("Odds").text and "1/8" in condition
				and "IV–8 · %d %%"%(17-i) in condition and "IV–9" not in condition,
				"у каждой части свой шанс, ещё закрытый источник не показан"): return false
		_key(KEY_ESCAPE)
	page.free()
	root.content_scale_size = previous
	return true


func _run() -> void:
	for count in range(1,5):
		if not _effects(count): return
	for width in [740,1280,1600]:
		for scale in [1.0,1.25]:
			await _resize(width,scale)
			gear = Gear.instantiate()
			root.add_child(gear)
			gear.present(_view(12))
			await process_frame
			for count in range(1,5):
				if not _compare(count): return
			for limit in [6,8]:
				if not _extended(limit): return
			gear.free()
			if not await _first_chance(): return
	print("COLLECTION_THRESHOLDS_OK")
	quit(0)
