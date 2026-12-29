extends SceneTree

const Bag := preload("res://r02/bag/bag.gd")

var _bag := Bag.new()
var _calls: Array[Dictionary] = []
var _failed := false


func _initialize() -> void:
	_check_bag.call_deferred()


func _row(id: int) -> Dictionary:
	return {
		"id":str(id), "key":"row-%d" % id, "name":"Клинок", "rank":"+0",
		"quality":"Серый", "color":"#c6cfd3", "slot":0, "new":id == 13,
		"owner":"", "reason":"Закреплено" if id == 1 else "", "can_salvage":id != 1,
		"pinned":id == 1, "can_forge":true, "metal":0 if id == 1 else 2,
		"stat":"Атака +1", "effect":"", "comparison":[], "note":"", "shape":"a",
	}


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failed = true
		push_error(message)


func _check_bag() -> void:
	root.add_child(_bag)
	_bag.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bag.requested.connect(func(request: Dictionary): _calls.append(request))
	var rows := []
	for id in range(1, 14):
		rows.append(_row(id))
	var view := {"rows":rows, "metal":"7", "revision":"1", "message":"", "code":"ready", "offer":null}
	_bag.begin(false, false)
	_bag.present(view)
	await process_frame
	_expect(_bag._list.get_child_count() == 8 and not _bag._next.disabled, "Первая страница должна вести к оставшимся пяти вещам")
	_bag._mode.pressed.emit()
	_bag._all.pressed.emit()
	_expect(_bag._chosen.size() == 12 and not _bag._chosen.has("1"), "Выбор должен пропустить защиту на второй странице")
	_bag._inspect("12")
	_expect(_bag._chosen.size() == 12, "Осмотр не должен менять отметки")
	_unmark_first()
	_bag._next.pressed.emit()
	_expect(_bag._list.get_child_count() == 5 and _bag._next.disabled and not _bag._prev.disabled,
		"Вторая страница должна показывать последние пять вещей")
	_unmark_first()
	_bag._fresh.select(1)
	_bag._fresh.item_selected.emit(1)
	_expect(_bag._total.text.contains("Скрыто фильтром   10"), "Счётчик должен учитывать обе страницы")
	_bag._review.pressed.emit()
	var ids: Array = _calls[0].ids
	_expect(ids.size() == 10 and not ids.has("13") and not ids.has("5"), "Расчёт должен включать только оставшиеся экземпляры")
	rows.append(_row(14))
	view.offer = {"key":"first", "ids":ids, "count":10, "metal":20}
	view.code = "preview"
	_bag.present(view)
	_expect(_bag._filtered.size() == 10 and not _bag._chosen.has("14"), "Новая вещь не должна попасть в партию")
	_expect(_bag._back.has_focus(), "Проверка должна начинаться с фокуса на отмене")
	_bag._back.pressed.emit()
	_expect(_calls.back().op == "bag", "Отмена должна только запросить сумку")
	view.offer = null
	view.code = "ready"
	_bag.present(view)
	_expect(_bag._fresh.selected == 1 and _bag._chosen.size() == 10, "Отмена должна вернуть фильтр и выбор")
	_bag._review.pressed.emit()
	view.code = "changed"
	_bag.present(view)
	_expect(_bag._offer.is_empty() and _bag._chosen.size() == 10, "Отказ должен вернуть черновик")
	_bag._review.pressed.emit()
	view.offer = {"key":"second", "ids":ids, "count":10, "metal":19}
	view.code = "preview"
	_bag.present(view)
	_expect(_calls.size() == 4 and _bag._total.text.contains("+19"), "Новый расчёт должен ждать подтверждения")
	_bag._review.pressed.emit()
	_bag._review.pressed.emit()
	_expect(_calls.size() == 5 and _calls.back() == {"op":"confirm", "key":"second"}, "Двойное нажатие должно отправить новый ключ один раз")
	_check_manual()
	_check_pin()
	_check_series()
	_check_filters()
	_check_protection()
	_check_reference()
	_check_receipt()
	_bag.queue_free()
	if not _failed:
		print("GL_UI_BAG_OK")
	quit(1 if _failed else 0)


