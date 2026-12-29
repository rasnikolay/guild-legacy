extends SceneTree

# Ввод через viewport. Ответы меню вымышленные, без профиля и адаптера.
var _sent := []


func _initialize() -> void:
	_run.call_deferred()


func _key(code: Key, unicode := 0) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.unicode = unicode
		event.pressed = down
		root.push_input(event, true)


func _type(text: String) -> void:
	for i in text.length():
		_key(KEY_SPACE if text[i] == " " else KEY_NONE, text.unicode_at(i))


func _run() -> void:
	var menu = preload("res://r02/saves/saves.tscn").instantiate()
	root.add_child(menu)
	menu.show()
	menu.requested.connect(func(command): _sent.append(command))
	menu.present({"rows":[]})
	await process_frame
	_key(KEY_ENTER)
	_type("Новый дом")
	_key(KEY_ENTER)
	_type("Ира")
	if not menu._founder.has_focus() or menu._guild.text != "Новый дом" or menu._founder.text != "Ира":
		push_error("Ввод и Enter должны вести от названия к имени")
		quit(1)
		return
	await process_frame
	if menu._crest_name.text != "Ира" or menu._crest_guild.text != "Гильдия «Новый дом»":
		push_error("Знамя должно повторять ввод до создания кампании")
		quit(1)
		return
	_key(KEY_ESCAPE)
	if not menu._new.has_focus() or not _sent.is_empty():
		push_error("Отмена первой формы должна вернуть кнопку создания")
		quit(1)
		return
	menu.present({"rows":[{"key":"a","label":"Дом","number":"1","current":true,"detail":"","valid":true}]})
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	_key(KEY_ESCAPE)
	if not menu._buttons[0].has_focus() or not _sent.is_empty():
		push_error("Отмена должна вернуть выбранную запись")
		quit(1)
		return
	_key(KEY_ENTER)
	if _sent != [{"op":"open","key":"a"}]:
		push_error("Enter должен открыть ровно выбранную кампанию")
		quit(1)
		return
	menu.hide()
	_sent.clear()
	await _visit()


func _visit() -> void:
	var home := preload("res://studio/home.gd").new()
	root.add_child(home)
	var chapter := {"stage":"promises","title":"Выбор","text":"Выберите путь.","routes":[],"left_done":false,"right_done":false}
	var hero := {"id":"1","name":"Ира","level":"1","attack":"8","health":"40","busy_reason":"В походе",
		"reason":"","items":[],"sets":[],"exchanges":[],"experience":"0"}
	var data := {"guild":"Дом","founder":"Ира","level":"1","heroes":[hero],"hero_id":"1",
		"room":0,"gold":"0","metal":"0","last":false,"forge":false,"briefing":chapter}
	var seats := ["1","","","",""]
	var view := {"company":{"slots":seats,"limit":3,"heroes":[hero],"recruits":[]},
		"runs":[{"id":"8","slots":seats,"title":"Путь","room":1,"paused":false,"speed":2}],
		"routes":[],"chapter":chapter,"repeat_enabled":true}
	for id in [2,7]:
		chapter.routes.append({"route_id":id,"difficulty":0,"title":"Путь %d" % id})
		view.routes.append({"id":id,"scene_id":0,"difficulty":0,"location_id":0,"location":"Двор",
			"title":"Путь","active":false,"key":"start","unlocked":true,"cleared":false,
			"wins":"","best":"","detail":"","loot":[],"start_speed":1})
	home.chapter_requested.connect(func(pair): _sent.append(pair))
	home.heroes.present(data)
	home.show()
	home.present(data,true)
	await process_frame
	if not await _picker_return(home, data):
		quit(1)
		return
	if not _history_card(home, data) or not _updated_goal(home, data) or not _equipment_change():
		quit(1)
		return
	home.refresh_live(data,true)
	home._buttons.begin.grab_focus()
	for key in [KEY_F2,KEY_DOWN,KEY_RIGHT,KEY_ENTER]:
		_key(key)
	if _sent != [Vector2i(7,0)]:
		push_error("Из двора должна открыться вторая выбранная дорога")
		quit(1)
		return
	home.hide()
	var screen = preload("res://r02/map/map.tscn").instantiate()
	root.add_child(screen)
	screen.close_requested.connect(func(): _sent.append("close"))
	screen.party_requested.connect(func(request): _sent.append(request))
	screen.depart_requested.connect(func(request): _sent.append(request))
	view.selected = _sent[0].x
	screen.show()
	screen.present(view)
	await process_frame
	_key(KEY_DOWN)
	if not screen.get_node("%Company").has_focus() or not screen._depart.disabled or screen._free.visible or not screen._chapter.state.text.contains("в походе"):
		push_error("При занятом герое должен остаться просмотр отряда без отправки")
		quit(1)
		return
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	if not screen._forecast.back.has_focus():
		push_error("Прогноз должен получать фокус возврата")
		quit(1)
		return
	_key(KEY_ESCAPE)
	if not screen._more.has_focus():
		push_error("Esc должен вернуть фокус к прогнозу")
		quit(1)
		return
	_key(KEY_ESCAPE)
	screen.hide()
	home.show()
	home.present(data,true)
	if not home._about.has_focus() or _sent != [Vector2i(7,0),"close"]:
		push_error("Возврат к герою не должен отправлять отряд")
		quit(1)
		return
	home.hide()
	if not _formation(screen,view) or not _chapter_hero(screen,view) or not _tempo_refresh(screen,view):
		quit(1)
		return
	if not _role_return(screen,view) or not _exchange() or not _first_payment() or not _inspect():
		quit(1)
		return
	print("GL_CHAPTER_KEYS_OK")
	quit(0)


