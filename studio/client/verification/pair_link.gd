extends "res://verification/pair_search.gd"

class ReceiptStub extends Control:
	var _attempt := {}


var receipt := ReceiptStub.new()


func _linked_view() -> Dictionary:
	var view := _pair_view()
	var choice: Dictionary = view.pairs[1].choices[1]
	choice.erase("missing_slot")
	choice.merge({"items":["Броня","Обувь"],"item_ids":["6","9"],"slots":[1,3],
		"reason":"Нужна заточка","sharpen":{"item_ids":["6","9"],"gold":6,"metal":4,
			"missing_gold":0,"missing_metal":2}},true)
	return view


func _accept(change := "") -> void:
	progress.hide()
	menu.page = "receipt"
	menu._report_id = "12"
	menu.calls.clear()
	var origin := {"hero":"4","slot":3,"preset":1,"id":"guard","name":"Набор","from_sets":false}
	menu._route_nodes["12"] = {"id":"targets","context":{"pair_origin":origin,"route_id":1,
		"difficulty":0,"version":1,"title":"Источник","previous_id":""}}
	var item := {"hero_id":"4","slot":3,"preset":1,"set_name":"Набор","id":"9","previous_id":"",
		"route_id":1,"difficulty":0,"key":"review","actual":{"current_find":true}}
	receipt._attempt = {"run_id":"12","attempt_id":"17","has_find":true,"find_id":"9","won":true,
		"set_target":item,"grant_version":1}
	var account := _home()
	account.revision = "20"
	account.reports = [{"id":"12","attempt_id":"17","won":true,"find_id":"9"}]
	var view := _linked_view()
	var choice: Dictionary = view.pairs[1].choices[1]
	match change:
		"other": receipt._attempt.find_id = "8"
		"earlier": item.actual.current_find = false
		"attempt": account.reports[0].attempt_id = "18"
		"campaign": menu._route_nodes.clear()
		"slot": choice.item_ids.reverse()
		"absent": choice.item_ids[0] = null
		"journal": receipt._attempt.journal_id = "supply"
		"single":
			choice.sharpen = {"item_ids":["6"],"gold":3,"metal":2,"missing_gold":0,"missing_metal":0}
	menu._replace_target(item)
	_reply("progress",account,view)
	_check(menu.calls == [{"op":"replace_target","key":"review"}],"Повторная команда при возврате")


func _run() -> void:
	_mount()
	receipt.name = "Receipt"
	menu.add_child(receipt)
	menu._screens.receipt = receipt
	await process_frame
	var pairs = progress._pairs
	for change in ["other","earlier","attempt","campaign","slot","absent"]:
		_accept(change)
		_check(not pairs.is_visible_in_tree() or (pairs._linked.is_empty() and not pairs._detail.text.contains("Находка №")),
			"Недоказанная запись · " + change)
	_accept("journal")
	_check(pairs._detail.text.contains("Источник"),"Подтверждённый источник")
	_accept("single")
	_check(pairs._apply.text == "К заточке №6" and pairs._detail.text.contains("Средств хватает"),"Осталась первая вещь")
	_accept()
	_check(pairs._apply.has_focus() and pairs._apply.text == "К заточке №9" and pairs._detail.text.contains("Находка №9")
		and pairs._detail.text.contains("Не хватает 2 металла") and not pairs._detail.text.contains("Источник"),
		"Выдача и дефицит по текущей цене")
	pairs._apply.pressed.emit()
	_check(menu.pending == "bag" and menu._skill_goal.get("item_id") == "9","Переход к конкретной вещи")
	_reply("bag",menu.snapshot,{"rows":[{"id":"9","key":"fresh","can_forge":true,"rank":"+0","owner_id":""}]})
	_check(menu.calls.size() == 3 and menu.calls.back() == {"op":"forge","key":"fresh"},"Только открыть кузницу")
	menu.free()
	await process_frame
	if not failed:
		print("GL_PAIR_LINK_OK")
	quit(1 if failed else 0)