func _unmark_first() -> void:
	var mark: CheckBox = _bag._list.get_child(0).get_child(1)
	mark.button_pressed = false


func _check_manual() -> void:
	var rows := []
	for id in range(2, 15):
		var row := _row(id)
		row.metal = 1
		row.pinned = id == 2
		row.can_salvage = not row.pinned
		rows.append(row)
	var view := {"rows":rows, "metal":"5", "message":"", "code":"ready"}
	_bag.begin(false, false)
	_bag.present(view)
	_bag._mode.pressed.emit()
	_bag._all.pressed.emit()
	_bag._search.text = "№3"
	_bag._filter(0)
	for cancel in [true, false]:
		_bag._review.pressed.emit()
		var ids: Array = _calls.back().ids
		_expect(ids.size() == 12 and "2" not in ids, "Защищённая вещь не должна попасть в ручную проверку")
		view.code = "preview"
		view.offer = {"key":"initial", "ids":ids, "count":12, "metal":12}
		_bag.present(view)
		_expect(_bag._hidden.text.contains("· 11") and _bag._hidden.text.contains("№4") and _bag._hidden.text.contains("№12"),
			"Проверка должна назвать скрытые номера")
		_bag._exclude(true, "4")
		_bag._exclude(true, "12")
		_bag._review.pressed.emit()
		var left := ids.filter(func(id): return id != "4" and id != "12")
		_expect(_calls.back() == {"op":"salvage_preview","ids":left}, "Пересчёт должен использовать только оставшиеся номера")
		view.offer = {"key":"revised", "ids":left, "count":10, "metal":10}
		_bag.present(view)
		if cancel:
			_bag._back.pressed.emit()
			_expect(_calls.back() == {"op":"bag"}, "Отмена должна перечитать сумку")
			view.offer = null
			view.code = "ready"
			_bag.present(view)
			_expect(_bag._chosen.size() == 12 and _bag._search.text == "№3", "Отмена должна вернуть полный выбор и поиск")
		else:
			var before := _calls.size()
			_bag._review.pressed.emit()
			_bag._review.pressed.emit()
			_expect(_calls.size() == before + 1 and _calls.back() == {"op":"confirm","key":"revised"},
				"Подтверждение должно отправить только свежий ключ один раз")
			view.rows = rows.filter(func(row): return row.id not in left)
			view.offer = null
			view.code = "applied"
			_bag.present(view)
			_expect(_bag._chosen.is_empty() and _bag._review.disabled and _bag._rows.has("4") and _bag._rows.has("12"),
				"После применения исключённые вещи остаются в сумке без отметок")
			view.storage_hold = true
			_bag.present(view)
			_expect(_bag._filtered.is_empty() and _bag._hold_notice.is_empty(), "Пустой поиск не означает отсутствие доступных вещей")
			view.rows = [rows[0]]
			_bag.present(view)
			_expect(_bag._message.text.contains("защищены или заняты"), "Нужна причина отсутствия доступных вещей во всей сумке")
			view.salvage_count = 0
			view.rows[0].release_key = "fresh-release"
			_bag.begin(false, false)
			_bag.present(view)
			_bag._inspect("2")
			_expect(_bag._pin.is_visible_in_tree() and not _bag._pin.disabled, "Доступно отдельное снятие защиты")
			var count := _calls.size()
			_bag._pin.pressed.emit()
			_bag._pin.pressed.emit()
			_expect(_calls.size() == count + 1 and _calls.back() == {"op":"pin","key":"fresh-release","pinned":false}, "Снять закрепление можно один раз по отдельному ключу")
			view.rows[0].pinned = false
			view.rows[0].can_salvage = true
			view.salvage_count = 1
			view.focus_id = "2"
			_bag.present(view)
			_expect(_bag._chosen.is_empty() and not _bag._pin.visible, "Освобождение вещи не должно отмечать её для разбора")


