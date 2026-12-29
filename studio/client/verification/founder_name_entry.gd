extends "res://verification/desktop_entry.gd"

var yard: Control
var companion: Dictionary
var portrait: Texture2D
var expired: Dictionary
var owners := {}


func _open() -> bool:
	var details = yard._briefing
	if not details.visible:
		_key(KEY_F2)
		await process_frame
	if not _check(details.visible and details.rename_founder.visible, "Вход из карточки героя"): return false
	var frame: Rect2 = root.get_final_transform() * details.rename_founder.get_global_rect()
	if not _check(frame.size.y >= 40 and Rect2(Vector2.ZERO, Vector2(root.size)).encloses(frame)
			and not details.rename_founder.get_global_rect().intersects(details._rank.get_global_rect()),
			"Вход виден и не перекрывает роль"): return false
	_click(details.rename_founder)
	if not await _page("home"): return false
	for i in 4: await process_frame
	var form = game._rename
	return _check(form != null and form.field.has_focus() and form.field.text == game.snapshot.founder
			and form._owner.text.contains("№" + game.snapshot.founder_id)
			and form._owner.text.contains(game.snapshot.founder) and form.action.disabled, "Имя и номер основателя")


func _type(value: String) -> void:
	game._rename.field.text = value
	game._rename.field.text_changed.emit(value)


func _cancel() -> bool:
	var before: Dictionary = game.snapshot
	if not await _open(): return false
	expired = game._rename._ticket.duplicate()
	_type("Отмена")
	for code in [KEY_F2, KEY_F3, KEY_DOWN, KEY_UP]:
		_key(code)
	if not _check(game._rename.field.has_focus() and yard._briefing.visible, "Под формой нет переходов"): return false
	_key(KEY_ESCAPE)
	if not await _page("home"): return false
	return _check(game._rename == null and yard._briefing.rename_founder.has_focus()
			and game.snapshot.founder == before.founder and game.snapshot.revision == before.revision,
			"Отмена без смены имени и с возвратом фокуса")


func _hire() -> bool:
	_click(yard._buttons.tavern)
	if not await _page("home"): return false
	var inn = game._tavern
	companion = inn._home.lands.recruits.front()
	portrait = inn._roster._portrait.texture
	_click(inn._roster.hire)
	await process_frame
	_click(inn._dialog.action)
	if not await _page("home"): return false
	_key(KEY_ESCAPE)
	if not await _page("home"): return false
	yard.heroes.item_selected.emit(1)
	if not await _page("home"): return false
	return _check(game.snapshot.hero_id == companion.id and yard.heroes._portrait.texture == portrait,
			"Выбор приглашённого спутника")


func _equipment() -> Dictionary:
	game._send({"op":"bag"})
	if not await _page("bag"): return {}
	var ids := {}
	for row in game.get_node("Bag")._rows.values():
		if row.owner_id != "": ids[row.id] = row.owner_id
	_key(KEY_ESCAPE)
	if not await _page("home"): return {}
	return ids


func _stale() -> bool:
	if not await _open(): return false
	var form = game._rename
	var revision: String = game.snapshot.revision
	_type("  " + companion.name + "\u3000")
	# Ранее отменённый ключ действительно выдан этой же игрой.
	form._ticket = expired
	_key(KEY_ENTER)
	while not game.pending.is_empty(): await process_frame
	if not _check(not game.last_error.is_empty() and form._warning.visible and form.field.has_focus()
			and game.snapshot.revision == revision and form.field.normalized() == companion.name,
			"Отказ без потери черновика и записи"): return false
	_click(form.action)
	if not _check(game.pending == "founder_name", "Повторная проверка только читает"): return false
	while not game.pending.is_empty(): await process_frame
	return _check(game.last_error.is_empty() and game._rename == form and form.field.has_focus()
			and not form.action.disabled and form.field.normalized() == companion.name and form._ticket != expired
			and game.snapshot.revision == revision, "Новый ключ требует отдельного подтверждения")


