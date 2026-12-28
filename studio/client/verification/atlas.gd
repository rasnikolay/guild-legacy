extends SceneTree

var _game
var _folder: String
var _shot := false
var _failed := false
var _limit := 0

func _initialize() -> void:
	_limit=Time.get_ticks_msec()+110000
	_run.call_deferred()

func _check(condition: bool, clue: String) -> bool:
	if condition:
		return true
	if not _failed:
		push_error(clue)
		_failed=true
		quit(1)
	return false

func _page(expected: String, wait := 8) -> bool:
	for frame in 3500:
		if not _game.pending.is_empty():
			OS.delay_msec(2)
		await process_frame
		if _game.page=="blocked" or not _game.last_error.is_empty() or Time.get_ticks_msec()>_limit:
			break
		if _game.page==expected and _game.pending.is_empty():
			for _i in wait:
				await process_frame
			return true
	return _check(false,"Не открыт %s, сейчас %s, %s. %s" % [expected,_game.page,_game.pending,_game.last_error])

func _picture(title: String) -> void:
	if not _shot:
		return
	for _i in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	_check(image!=null and image.save_png(_folder.path_join(title+".png"))==OK,"Не записан тестовый кадр")

func _tap(key: Key) -> void:
	for state in [true,false]:
		var event=InputEventKey.new()
		event.keycode=key
		event.pressed=state
		root.push_input(event,true)

func _press(button: Button) -> void:
	if not _check(button!=null and button.is_visible_in_tree() and not button.disabled,"Недоступна кнопка %s" % button):
		return
	_click(button.get_global_rect().get_center())


func _click(point: Vector2) -> void:
	var move:=InputEventMouseMotion.new()
	move.position=point
	root.push_input(move,true)
	for state in [true,false]:
		var event=InputEventMouseButton.new()
		event.position=point
		event.button_index=MOUSE_BUTTON_LEFT
		event.pressed=state
		root.push_input(event,true)

func _run() -> void:
	var args:=OS.get_cmdline_user_args()
	if not _check(args.size()>=2,"Нужна отдельная пустая папка для проверки"):
		return
	_folder=args[0].simplify_path()
	_shot="frames" in args
	if not _check(_folder.is_absolute_path() and _folder.get_file().begins_with("gl-studio-")
			and FileAccess.file_exists(_folder.path_join(".gl-test")),"Нет метки тестовой папки"):
		return
	var packed=load("res://studio/main.tscn")
	if not _check(packed!=null,"Студия не загружена"):
		return
	_game=packed.instantiate()
	_game.muted=true
	_game.studio_root=_folder.path_join("r02-studio-v4")
	root.add_child(_game)
	if not await _page("home"): return
	_home = _game.get_node("Home")
	_map = _game.get_node("Map")
	_fight = _game.get_node("Fight")
	_gear = _game.get_node("Gear")
	if args[1]=="play":
		if not await _play(): return
		print("GL_ATLAS_PLAY_OK")
	elif args[1]=="reopen":
		if not await _resume(): return
		print("GL_ATLAS_REOPEN_OK")
	else:
		_check(false,"Неизвестный шаг")
		return
	_game.queue_free()
	await process_frame
	await process_frame
	quit(1 if _failed else 0)

var _map
var _fight
var _home
var _gear
var _stock: Array


