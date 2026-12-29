extends "res://verification/music_entry.gd"

# Тот же изолированный профиль, что у music_entry. Только headless и Dummy.
const PLOT := 2
var inn: Control
var home: Control
var person: String


func _visit() -> bool:
	if home._sheet.visible: _click(home._close)
	var point := _pixel(home._buttons.tavern)
	_remember_playbacks()
	_tap(point)
	if not await _page("home") or not _place("tavern"): return false
	if not _check(inn.visible and not game._lands.visible and not home.visible
			and not game.get_node("Outdoors").visible and inn._pending.is_empty()
			and inn._roster.choices.get_child(0).has_focus(), "войти в зал с фокусом на госте"): return false
	if not _second(point): return false
	return _check(landed.is_empty() and inn.visible and game.pending.is_empty(), "второй щелчок не должен попасть в зал")


func _yard() -> bool:
	if not await _page("home") or not _place("home"): return false
	return _check(not inn.visible and home._buttons.tavern.has_focus() and game.get_node("Outdoors").visible,
			"вернуть фокус к входу в таверну")


func _invitation() -> bool:
	game._send({"op":"settle"})
	if not await _visit(): return false
	var until := Time.get_ticks_msec() + 2500
	while sound._music._blend < 1 and Time.get_ticks_msec() < until:
		OS.delay_msec(2)
		await process_frame
	var track = sound._music._current
	if not _check(track.playing and track.theme == "tavern" and sound._music._blend == 1, "музыка таверны"): return false
	_click(inn._hall.inspect)
	if not _check(inn._hall.looking, "осмотреть зал"): return false
	_key(KEY_ESCAPE)
	if not _check(inn.visible and not inn._hall.looking and inn._hall.inspect.has_focus(), "Esc из осмотра"): return false
	await process_frame
	var revision: String = game.snapshot.revision
	person = inn._id
	_click(inn._roster.hire)
	await process_frame
	if not _check(is_instance_valid(inn._dialog) and inn._dialog.cancel.has_focus(), "фокус на отмене"): return false
	_key(KEY_ESCAPE)
	if not _check(inn.visible and inn._roster.hire.has_focus() and game.pending.is_empty()
			and game.snapshot.revision == revision and _place("tavern"), "Esc должен отменить только приглашение"): return false
	_click(inn._roster.hire)
	await process_frame
	var confirm := _pixel(inn._dialog.action)
	_tap(confirm)
	_tap(confirm, true)
	if not await _page("home"): return false
	if not _check(inn.visible and not inn._guest and inn._id == person and inn._roster.choices.get_child(0).has_focus()
			and game.snapshot.lands.candidates.size() == 1 and game.snapshot.lands.candidates[0].id == person
			and inn._roster._detail.text.contains("Можно взять в бой"), "один найм и переход к новому спутнику"): return false
	_remember_playbacks()
	_key(KEY_ESCAPE)
	return await _yard()


func _post(destination: String) -> bool:
	var lands = game._lands
	_remember_playbacks()
	if not home._sheet.visible: _click(home._menu)
	_click(home._ledger.bar.cells.wheat)
	if not await _page("home") or not _check(lands.visible and lands._index == PLOT, "выбор земли"): return false
	_click(lands._guard)
	await process_frame
	_click(lands._dialog._choices[0])
	_click(lands._dialog.action)
	return await _page(destination)