func _save() -> bool:
	var before: Dictionary = game.snapshot
	_key(KEY_ENTER)
	_key(KEY_ENTER)
	if not await _page("home"): return false
	var data: Dictionary = game.snapshot
	if not _check(game._rename == null and yard._briefing.rename_founder.has_focus()
			and data.campaign_id == before.campaign_id and data.founder_id == before.founder_id
			and data.founder == companion.name and int(data.revision) == int(before.revision) + 1
			and data.hero_id == companion.id and yard.heroes._portrait.texture == portrait
			and data.yard.heroes == before.yard.heroes and data.level == before.level,
			"Одна запись основателя при выбранном спутнике"): return false
	for i in 2:
		var id: String = yard.heroes.get_item_metadata(i)
		if not _check(yard.heroes.get_item_text(i).begins_with("№%s · %s" % [id, companion.name]),
				"Номер тёзки в списке"): return false
	if not _check(yard._briefing.rename_founder.tooltip_text.contains(companion.name)
			and yard._briefing.heading.text.begins_with("№" + companion.id)
			and yard.heroes.text.begins_with("№" + companion.id), "Номер тёзки в карточке и во дворе"): return false
	_key(KEY_ESCAPE)
	return _check(yard._about.has_focus() and await _equipment() == owners, "Возврат во двор без смены владельцев")


func _reopen() -> bool:
	var folder: String = game.studio_root
	game.queue_free()
	await process_frame
	game = load("res://studio/main.tscn").instantiate()
	game.studio_root = folder
	game.muted = true
	root.add_child(game)
	if not await _page("home"): return false
	yard = game.get_node("Home")
	if not _check(game.snapshot.founder == companion.name and game.snapshot.heroes.size() == 2,
			"Имя после повторного входа"): return false
	_click(yard._buttons.tavern)
	if not await _page("home"): return false
	var roster = game._tavern._roster
	_click(roster.members)
	await process_frame
	if not _check(roster._name.text == "№%s · %s" % [companion.id, companion.name]
			and roster._bio.text == companion.bio and roster._portrait.texture == portrait, "Тёзка в таверне после входа"): return false
	_key(KEY_ESCAPE)
	return await _page("home")


func _settlement() -> bool:
	game._send({"op":"map"})
	if not await _page("map"): return false
	var route: Dictionary = game.get_node("Map")._routes.front()
	game._send({"op":"depart", "key":route.key, "slots":[game.snapshot.founder_id, "", "", "", ""],
		"background":true, "repeat":false, "away":false, "revision":game.snapshot.revision})
	if not await _page("home") or not await _open(): return false
	var form = game._rename
	_type("Черновик")
	# Остановлена только выдача ответа. Подтверждение попадает в очередь до run_ack.
	game.set_process(false)
	while game.pending.is_empty(): await process_frame
	if not _check(game.pending == "settle", "Итог зала от игры"): return false
	_key(KEY_ENTER)
	if not _check(game._after_settle.get("op") == "rename_founder", "Имя ожидает расчёта"): return false
	game.set_process(true)
	if not await _page("home"): return false
	if not _check(game._rename == form and form.field.text == "Черновик" and form._warning.text.contains("Зал")
			and game._after_settle.is_empty() and game.snapshot.founder == companion.name
			and form._ticket.is_empty(), "Старое подтверждение нельзя отправлять после зала"): return false
	_key(KEY_ENTER)
	if not _check(game.pending == "founder_name", "Сначала новый ключ"): return false
	if not await _page("home"): return false
	if not _check(form.field.text == "Черновик" and not form.action.disabled, "Снова доступно сохранение"): return false
	_click(form.cancel)
	return await _page("home") and _check(game.snapshot.founder == companion.name, "Отмена после зала")


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(home.begins_with("/private/tmp/gl-") and OS.get_environment("CFFIXED_USER_HOME") == home
			and AudioServer.get_driver_name() == "Dummy" and OS.get_user_data_dir().begins_with(home + "/")
			and OS.get_cmdline_user_args() == PackedStringArray([home.path_join("gl-studio-founder")]),
			"Нужны Dummy и изолированный HOME"): return
	if not await _start(): return
	yard = game.get_node("Home")
	if not await _hire(): return
	owners = await _equipment()
	if not _check(owners.values().has(companion.id) and owners.values().has(game.snapshot.founder_id),
			"Вещи обоих героев"): return
	root.size = Vector2i(740, 720)
	root.content_scale_factor = 1.25
	root.size_changed.emit()
	for i in 5: await process_frame
	if not await _cancel() or not await _stale() or not await _save(): return
	if not await _reopen() or not await _settlement(): return
	print("GL_FOUNDER_NAME_ENTRY_OK")
	quit()