func _updated_goal(home, data: Dictionary) -> bool:
	var changed := data.duplicate(true)
	var hero: Dictionary = changed.heroes[0]
	hero.name = "Длинное имя героя для проверки ширины"
	hero.role = {"id":"swordsman","title":"Мечник","guild_role":"Основатель","effect":"Удар","active_specialty":""}
	home.refresh_live(changed, true)
	_key(KEY_F2)
	var card = home._briefing
	if not card.back.has_focus() or not card._portrait.visible or not card.heading.tooltip_text.contains(hero.name) or card.heading.get_rect().end.x >= card.body.position.x:
		push_error("F2 должен открыть выбранного героя с полным именем в подсказке")
		return false
	_key(KEY_DOWN)
	_key(KEY_RIGHT)
	changed.gold = "5"
	hero.last_contribution = {"assignment_id":"8","attempt_id":"10","room":1,"damage_dealt":13}
	home.refresh_live(changed, true)
	if not card.other.has_focus() or not card.body.get_parsed_text().contains("Урон 13"):
		push_error("Новый итог должен обновить текст без смены выбранной дороги")
		return false
	changed.briefing.routes.remove_at(0)
	changed.briefing.next_route_id = 7
	changed.briefing.difficulty = 0
	home.refresh_live(changed, true)
	if not card.route.has_focus() or card.other.visible:
		push_error("Сохранившийся маршрут должен получить фокус на новой позиции")
		return false
	card.route.button_down.emit()
	changed.briefing.next_route_id = 2
	changed.briefing.routes[0] = {"route_id":2,"difficulty":0,"title":"Путь 2"}
	home.refresh_live(changed, true)
	card.route.pressed.emit()
	if not card.back.has_focus() or not _sent.is_empty():
		push_error("Нажатие до смены цели не должно принять новую цель")
		return false
	_key(KEY_ESCAPE)
	if not home._about.has_focus():
		push_error("Esc должен вернуть фокус к карточке героя")
		return false
	return true


func _equipment_change() -> bool:
	const Studio := preload("res://studio/main.gd")
	var trip := {"run_id":"8","attempt_id":"10","hero_id":"1","item_id":"41",
		"route_id":0,"difficulty":0,"slots":["1","","","",""]}
	var before := {"hero_id":"1","heroes":[{"id":"1","attack":"8"}],"gold":"5","metal":"2"}
	var after := before.duplicate(true)
	after.heroes[0].attack = "10"
	var view := {"hero_id":"1","find_retry":trip,"focus_id":"41",
		"find_compare":{"hero_id":"1","focus_id":"41","worn_id":"41","items":[{"id":"41","owner_id":"1"}]}}
	var change := Studio.receipt_change(trip, view, before, after)
	if change != {"hero_id":"1","item_id":"41","attack_before":"8","attack_after":"10",
			"gold_before":"5","gold_after":"5","metal_before":"2","metal_after":"2"}:
		push_error("После надевания нужны атака и казна из двух ответов")
		return false
	view.find_compare.items[0].owner_id = "2"
	if not Studio.receipt_change(trip, view, before, after).is_empty():
		push_error("Чужая вещь не должна давать результат надевания")
		return false
	return true