func _check_pin() -> void:
	var blade := _row(2)
	blade.effective_trait = "shield"
	blade.can_pin = true
	var second := _row(12)
	second.effective_trait = "group"
	_expect(Bag.search_matches(second, "№12") and not Bag.search_matches(second, "№2"), "Номер должен совпадать целиком")
	_expect(Bag.search_matches(blade, "щит") and not Bag.search_matches(second, "щит"), "Поиск должен учитывать действующее свойство")
	var view := {"rows":[blade, second], "metal":"0", "message":"", "code":"ready", "pin_enabled":true}
	_bag.begin(false, false)
	_bag.present(view)
	_bag._mode.pressed.emit()
	_bag._all.pressed.emit()
	_bag._search.text = "№2"
	_bag._filter(0)
	_bag._pin.pressed.emit()
	_expect(_calls.back() == {"op":"pin", "key":"row-2", "pinned":true}, "Закрепление должно использовать ключ показанной вещи")
	blade.pinned = true
	blade.can_salvage = false
	view.focus_id = "2"
	_bag.present(view)
	_expect(_bag._chosen.keys() == ["12"] and _bag._message.text.contains("снята"), "Нужно снять только защищённую отметку")
	_expect(_bag._search.text == "№2" and _bag._pin.has_focus(), "Ответ должен сохранить поиск и фокус закрепления")
	blade.protected_by = ["А · 1 · Первый", "Б · 2 · Второй"]
	blade.busy_reason = "Занято"
	_bag.present(view)
	_expect(_bag._pin.disabled, "Занятую вещь нельзя открепить")
	_expect(_bag._details.get_parsed_text().contains("А · 1 · Первый") and _bag._details.get_parsed_text().contains("Б · 2 · Второй"),
		"Сумка должна показать оба набора, защищающих одну вещь")