func _inspect_places(tag: String) -> bool:
	var original: Vector2i = _map.selection()
	var slots: Array = _map._party.slots.duplicate()
	var order: Dictionary = _map._order.duplicate(true)
	var button: Button = _map._all_paths if _map._all_paths.visible else _map._nav._browse
	_press(button)
	await process_frame
	var board = _map._places
	var open := {}
	for row in _map._routes:
		if row.unlocked:
			open[int(row.location_id)] = true
	if not _check(board.visible and board._pins.size() == open.size(), "Число точек не совпадает с открытыми местами"): return false
	for i in board._pins.size():
		var row: Dictionary = board._places[i]
		if not _check(row.unlocked and open.erase(int(row.location_id)), "Закрытое или повторное место"): return false
		if i != board._place():
			_press(board._pins[i])
		if not _check(board._place() == i and board._pins[i].has_focus(), "Выбор места не переместил фокус"): return false
	await _picture("places_" + tag)
	var preview: int = board._selected
	var displayed := 0
	for i in board._names.size():
		if board._names[i].visible:
			displayed += 1
			if not _check(board._portraits[i].visible, "Не показан портрет участника"): return false
	if not _check(displayed == _map._party.members().size(), "Осмотр должен показывать только участников"): return false
	_press(board.edit)
	if not _check(_map._party.visible and not board.visible, "Не открыт редактор строя"): return false
	_tap(KEY_ESCAPE)
	await process_frame
	if not _check(board.visible and board._selected == preview and board.edit.has_focus(),
			"После редактора нужен тот же осмотр и фокус"): return false
	_tap(KEY_ESCAPE)
	return _check(button.has_focus() and not board.visible and _map.selection() == original
		and _map._party.slots == slots and _map._order == order, "Осмотр изменил путь, строй или заказ")


func _choose_place(index: int) -> bool:
	var row: Dictionary = _map._routes[index]
	if not _check(row.unlocked, "Нужен открытый путь"): return false
	if _map._selected == index and _map._cards[index].visible:
		return true
	# После выхода из главы HBoxContainer раскладывает навигатор отложенно.
	# Нажимаем один раз по фактической кнопке следующего кадра.
	await process_frame
	var guided: bool = _map._all_paths.visible
	var button: Button = _map._all_paths if guided else _map._nav._browse
	var rect := button.get_global_rect()
	var clue := "вариант %d, %s, %s" % [index, "глава" if guided else "навигатор", rect]
	if not _check(rect.has_area() and _map.get_global_rect().encloses(rect), "Нет области кнопки: " + clue): return false
	_press(button)
	var board = _map._places
	if not _check(board.visible, "Не открылся выбор места: " + clue): return false
	for i in board._places.size():
		if board._places[i].location_id == row.location_id and i != board._place():
			_press(board._pins[i])
			break
	for level in 2:
		var field: String = ["id","difficulty"][level]
		for step in _map._routes.size():
			if _map._routes[board._selected][field] == row[field]:
				break
			if board._steps[level].disabled:
				return _check(false, "Недоступен вариант открытого места")
			_press(board._steps[level])
	if not _check(board._selected == index, "Вариант места не совпал"): return false
	_press(board.choose)
	return _check(not board.visible and _map._selected == index and _map._cards[index].visible,
		"Выбор места не перевёл к подготовке похода")


