extends "res://verification/pair_search.gd"

const Steps := preload("res://r02/progress/pair_steps.gd")
var forge = preload("res://r02/forge/forge.tscn").instantiate()


func _funds(n: int) -> Dictionary:
	var home := _home(str(6-3*n),str(2-n))
	home.merge({"campaign_id":"17","revision":str(41+n)})
	return home


func _steps_view(paid: Array) -> Dictionary:
	var n := paid.size()
	var view := _pair_view()
	var pair: Dictionary = view.pairs[1].choices[1]
	pair.erase("missing_slot")
	pair.merge({"item_ids":["11","12"],"items":["Броня №11","Обувь №12"],"slots":[1,3],
		"reason":"Нужна заточка" if n < 2 else "","key":"pick" if n == 2 else "",
		"sharpen":{"item_ids":[],"gold":3*(2-n),"metal":2*(2-n),"missing_gold":0,"missing_metal":2-n}},true)
	view.pair_steps = {"campaign_id":"17","revision":str(41+n),"hero_id":"4","item_id":"9",
		"preset":1,"name":"Набор","pair":"guard","alloy":str(2-n),"choices":[],"parts":[],
		"focus":{"id":"guild_drill","missing_gold":12+3*n,"missing_metal":1+n}}
	for id in pair.item_ids:
		view.pair_steps.parts.append({"item_id":id,"level":int(id in paid)})
		if id not in paid:
			pair.sharpen.item_ids.append(id)
			view.pair_steps.choices.append({"item_id":id,"gold":3,"metal":1,"alloy":1,
				"remaining":{"gold":str(3-3*n),"metal":str(1-n),"alloy":str(1-n)},
				"focus":{"id":"guild_drill","missing_gold":15+3*n,"missing_metal":2+n}})
	return JSON.parse_string(JSON.stringify(view))


func _shop(id: String, paid: Array) -> Dictionary:
	var view := _steps_view(paid)
	var home := _funds(paid.size())
	var before := {"level":0,"health":35,"group":8,"shielded":8,"effective_trait":""}
	var after := before.duplicate()
	after.level = 1
	var quote := Steps.choice(view.pair_steps,id)
	return {"item_id":id,"id":id,"name":"Вещь","rank":"+1" if id in paid else "+0","owner_id":"4",
		"details":"Герой","pair_steps":view.pair_steps,"workshop_enabled":true,"sources":[],
		"alloy":view.pair_steps.alloy,"workshop_stock":{"gold":home.gold,"metal":home.metal},
		"plan_escort":true,"plan_mining":true,"reforge":{"allowed":false,"reason":"Недоступно","key":""},
		"alloy_sharpen":{"id":"alloy_sharpen","allowed":true,"hero_id":"4","hero":"Рен","key":"review",
			"before":before,"after":after,"gold":3,"metal":1,"alloy_cost":1,"remaining":quote.get("remaining")}}


func _open_part(id: String, paid: Array) -> bool:
	var pairs = progress._pairs
	var i: int = pairs._ids.find(id)
	if i < 0 or not pairs._checks[i].text.contains("№"+id):
		return false
	pairs._checks[i].pressed.emit()
	if menu.calls.is_empty() or menu.calls.back() != {"op":"bag"}:
		return false
	_reply("bag",_funds(paid.size()),{"rows":[
		{"id":"13","owner_id":"4","rank":"+0","can_forge":true,"key":"other"},
		{"id":id,"owner_id":"4","rank":"+0","can_forge":true,"key":"exact"}]})
	if menu.calls.back() != {"op":"forge","key":"exact"}:
		return false
	_reply("forge",_funds(paid.size()),_shop(id,paid))
	return forge._workshop.is_visible_in_tree() and menu.calls.back().op == "forge"


func _pay_one(id: String, paid: Array) -> bool:
	if not _open_part(id,paid):
		return false
	var panel = forge._workshop
	panel._apply.pressed.emit()
	if menu.calls.back() != {"op":"reforge_preview","key":"review"}:
		return false
	var view := _shop(id,paid)
	view.reforge_offer = view.alloy_sharpen.duplicate()
	view.reforge_offer.key = "token"+id
	_reply("forge",_funds(paid.size()),view)
	if panel._apply.disabled or not panel._back.has_focus():
		return false
	panel._apply.pressed.emit()
	if menu.calls.back() != {"op":"confirm","key":"token"+id}:
		return false
	paid.append(id)
	var result := _shop(id,paid)
	result.confirmed_token = "token"+id
	_reply("forge",_funds(paid.size()),result)
	if menu.calls.back() != {"op":"progress"}:
		return false
	_reply("progress",_funds(paid.size()),_steps_view(paid))
	return progress._pairs.is_visible_in_tree() and menu.calls.back().op == "progress"


func _changed_parts() -> void:
	var trip := {"id":"11","steps":_steps_view([]).pair_steps,"gold":"6","metal":"2"}
	var view := _shop("11",["11"])
	var offer := {"id":"alloy_sharpen","key":"ok"}
	view.confirmed_token = "other"
	_check(Steps.paid(trip,_funds(1),view,offer).is_empty(),"Чужое подтверждение")
	view.confirmed_token = "ok"
	for field in ["campaign_id","hero_id","revision","gold","metal"]:
		var changed := _funds(1)
		changed[field] = "99"
		_check(Steps.paid(trip,changed,view,offer).is_empty(),"Изменение " + field)
	view.pair_steps.parts[1].level = 1
	_check(Steps.paid(trip,_funds(1),view,offer).is_empty(),"Другая ступень второй вещи")


func _run() -> void:
	_mount()
	forge.name = "Forge"
	forge.hide()
	menu.add_child(forge)
	menu._screens.forge = forge
	forge.close_requested.connect(menu._leave)
	forge.skill_requested.connect(menu._send)
	await process_frame
	_changed_parts()
	menu._show_page("progress",{"home":_funds(0),"view":_steps_view([])})
	progress._lesson._all.pressed.emit()
	progress._skills.pairs_button.pressed.emit()
	var pairs = progress._pairs
	_check(_open_part("11",[]),"Открыть первую вещь по номеру")
	if not failed:
		_escape()
		_escape()
		_check(menu.calls.back() == {"op":"progress"},"Esc к развитию")
	if not failed:
		_reply("progress",_funds(0),_steps_view([]))
		_check(pairs._checks[0].has_focus() and menu.calls.size() == 3,"Возврат к той же строке без оплаты")
	var paid := []
	if not failed:
		_check(_pay_one("12",paid) and pairs._ids == PackedStringArray(["11"]),"Начать со второй вещи")
	if not failed:
		_check(_pay_one("11",paid) and pairs._ids.is_empty() and not pairs._apply.disabled,"Отдельный выбор без применения")
	menu.free()
	await process_frame
	if not failed:
		print("GL_PAIR_STEPS_OK")
	quit(1 if failed else 0)