func _check_series() -> void:
	var rows := []
	for id in range(1, 13):
		rows.append(_row(id))
	var view := {"rows":rows, "metal":"0", "message":"", "code":"ready", "surplus_enabled":true, "scope_key":"page",
		"groups":[{"assignment_id":"81","title":"А","recent_ids":["1","2","3","4"],"total":"4"},
			{"assignment_id":"82","title":"Б","recent_ids":["4","5","6","7","8"],"total":"5"},
			{"assignment_id":"83","title":"В","recent_ids":["9","10","11","9007199254740993"],"total":"4"}],
		"rules":{"automatic":false, "gray":0, "green":0, "blue":0},
		"history":[{"id":"9007199254740993", "title":"Образец", "metal":1, "returned":false, "reason":""}]}
	_bag.begin(false, false)
	_bag.present(view)
	_bag._chosen["12"] = true
	_bag._search.text = "№12"
	_bag._filter(0)
	_bag._fresh.select(3)
	_bag._fresh.item_selected.emit(3)
	_expect(_bag._chosen.is_empty() and _bag._filtered.size() == 11, "Объединение должно отделить отметки, дубли и квитанции")
	_expect(_bag._total.text.contains("квитанций 1") and _bag._fresh.get_item_text(4).contains("4 из 4"), "Нужны честные границы выдач")
	_expect(_bag._extras.visible and not _bag._reserve.visible and not _bag._filtered_surplus.visible,
		"До раскрытия излишков управление запасом не занимает место")
	_bag._extras.pressed.emit()
	_expect(_bag._reserve.visible and not _bag._surplus.visible and _bag._filtered_surplus.visible,
		"В серии излишки можно проверить только по фильтру")
	_bag._filtered_surplus.pressed.emit()
	var request: Dictionary = _calls.back()
	_expect(request.scope_key == "page" and request.keep == 1 and request.ids.size() == 11 and "12" not in request.ids,
		"Фильтр должен передать все страницы без исходной отметки")
	var ids := ["3","4","5","6","7","8","9"]
	view.offer = {"key":"review", "keep":1, "filtered":true, "scope_count":11, "free_count":8,
		"excluded_count":3, "reserved_count":1, "removed_count":0, "ids":ids, "count":7, "metal":7}
	view.code = "preview"
	rows.append(_row(13))
	_bag.present(view)
	var skip: CheckBox = _bag._list.get_child(0).get_child(1)
	skip.button_pressed = true
	_bag._review.pressed.emit()
	_expect(_calls.back() == {"op":"surplus_preview", "scope_key":"review", "keep":1, "ids":ids.slice(1)},
		"Сокращение должно передать только оставшиеся номера с ключом проверки")
	var retry: Dictionary = _calls.back()
	_bag.reject_oversize()
	_expect(_bag._review.has_focus() and _bag._excluded.keys() == ["3"] and _bag._offer.key == "review",
		"Отказ до отправки должен сохранить исключения, ключ и фокус пересчёта")
	_bag._review.pressed.emit()
	_expect(_calls.back() == retry and _bag._pending, "Повтор не должен менять состав или дробить запрос")
	view.offer.ids = ids.slice(1)
	view.offer.key = "narrow"
	view.offer.count = 6
	view.offer.metal = 6
	view.offer.removed_count = 1
	_bag.present(view)
	var before := _calls.size()
	_bag._review.pressed.emit()
	_bag._review.pressed.emit()
	_expect(_calls.size() == before + 1 and _calls.back() == {"op":"confirm", "key":"narrow"}, "После пересчёта подтверждается только новый ключ один раз")
	view.offer = null
	view.code = "applied"
	view.scope_key = "after-review"
	view.rows = rows.filter(func(row): return row.id not in ids.slice(1))
	_bag.present(view)
	_expect(_bag._filtered.size() == 5, "Новая выдача не должна добавляться в открытую выборку")
	_bag._leave()
	_expect(not _bag._reserve.visible and _bag._extras.has_focus() and _bag._source >= 0,
		"Esc сначала закрывает излишки, не покидая серию")
	_bag._leave()
	_expect(_bag._chosen.keys() == ["12"] and _bag._search.text == "№12", "Esc должен восстановить независимый черновик")
	_bag._extras.pressed.emit()
	_expect(_bag._filtered_surplus.is_visible_in_tree() and not _bag._filtered_surplus.disabled,
		"После выхода из серии должен остаться разбор только по фильтру")
	_bag._filtered_surplus.pressed.emit()
	_expect(_calls.back() == {"op":"surplus_preview", "scope_key":"after-review", "keep":1, "ids":["12"]},
		"После Esc нужен ключ последнего показа и только строки восстановленного поиска")



func _check_filters() -> void:
	var rows := []
	for id in range(1,14):
		var row := _row(id)
		if id == 2:
			row.name = "А"
			row.slot = 1
			row.color = "#9ce3b9"
		rows.append(row)
	_bag.begin(false, false)
	_bag.present({"rows":rows, "metal":"7", "message":"", "code":"ready"})
	_bag._next.pressed.emit()
	_bag._inspect("2")
	_bag._sort.select(1)
	_bag._sort.item_selected.emit(1)
	_expect(_bag._page == 0 and _bag._selected == "2" and _bag._filtered[0].id == "2",
		"Сортировка должна найти тот же номер на другой странице")
	for menu in [_bag._slot, _bag._quality]:
		menu.select(2)
		menu.item_selected.emit(2)
		_expect(_bag._filtered.size() == 1 and _bag._selected == "2" and not _bag._next.visible,
			"Фильтр должен учитывать обе страницы и убирать лишнюю навигацию")
		menu.select(0)
		menu.item_selected.emit(0)
		_expect(_bag._filtered.size() == 13 and _bag._next.visible, "Сброс фильтра должен вернуть обе страницы")


