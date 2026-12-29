extends "res://verification/lands_entry.gd"

# Первое назначение на старой версии. Отмена не должна менять выбор двора.
var home: Control
var person: String
var portrait: Texture2D


func _pick_companion() -> bool:
	_click(home._buttons.tavern)
	if not await _page("home"): return false
	var inn = game._tavern
	person = inn._id
	portrait = inn._roster._portrait.texture
	_click(inn._roster.hire)
	await process_frame
	_click(inn._dialog.action)
	if not await _page("home"): return false
	_key(KEY_ESCAPE)
	if not await _page("home") or not _check(home._buttons.tavern.has_focus(), "выход из таверны"): return false
	_click(home.heroes)
	for code in [KEY_DOWN, KEY_DOWN, KEY_ENTER]:
		await process_frame
		_key(code)
	if not await _page("home"): return false
	return _check(person != game.snapshot.founder_id and game.snapshot.hero_id == person
			and home.heroes._portrait.texture == portrait, "выбрать нанятого спутника")


func _preview(keyboard: bool) -> bool:
	if keyboard:
		bar.lands.grab_focus()
		_key(KEY_ENTER)
		if not await _page("home") or not _check(screen.visible, "вход с клавиатуры"): return false
	elif not await _enter(bar.lands, -1):
		return false
	_click(screen._map.marks[PLOT])
	await process_frame
	if not await _choose("saves"): return false
	var saves = game.get_node("Saves")
	return _check(not screen.visible and saves._confirm.visible and saves._back.has_focus(), "предложение копии")


func _decline(keyboard: bool) -> bool:
	root.size = Vector2i(740 if keyboard else 1280, 720)
	root.content_scale_factor = 1.25 if keyboard else 1.0
	for i in 3: await process_frame
	for i in 10: _click(home._zoom_up)
	if not await _wait_for_camera(): return false
	_key(KEY_W)
	_key(KEY_A)
	var before: Transform2D = home._panorama.view
	var campaign: String = game.snapshot.campaign_id
	var revision: String = game.snapshot.revision
	if not await _preview(keyboard): return false
	var saves = game.get_node("Saves")
	for target in ["saves", "home"]:
		if keyboard: _key(KEY_ESCAPE)
		else: _click(saves._back)
		if not await _page(target): return false
	if not _check(game.snapshot.campaign_id == campaign and game.snapshot.revision == revision
			and game.snapshot.lands.plots[PLOT].guard == "", "отмена не меняет кампанию и караул"): return false
	if not _check(game.snapshot.hero_id == person and home.heroes.current.id == person
			and home.heroes._portrait.texture == portrait, "вернуть выбранного героя и портрет"): return false
	if not _check(bar.lands.has_focus() and game.get_node("Outdoors").transform == before,
			"вернуть фокус на Земли и прежнюю камеру"): return false
	_key(KEY_ENTER)
	if not await _page("home") or not _check(screen.visible and game.snapshot.hero_id == person,
			"повторный вход должен получить того же героя от игры"): return false
	_key(KEY_ESCAPE)
	return await _returned()


func _run() -> void:
	var dir := OS.get_environment("HOME")
	if not _check(AudioServer.get_driver_name() == "Dummy" and dir.begins_with("/private/tmp/gl-")
			and OS.get_environment("CFFIXED_USER_HOME") == dir and OS.get_user_data_dir().begins_with(dir + "/"),
			"нужны Dummy и изолированный HOME"): return
	if not await _start(): return
	root.size = Vector2i(1280, 720)
	home = game.get_node("Home")
	screen = game._lands
	bar = home._ledger.bar
	if not await _pick_companion() or not await _decline(true) or not await _decline(false): return
	if not await _preview(false): return
	_click(game.get_node("Saves")._confirm)
	if not await _page("home"): return
	if not _check(game.snapshot.hero_id == game.snapshot.founder_id and game.snapshot.lands.plots[PLOT].guard == ""
			and home._buttons.begin.has_focus(), "новая копия открывается без повтора назначения и прежнего выбора"): return
	if not await _assign(): return
	if not _check(game.snapshot.lands.plots[PLOT].guard == person, "назначение только после повтора"): return
	print("GL_LANDS_CANCEL_OK")
	quit()