func _offer(route: int, unlocked: int, count: int, tag: String) -> bool:
	var yard: Dictionary = _game.snapshot.duplicate(true)
	_press(_home._buttons.begin)
	if not await _page("map"): return false
	if not _check(_map._routes.size() >= 8, "Состав карты"): return false
	for field in ["revision", "runs", "gold", "metal"]:
		if not _check(yard.has(field) and _game.snapshot.has(field) and yard[field] == _game.snapshot[field],
				"Переход на карту изменил " + field): return false
	var original: Dictionary = _game.snapshot.duplicate(true)
	if not await _inspect_places(tag): return false
	if not _check(_game.pending.is_empty() and _game.snapshot == original, "Осмотр изменил состояние карты"): return false
	var seen := {}
	for i in _map._routes.size():
		var variant: Dictionary = _map._routes[i]
		var pair := Vector2i(int(variant.id), int(variant.difficulty))
		if not _check(not seen.has(pair), "Повтор варианта карты"): return false
		seen[pair] = true
		if variant.unlocked:
			if not await _choose_place(i): return false
			if not _check(_map.selection() == pair and _map._cards[i].get_node("Picture").texture != null
					and (not _map._nav.visible or _map._nav._menus[2].get_selected_id() == pair.y),
					"Неверный вариант на карте"): return false
		else:
			var before: Vector2i = _map.selection()
			_map._navigate(i)
			if not _check(not _map._cards[i].visible and _map._cards[i].get_node("Picture").texture == null
					and _map.selection() == before and not variant.get("payout") is Dictionary,
					"Закрытый вариант не должен появляться или менять выбор"): return false
		var sum := 0
		for row in variant.loot:
			sum += int(row.percent)
		if not _check(variant.loot.is_empty() or sum == 100, "Неверная сумма шансов"): return false
	for key in [Vector2i(0,0), Vector2i(1,0), Vector2i(2,0), Vector2i(3,0),
			Vector2i(3,1), Vector2i(4,0), Vector2i(4,1), Vector2i(5,0)]:
		if not _check(seen.has(key), "Пропал исходный вариант карты"): return false
	for i in 3:
		if not _check(_map._routes[i].unlocked == (i<unlocked), "Неверные условия доступа"): return false
	if not await _choose_place(route): return false
	_press(_map._cards[route])
	if not _check(_map._selected==route and not _map._depart.disabled, "Выбор маршрута"): return false
	await _picture("map_"+tag)
	_press(_map._loot)
	await process_frame
	_stock = _map._routes[route].loot
	if not _check(_map._sheet.visible and _map._depart.disabled and _stock.size()==count, "Лист добычи"): return false
	var total := 0
	for i in 6:
		var row: Button = _map._sheet._rows[i]
		if not _check(row.is_visible_in_tree() == (i < count), "Осталась чужая строка"): return false
		if i >= count: continue
		var item: Dictionary = _stock[i]
		total += int(item.percent)
		if not _check(row.get_node("Name").text == item.name and not item.name.is_empty()
				and row.get_node("Quality").text == item.quality and not item.quality.is_empty()
				and row.get_node("Chance").text == "%d %%" % int(item.percent)
				and row.get_node("Stat").text == item.stat, "Искажена строка добычи"): return false
	if not _check(total == 100, "Сумма шансов"): return false
	_map._depart.pressed.emit()
	_tap(KEY_DOWN)
	await _picture("loot_"+tag)
	if not _check(_game.pending.is_empty() and _game.snapshot == original, "Просмотр начал вылазку"): return false
	_tap(KEY_ESCAPE)
	await process_frame
	return _check(not _map._sheet.visible and _map._loot.has_focus(), "Не вернулся фокус")


func _enter(route: int, paused := false) -> bool:
	if not _check(_map.selection() == Vector2i(route, 0), "Перед входом изменились маршрут или сложность"): return false
	# Приём спутника выдаёт клинок. От следующего номера зависят имя и отделка добычи.
	var fresh: Array = _map._routes[_map._selected].loot
	if not _check(not fresh.is_empty() and fresh.size() == _stock.size(), "Изменился размер списка выдачи"): return false
	_stock = fresh.duplicate(true)
	if paused:
		_map._nav.watch.get_popup().index_pressed.emit(0)
	else:
		_press(_map._depart)
		_tap(KEY_SPACE)
	if not await _page("fight"): return false
	var hud = _fight._hud
	var data: Dictionary = _game.snapshot
	return _check(_fight._speed == 0 and _fight._view.tick == 0
			and int(_fight._view.route_id)==route and data.route_id == route
			and hud._gold.text == "Золото  "+data.gold and hud._metal.text == "Металл  "+data.metal
			and hud._resources.is_visible_in_tree() and not hud.has_node("Bottom/Auto"),
			"Пауза, маршрут или запасы при входе")