func _check_protection() -> void:
	var row := _row(2)
	row.reason = Bag.LOCKED
	row.can_salvage = false
	row.can_forge = false
	_bag.begin(false, false)
	_bag.present({"rows":[row], "metal":"0", "message":"", "code":"ready", "sharpen_prices":{"by_rank":{}}})
	var line := _bag._list.get_child(0)
	var inspect: Button = line.get_node("Inspect")
	_expect(not line.get_node("Action").visible and row.reason in inspect.tooltip_text
		and row.reason in inspect.accessibility_name and row.reason not in inspect.get_node("Caption").text
		and _bag._details.get_parsed_text().count(row.reason) == 1 and not _bag._estimate.visible,
		"Условие кузницы должно быть в подсказке и один раз в карточке, разбор недоступен")


func _check_receipt() -> void:
	var receipt = preload("res://r02/receipt/receipt.tscn").instantiate()
	root.add_child(receipt)
	var source := {"kind":"salvage", "item_id":"9007199254740993", "metal":1, "text":"Проверка вещи"}
	var goal := {"id":"training", "title":"Цель", "effect":"Пример", "ready":true, "selected":false,
		"available":false, "reason":"Нужен 1 металл.", "busy_reason":"",
		"cost":{"gold":5,"metal":2}, "have":{"gold":5,"metal":1},
		"missing":{"gold":0,"metal":1}, "source":source}
	var view := {"room":3, "steps":"100", "seconds":"2", "won":true, "focus":goal}
	var checks := []
	receipt.metal_requested.connect(func(): checks.append(receipt.metal_goal.duplicate(true)))
	receipt.present(view)
	_expect(receipt._study.is_visible_in_tree() and receipt._study.text.contains("металл 1/2 · Нужен 1 металл"),
		"До выдачи итог должен показывать запас и нехватку одного металла")
	_expect(receipt._metal.is_visible_in_tree() and receipt.get_node("%Develop").is_visible_in_tree(),
		"При нехватке единицы должны остаться оба действия")
	receipt._metal.pressed.emit()
	receipt._metal.pressed.emit()
	_expect(checks.size() == 1 and checks[0].item_id == source.item_id,
		"Повторный ввод должен запросить проверку исходного номера ровно один раз")
	source.item_id = "9007199254740994"
	_expect(receipt.metal_candidate(view) != checks[0], "Другой экземпляр должен отличаться от показанного")
	var busy := view.duplicate(true)
	busy.focus.busy_reason = "Занято"
	busy.focus.reason = busy.focus.busy_reason
	receipt.present(busy)
	_expect(not receipt._metal.visible, "При занятости прямой переход должен быть скрыт")
	var before := goal.duplicate(true)
	goal.have.metal += 1
	goal.missing.metal = 0
	goal.available = true
	goal.reason = ""
	goal.source = {"kind":"none", "text":"Средств достаточно."}
	_expect(receipt.metal_candidate(view).is_empty(), "После выплаты лишний разбор не нужен")
	view.contribution_enabled = true
	goal.contribution = {"expected_gold":"18","gold":"6","metal":"1","groups":[
		{"status":"done","assignment_id":"81","series":false,"wins":"1","losses":"0","gold":"6","metal":"1"},
		{"status":"unknown","assignment_id":"82","series":true}],"reason":"Часть данных недоступна"}
	receipt.present(view)
	_expect(receipt._study.text.contains("металл 2/2 · Можно изучить") and not receipt._metal.visible,
		"После выдачи итог должен показывать полный запас и доступность цели")
	_expect(receipt._study.text.contains("Подтверждено · золото 6") and receipt._study.text.contains("нет подтверждённых данных"),
		"Текущий вклад должен отличать недоступные итоги от нулевых")
	# Без недостачи и занятости пояснение приходит непосредственно в reason.
	var blocked := view.duplicate(true)
	blocked.focus.available = false
	blocked.focus.reason = "Действие временно недоступно."
	receipt.present(blocked)
	_expect(receipt._study.is_visible_in_tree() and receipt._study.text.contains("металл 2/2 · " + blocked.focus.reason),
		"Итог должен показывать причину недоступности при полном запасе")
	view.erase("focus")
	view.suggested = before
	_expect(receipt.metal_candidate(view).is_empty(), "Рекомендация не должна заменять явную цель")
	var replacements := []
	receipt.replacement.connect(func(item): replacements.append(item.key))
	view.set_target = {"hero":"А", "preset":0, "set_name":"Первый", "previous":"Клинок", "name":"Клинок",
		"id":"42", "before":"Атака 1", "after":"Атака 2", "owner":"", "key":"target", "reason":"",
		"impact":{"items":[{"id":"42","title":"Клинок","owner_before":"Склад","owner_after":"Склад",
			"sets_before":["Второй"],"sets_after":["Первый","Второй"]}]}}
	receipt.present(view)
	receipt._replace.pressed.emit()
	_expect(receipt._impact._cancel.has_focus() and receipt._impact._details.text.contains("Первый, Второй")
		and replacements.is_empty(), "Проверка должна показать ссылки и оставить фокус на отмене")
	receipt._impact._cancel.pressed.emit()
	_expect(receipt._replace.has_focus() and replacements.is_empty(), "Отмена должна вернуть к той же находке")
	receipt._replace.pressed.emit()
	receipt._impact._confirm.pressed.emit()
	receipt._impact._confirm.pressed.emit()
	_expect(replacements == ["target"], "Явное подтверждение должно использовать ключ один раз")
	var paths := []
	receipt.path_requested.connect(func(hero, goal_id): paths.append([hero, goal_id]))
	var mark := {"id":"assault", "missing_level":0, "missing_uses":2, "reached":false}
	view.until_personal = {"hero_id":"2", "id":"assault"}
	view.members = [{"hero_id":"2","name":"Б","path":{"hero_id":"2","id":"assault","skill_title":"Размах","milestones":[mark]}}]
	receipt.present(view)
	receipt.income.remaining.pressed.emit()
	receipt.income.remaining.pressed.emit()
	_expect(paths == [["2", "assault"]] and receipt.income._goal.text.contains("№42"),
		"После находки должен открыться только оставшийся рубеж участника")
	mark.reached = true
	view.set_target.id = ""
	view.set_target.key = ""
	receipt.present(view)
	_expect(not receipt.income.remaining.visible and receipt.income._goal.text.contains("ручного поиска"),
		"После достижения рубежа без находки должен остаться ручной поиск")
	var step := {"hero_id":"2","id":"assault","reached":true,"kind":"skill","status":"ready","action_id":"assault","title":"Натиск"}
	view.members[0].path.return_step = step
	receipt.present(view)
	_expect(receipt.income.remaining.visible and receipt.expected_action("2", "assault") == "assault",
		"Достигнутый рубеж должен оставить доступным выбор ветви")
	step.status = "busy"
	receipt.present(view)
	_expect(receipt.income.remaining.visible and receipt.expected_action("2", "assault").is_empty(),
		"Занятому герою доступен только просмотр")
	step.status = "done"
	receipt.present(view)
	_expect(not receipt.income.remaining.visible, "Завершённый путь не должен предлагать действие")
	step.status = "ready"
	step.hero_id = "1"
	receipt.present(view)
	_expect(not receipt.income.remaining.visible, "Нельзя подменять участника при том же рубеже")
	step.hero_id = "2"
	step.id = "defense"
	receipt.present(view)
	_expect(not receipt.income.remaining.visible, "Нельзя подменять рубеж участника")
	receipt.queue_free()