func _first_payment() -> bool:
	var board := preload("res://r02/map/places.gd").new()
	root.add_child(board)
	var row := {"id":2,"difficulty":0,"unlocked":true,"key":"ok","payout":{"gold":5,"xp":30,"metal":2}}
	board._show_facts(row)
	var text := board._facts.get_parsed_text()
	if not text.contains("Гильдии за первую победу · 2 металла") or not text.contains("Каждому герою · 30 опыта"):
		push_error("Разовую выплату гильдии нужно отличать от опыта героя")
		return false
	for key in ["zero","absent"]:
		if key == "zero":
			row.payout.metal = 0
		else:
			row.payout.erase("metal")
		board._show_facts(row)
		if board._facts.get_parsed_text().contains("первую победу"):
			push_error("Без новой выплаты не должно быть строки первой победы")
			return false
	board.queue_free()
	return true


func _inspect() -> bool:
	var board := preload("res://r02/map/places.gd").new()
	root.add_child(board)
	var choices := []
	board.picked.connect(func(i): choices.append(i))
	var row := {"id":2,"scene_id":0,"location_id":2,"location":"А","difficulty":0,"title":"А",
		"unlocked":true,"key":"","wins":"3","best":"10 с","payout":{"gold":7,"xp":40,"missing_after":{"gold":2,"metal":0}}}
	row.goal = "Проверьте первый путь"
	var harder := row.duplicate(true)
	harder.goal = "Проверьте второй путь"
	harder.merge({"key":"go","difficulty":1,"condition":"retinue","wins":"0","best":"",
		"payout":{"gold":9,"xp":50,"missing_after":{"gold":0,"metal":0}}},true)
	var closed := row.duplicate(true)
	closed.merge({"unlocked":false,"id":1,"location_id":1},true)
	board.open([row,closed,harder],0,[],[])
	if board._pins.size() != 1 or not board._facts.get_parsed_text().contains("2 золота"):
		push_error("Открытое место без ключа должно остаться видимым с остатком")
		return false
	if not board._pins[0].has_focus() or board._steps[0].visible or board._objective.text != row.goal or board._facts.get_parsed_text().contains(row.goal):
		push_error("При одном месте цель должна заменить повтор названия без смены фокуса")
		return false
	for key in [KEY_ENTER,KEY_RIGHT]:
		var event := InputEventKey.new()
		event.keycode = key
		event.pressed = true
		board.handle(event)
	var text := board._facts.get_parsed_text()
	if board._objective.text != harder.goal or not choices.is_empty() or not text.contains("9 золота") or text.contains("Рекорд") or not text.contains("хватит"):
		push_error("Осмотр другой сложности должен сменить прогноз и рекорд без применения")
		return false
	if not text.contains("Каждому герою · 40 → 50 опыта") or not text.contains("В казну 7 → 9 золота"):
		push_error("Сравнение сложностей должно сохранить получателей и обе величины награды")
		return false
	var accept := InputEventKey.new()
	accept.keycode = KEY_ENTER
	accept.pressed = true
	board.handle(accept)
	if choices != [2] or board.visible:
		push_error("Подтверждение должно передать исходный индекс выбранной сложности")
		return false
	return true


func _exchange() -> bool:
	const Comparison := preload("res://r02/map/comparison.gd")
	var preview := {"max_hp":30, "group":12, "shielded":8, "opening":{"targets":2, "shield":0}}
	var row := {"preview":preview}
	if Comparison.summary(row).contains("Шаг 16"):
		push_error("Без расчёта не должно быть строки остатков")
		return false
	preview.exchange = {"attack":"sweep", "hp_after_volley":18, "damage":[12,6], "hp_after_pair":27, "blocked":1}
	if not Comparison.summary(row).contains("у каждой цели осталось 18"):
		push_error("Прежний прогноз должен сохранить общий остаток")
		return false
	for second in [8,18]:
		preview.exchange.second_hp_after_volley = second
		var text := Comparison.summary(row)
		if not text.contains("первая — 18, вторая — %d" % second) or text.contains("у каждой"):
			push_error("Два значения нужно показать отдельно в порядке целей")
			return false
	return true


