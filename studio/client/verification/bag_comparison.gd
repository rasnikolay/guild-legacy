extends "res://verification/founder_name_entry.gd"

var bag: Control


func _choose(id: String) -> bool:
	for line in bag._list.get_children():
		var button: Button = line.get_node("Inspect")
		if button.get_meta("item") != id: continue
		_click(button)
		await process_frame
		return _check(button.has_focus() and bag._selected == id, "Нажатие должно выбрать экземпляр в сумке")
	return _check(false, "Вещь должна присутствовать в сетке")


func _card(side: String, item: Dictionary) -> bool:
	var title: Label = bag._pair.get_node(side + "Name")
	var stat: Label = bag._pair.get_node(side + "Stat")
	var amount: Label = bag._pair.get_node(side + "StatAmount")
	return _check(title.is_visible_in_tree() and item.name in title.accessibility_name
			and stat.is_visible_in_tree() and amount.is_visible_in_tree()
			and stat.text + " " + amount.text.get_slice(" ",0) == item.stat,
			"Название и характеристика должны относиться к одной вещи · " + side)


func _rating(item: Dictionary) -> bool:
	var strip: Control = bag._score
	var score: Dictionary = item.score
	for field in ["Before","Score","Delta","After"]:
		var label: Label = strip.get_node(field)
		if not _check(label.is_visible_in_tree() and not label.text.is_empty()
				and Rect2(Vector2.ZERO,strip.size).encloses(label.get_rect()),
				"Все подписи должны быть видны внутри полосы оценки · " + field): return false
	return _check(strip.is_visible_in_tree() and strip.get_rect().has_area()
			and strip.get_node("Before").text == score.before and strip.get_node("After").text == score.after
			and strip.get_node("Delta").text == score.delta and strip.get_node("Score").tooltip_text == score.hint,
			"Оценка, изменение и пояснение должны соответствовать выбранному экземпляру")


func _pair(worn: Dictionary, item: Dictionary) -> bool:
	var cards: Array = bag._pair._items
	if not _check(bag._selected == item.id and cards.size() == 2 and cards[0].get("id") == worn.id
			and cards[0].owner_id == game.snapshot.hero_id and cards[1].id == item.id,
			"На карточках должны быть вещь выбранного героя и выбранная плитка"): return false
	return _card("Worn",worn) and _card("Bag",item) and _rating(item)


func _switch_item(worn: Dictionary, first: Dictionary, second: Dictionary) -> bool:
	if not _check(first.stat != second.stat and first.score.after != second.score.after,
			"Для проверки смены вещи нужны разные характеристики и оценки"): return false
	if not await _choose(first.id) or not _pair(worn,first): return false
	return await _choose(second.id) and _pair(worn,second)


func _equal_results(item: Dictionary) -> bool:
	var lines: Array = item.comparison
	if not _check(lines.size() == 3 and not item.metric.is_empty(), "Для стартового меча нужны три условия"): return false
	var first: Dictionary = lines.front()
	var text: String = bag._details.get_parsed_text()
	for line: Dictionary in lines:
		if not _check(line.before == first.before and line.after == first.after and line.delta == first.delta
				and line.tone == first.tone and line.label not in text, "Одинаковые результаты не должны повторяться"): return false
	var result := "%s→%s(%s)" % [first.before,first.after,first.delta]
	var compact := text.replace(" ","")
	return _check(compact.count(result) == 1 and text.count(item.metric) == 1
			and item.metric.replace(" ","") + result in compact,
			"В свойствах должна остаться одна строка с итогом трёх условий")


func _resize_pair(worn: Dictionary, item: Dictionary) -> bool:
	for width in [740,1280]:
		for zoom in [1.0,1.25]:
			root.size = Vector2i(width,720)
			root.content_scale_factor = zoom
			for i in 4: await process_frame
			if not _pair(worn,item): return false
			var strip: Rect2 = bag._score.get_rect()
			if not _check(bag._pair.get_rect().end.y <= strip.position.y and strip.end.y <= bag._details.position.y
					and Rect2(Vector2.ZERO,bag._panel.size).encloses(strip),
					"После смены размера оценка должна оставаться между карточками и свойствами"): return false
	return true


