extends "res://verification/pair_search.gd"

const Trial := preload("res://r02/gear/pair_trial.gd")
var gear = preload("res://r02/gear/gear.tscn").instantiate()


func _account(revision := "41") -> Dictionary:
	var home := _home()
	home.merge({"campaign_id":"17","revision":revision})
	return home


func _sets_view(active := 0) -> Dictionary:
	var view := _pair_view()
	view.busy_reason = ""
	var ids := ["11","12","13","14"]
	view.pairs = []
	view.loadouts = []
	for i in 2:
		var name: String = ["Первый","Второй"][i]
		var id: String = ["guard","tempo"][i]
		var row := {"id":id,"title":id,"condition":"Две вещи","before":"Сейчас","after":"Будет",
			"reason":"Уже выбрано.","key":"","selected":true,"slots":[1,3] if i == 0 else [0,2],
			"item_ids":["12","14"] if i == 0 else ["11","13"],"items":["Вещь","Вещь"]}
		view.pairs.append({"name":name,"preset":i,"active":i == active,"can_try":i != active,
			"selected":id,"reason":"","choices":[row]})
		view.loadouts.append({"name":name,"pair":id,"item_ids":ids,"items":["А","Б","В","Г"],
			"matches_current":i == active,"skills":"Приём","targets":[]})
	return JSON.parse_string(JSON.stringify(view))


func _stock_view(review := false, active := 0) -> Dictionary:
	var data := _sets_view(active)
	for i in 2:
		data.loadouts[i].merge({"apply_key":"apply-%d" % i,"save_key":"save","reason":"","save_reason":""})
	var view := {"hero_id":"4","pairs_enabled":true,"busy_reason":"","loadouts":data.loadouts}
	if review:
		var role := {"title":"Роль","effect":"Прежняя"}
		view.loadout_offer = {"save":false,"replacement":false,"key":"confirm-b","name":"Второй","preset":1,
			"before":data.loadouts[0].items,"after":data.loadouts[1].items,"before_skills":"Приём","after_skills":"Приём",
			"role_before":role,"role_after":role,"impact":{"items":[],"hero_id":"4","preset":"second"},
			"pair_before":{"id":"guard","title":"Защита","effect":"Первый эффект"},
			"pair_after":{"id":"tempo","title":"Темп","effect":"Второй эффект"}}
	return JSON.parse_string(JSON.stringify(view))


func _verify_address() -> void:
	var home := _account()
	var trial := Trial.capture(home,_sets_view(),1)
	_check(not trial.is_empty() and Trial.capture(home,_sets_view(),0).is_empty(),"Доступна только неактивная связка")
	if trial.is_empty():
		return
	for field in ["campaign_id","revision","hero_id"]:
		var other := home.duplicate()
		other[field] = "99"
		_check(Trial.apply_key(trial,other,_stock_view()).is_empty(),"Изменение " + field)
	for field in ["busy","item","preset","owner","pair"]:
		var view := _stock_view(true)
		match field:
			"busy": view.busy_reason = "Занят"
			"item": view.loadouts[1].item_ids[2] = "99"
			"preset": view.loadout_offer.preset = 1.5
			"owner": view.loadout_offer.impact.hero_id = "5"
			"pair": view.loadout_offer.pair_after.id = "guard"
		_check(not Trial.verified(trial,home,view),"Устаревший просмотр · "+field)


func _review_set() -> bool:
	var pairs = progress._pairs
	if pairs._apply.disabled or pairs._apply.text != "Примерить набор №2":
		return false
	pairs._apply.pressed.emit()
	if menu.calls.is_empty() or menu.calls.back() != {"op":"gear"}:
		return false
	_reply("gear",_account(),_stock_view())
	if menu.calls.back() != {"op":"loadout_preview","key":"apply-1"}:
		return false
	_reply("gear",_account(),_stock_view(true))
	var sets = gear._sets
	return (sets._pair_change.is_visible_in_tree() and sets._back.has_focus()
		and sets._current.get_parsed_text().contains("Первый эффект")
		and sets._next.get_parsed_text().contains("Второй эффект") and menu.calls.back().op == "loadout_preview")


func _run() -> void:
	_mount()
	menu.get_node("Gear").free()
	gear.name = "Gear"
	gear.hide()
	menu.add_child(gear)
	menu._screens.gear = gear
	gear.loadout_requested.connect(menu._send)
	await process_frame
	_verify_address()
	menu._show_page("progress",{"home":_account(),"view":_sets_view()})
	progress._lesson._all.pressed.emit()
	progress._skills.pairs_button.pressed.emit()
	var pairs = progress._pairs
	pairs._tabs[1].pressed.emit()
	_check(_review_set(),"Примерка двух одинаково одетых наборов")
	if not failed:
		_escape()
		_check(menu.calls.size() == 3 and menu.calls.back() == {"op":"progress"} and not gear._sets._pair_change.visible,
			"Esc без надевания")
	if not failed:
		_reply("progress",_account(),_sets_view())
		_check(pairs._preset == 1 and pairs._choices[0].has_focus() and _review_set(),"Возврат к выбранной строке")
	if not failed:
		gear._sets._confirm.pressed.emit()
		gear._sets._confirm.pressed.emit()
		_check(menu.calls.size() == 6 and menu.calls.back() == {"op":"confirm","key":"confirm-b"},"Одно надевание №2")
	if not failed:
		_reply("gear",_account("42"),_stock_view(false,1))
		_check(menu.calls.back() == {"op":"progress"},"Свежая проверка после надевания")
	if not failed:
		_reply("progress",_account("42"),_sets_view(1))
		_check(pairs.visible and pairs._preset == 1 and pairs._sets[1].active and pairs._apply.disabled
			and menu.calls.size() == 7,"Действует вторая связка без повторного запроса")
	menu.free()
	await process_frame
	if not failed:
		print("GL_PAIR_TRIAL_OK")
	quit(1 if failed else 0)
