extends "res://verification/loot_route.gd"

const Chapters := preload("res://verification/chapters.gd")

var screen
var gear


func _press(id: String) -> bool:
	var place: Control = screen.modal.sheet if screen.modal.visible else screen.labels
	var button := place.get_node_or_null(NodePath(id)) as Button
	return _check(button != null,"нет кнопки " + id) and _tap(button)


func _deploy() -> bool:
	return Chapters.deploy(self,_tap)


func _finish_view() -> bool:
	return Chapters.finish_view(self)


func _to_gate(n: int) -> bool:
	return await Chapters.to_gate(self,n)


func _forecast(cleared: bool) -> bool:
	var before: Dictionary = game.snapshot.duplicate(true)
	var rows: Array = screen.view.entries[9].drops
	if not _check(rows.size() == 3 and rows[0].first_pct == 100,"правило первой победы"): return false
	if not _check(screen.labels.get_node("Drops").has_node("NewItem") != cleared,"метка доступна до первой победы"): return false
	if not _press("Drops"): return false
	await process_frame
	var sheet: Control = screen.modal.sheet
	if not _check(sheet.get_node("Title0").text == "Шлем · Здоровье +2","прогноз показывает базовое здоровье"): return false
	for i in rows.size():
		if not _check(sheet.get_node("Icon%d"%i).has_node("NewItem") != cleared,"новая вещь в прогнозе"): return false
		if not _check(sheet.get_node("Title%d"%i).text == rows[i].title,"прогноз вида"): return false
		for mode in 2:
			var label: Label = sheet.get_node("Odds%d_%d"%[i,mode])
			var pct: int = rows[i].repeat_pct if mode else rows[i].first_pct
			if not _check(label.text == "%d %%"%pct,"прогноз процента"): return false
			if bool(mode) == cleared and not _check(label.get_theme_color("font_color") == screen.UI.GOLD,"выделен текущий приз"): return false
	_key(KEY_ESCAPE)
	return _check(game.snapshot == before and screen.labels.get_node("Drops").has_focus(),"просмотр без выдачи")


func _threshold() -> bool:
	if not _check(not screen.labels.has_node("Drops") and not screen.labels.has_node("Loot"),"обычный этап без вещевой награды"): return false
	if not _press("Target") or not await _to_gate(10): return false
	if not _check(screen.target == 10 and screen.receipt.loot.is_empty(),"дорога до рубежа"): return false
	if not await _forecast(false): return false
	if not _deploy() or not await _page("chapters"): return false
	if not _check(screen._watching and screen.receipt.loot.is_empty() and not screen.labels.has_node("Loot"),"после поражения нет находки"): return false
	if not _press("Done") or not _press("Lessons") or not _press("Train0") or not await _page("chapters"): return false
	if not _press("Close") or not _deploy() or not await _page("chapters"): return false
	if not _check(screen._watching and screen.receipt.first and screen.receipt.loot.size() == 1,"один первый приз"): return false
	if not _check(not screen.labels.has_node("Loot") and not screen.labels.has_node("Found")
			and not screen.labels.has_node("FoundIcon"),"до конца боя находка не должна раскрыться"): return false
	var before: Dictionary = game.snapshot.duplicate(true)
	var issued: Dictionary = screen.receipt.duplicate(true)
	if not await _finish_first(screen): return false
	# Повторный расчёт последнего кадра снова посылает сигнал завершения.
	screen.field._simulate()
	if not _check(screen._watching and game.pending.is_empty() and game.snapshot == before and screen.receipt == issued,
			"конец показа не повторяет бой и выдачу"): return false
	var row: Dictionary = screen.receipt.loot[0]
	return _check(row.stage == 10 and row.win == 1 and row.item_id is String and not row.title.is_empty(),"экземпляр с номером победы")


