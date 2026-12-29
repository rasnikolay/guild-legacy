extends "res://verification/guild_entry.gd"

var atlas = preload("res://r02/map/map.tscn").instantiate()


func _account(gold: int, metal: int) -> Dictionary:
	var home := _home(str(gold),str(metal))
	home.campaign_id = "1"
	home.revision = str(gold)
	return home


func _terms(gold: int, metal: int) -> Dictionary:
	var view := _view()
	var row: Dictionary = view.skills.actions[1]
	row.merge({"title":"Учения гильдии","gold":60,"metal":6,"missing_gold":60-gold,
		"missing_metal":6-metal,"reason":"Нужны средства"},true)
	if gold == 60 and metal < 6:
		row.resource_source = {"kind":"salvage","item_id":"12","metal":1}
	view.focus = row.duplicate(true)
	view.focus.merge({"cost":{"gold":60,"metal":6},"have":{"gold":gold,"metal":metal},
		"missing":{"gold":60-gold,"metal":6-metal},"source":row.resource_source.duplicate()},true)
	return view


func _routes_for(gold: int, metal: int) -> Dictionary:
	var home := _account(gold,metal)
	var hero: Dictionary = home.heroes[0].duplicate(true)
	hero.merge({"reason":"","items":[],"sets":[],"exchanges":[],"experience":"0"})
	var view := {"party_home":home,"company":{"slots":["4","","","",""],"limit":3,"heroes":[hero],"recruits":[]},
		"selected":4,"focus":_terms(gold,metal).focus,"routes":[],"runs":[]}
	if gold == 43:
		view.runs = [{"id":"8","title":"Соседи","room":3,"speed":2,"paused":false,"slots":["3","","","",""]}]
	for i in 2:
		var income := 7+2*i
		var pay := {"gold":income,"xp":40+10*i,"metal":0,"missing_after":{"gold":maxi(0,60-gold-income),"metal":6-metal}}
		if gold < 60:
			pay.gold_wins = 3-i if gold == 43 else 1
		view.routes.append({"id":4,"difficulty":i,"condition":"normal" if i == 0 else "fortified",
			"scene_id":0,"location_id":0,"location":"Двор","title":"Путь","active":false,"key":"fresh%d" % i,
			"grant_version":2+i,"unlocked":true,"cleared":true,"wins":"1","best":"","detail":"","loot":[],
			"start_speed":2,"repeat_reason":"Проверить условия повтора","repeat_condition":"Победа","openings":[],"payout":pay})
	return view


func _inspect(gold: int, metal: int) -> void:
	menu.calls.clear()
	menu.page = "map"
	menu.snapshot = _account(gold,metal)
	progress.hide()
	atlas.show()
	atlas.present(JSON.parse_string(JSON.stringify(_routes_for(gold,metal))))
	atlas._show_places(0)


func _settlement() -> void:
	_inspect(43,6)
	var board = atlas._places
	board._steps[1].grab_focus()
	board._cycle(2)
	var text: String = board._facts.get_parsed_text()
	_check(text.contains("Обычная · 3") and text.contains("Укрепление · 2") and text.contains("8 золота")
		and text.contains("Проверить условия повтора"),"Обе сложности и ограничение повтора")
	var fresh := _routes_for(53,6)
	var home: Dictionary = fresh.party_home
	home.focus = fresh.focus
	menu.pending = "settle"
	_reply("run_ack",home,{})
	_check(menu.calls == [{"op":"map","refresh":true}],"Один пересчёт при выплате без сравнения вещей")
	if menu.pending != "map":
		return
	_reply("map",home,fresh)
	text = board._facts.get_parsed_text()
	_check(board.visible and board._steps[1].has_focus() and board._selected == 1
		and text.contains("обе по одной победе") and not text.contains("Обычная · 3"),"Сохранить осмотр с новой ценой")
	if not board.visible:
		return
	atlas._routes[0].payout.erase("gold_wins")
	board._update()
	_check(not board._facts.get_parsed_text().contains("обе по одной победе"),"Без второй выплаты нет сравнения")
	_escape()
	_check(not board.visible and atlas.selection() == Vector2i(4,0) and menu.calls.size() == 1,"Esc без смены пути")


func _review_metal(change: String) -> void:
	_inspect(60,5)
	var board = atlas._places
	_check(board.metal.visible and board._facts.get_parsed_text().contains("Нужен ещё металл"),"Отдельный остаток металла")
	board.metal.pressed.emit()
	_check(menu.calls == [{"op":"progress"}],"Сначала проверить условия")
	var home := _account(60,5)
	var view := _terms(60,5)
	match change:
		"campaign": home.campaign_id = "2"
		"revision": home.revision = "61"
		"item": view.focus.source.item_id = "13"
	_reply("progress",home,view)
	if not change.is_empty():
		_check(menu.calls.size() == 1,"Отклонить устаревшие условия · " + change)
		return
	_check(menu.calls.back() == {"op":"bag"},"Открыть сумку только для подтверждённой вещи")
	_reply("bag",home,_stock())
	_check(menu.calls.back() == {"op":"salvage_preview","ids":["12"]},"Проверить выбранную вещь")
	_reply("bag",home,_stock("preview"))
	_check(bag._back.has_focus(),"Фокус отмены")
	bag._back.pressed.emit()
	_reply("bag",home,_stock())
	_reply("progress",home,view)
	_check(menu.calls.slice(3) == [{"op":"bag"},{"op":"progress"}] and hall.is_visible_in_tree()
		and hall._current == view.focus.id,"После отмены вернуться к той же цели без записи")


func _run() -> void:
	_mount()
	atlas.name = "Map"
	menu.add_child(atlas)
	menu._screens.map = atlas
	atlas.party_requested.connect(menu._send)
	atlas.metal_requested.connect(menu._map_metal)
	await process_frame
	_settlement()
	for change in ["item","campaign","revision",""]:
		_review_metal(change)
	menu.free()
	await process_frame
	if not failed:
		print("GL_PRICE_ENTRY_OK")
	quit(1 if failed else 0)
