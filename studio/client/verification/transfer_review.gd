extends "res://verification/party.gd"


func _exchange_view() -> Dictionary:
	var heroes := [_hero("1"),_hero("2")]
	for hero in heroes:
		hero.name = "Ира"
	heroes[1].exchanges = [{"item_id":"9","title":"Вещь","owner":"Ира","owner_id":"1",
		"reason":"","key":"preview","preview":true}]
	return {"party_home":{"campaign_id":"17","revision":"33"},
		"company":{"limit":3,"slots":["1","","2","",""],"heroes":heroes,"recruits":[]}}


func _transfer(changed: bool) -> Dictionary:
	var active := {"id":"guard","title":"Защита","effect":"Пример"}
	var plain := {"id":"none","title":"Нет","effect":"Нет эффекта"}
	var donor := {"hero_id":"1","group_before":11,"group_after":3,"hp_before":34,"hp_after":32,
		"pair_before":active,"pair_after":plain if changed else active}
	var recipient := {"hero_id":"2","group_before":3,"group_after":11,"hp_before":30,"hp_after":32,
		"pair_before":plain,"pair_after":plain}
	var items := []
	for id in ["9","7"]:
		items.append({"id":id,"title":"Вещь","owner_before":"Ира","owner_after":"Ира","sets_before":[],"sets_after":[]})
	return {"key":"change","before":["Ира — №9","Ира — №7"],"after":["Ира — №7","Ира — №9"],
		"transfer":{"item_id":"9","replaced_id":"7","donor":donor,"recipient":recipient},
		"impact":{"hero_id":"2","items":items}}


func _check_transfer(panel: Party, mode: String) -> void:
	_calls.clear()
	panel.discard()
	var view := _exchange_view()
	panel.configure(view,-1,false)
	panel.open("2")
	panel._gear.pressed.emit()
	_check(panel._exchange.get_item_text(0).begins_with("№1 Ира"),"В списке нужен номер владельца")
	panel._review.pressed.emit()
	view.company_offer = _transfer(mode != "same")
	match mode:
		"item": view.company_offer.impact.items.reverse()
		"owner": view.company_offer.transfer.donor.hero_id = "2"
		"revision": view.party_home.revision = "34"
	panel.configure(JSON.parse_string(JSON.stringify(view)),-1,true)
	_check(_calls == [{"op":"company_preview","key":"preview"}],"Просмотр не должен совершать обмен")
	if mode in ["item","owner","revision"]:
		panel._confirm.pressed.emit()
		_check(panel._confirm.disabled and not panel._pairs.visible and _calls.size() == 1,"Другой ответ должен снять подтверждение")
		return
	var changed := mode != "same"
	_check(panel._pairs.visible == changed and panel._diff.position.y == (260 if changed else 116),
		"Подписи связок должны занимать место только при изменении")
	for value in ["№1 Ира → №2 Ира","№2 Ира → №1 Ира","34 → 32","30 → 32","11 → 3","3 → 11"]:
		_check(panel._diff.text.contains(value),"Нет разницы или номера · " + value)
	if changed:
		panel.leave()
		_check(not panel._pairs.visible and _calls.back() == {"op":"map","refresh":true},"Отмена должна только обновить карту")
	else:
		panel._confirm.pressed.emit()
		panel._confirm.pressed.emit()
		_check(_calls.size() == 2 and _calls.back() == {"op":"confirm","key":"change"},"Подтверждение должно быть единственным")


func _run() -> void:
	var panel := Party.new()
	root.add_child(panel)
	panel.requested.connect(func(request: Dictionary): _calls.append(request))
	for mode in ["changed","item","owner","revision","same"]:
		_check_transfer(panel,mode)
	if not _failed:
		print("GL_TRANSFER_REVIEW_OK")
	quit(1 if _failed else 0)
