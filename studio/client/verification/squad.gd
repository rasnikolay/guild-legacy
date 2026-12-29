extends "res://verification/workshop.gd"

func _key(code: Key) -> void:
	for down in [true,false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		root.push_input(event,true)
	await _wait()


func _give(screen) -> bool:
	if not await _fresh(screen.room.buttons.exchange): return false
	var e = screen.room
	if not await _fresh(e._members[1]): return false
	var item_index := -1
	for i in e._rows.size():
		if e._rows[i].slot == "Сапоги" and not e._rows[i].equipped:
			item_index = i
	if not _check(item_index >= 0, "Нет выбранной вещи на складе"): return false
	await _capture("exchange")
	if not await _fresh(e._items[item_index]): return false
	var proposal: String = e._preview.token
	if not _check(e._preview.to == e._heroes[1].name, "Просмотр показал другого получателя"): return false
	await _capture("preview")
	await _key(KEY_ESCAPE)
	if not _check(screen.page == "exchange" and e._preview.is_empty(), "Esc должен отменить передачу"): return false
	if not await _fresh(e._items[item_index]): return false
	if not _check(e._preview.token != proposal, "Повторно использован ключ просмотра"): return false
	if not await _fresh(e._confirm): return false
	if not _check(e._preview.is_empty() and e._heroes[1].gear[3]!="—", "Сапоги не надеты"): return false
	if not await _fresh(e._members[0]): return false
	item_index = -1
	for i in e._rows.size():
		if e._rows[i].slot=="Сапоги" and e._rows[i].equipped:
			item_index=i
	if not _check(item_index >= 0, "После смены героя пропали надетые сапоги"): return false
	if not await _fresh(e._items[item_index]): return false
	if not _check(e._preview.from == e._heroes[1].name, "Не тот прежний владелец"): return false
	await _capture("other")
	if not await _fresh(e._back): return false
	if not await _fresh(e._back): return false
	return _check(screen.page == "home" and screen.body.roster[1].appearance.boots
			and not screen.body.roster[0].appearance.boots, "Отмена изменила владельца")


func _lineup(screen) -> bool:
	if not await _fresh(screen.room.buttons.lineup): return false
	if not await _click(screen.room._members[1]): return false
	if not await _click(screen.room._places[3]): return false
	if not await _fresh(screen.room._apply): return false
	if not await _fresh(screen.room.buttons.reopen): return false
	await _capture("roster")
	if not _check(screen.room.buttons.reopen.has_focus(), "Повторный ввод не должен снова открыть расстановку"): return false
	return _check(screen.body.roster[0].slot == 0 and screen.body.roster[1].slot == 3
			and screen.body.roster[1].appearance.boots, "Потеряны строй или экипировка при чтении")


func _duel(screen) -> bool:
	var before: Array = screen.body.roster
	if not await _fresh(screen.room.buttons.battle): return false
	await _key(KEY_SPACE)
	if not _check(screen._speed==0 and screen.body.turn==0 and screen.body.target==0, "Нет цели на начальной паузе"): return false
	var frozen: float = screen._phase
	var key: String = _bench.ticket
	for i in 12:
		await process_frame
	if not _check(screen._phase==frozen and _bench.ticket==key,"На паузе прошёл обмен"): return false
	await _capture("paused")
	await _key(KEY_ESCAPE)
	if not _check(screen.page=="home" and screen.body.locked and screen.room.buttons.lineup.disabled,
			"После выхода посреди встречи доступна смена строя"): return false
	if not await _fresh(screen.room.buttons.reopen): return false
	if not _check(screen.body.locked and screen.body.roster==before, "До завершения начислен опыт"): return false
	if not await _fresh(screen.room.buttons.battle): return false
	await _key(KEY_4)
	if not _check(screen._speed==4, "Не принята скорость ×4"): return false
	var healed := false
	var contact := false
	var best := false
	var last_pause := false
	for i in 480:
		await process_frame
		if screen.body.status != "live" and not last_pause:
			var stopped: float = screen._phase
			await _key(KEY_SPACE)
			if not _check(screen._speed==0 and screen._phase==stopped, "Пауза недоступна на последнем ударе"): return false
			await _key(KEY_4)
			last_pause = true
		if screen.body.turn == 1 and screen._phase>=0.44 and not contact:
			contact = true
			await _capture("strike")
		if screen.body.turn == 3 and screen._phase>=0.87 and not healed:
			if not _check(screen.body.heroes[0].heal>0, "Нет лечения с задней линии"): return false
			healed = true
			await _capture("heal")
		if screen.body.status != "live" and screen._phase>=1.0:
			best=screen.body.status=="won"
			break
	if not _check(contact and healed and best and last_pause,"Бой не дошёл до контролируемой победы"): return false
	await _capture("won")
	await _key(KEY_ESCAPE)
	if not await _fresh(screen.room.buttons.reopen): return false
	for i in 2:
		if not _check(int(screen.body.roster[i].xp) == int(before[i].xp)+25, "Не подтверждён опыт участника"): return false
	return _check(not screen.body.locked and not screen.room.buttons.lineup.disabled, "Итог не открыл смену строя")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		_folder = args[0]
		if not _check(_folder.is_absolute_path() and _folder.get_file().begins_with("gl-squad-")
				and FileAccess.file_exists(_folder.path_join(".gl-test")), "Требуется тестовая папка"):
			return
	_bench = Scene.instantiate()
	root.add_child(_bench)
	await _wait()
	if not _check(_bench.backend != null, "Не подключён стенд"): return
	if not await _fresh(_bench.buttons.squad): return
	var screen = _bench.screen
	if not _check(screen.body.roster.size()==1,"Состав изменился без подтверждения"): return
	await _capture("single")
	if not await _fresh(screen.room.buttons.invite): return
	if not _check(screen.body.roster.size()==2 and screen.body.roster[1].slot==null, "Новый участник сам занял место"): return
	if not await _give(screen): return
	if not await _lineup(screen): return
	if not await _duel(screen): return
	if not await _click(screen.room.buttons.back): return
	if not _check(_bench.menu.visible and _bench.buttons.squad.has_focus(),"Фокус не вернулся в меню"): return
	if not _failed:
		print("GL_SQUAD_OK")
		quit(0)
