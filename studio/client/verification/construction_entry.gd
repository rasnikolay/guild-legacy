extends "res://verification/desktop_click.gd"

const Construction := preload("res://studio/construction/construction.gd")
const Home := preload("res://studio/home.gd")
const ARCHIVE := "95608cdda97bedf2205f7ddb8287ff043d49593d8cb369e5b83ac894ffb245dc"
var yard: Home
var building: Construction
var sign: Button
var hero: String
var camera: Transform2D
var commands: Array[Dictionary] = []


func _run() -> void:
	var dir := OS.get_environment("HOME")
	var archive := dir.path_join("yard-before.glstudio")
	if not _check(dir.begins_with("/private/tmp/gl-") and OS.get_environment("CFFIXED_USER_HOME") == dir
			and OS.get_user_data_dir().begins_with(dir + "/") and AudioServer.get_driver_name() == "Dummy"
			and FileAccess.file_exists(archive) and not DirAccess.open(dir).is_link(archive)
			and FileAccess.get_sha256(archive) == ARCHIVE, "только изолированный HOME и учебный экспорт"): return
	deadline += 55000
	if not await _start(): return
	yard = game.get_node("Home")
	building = game._construction
	sign = yard._entrances.construction
	building.requested.connect(func(request): commands.append(request))
	game._send({"op":"saves"})
	if not await _page("saves"): return
	game._send({"op":"preview", "path":archive})
	if not await _page("saves"): return
	_click(game.get_node("Saves")._confirm)
	if not await _page("home"): return
	if not await _route(): return
	if not await _settled_build(): return
	if not await _payments(): return
	print("GL_CONSTRUCTION_ENTRY_OK")
	quit()


func _ready_room(index: int) -> bool:
	if not await _page("home"): return false
	return _check(building.visible and not game._lands.visible and not yard.visible
			and not game.get_node("Outdoors").visible and building._pending.is_empty()
			and building._index == index and building.room.tabs[index].has_focus(), "переход к выбранной постройке")


func _returned() -> bool:
	if not await _page("home"): return false
	return _check(yard.visible and not building.visible and sign.has_focus() and game.snapshot.hero_id == hero
			and yard._panorama.view == camera and game.get_node("Outdoors").transform == camera,
			"прежняя камера, герой и фокус на стройке")


func _route() -> bool:
	if not _check(sign.is_visible_in_tree() and not sign.disabled, "доступная вывеска"): return false
	root.size = Vector2i(740, 720)
	root.content_scale_factor = 1.25
	await process_frame
	for person in game.snapshot.heroes:
		if person.id != game.snapshot.hero_id:
			game._send({"op":"select_hero", "id":person.id, "page":"home"})
			if not await _page("home"): return false
			break
	hero = game.snapshot.hero_id
	yard._zoom_to(2.0)
	if not await _wait_for_camera(): return false
	_key(KEY_W)
	camera = yard._panorama.view
	yard._entrances.school.grab_focus()
	_key(KEY_RIGHT)
	if not _check(sign.has_focus(), "после развития стрелка выбирает стройку"): return false
	_key(KEY_ENTER)
	if not await _ready_room(0): return false
	building.room.tabs[1].grab_focus()
	_key(KEY_ENTER)
	_click(building.room.guard)
	if not await _page("home"): return false
	if not _check(game._lands.visible and game._lands._index == 1 and not building.visible, "земля мастерской"): return false
	_click(game._lands._back)
	if not await _ready_room(1): return false
	_key(KEY_ESCAPE)
	if not await _returned(): return false
	if not _check(commands.all(func(req): return req.op == "lands"), "осмотр не должен отдавать приказ"): return false
	var point: Vector2 = root.get_final_transform() * (sign.global_position + sign.facade.get_center())
	_tap(point)
	if not await _ready_room(0): return false
	_tap(point, true)
	return _check(not is_instance_valid(building.confirmation) and building.visible and building._index == 0,
			"двойное нажатие по фасаду не должно перейти на новый экран повторно")