func _formation(screen, view: Dictionary) -> bool:
	var changed := ["","","1","",""]
	var initial := {"hero_ids":["1"],"slots":["1","","","",""],
		"opening":[{"room":1,"targets":9,"shield":0}],"personal_warnings":[{"warning":"старое"}]}
	var variant := view.duplicate(true)
	var route: Dictionary = variant.routes[1]
	variant.company.slots = changed
	variant.runs = []
	variant.opening_enabled = true
	route.openings = [initial]
	screen.discard()
	screen.show()
	screen.present(variant)
	if not screen._personal_opening().is_empty() or screen.get_node("%Danger").text.contains("целей 9"):
		push_error("Один герой на другом месте не должен получить прежний прогноз")
		return false
	_sent.clear()
	screen._more.pressed.emit()
	if _sent != [{"op":"opening","key":"start","slots":changed}]:
		push_error("Нужен запрос прогноза по всем пяти местам")
		return false
	var result := {"hero_ids":["1"],"slots":changed,"route_id":7,"difficulty":0,
		"opening":[{"room":1,"targets":2,"shield":0}],"personal_warnings":[]}
	screen.receive_teams("opening",result)
	if not screen._forecast.visible or not screen._forecast.body.get_parsed_text().contains("целей 2") or screen._personal_opening() != result:
		push_error("Точный ответ должен обновить прогноз и личную строку")
		return false
	screen._forecast.close()
	screen._party.slots = ["","1","","",""]
	screen._more.pressed.emit()
	screen.receive_teams("opening",result)
	if screen._forecast.visible or not screen._personal_opening().is_empty():
		push_error("Поздний ответ с другими местами не должен открыть прогноз")
		return false
	screen.hide()
	return true


func _picker_return(home, data: Dictionary) -> bool:
	home._menu.grab_focus()
	_key(KEY_ENTER)
	home.heroes.grab_focus()
	_key(KEY_ENTER)
	await process_frame
	var popup: PopupMenu = home.heroes.get_popup()
	if not popup.visible:
		push_error("Enter должен открыть выбор героя")
		return false
	var updated := data.duplicate(true)
	updated.heroes[0].busy_reason = ""
	updated.heroes[0].last_contribution = {"assignment_id":"8","attempt_id":"10","room":1,"damage_dealt":17}
	home.refresh_live(updated,true)
	popup.hide()
	await process_frame
	_key(KEY_ESCAPE)
	_key(KEY_F2)
	var text: String = home._briefing.body.get_parsed_text()
	if not home.heroes.current.busy_reason.is_empty() or text.contains("В походе") or not text.contains("Урон 17"):
		push_error("После отмены выбора сведения должны учитывать возвращение героя")
		return false
	_key(KEY_ESCAPE)
	return true


func _chapter_hero(screen, view: Dictionary) -> bool:
	var changed := view.duplicate(true)
	changed.runs = []
	changed.chapter.routes.remove_at(0)
	var first: Dictionary = changed.company.heroes[0]
	first.busy_reason = ""
	first.role = {"id":"swordsman","title":"Мечник"}
	var second := first.duplicate(true)
	second.id = "2"
	second.role = {"id":"guard","title":"Страж"}
	changed.company.heroes.append(second)
	changed.party_home = {"hero_id":"1","heroes":[first,second],"yard":{"heroes":[
		{"hero_id":"1","free":true,"equipment":{}},{"hero_id":"2","free":true,"equipment":{"wide":true}}]}}
	screen.discard()
	screen.show()
	screen.present(changed)
	var card = screen._chapter
	if not card._portrait.visible or not card._identity.text.contains("№1"):
		push_error("Перед сменой строя нужен первый герой")
		return false
	if not screen._party.prepare_group(["","","2","",""]):
		push_error("Не удалось заменить участника")
		return false
	screen._return_from_party()
	if not card._portrait.visible or card._shown_id != "2" or not card._identity.text.contains("Страж") or not card.seats[2].text.contains("№2 Ира"):
		push_error("После замены одноимённого героя нужны его номер и роль")
		return false
	screen.refresh_live(view)
	if card._portrait.visible or card._identity.visible or card._badge.visible:
		push_error("После изменения занятости прежняя карточка должна скрыться")
		return false
	return true


func _tempo_refresh(screen, view: Dictionary) -> bool:
	for speed in [4,1]:
		var draft := view.duplicate(true)
		draft.erase("chapter")
		var other: Dictionary = draft.company.heroes[0].duplicate(true)
		other.id = "2"
		other.busy_reason = ""
		draft.company.heroes.append(other)
		draft.company.slots = ["2","","","",""]
		screen.discard()
		screen.show()
		screen.present(draft)
		_sent.clear()
		screen.refresh_live({"runs":[]})
		screen._depart.grab_focus()
		_key(KEY_ENTER)
		if _sent != [{"op":"map","refresh":true}]:
			push_error("После выплаты сначала нужна свежая карта")
			return false
		_sent.clear()
		draft.runs = []
		draft.routes[1].key = "fresh"
		draft.routes[1].start_speed = speed
		draft.routes[1].cleared = true
		screen.present(draft)
		if speed == 4:
			if not _sent.is_empty() or not screen._depart.has_focus() or not screen._depart.text.contains("×4"):
				push_error("Новый темп требует повторного решения")
				return false
			_key(KEY_ENTER)
		if _sent != [{"op":"depart","key":"fresh","slots":draft.company.slots}]:
			push_error("При тех же условиях нужна ровно одна отправка со свежим ключом")
			return false
	screen.discard()
	screen.hide()
	return true