func _guard_duty() -> bool:
	if not await _post("saves"): return false
	var saves = game.get_node("Saves")
	if not _check(not game._lands.visible and not inn.visible and saves._back.has_focus()
			and saves._confirm.visible, "перед назначением предложить копию старого профиля"): return false
	_click(saves._confirm)
	if not await _page("home"): return false
	if not _check(game.snapshot.lands.plots[PLOT].guard == "" and game.snapshot.lands.candidates[0].id == person,
			"сохранить найм без повторного назначения"): return false
	if not await _post("home"): return false
	_click(game._lands._back)
	if not await _page("home") or not await _visit(): return false
	_click(inn._hall.table)
	if not _check(inn._id == person and inn._roster._status.text.contains(game.snapshot.lands.plots[PLOT].name)
			and inn._roster._detail.text.contains("отзовите"), "за столом должны быть видны караул и способ отзыва"): return false
	_remember_playbacks()
	_click(inn._back)
	if not await _yard(): return false
	if not home._sheet.visible: _click(home._menu)
	_click(home._ledger.bar.cells.wheat)
	if not await _page("home"): return false
	_click(game._lands._recall)
	await process_frame
	_click(game._lands._dialog.action)
	if not await _page("home"): return false
	_click(game._lands._back)
	return await _page("home")


func _away() -> bool:
	if home._sheet.visible: _click(home._close)
	_click(home._buttons.begin)
	if not await _page("map"): return false
	var route: Dictionary = game.get_node("Map")._routes[0]
	game._send({"op":"depart", "key":route.key, "slots":[game.snapshot.founder_id, person, "", "", ""], "background":true})
	if not await _page("home"): return false
	root.size = Vector2i(740, 720)
	for i in 3: await process_frame
	if not await _visit(): return false
	_click(inn._roster.members)
	if not _check(inn._id == person and inn._roster._status.text.contains(game.snapshot.runs[0].title)
			and inn._roster._detail.text.contains("после возвращения"), "показать занятого в походе спутника"): return false
	_click(inn._roster.guests)
	_click(inn._roster.hire)
	await process_frame
	# Удерживаем обработку настоящего ответа Rust до постановки приглашения в очередь.
	game.set_process(false)
	while game.pending.is_empty(): await process_frame
	if not _check(game.pending == "settle" and is_instance_valid(inn._dialog), "расчёт при открытом приглашении"): return false
	_click(inn._dialog.action)
	if not _check(game._after_settle.get("order", {}).get("action") == "join", "найм в очереди"): return false
	game.set_process(true)
	if not await _page("home"): return false
	if not _check(game._after_settle.is_empty() and inn._roster.message.visible and inn._guest
			and inn._roster.choices.get_child(0).has_focus() and game.snapshot.lands.candidates.size() == 1,
			"при смене ревизии запросить новый выбор без найма"): return false
	_click(inn._roster.members)
	while not game.snapshot.runs.is_empty(): await process_frame
	if not _check(inn._id == person and inn._roster._detail.text.contains("Можно взять в бой")
			and inn._roster.choices.get_child(0).has_focus(), "обновить занятие после похода без потери фокуса"): return false
	_remember_playbacks()
	_click(inn._back)
	return await _yard()


func _run() -> void:
	var dir := OS.get_environment("HOME")
	if not _check(AudioServer.get_driver_name() == "Dummy" and dir.begins_with("/private/tmp/gl-")
			and OS.get_environment("CFFIXED_USER_HOME") == dir and OS.get_user_data_dir().begins_with(dir + "/"),
			"нужны Dummy и изолированный HOME"): return
	deadline += 20000
	if not await _start(): return
	root.size = Vector2i(1280, 720)
	home = game.get_node("Home")
	inn = game._tavern
	sound = game.get_node("Ambience")
	sound._silent_scene = false
	sound.set_muted(false)
	process_frame.connect(_remember_playbacks)
	if not _menu(home) or not await _invitation() or not await _guard_duty() or not await _away(): return
	process_frame.disconnect(_remember_playbacks)
	_remember_playbacks()
	sound.set_place("silent")
	game.queue_free()
	var until := Time.get_ticks_msec() + 2000
	while (is_instance_valid(game) or not _released()) and Time.get_ticks_msec() < until:
		OS.delay_msec(2)
		await process_frame
	if not _check(not is_instance_valid(game) and not _playbacks.is_empty() and _released(),
			"освободить сцену и звуковые потоки"): return
	print("GL_TAVERN_ENTRY_OK")
	quit()