func _short_window(item: Dictionary) -> bool:
	# В узком окне при уменьшении высоты характеристика переходит с карточки
	# в текст свойств. Фокус и выбор при этом не меняем.
	for height in [720,560,720]:
		root.size = Vector2i(740,height)
		for i in 4: await process_frame
		if not _check(bag._selected == item.id and bag._pair._items.size() == 2 and bag._pair._items[1].id == item.id,
				"При смене высоты не должен меняться номер вещи") or not _rating(item): return false
		var details: String = bag._details.get_parsed_text()
		if height == 560:
			if not _check(not bag._pair.shows_stat() and bag._pair.size.y >= 126,
					"Нужна низкая карточка без строки характеристики · %s" % bag._pair.size): return false
			if not _check(item.stat in details,
					"Когда карточка стала ниже, характеристика должна остаться в свойствах"): return false
		elif not _card("Bag",item) or not _check(item.stat not in details,
				"После увеличения окна характеристика не должна повторяться в свойствах"): return false
	return true


func _notice(item: Dictionary) -> bool:
	# При той же ширине и высоте окна сообщение отнимает строку у примерки.
	root.size = Vector2i(740,600)
	for i in 4: await process_frame
	if not _card("Bag",item): return false
	var previous: String = bag._message.text
	bag._message.text = "Проверка расположения свойств"
	for i in 4: await process_frame
	if not _check(bag._message.visible and not bag._pair.shows_stat() and item.stat in bag._details.get_parsed_text()
			and bag._selected == item.id, "При сообщении свойство выбранной вещи должно перейти в описание"): return false
	bag._message.text = previous
	for i in 4: await process_frame
	return _card("Bag",item) and _rating(item) and _check(item.stat not in bag._details.get_parsed_text(),
			"После закрытия сообщения свойство должно остаться только на карточке")


func _worn_only(worn: Dictionary) -> bool:
	if not await _choose(worn.id): return false
	var pair: Control = bag._pair
	return _check(pair.is_visible_in_tree() and pair._items.size() == 1 and pair._items[0].id == worn.id
			and pair.get_node("BagName").is_visible_in_tree() and worn.name in pair.get_node("BagName").accessibility_name
			and pair.get_node("Owner").is_visible_in_tree() and pair.get_node("Owner").text == worn.owner
			and not pair.get_node("WornName").visible and not pair.get_node("BagStat").visible
			and not bag._score.visible, "На надетой вещи должна остаться только её карточка с владельцем")


func _search(text: String) -> void:
	bag._search.text = text
	bag._search.text_changed.emit(text)
	await process_frame


func _empty_search(worn: Dictionary, item: Dictionary) -> bool:
	if not await _choose(item.id) or not _pair(worn,item): return false
	await _search("#0")
	if not _check(bag._list.get_child_count() == 0 and bag._selected.is_empty() and not bag._pair.visible
			and not bag._score.visible and "Нет вещей" in bag._details.get_parsed_text(),
			"При пустой выдаче обе карточки и оценка должны исчезнуть"): return false
	await _search("")
	return true


func _filtered_owner(id: String) -> bool:
	_key(KEY_ESCAPE)
	if not await _page("home") or not await _hire(): return false
	game._send({"op":"bag"})
	if not await _page("bag"): return false
	await _search("#" + id)
	for hero: String in [companion.id,game.snapshot.founder_id]:
		if hero != companion.id:
			var index := range(bag.heroes.item_count).find_custom(func(i): return bag.heroes.get_item_metadata(i) == hero)
			if not _check(index >= 0, "В выборе должен быть второй владелец"): return false
			bag.heroes.item_selected.emit(index)
			if not await _page("bag"): return false
		var item: Dictionary = bag._rows[id]
		var worn: Array = bag._rows.values().filter(func(row): return row.slot == item.slot and row.owner_id == hero)
		if not _check(game.snapshot.hero_id == hero and bag.heroes.current.id == hero and worn.size() == 1
				and bag._list.get_child_count() == 1 and bag._list.get_child(0).get_node("Inspect").get_meta("item") == id,
				"При смене героя отбор должен оставить в сетке только выбранный меч"): return false
		if not _pair(worn[0],item): return false
	return true