func _first() -> bool:
	var row: Dictionary = screen.receipt.loot[0]
	var before: Dictionary = game.snapshot.duplicate(true)
	var issued: Dictionary = screen.receipt.duplicate(true)
	var line: Array = screen._line_for(10)
	var old_key: String = screen.view.key
	if not _check(screen.labels.get_node("Found").text.contains(row.item_id),"номер в результате"): return false
	var point := _bounds(screen.labels.get_node("Loot")).get_center()
	if not _press("Loot") or not await _page("gear"): return false
	_mouse(point,true)
	if not await _scales(gear._equip,[gear._back,gear._equip,gear._retry]): return false
	if not _check(gear._review.visible and gear._problem == "" and gear._review._right.id == row.item_id
			and gear._equip.has_focus() and game.pending == "","сравнение именно первого приза"): return false
	if not _check(row.item.stat == "Здоровье +2" and gear._review._right.stat == row.item.stat
			and gear._review._right.rank == "+0","у находки и сравнения одно здоровье при нулевой заточке"): return false
	_key(KEY_ESCAPE)
	if not await _page("chapters"): return false
	if not _check(screen.selected == 10 and screen.target == 11 and screen._line_for(10) == line
			and screen.receipt == issued and not screen._watching and screen.labels.get_node("Loot").has_focus()
			and screen.view.key != old_key and game.snapshot == before,"отказ вернул тот же этап и обновил ключ"): return false
	if not await _forecast(true): return false
	if not _press("Loot") or not await _page("gear"): return false
	var equip := _bounds(gear._equip).get_center()
	if not _tap(gear._equip): return false
	_mouse(equip,true)
	if not await _page("gear"): return false
	if not _check(gear._worn_id == row.item_id and not gear._equip.visible and gear._retry.has_focus()
			and int(game.snapshot.revision) == int(before.revision)+1,"одна команда надевания"): return false
	var equipped: Dictionary = game.snapshot.duplicate(true)
	if not _tap(gear._retry) or not await _page("chapters"): return false
	if not _check(screen.selected == 10 and not screen._watching and screen._line_for(10) == line
			and screen.labels.get_node("Loot").has_focus() and screen.receipt == issued,"явный возврат к этапу"): return false
	_key(KEY_ENTER)
	if not await _page("gear"): return false
	if not _check(gear._worn_id == row.item_id and gear._review._right.id == row.item_id and not gear._equip.visible,"повторное открытие надетой вещи"): return false
	_key(KEY_ESCAPE)
	if not await _page("chapters"): return false
	if not _check(screen.selected == 10 and screen.receipt == issued and not screen._watching
			and not screen.lineup.visible and game.pending.is_empty(),"возврат без повторного запуска боя"): return false
	for key in ["revision","gold","metal","equipment"]:
		if not _check(game.snapshot[key] == equipped[key],"без повторной выдачи · "+key): return false
	return true


func _inspect_repeat(issued: Dictionary) -> bool:
	if issued.loot.is_empty():
		return _check(not screen.labels.has_node("Loot"),"пустой итог без сравнения")
	var before: Dictionary = game.snapshot.duplicate(true)
	var index: int = issued.loot.size()-1
	if not _press("Loot"): return false
	if index>0:
		for i in range(index/5):
			if not _press("Next"): return false
		if not _press("Item%d"%index): return false
	if not await _page("gear"): return false
	if not _check(gear._review._right.id == issued.loot[index].item_id,"последний выданный номер"): return false
	_key(KEY_ESCAPE)
	if not await _page("chapters"): return false
	if index>0:
		if not _check(screen.modal.visible and screen.modal.sheet.get_node("Item%d"%index).has_focus(),
				"возврат к выбранной строке"): return false
		_key(KEY_ESCAPE)
	return _check(screen.receipt == issued and game.snapshot == before and not screen._watching
			and screen.labels.get_node("Loot").has_focus(),"просмотр находок не повторяет выдачу")


func _series() -> bool:
	var original: Dictionary = screen.receipt.loot[0]
	var seen := {}
	for win in range(2,7):
		if not _deploy() or not await _page("chapters"): return false
		var battle: Dictionary = screen.receipt.duplicate(true)
		if not _check(not battle.first and battle.wins == 1 and battle.last.stage == 10
				and battle.last.heroes[0].equipment == game.snapshot.equipment,
				"один повтор обновлённым составом"): return false
		for row in battle.loot:
			if not _check(row.stage == 10 and row.item_id != original.item_id and not seen.has(row.item_id)
					and row.win == win, "экземпляр выдан за свой повтор"): return false
			seen[row.item_id] = true
		if not _finish_view() or not await _inspect_repeat(battle): return false
	if not await _explicit(): return false
	var before: Dictionary = game.snapshot.duplicate(true)
	var issued: Dictionary = screen.receipt.duplicate(true)
	# Даже со свежим ключом старый номер не должен открывать соседний экземпляр.
	game._send({"op":"chapter_gear","key":screen.view.key,"id":original.item_id})
	for i in 200:
		if game.pending.is_empty(): break
		await process_frame
		OS.delay_msec(2)
	return _check(not game.last_error.is_empty() and game.page=="chapters" and game.snapshot==before
			and screen._notice.text==game.last_error and screen.receipt==issued,"отказ для предыдущей выдачи")


