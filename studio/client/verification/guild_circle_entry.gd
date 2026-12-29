extends "res://verification/desktop_entry.gd"

var _circle
var _lesson
var _progress


func _pick(id: int) -> bool:
	var map = _circle._orbit
	var center: Vector2 = map._project(map._chart.nodes[id].at)
	if not _check(map._hit(center) == id, "положение таланта " + str(id)): return false
	var at: Vector2 = map.get_global_transform() * center
	for down in [true,false]:
		var click := InputEventMouseButton.new()
		click.position = at
		click.global_position = at
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = down
		root.push_input(click,true)
	await process_frame
	return _check(_circle._chosen == id,"выбор таланта " + str(id))


func _open(source: Button) -> bool:
	if not _check(source.is_visible_in_tree() and not source.disabled,"вход в круг"): return false
	_click(source)
	if not await _page("progress"): return false
	return _check(_circle.is_visible_in_tree() and _circle._orbit.has_focus(),"фокус на круге")


func _fit() -> bool:
	for wh in [Vector2i(1710,1040),Vector2i(1710,1107)]:
		root.size = wh
		for ratio in [1.0,1.25]:
			root.content_scale_factor = ratio
			for i in 4: await process_frame
			var map: Control = _circle._orbit
			var card: Control = _circle._card
			if not _check(not map.get_global_rect().intersects(card.get_global_rect()),"карта и карточка раздельны"): return false
			if not _check(_circle.get_global_rect().grow(1).encloses(card.get_global_rect()),"карточка в окне"): return false
			for a: Button in _circle._controls:
				if not a.visible: continue
				for b: Button in _circle._controls:
					if a == b or not b.visible: continue
					if not _check(not a.get_rect().intersects(b.get_rect()),"кнопки " + a.text + " / " + b.text): return false
			if not _check(_circle._review.size.y < _circle.size.y,"подтверждение в окне"): return false
	return true


func _walk_paths() -> bool:
	var data: Dictionary = _circle._data
	if not _check(data.nodes.size() == 373 and data.edges.size() == 424,"полный каталог"): return false
	var edges := {}
	for e in data.edges:
		edges[Vector2i(e[0], e[1])] = true
		edges[Vector2i(e[1], e[0])] = true
	var options := 0
	for id in range(1, data.nodes.size()):
		var choices: Array = _circle._routes.choices(id)
		if not _check(not choices.is_empty() and choices.size() <= 3,"есть путь к " + str(id)): return false
		var seen := {}
		var price := 0
		for c in choices:
			options += 1
			var previous := int(c.source)
			var bill := 0
			if not _check(previous == 0 and not seen.has(str(c.path)), "разные пути от центра"): return false
			seen[str(c.path)] = true
			var steps := {}
			for next in c.path:
				if not _check(edges.has(Vector2i(previous, next)) and not steps.has(next), "каждый шаг по связи"): return false
				steps[next] = true
				bill += int(data.nodes[next].cost)
				previous = next
			if not _check(previous == id and bill == int(c.price) and bill >= price, "цель и цена маршрута"): return false
			price = bill
	print("GL_CIRCLE_PATHS ", options)
	return true


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(home.begins_with("/private/tmp/gl-") and OS.get_environment("CFFIXED_USER_HOME") == home
			and OS.get_user_data_dir().begins_with(home + "/") and AudioServer.get_driver_name() == "Dummy",
			"нужны изолированный HOME и Dummy"): return
	if not await _start(): return
	var door: Button = game.get_node("Home")._entrances.school
	_click(door)
	if not await _page("progress"): return
	_progress = game.get_node("Progress")
	_lesson = _progress._lesson
	_circle = _progress._circle
	if not await _open(_lesson._circle): return
	if not _walk_paths(): return
	if not await _fit(): return
	var card = _circle._card
	var map = _circle._orbit
	if not _check(_circle._chosen == 0 and int(_circle._data.points) == 4,"новая гильдия"): return
	_click(_circle._summary)
	if not _check(_circle._screen.visible and not _circle._confirm.visible,"сводка"): return
	_key(KEY_ESCAPE)
	if not await _pick(53): return
	if not _check(card._buy.disabled and card._alternate.visible,"дорогой путь"): return
	var first: Array = _circle._paths[0].path
	var abridged = card._steps[2]
	if not _check(abridged.visible and abridged.target == -1 and not abridged.disabled,"полный маршрут доступен до накопления очков"): return
	_click(abridged)
	if not _check(_circle._screen.visible and not _circle._confirm.visible,"просмотр без покупки"): return
	for step in first:
		if not _check(_circle._content.get_parsed_text().contains(_circle._data.nodes[int(step)].name),"все шаги пути"): return
	_circle._submit()
	_key(KEY_ESCAPE)
	if not _check(int(_circle._data.points) == 4 and not _circle._pending,"просмотр без списания"): return
	_click(card._alternate)
	if not _check(_circle._index == 1 and _circle._paths[1].path != first,"другая ветвь"): return
	if not await _pick(1): return
	if not _check(_circle._paths[0].path == [75,1] and card._price == 3,"первый выбор"): return
	_click(card._buy)
	if not _check(_circle._screen.visible and _circle._cancel.has_focus(),"безопасный фокус"): return
	_key(KEY_ESCAPE)
	if not _check(not _circle._screen.visible and int(_circle._data.points) == 4,"отмена без списания"): return
	_click(card._buy)
	_click(_circle._confirm)
	if not await _page("saves"): return
	_click(game.get_node("Saves")._confirm)
	if not await _page("home"): return
	_click(door)
	if not await _page("progress"): return
	_click(_lesson._other)
	await process_frame
	if not await _open(_progress._circle_button): return
	if not _check(int(_circle._data.points) == 4,"на новой копии нет черновика"): return
	if not await _pick(1): return
	_click(_circle._center)
	for frame in 20:
		if not map.in_motion(): break
		await process_frame
	if not _check(not map.in_motion() and map._hit(map.size * 0.5) == 1, "центр и выбор после приближения"): return
	var before: Vector2 = map._camera
	_click(card._buy)
	_click(_circle._confirm)
	if not await _page("progress"): return
	if not _check(_circle.visible and int(_circle._data.points) == 1 and _circle._chosen == 1
			and map._camera.is_equal_approx(before) and map.factor >= 2.16,"путь с сохранением камеры"): return
	if not await _pick(75): return
	_click(card._more)
	if not _check(card._buy.disabled and card._price == 2,"нехватка на два ранга"): return
	_click(card._less)
	_click(card._buy)
	_click(_circle._confirm)
	if not await _page("progress"): return
	if not _check(int(_circle._data.nodes[75].rank) == 2 and int(_circle._data.points) == 0,"повторное усиление"): return
	_key(KEY_ESCAPE)
	if not _check(_progress._circle_button.has_focus(),"возврат к герою"): return
	if not await _open(_progress._circle_button): return
	if not _check(int(_circle._data.nodes[75].rank) == 2 and _circle._talents == 2,"повторный вход"): return
	_click(_circle._reset)
	_click(_circle._cancel)
	if not _check(_circle._talents == 2,"отмена возврата очков"): return
	_click(_circle._reset)
	_click(_circle._confirm)
	if not await _page("progress"): return
	if not _check(int(_circle._data.points) == 4 and _circle._talents == 0,"сброс"): return
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	await process_frame
	if _lesson.visible:
		if not await _open(_lesson._circle): return
		_key(KEY_ESCAPE)
		if not _check(_lesson._circle.has_focus(),"возврат к уроку"): return
	print("GL_GUILD_CIRCLE_ENTRY_OK")
	quit(0)