func _different_results(first: Dictionary, second: Dictionary) -> bool:
	# Только в копии ответа заменяем один результат. Остальные два по-прежнему совпадают.
	if not _check(first.comparison[1].after != second.comparison[1].after,
			"Для проверки разных итогов нужно изменить результат одного условия"): return false
	var item := first.duplicate(true)
	item.comparison[1] = second.comparison[1].duplicate()
	bag._rows[item.id] = item
	await _search("#" + item.id)
	var text: String = bag._details.get_parsed_text().replace(" ","")
	for line: Dictionary in item.comparison:
		var entry := "%s%s→%s(%s)" % [line.label,line.before,line.after,line.delta]
		if not _check(text.count(entry.replace(" ","")) == 1,
				"Если одно условие даёт другой итог, все три условия должны сохранить свои результаты"): return false
	bag._rows[item.id] = first
	await _search("")
	return true


func _vacant() -> bool:
	# Учебный ответ для свободного места. У другого героя то же место занято.
	var item := {"id":"101","slot":1,"name":"Нагрудник","rank":"+0","quality":"Серый","color":"#c6cfd3",
			"owner":"","owner_id":"","new":false,"stat":"Здоровье +8","effect":"","note":"","comparison":[],
			"reason":"","can_salvage":false,"can_forge":false,"pinned":false,
			"score":{"before":"0","after":"8","delta":"+8","tone":"gain","hint":"Здоровье"}}
	var other := item.merged({"id":"102","owner":companion.name,"owner_id":companion.id,"stat":"Здоровье +9"},true)
	other.erase("score")
	await _search("")
	bag.present({"hero_id":game.snapshot.hero_id,"rows":[other,item],"focus_id":item.id,
			"metal":game.snapshot.metal,"message":"","code":"ready"},game.snapshot)
	await process_frame
	var pair: Control = bag._pair
	return _check(bag._selected == item.id and pair._items.size() == 2 and pair._items[0].is_empty() and pair._items[1].id == item.id
			and pair.get_node("WornName").is_visible_in_tree() and pair.get_node("WornName").text == "Свободно"
			and not pair.get_node("WornStat").visible and not pair.get_node("WornStatAmount").visible,
			"У свободного места не должно быть характеристики чужой вещи") and _card("Bag",item) and _rating(item)


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(AudioServer.get_driver_name() == "Dummy" and home.begins_with("/private/tmp/gl-")
			and OS.get_environment("CFFIXED_USER_HOME") == home and OS.get_user_data_dir().begins_with(home + "/"),
			"Нужны учебный HOME и Dummy"): return
	root.size = Vector2i(1280,720)
	if not await _start(): return
	yard = game.get_node("Home")
	game._send({"op":"bag"})
	if not await _page("bag"): return
	bag = game.get_node("Bag")
	var rows: Array = bag._rows.values().duplicate(true)
	var stock := rows.filter(func(row): return row.slot == 0 and row.owner_id.is_empty())
	var worn := rows.filter(func(row): return row.slot == 0 and row.owner_id == game.snapshot.hero_id)
	if not _check(worn.size() == 1 and stock.size() >= 2, "Нужны стартовые мечи на герое и в сумке"): return
	if not await _switch_item(worn[0],stock[1],stock[0]): return
	if not _equal_results(stock[0]): return
	if not await _resize_pair(worn[0],stock[0]): return
	if not await _worn_only(worn[0]) or not await _empty_search(worn[0],stock[0]): return
	if not await _different_results(stock[0],stock[1]): return
	if not await _filtered_owner(stock[1].id): return
	if not await _short_window(stock[1]) or not await _notice(stock[1]): return
	if not await _vacant(): return
	print("GL_BAG_COMPARISON_OK")
	quit()