func _clear(route: int, gold: String) -> bool:
	_tap(KEY_4)
	var seen := [false,false,false]
	var crossed := [false,false]
	var starts := 0
	var balances: Array = [_game.snapshot.gold,_game.snapshot.metal]
	for frame in 2600:
		if not _game.pending.is_empty(): OS.delay_msec(2)
		await process_frame
		if _game.page != "fight": break
		var room: int = _fight._room-1
		if _fight._view.finished and _game.snapshot.runs.is_empty():
			continue
		if not _check(_game.snapshot.gold == balances[0] and _game.snapshot.metal == balances[1]
				and _fight._hud._gold.text == "Золото  "+balances[0] and _fight._hud._metal.text == "Металл  "+balances[1]
				and int(_fight._view.route_id)==route, "До завершения изменились запасы или место"): return false
		if _fight._phase == _fight.Phase.CROSSING and room > 0 and _fight._cross_steps >= 120 and not crossed[room-1]:
			crossed[room-1] = true
			_tap(KEY_SPACE)
			var before: int = _fight._cross_steps
			await _picture("pass_%d_%d" % [route,room])
			await process_frame
			if not _check(_fight._cross_steps==before, "Пауза в переходе"): return false
			_tap(KEY_4)
		if _fight._phase == _fight.Phase.ACTIVE:
			for event in _fight._view.get("events",[]):
				if event.kind == "started" and event.attack == "power_strike":
					starts += 1
			if not seen[room] and _fight._view.tick >= 4:
				seen[room] = true
				_tap(KEY_SPACE)
				var before: int = int(_fight._view.cooldown_ticks)
				await _picture("fight_%d_%d" % [route,room])
				for t in 6: await process_frame
				if not _check(before>0 and before==int(_fight._view.cooldown_ticks) and _fight._party_hud.is_visible_in_tree(), "Перезарядка на паузе"): return false
				_tap(KEY_4)
	if not await _page("receipt",17): return false
	if not _check(_game.snapshot.gold == gold and not seen.has(false) and not crossed.has(false) and starts>=3,
			"Неверный итог или потеря автоматики на маршруте "+str(route)): return false
	if _game.snapshot.wins == "1":
		if not _check(_game.get_node("Receipt").get_node("%Message").text.contains("Цель получена"),
				"Гарантированная цель должна быть отмечена в итоге"): return false
	await _picture("finish_"+str(route))
	var receipt = _game.get_node("Receipt")
	var source: Dictionary = receipt.find_origin.duplicate(true)
	if not _check(source.get("route_id") == route and source.get("difficulty") == 0
			and source.get("item_id", "") != "" and source.item_id == receipt._attempt.find_id
			and source.attempt_id == receipt._attempt.attempt_id, "Находка не связана с исходной попыткой"): return false
	_press(receipt._gear)
	if not await _page("gear"): return false
	var item: Dictionary = _gear._chosen()
	if not _check(_game._find_origin == source and item.get("id") == source.item_id,
			"Открыта другая вещь вместо находки из итога"): return false
	for offer: Dictionary in _stock:
		if offer.name == item.name and offer.color == item.color and offer.stat == item.stat and offer.shape == item.shape:
			return true
	return _check(false, "Полученная вещь отсутствовала в списке")


func _return_from_find() -> bool:
	var source: Dictionary = _game._find_origin.duplicate(true)
	if not _check(not source.is_empty(), "Нет исходного итога находки"): return false
	var revision: String = _game.snapshot.revision
	_tap(KEY_ESCAPE)
	if not await _page("receipt"): return false
	if not _check(_game.get_node("Receipt").find_origin == source and _game.snapshot.revision == revision,
			"После снаряжения нужен тот же итог без повторной отправки"): return false
	_tap(KEY_ESCAPE)
	if not await _page("home"): return false
	return _check(_game.snapshot.revision == revision, "Выход из итога изменил запись")