func _check_reference() -> void:
	var item := _row(17)
	item.can_salvage = false
	item.protected_by = ["А · 1 · Первый", "Б · 2 · Второй"]
	var target := {"item_id":"17", "hero_id":"2", "preset":"second"}
	item.protected_links = [{"item_id":"17", "hero_id":"1", "preset":"first"}, target]
	var bag := {"rows":[_row(11), _row(12), item], "hero_id":"1", "metal":"0", "message":"", "code":"ready"}
	_bag.begin(false, false)
	bag.groups = [{"assignment_id":"81","title":"А","recent_ids":["11","12","17"],"total":"3"},
		{"assignment_id":"82","title":"Б","recent_ids":["19"],"total":"1"}]
	_bag.present(bag)
	_bag._fresh.select(4)
	_bag._fresh.item_selected.emit(4)
	_bag._mode.pressed.emit()
	_bag._all.pressed.emit()
	_bag._search.text = "№17"
	_bag._filter(0)
	_bag._inspect_link(1)
	_expect(_calls.back() == {"op":"select_hero", "id":"2", "page":"gear"}, "Выбранная защита должна открыть владельца набора")
	var option := target.duplicate()
	option.merge({"new_id":"24", "key":"fresh", "reason":""})
	var row := {"name":"Второй", "skills":"Приём", "items":["Клинок"], "replacements":[option]}
	var gear := {"ok":true, "page":"gear", "view":{"loadouts":[{},row], "hero_name":"Б", "hero_id":"2"}}
	_bag.receive_reference("select_hero", gear)
	_expect(_calls.back() == {"op":"loadout_preview","key":"fresh"}, "Нужна свежая проверка одной ссылки без смены имени")
	var old := {"id":"17","title":"Клинок","owner_before":"Склад","owner_after":"Склад",
		"sets_before":item.protected_by,"sets_after":["А · 1 · Первый"]}
	var new_item := {"id":"24","title":"Клинок","owner_before":"Б","owner_after":"Б",
		"sets_before":[],"sets_after":["Б · 2 · Второй"]}
	gear.view.loadout_offer = {"replacement":true,"save":true,"key":"review",
		"impact":{"hero_id":"2","hero_name":"Б","preset":"second","name":"Второй","items":[old,new_item]}}
	_bag.receive_reference("loadout_preview", gear)
	_expect(_bag._reference._details.text.contains("№17 → №24") and _bag._reference._cancel.has_focus(),
		"Проверка должна сохранить номера одинаковых вещей и дать отмену")
	_bag._reference._confirm.pressed.emit()
	_expect(_calls.back() == {"op":"confirm", "key":"review"}, "Запись должна использовать ключ проверки")
	_bag.receive_reference("confirm", gear)
	_expect(_calls.back() == {"op":"select_hero","id":"1","page":"bag"}, "Возврат должен восстановить исходного героя")
	item.protected_by = old.sets_after
	item.protected_links.resize(1)
	var incoming := _row(15)
	incoming.can_salvage = false
	bag.rows.append(incoming)
	bag.groups[0].recent_ids.append("15")
	bag.groups[0].total = "4"
	bag.groups.reverse()
	_bag.receive_reference("select_hero", {"page":"bag","ok":true,"view":bag})
	_bag.present(bag)
	_expect(_bag._chosen.size() == 2 and _bag._chosen.has("11") and _bag._chosen.has("12") and _bag._search.text == "№17",
		"Возврат должен сохранить скрытые отметки, не отмечая изменённую вещь")

	_expect(_bag._selected == "17" and _bag._links.get_popup().item_count == 1 and "15" not in _bag._recent_ids(),
		"Нужно сохранить номер и оставшуюся защиту из исходной серии")
	_expect(_bag._fresh.tooltip_text.contains("№15"), "Новая находка должна быть показана отдельно")
	_bag._fresh.item_selected.emit(_bag._fresh.item_count - 1)
	_expect("15" in _bag._recent_ids() and "19" not in _bag._recent_ids() and _bag._chosen.size() == 2 and not _bag._chosen.has("15"),
		"Обновление должно найти серию по ID и не расширять ручной выбор")