func _explicit() -> bool:
	var revision := int(game.snapshot.revision)
	if not _press("Action") or not _check(screen.lineup.visible,"подготовка повтора"): return false
	var point := _bounds(screen.lineup.start).get_center()
	var sent := []
	var track := func(command): sent.append(command)
	screen.requested.connect(track)
	if not _tap(screen.lineup.start): return false
	_mouse(point,true)
	if not await _page("chapters"): return false
	if not _check(sent.size() == 1 and sent[0].order.kind == "deploy" and sent[0].order.stage == 10
			and screen._watching and not screen.receipt.first and screen.receipt.wins == 1
			and int(game.snapshot.revision) == revision+1,"двойное нажатие отправляет один приказ"): return false
	var before: Dictionary = game.snapshot.duplicate(true)
	var issued: Dictionary = screen.receipt.duplicate(true)
	_key(KEY_ESCAPE)
	await process_frame
	screen.requested.disconnect(track)
	return _check(sent.size() == 1 and not screen._watching and not screen.lineup.visible and screen.selected == 10 and game.pending.is_empty()
			and game.snapshot == before and screen.receipt == issued,"повтор закрывается сразу без повторной выдачи")


# Отдельная панель без подключения к адаптеру. Длинный список не зависит от случайной серии.
func _many() -> bool:
	var data: Dictionary = screen.view.duplicate(true)
	var account: Dictionary = screen.home.duplicate(true)
	screen.hide()
	var sample = preload("res://studio/chapters/page.gd").new()
	root.add_child(sample)
	sample.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var commands := []
	sample.requested.connect(func(command): commands.append(command))
	data.receipt.loot=[]
	sample.present(data,account)
	if not _check(not sample.labels.has_node("Loot"),"пустой результат без находок"): return false
	for i in 15:
		data.receipt.loot.append({"item_id":str(9007199254740993+i),"title":"Образец","stage":10,"win":2+i/3})
	sample.present(data,account)
	sample.field.frame=sample.receipt.last.ticks+25
	sample.field._simulate()
	await process_frame
	if not _tap(sample.labels.get_node("Loot")): return false
	var sheet: Control = sample.modal.sheet
	for step in 3:
		if step>0 and not _tap(sheet.get_node("Next")): return false
		for i in 5:
			var index := step*5+i
			var b: Button = sheet.get_node("Item%d"%index)
			if not _check(_visible(b) and b.tooltip_text.contains(data.receipt.loot[index].item_id),"сохранён порядок находок"): return false
	var target: Button = sheet.get_node("Item14")
	target.grab_focus()
	if not await _scales(target,[sheet.get_node("Close"),sheet.get_node("Previous"),target]): return false
	if not _tap(target): return false
	if not _check(commands==[{"op":"chapter_gear","key":data.key,"id":data.receipt.loot[14].item_id}],
			"номер выбранной вещи без округления"): return false
	sample.show_error("Вещь недоступна")
	if not _check(sample.modal.visible and sheet.get_node("Hint").text=="Вещь недоступна","объяснение на том же месте"): return false
	if not _tap(target): return false
	sample.hide()
	sample.show()
	data.receipt=null
	sample.present(data,account)
	if not _check(sample.modal.visible and sheet.get_node("Item14").has_focus(),"возврат на последнюю страницу"): return false
	_key(KEY_ESCAPE)
	if not _check(not sample.modal.visible and sample.labels.get_node("Loot").has_focus() and commands.size()==2,
			"выход к этапу без боя"): return false
	sample.free()
	return true


func _new_kind() -> bool:
	var rewards = preload("res://studio/chapters/rewards.gd")
	var ring := {"item":{"kind":"Кольцо","slot":12,"power":3,"quality":"Обычное"}}
	var next := ring.duplicate(true)
	next.item.slot=13
	next.item.power=6
	var different := next.duplicate(true)
	different.item.quality="Редкое"
	var part := {"item":{"part":{"code":1,"index":1,"name":"Образец"}}}
	var other := part.duplicate(true)
	other.item.part.code=2
	var road := {"goal":2,"entries":[{"drops":[ring,part]},{"drops":[next,different,part,other]}]}
	return _check(rewards.newly_available(road,2)==[1,3] and rewards.newly_available(road,1).is_empty(),
			"плюс только у новой редкости и новой части, независимо от руки, силы и подписи")


func _run() -> void:
	if not _new_kind(): return
	if not await _start(): return
	await _resize(1280,1.0)
	if not await _prepare(): return
	screen = game.get_node("Chapters")
	gear = game.get_node("Gear")
	if OS.get_environment("GL_TEST_WIDE") != "1": await _resize(740,1.25)
	if not await _threshold() or not await _first(): return
	if not await _series() or not await _many(): return
	print("CHAPTER_LOOT_OK")
	quit(0)