func _role_return(screen, view: Dictionary) -> bool:
	var draft := view.duplicate(true)
	draft.runs = []
	draft.compare_enabled = true
	var hero: Dictionary = draft.company.heroes[0]
	hero.busy_reason = ""
	hero.sets = [{"name":"А","reason":"","key":"a"},{"name":"Б","reason":"","key":"b"}]
	var role := {"id":"guard","title":"Страж","effect":"Охраняет союзника"}
	draft.party_home = {"hero_id":"2","heroes":[{"id":"2","name":"Ира","role":null},
		{"id":"1","name":"Ира","role":role}]}
	screen.show()
	screen.present(draft)
	var party = screen._party
	var panel = screen._comparison
	_sent.clear()
	screen.get_node("%Company").pressed.emit()
	party._compare.pressed.emit()
	var rows := []
	for i in 2:
		rows.append({"preset":i,"name":hero.sets[i].name,"role":role,"matches_current":true,
			"reason":"","items":[],"skills":""})
	var answer := {"route_id":7,"difficulty":0,"hero_id":"1","room":1,"sets":rows}
	screen.receive_comparison(answer)
	if not panel._heading.text.contains("Страж") or not panel._columns.all(func(node): return node.get_parsed_text().contains("Как сейчас")):
		push_error("Оба набора могут совпадать с экипировкой выбранного героя")
		return false
	panel._rooms[1].pressed.emit()
	answer.room = 2
	rows[1].role = null
	rows[1].matches_current = false
	rows[1].reason = "Нет клинка"
	screen.receive_comparison(answer)
	var text: String = panel._columns[1].get_parsed_text()
	if not text.contains("Нет клинка") or text.contains("Страж") or not panel._columns[0].get_parsed_text().contains(role.effect):
		push_error("У пустого набора нужна причина без роли соседнего набора")
		return false
	panel._columns[0].grab_focus()
	_key(KEY_ESCAPE)
	if not party._sets[0].has_focus() or party._chosen != "1" or _sent.size() != 2 or not _sent.all(func(row): return row.op == "compare_sets"):
		push_error("Esc должен вернуть к тому же набору без применения")
		return false
	screen.discard()
	screen.hide()
	return true


func _history_card(home, data: Dictionary) -> bool:
	var changed := data.duplicate(true)
	var story := {"title":"Заметка","text":"Из двора","summary":"Кратко","ready":false,
		"sweep_ids":["1"],"brace_hit_ids":["1"]}
	changed.briefing = {"stage":"complete","title":"Глава","text":"Первая часть",
		"lesson":{"training":true,"action_ids":[]},"signal":story}
	var other: Dictionary = changed.heroes[0].duplicate(true)
	other.id = "2"
	changed.heroes.append(other)
	home.refresh_live(changed, true)
	_key(KEY_F2)
	var card = home._briefing
	var text: String = card.body.get_parsed_text()
	if not card._portrait._live or not text.contains("Первая часть") or not text.contains("Из двора") or not text.contains("Размах, Защитный удар"):
		push_error("Дополнительная запись должна сохранить главу и оба подтверждённых приёма")
		return false
	changed.hero_id = "2"
	home.refresh_live(changed, true)
	if card.body.get_parsed_text().contains("Герой уже применял"):
		push_error("Тёзка не должен наследовать достижения героя")
		return false
	_key(KEY_ESCAPE)
	home.hide()
	var board := preload("res://r02/map/places.gd").new()
	root.add_child(board)
	var route := {"id":2,"scene_id":0,"location_id":2,"location":"А","difficulty":0,"title":"А",
		"unlocked":true,"key":"open"}
	board.open([route],0,[],["2","1"],changed)
	if board._history[0].visible or not board._history[1].visible or board._portraits[1]._live:
		push_error("Знаки должны следовать за героем независимо от места")
		return false
	changed.briefing.lesson.training = false
	board.open([route],0,[],["1","2"],changed)
	if board._history.any(func(strip): return strip.visible) or not board._pins[0].has_focus():
		push_error("При отсутствии условия карта должна скрыть прежние знаки и сохранить выбор")
		return false
	board.clear()
	board.queue_free()
	home.show()
	return true