func _play() -> bool:
	_press(_home._buttons.begin)
	if not await _page("map"): return false
	if not _check(_map._rates[0].get_selected_id() == 1 and _map._rates[1].get_selected_id() == 2,
			"Кампания должна начинаться с ×1 и ×2"): return false
	if not _check(not _map._cards[1].visible and _map._selected == 0, "Доступен только первый путь"): return false
	_map._speed.select(1)
	_map._speed.item_selected.emit(1)
	if not await _page("map"): return false
	if not _check(_map._selected == 0 and _map._rates[0].get_selected_id() == 2 and _game.snapshot.room == 0,
			"Темп нового пути должен сохраниться без отправки"): return false
	_tap(KEY_ESCAPE)
	if not await _page("home"): return false
	if not await _offer(0,1,1,"first"): return false
	_press(_map._loot)
	_press(_map.get_node("%ChooseGoal"))
	if not _check(_map._goal_index(_map._routes[0]) == 0 and _game.pending.is_empty(),
			"Защита цели не должна запускать поход"): return false
	if not await _enter(0): return false
	if not _check(_fight._view.run.goal_selected, "В поход не попала выбранная цель"): return false
	if not await _clear(0,"5"): return false
	if not await _return_from_find(): return false
	if not await _offer(0,2,1,"second"): return false
	if not _check(_map._rates[1].is_visible_in_tree(), "Нет выбора темпа пройденного пути"): return false
	_map._rates[1].select(2)
	_map._rates[1].item_selected.emit(2)
	if not await _page("map"): return false
	if not _check(_map._selected == 0 and _map._rates[1].get_selected_id() == 4 and _game.snapshot.room == 0,
			"Темп пройденного пути должен сохраниться без отправки"): return false
	if not await _enter(0): return false
	if not await _clear(0,"10"): return false
	_press(_gear._equip)
	if not await _page("gear"): return false
	_press(_gear._forge)
	if not await _page("forge"): return false
	var forge = _game.get_node("Forge")
	_press(forge._review)
	await process_frame
	_press(forge._confirm)
	if not await _page("forge"): return false
	_tap(KEY_ESCAPE)
	if not await _page("gear"): return false
	if not await _return_from_find(): return false
	if not _check(_game.snapshot.attack=="9" and _game.snapshot.gold=="7" and _game.snapshot.metal=="0", "Снаряжение"): return false
	if not await _offer(1,2,6,"high"): return false
	if not await _enter(1): return false
	_tap(KEY_ESCAPE)
	if not await _page("home"): return false
	_press(_home._buttons.begin)
	if not await _page("map"): return false
	if not await _choose_place(0): return false
	_press(_map._cards[0])
	if not _check(_map._depart.disabled, "Смена маршрута во время вылазки"): return false
	_tap(KEY_ESCAPE)
	return await _page("home")


func _assemble_party() -> bool:
	var party = _map._party
	if not _check(party.slots == ["1","","","",""] and _map._company.heroes.size() == 1,
			"После одиночной победы нужен исходный строй"): return false
	var metal: String = _game.snapshot.metal
	_press(_map.get_node("%Company"))
	for i in [1, 2]:
		_press(party._tabs[i])
		_press(party._join)
		if not await _page("map"): return false
		if not _check(party.visible and _map._company.heroes.size() == i + 1
				and _game.snapshot.gold == "14" and _game.snapshot.metal == metal
				and _game.snapshot.runs.is_empty(), "Приём спутника должен быть бесплатным и без отправки"): return false
	_press(party._all_free)
	_tap(KEY_ESCAPE)
	await process_frame
	return _check(not party.visible and party.slots == ["1","2","3","",""]
			and _map.selection() == Vector2i(2,0) and not _map._depart.disabled
			and _game.snapshot.runs.is_empty(), "Трое должны ждать отдельной отправки на выбранном пути")


func _resume() -> bool:
	if not _check(int(_game.snapshot.route_id)==1 and _game.snapshot.room==1, "Изменился маршрут после перезапуска"): return false
	_press(_home._buttons.begin)
	if not await _page("map"): return false
	if not _check(_map._selected==1 and _map._routes[1].active, "Потерян выбранный маршрут"): return false
	if not _check(_map._rates[0].get_selected_id() == 2 and _map._rates[1].get_selected_id() == 4,
			"Оба списка должны сохраниться после перезапуска"): return false
	_stock = _map._routes[1].loot
	if not await _enter(1, true): return false
	if not await _clear(1,"14"): return false
	if not await _return_from_find(): return false
	if not await _offer(2,3,6,"grove"): return false
	if not await _assemble_party(): return false
	if not await _enter(2): return false
	if not _check(_game.snapshot.runs.size() == 1 and _game.snapshot.runs[0].slots == ["1","2","3","",""],
			"В поход должен выйти выбранный отряд"): return false
	if not await _clear(2,"24"): return false
	if not await _return_from_find(): return false
	_press(_home._buttons.begin)
	if not await _page("map"): return false
	for i in 3:
		if not _check(_map._routes[i].wins==["2","1","1"][i] and _map._routes[i].best.ends_with(" с"), "Не сохранены рекорды"): return false
	await _picture("records")
	return true