func _press_once() -> void:
	for i in 14:
		var event := InputEventKey.new()
		event.keycode = KEY_SPACE
		event.pressed = i < 13
		event.echo = i > 0 and event.pressed
		root.push_input(event,true)


func _count(action: String) -> int:
	return commands.filter(func(request): return request.get("order", {}).get("action") == action).size()


func _settled_build() -> bool:
	_key(KEY_ESCAPE)
	if not await _returned(): return false
	game._send({"op":"map"})
	if not await _page("map"): return false
	var route: Dictionary = game.get_node("Map")._routes[0]
	game._send({"op":"depart", "key":route.key, "slots":[game.snapshot.founder_id, "", "", "", ""], "background":true})
	if not await _page("home"): return false
	_click(sign)
	if not await _ready_room(0): return false
	building.room.action.grab_focus()
	_key(KEY_ENTER)
	if not _check(is_instance_valid(building.confirmation), "смета до расчёта зала"): return false
	# Приостанавливаем только получение ответа клиентом, поход идёт своим ходом.
	game.set_process(false)
	while game.pending.is_empty(): await process_frame
	if not _check(game.pending == "settle", "результат зала при открытой смете"): return false
	building.confirmation.action.grab_focus()
	_key(KEY_ENTER)
	if not _check(game._after_settle.get("order") == {"action":"build","index":0}, "оплата в очереди"): return false
	game.set_process(true)
	if not await _ready_room(0): return false
	if not _check(game._after_settle.is_empty() and building._data.works[0].can_build,
			"после похода нужен новый выбор без старой оплаты"): return false
	commands.clear()
	while not game.snapshot.runs.is_empty(): await process_frame
	return await _page("home")


func _payments() -> bool:
	for index in 2:
		_click(building.room.tabs[index])
		for i in 4: await process_frame
		_click(building.room.action)
		if not _check(is_instance_valid(building.confirmation), "смета до оплаты"): return false
		await process_frame
		var pay := _pixel(building.confirmation.action)
		_tap(pay)
		_tap(pay, true)
		if not await _page("home"): return false
		if not _check(_count("build") == index + 1 and _count("assist") == 0 and building._data.works[index].can_assist,
				"одна оплата без сквозного ускорения"): return false
		if index == 0:
			_click(building.room.back)
			if not await _returned() or not await _finish(): return false
	building.room.action.grab_focus()
	_press_once()
	if not await _page("home"): return false
	if not _check(_count("assist") == 1, "удержание помогает только один раз"): return false
	while building._data.works[1].remaining_secs > 1:
		_key(KEY_SPACE)
		if not await _page("home"): return false
	var before := _count("assist")
	var point := _pixel(building.room.site.seconds)
	_tap(point)
	_tap(point, true)
	if not await _page("home"): return false
	if not _check(building._data.works[1].built and _count("assist") == before + 1
			and _count("build") == 2, "последняя секунда без повторного заказа"): return false
	_click(building.room.back)
	if not await _returned(): return false
	return _check(game.snapshot.lands.works.all(func(work): return work.built)
		and yard._entrances.site.seconds == 0, "две завершённые постройки во дворе")


func _finish() -> bool:
	var site := yard._entrances.site
	var initial := sign.tooltip_text
	if not _check(site.seconds > 0 and site.index == 0, "время оставшейся работы во дворе"): return false
	while initial == sign.tooltip_text: await process_frame
	if not _check(not game.snapshot.lands.works[0].built, "первое обновление отсчёта"): return false
	while not game.snapshot.lands.works[0].built: await process_frame
	if not _check(site.seconds == 0 and sign.has_focus() and game.snapshot.lands.works[1].can_build,
			"двор должен получить готовность от модели без потери фокуса"): return false
	_key(KEY_ENTER)
	if not await _page("home"): return false
	return _check(building.visible and building._data.works[0].built and building._index == 1
		and _count("build") == 1 and not building.room.action.disabled, "после завершения открывается вторая стройка")
