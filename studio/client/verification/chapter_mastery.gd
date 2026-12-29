extends "res://verification/chapters.gd"

# Два запуска с --headless --audio-driver Dummy и отдельным HOME под /private/tmp/gl-…
# После -- передать /private/tmp/gl-…/gl-studio-… с единственной меткой .gl-test и play.
# Затем запустить отдельный процесс с той же папкой и reopen. Используются только копии проверки.
const MOVES := ["basic", "power_strike", "sweep", "brace_hit", "cover", "sunder", "mend"]
var _folder: String
var _home
var _progress


func _start(moved := false) -> bool:
	var args := OS.get_cmdline_user_args()
	var home := OS.get_environment("HOME")
	if not _check(DisplayServer.get_name() == "headless" and AudioServer.get_driver_name() == "Dummy"
			and home.begins_with("/private/tmp/gl-") and OS.get_user_data_dir().begins_with(home + "/")
			and args.size() == 2 and args[1] in ["play", "reopen"], "режим изолированной проверки"): return false
	_folder = args[0].simplify_path()
	if not _check(_folder.begins_with("/private/tmp/gl-") and _folder.get_file().begins_with("gl-studio-"),
			"путь проверки"): return false
	var current := _folder
	while current != "/private/tmp":
		var parent := DirAccess.open(current.get_base_dir())
		if not _check(parent != null and not parent.is_link(current), "путь без ссылок"): return false
		current = current.get_base_dir()
	var dir := DirAccess.open(_folder)
	if not _check(dir != null and dir.file_exists(".gl-test"), "метка папки проверки"): return false
	dir.include_hidden = true
	for file in dir.get_files() + dir.get_directories():
		if not _check(not dir.is_link(file), "профиль без ссылок"): return false
	if args[1] == "play" and not _check(dir.get_directories().is_empty()
			and dir.get_files() == PackedStringArray([".gl-test"]), "только новый профиль"): return false
	if args[1] == "reopen" and not _check(dir.dir_exists("r02-studio-v4") and not dir.dir_exists("transferred")
			and dir.file_exists("before.glstudio") and dir.file_exists("after.glstudio"), "результат play"): return false
	root.size = WINDOWS[1]
	game = load("res://studio/main.tscn").instantiate()
	game.studio_root = _folder.path_join("transferred/r02-studio-v4" if moved else "r02-studio-v4")
	game.muted = true
	root.add_child(game)
	if not await _page("home"): return false
	_home = game.get_node("Home")
	_progress = game.get_node("Progress")
	screen = game.get_node("Chapters")
	return true


func _gate() -> bool:
	return _click(_home._entrances.gate) and await _page("chapters") and _enter_stage()


func _hero(id: String) -> bool:
	var picker = _home.heroes
	if picker.current.id != id:
		for i in picker.item_count:
			if picker.get_item_metadata(i) == id:
				picker.item_selected.emit(i)
				if not await _page("home"): return false
				break
	return _check(picker.current.id == id and game.snapshot.hero_id == id, "личный выбор героя " + id)


func _read(id: String) -> Dictionary:
	if not await _hero(id) or not _click(_home._buttons.progress) or not await _page("progress"): return {}
	var data: Dictionary = _progress._view
	if not _check(data.hero_id == id and data.skills.mastery.has_all(MOVES), "владение выбранного героя"): return {}
	var result := {}
	for move in MOVES:
		if not _check(str(data.skills.mastery[move]).is_valid_int(), "число зачётов " + move): return {}
		result[move] = int(data.skills.mastery[move])
	_key(KEY_ESCAPE)
	if not await _page("home"): return {}
	return result


# Одно применение может задеть несколько целей. Берём номера действий из записи боя.
func _gain(replay: Dictionary, id: String) -> Dictionary:
	var actors: Array = replay.heroes.filter(func(h): return h.hero_id == id)
	if not _check(actors.size() == 1, "единственный участник " + id): return {}
	var hits := {}
	var targets := {}
	for move in MOVES:
		hits[move] = {}
	for e in replay.events:
		if e.kind not in ["contact", "heal"] or e.actor_id != actors[0].actor_id: continue
		if (e.kind == "contact" and (e.damage > 0 or e.shield_loss > 0)) or (e.kind == "heal" and e.restored > 0):
			if not _check(e.attack in MOVES, "известное действие"): return {}
			hits[e.attack][e.action_id] = true
			if e.attack == "sweep": targets[e.victim_id] = true
	if replay.stage == 124 and id == "1" and not _check(targets.size() >= 2 and hits.sweep.size() == 1,
			"один размах должен задеть несколько целей"): return {}
	var result := {}
	for move in MOVES:
		result[move] = mini(3, hits[move].size())
	return result


func _sum(before: Dictionary, gain: Dictionary) -> Dictionary:
	var result := before.duplicate()
	for move in MOVES:
		result[move] += gain[move]
	return result


func _first() -> bool:
	game._send({"op":"saves"})
	if not await _page("saves"): return false
	game._send({"op":"create", "guild":"Гильдия", "founder":"Основатель"})
	if not await _page("home"): return false
	var before := await _read("1")
	if before.is_empty() or not await _gate(): return false
	if screen.view.copy:
		if not _press("Action") or not await _page("saves"): return false
		if not _click(game.get_node("Saves")._confirm) or not await _page("chapters"): return false
		if screen.world.visible and not _enter_stage(): return false
	if not _press("Single") or not await _page("chapters"): return false
	var battle: Dictionary = screen.receipt.last
	if not _check(screen.receipt.wins == 1 and battle.stage == 1 and battle.status == "win", "первая победа"): return false
	var gain := _gain(battle, "1")
	if not _check(gain.get("basic", 0) > 0 and gain.get("power_strike", 0) > 0, "два полезных приёма"): return false
	if not _press("Done") or not await _yard_from_stage(): return false
	var after := await _read("1")
	if not _check(after == _sum(before, gain), "первая победа, ожидалось %s, получено %s" % [_sum(before, gain), after]): return false
	return true


func _defeat() -> bool:
	if not await _gate() or not _press("Target") or not _press("Action") or not await _page("chapters"): return false
	if not _check(screen.view.goal == 10 and screen.receipt.wins == 8, "путь к первому рубежу"): return false
	if not await _yard_from_stage(): return false
	var before := await _read("1")
	if before.is_empty() or not await _gate(): return false
	var revision: String = game.snapshot.revision
	if not _press("Action") or not await _page("chapters"): return false
	if not _check(screen.receipt.wins == 0 and screen.receipt.last.status == "timeout"
			and _gain(screen.receipt.last, "1").get("basic", 0) > 0, "поражение с полезным действием"): return false
	if not _press("Done") or not await _yard_from_stage(): return false
	return _check(await _read("1") == before and game.snapshot.revision == revision,
			"поражение не должно приносить владение")


func _school(id: String, move: String, buy := false) -> bool:
	if not await _hero(id) or not _click(_home._buttons.progress) or not await _page("progress"): return false
	var panel = _progress._schools
	var book = _progress._skills
	var values: Dictionary = _progress._view.skills.mastery.duplicate()
	if not _click(_progress._lesson._schools): return false
	await process_frame
	if not _check(panel.is_visible_in_tree() and not panel._groups.is_empty(), "первая школа"): return false
	if not _click(panel._circle.enter): return false
	await process_frame
	var index: int = panel._groups[0].ids.find(move)
	if not _check(index >= 0, "строка первой школы " + move): return false
	if not _click(panel._rows[index]): return false
	await process_frame
	if not _check(panel.selected == move and panel._detail.is_visible_in_tree(), "карточка школы"): return false
	if move != "training":
		var line := "Владение · %s  %s" % [panel._actions[move].title, values[move]]
		if not _check(line in panel._detail.get_parsed_text().split("\n"), "личный счётчик в школе " + id): return false
		if not buy and not _check(panel._detail.get_content_height() <= panel._detail.size.y,
				"счётчик выбранного приёма за краем карточки школы"): return false
	if not _click(panel._open): return false
	await process_frame
	if not _check(book.is_visible_in_tree() and book.selected == move and book._hero_id == id,
			"книга того же героя и приёма"): return false
	var label: String = book._mastery.text
	if not _check(book._mastery.is_visible_in_tree() and book._mastery.get_line_count() > 0
			and book._mastery.get_line_count() == book._mastery.get_visible_line_count()
			and label.get_slice("\n", 0).ends_with(
			"Обычный удар %s    Мощный %s" % [values.basic, values.power_strike]), "счётчики ударов в книге"): return false
	if buy:
		if not _click(book._preview) or not await _page("progress"): return false
		if not _click(book._commit) or not await _page("progress"): return false
		if not _check(book._actions[move].selected and _progress._view.skills.mastery == values,
				"обучение не начисляет владение"): return false
	elif move == "sweep":
		if not _check(book._drill_link.is_visible_in_tree() and book._drill_link.text.ends_with("владение " + values.sweep),
				"счётчик размаха в книге"): return false
	elif not _check(label.contains("%s  %s / 12" % [panel._actions[move].title, values[move]]),
			"счётчик второго героя в книге"): return false
	_key(KEY_ESCAPE)
	await process_frame
	if not _check(panel.visible and panel.selected == move, "возврат к выбранной строке школы"): return false
	_key(KEY_ESCAPE)
	await process_frame
	if not _check(panel._circle.is_visible_in_tree(), "возврат к кругу"): return false
	_key(KEY_ESCAPE)
	await process_frame
	_key(KEY_ESCAPE)
	return await _page("home")


func _prepare_party() -> bool:
	# Только для оплаты обучения добываем металл в обычной вылазке.
	if not _click(_home._buttons.begin) or not await _page("map"): return false
	if not _click(game.get_node("Map")._depart) or not await _page("fight"): return false
	_key(KEY_4)
	for frame in 1200:
		if game.page != "fight" or not game.last_error.is_empty(): break
		await process_frame
		OS.delay_msec(2)
	if not await _page("receipt"): return false
	_key(KEY_ESCAPE)
	if not await _page("home") or not await _school("1", "training", true) or not await _school("1", "sweep", true): return false
	if not await _gate(): return false
	for n in range(10, 121, 10):
		if n > 10:
			if not _press("Action") or not await _page("chapters"): return false
		if not _check(screen.view.goal == n, "подход к рубежу %d" % n): return false
		if not await _train(0, n/10) or not await _train(1, n/10) or not await _fight(): return false
		if not _check(screen.view.cleared == n, "победа на рубеже %d" % n): return false
		if n % 40 == 0:
			if not await _advance(): return false
	if not _press("Party") or not _press("Pick2") or not await _page("chapters"): return false
	if not _press("Front2") or not await _page("chapters") or not _press("Close"): return false
	if not await _yard_from_stage(): return false
	return await _school("2", "brace_hit", true)


func _values() -> Dictionary:
	var result := {}
	for id in ["1", "2"]:
		result[id] = await _read(id)
		if result[id].is_empty(): return {}
	return result


func _party() -> bool:
	var expected := await _values()
	if expected.is_empty() or not await _gate(): return false
	for n in range(121, 125):
		if not _press("Single") or not await _page("chapters"): return false
		var replay: Dictionary = screen.receipt.last
		if not _check(screen.receipt.wins == 1 and replay.stage == n and replay.heroes.size() == 2,
				"победа пары %d" % n): return false
		for id in expected:
			var gain := _gain(replay, id)
			if gain.is_empty(): return false
			if n == 124 and not _check(gain.sweep == int(id == "1") and gain.brace_hit == int(id == "2"),
					"каждый участник применил свой приём"): return false
			expected[id] = _sum(expected[id], gain)
		if not _press("Done"): return false
	var revision: String = game.snapshot.revision
	for i in 2:
		if not _press("Replay") or not _check(screen._watching and game.pending.is_empty(), "воспроизведение"): return false
		if not _press("Done"): return false
	if not await _yard_from_stage(): return false
	if not _check(await _values() == expected and game.snapshot.revision == revision,
			"личные действия четырёх побед и два просмотра"): return false
	if not await _school("1", "sweep") or not await _school("2", "brace_hit"): return false
	if not await _gate() or not _chapter_first(1) or not _press("Action") or not _press("Go"): return false
	if not await _page("chapters"): return false
	var solo: Dictionary = screen.receipt.last
	if not _check(screen.receipt.wins == 1 and solo.heroes.size() == 1 and screen.view.line.size() == 2,
			"возврат в одиночную главу с резервом"): return false
	var solo_gain := _gain(solo, "1")
	if not _check(not solo_gain.is_empty() and solo_gain.values().max() > 0, "одиночный зачёт"): return false
	expected["1"] = _sum(expected["1"], solo_gain)
	if not await _yard_from_stage(): return false
	return _check(await _values() == expected, "свободный спутник не должен получить зачёт")


func _trial() -> bool:
	var expected := await _values()
	var revision: String = game.snapshot.revision
	if expected.is_empty() or not _click(_home._buttons.trial) or not await _page("trial"): return false
	var trial = game.get_node("Trial")
	if not _click(trial._tabs[1]) or not _check(trial._length > 1, "групповой пробный бой"): return false
	for i in trial._length: _key(KEY_RIGHT)
	if not _check(trial._index == trial._length - 1 and trial._play.disabled, "последний удар пробы"): return false
	_key(KEY_ESCAPE)
	if not await _page("home"): return false
	return _check(await _values() == expected and game.snapshot.revision == revision,
			"пробный бой не меняет владение и запись")


func _copy(name: String, saving: bool) -> bool:
	game._send({"op":"saves"})
	if not await _page("saves"): return false
	var menu = game.get_node("Saves")
	var file: FileDialog = menu._file
	var target := _folder.path_join(name)
	if not _check(not file.use_native_dialog and not file.visible and FileAccess.file_exists(target) != saving,
			"изолированный путь переноса"): return false
	if not _click(menu._export if saving else menu._import): return false
	await process_frame
	if not _check(file.visible, "выбор файла"): return false
	file.file_selected.emit(target)
	file.hide()
	if not await _page("saves"): return false
	if saving:
		if not _check(FileAccess.file_exists(target), "файл записан"): return false
		_key(KEY_ESCAPE)
	elif not _click(menu._confirm): return false
	return await _page("home")


func _stage() -> bool:
	if not await _gate() or not _press("Target"): return false
	if screen.world.visible and not _enter_stage(): return false
	if not _click(screen.field.layer.get_child(3)): return false
	return _check(screen.selected == 124 and screen.view.cleared == 124, "выбор пройденного боя пары")


func _series() -> bool:
	var before := await _values()
	if before.is_empty() or not await _copy("before.glstudio", true) or not await _stage(): return false
	if not _press("Single") or not await _page("chapters"): return false
	var batch: Dictionary = screen.receipt.duplicate(true)
	if not _check(batch.wins == 5 and batch.last.stage == 124 and not batch.first, "серия из пяти побед"): return false
	if not await _yard_from_stage(): return false
	var after := await _values()
	if after.is_empty() or not await _copy("after.glstudio", true): return false
	if not _check(after["1"].sweep - before["1"].sweep == 5 and after["2"].brace_hit - before["2"].brace_hit == 5,
			"пять личных зачётов каждого приёма, без общего ограничения на серию"): return false
	if not await _copy("before.glstudio", false) or not _check(await _values() == before,
			"точка перед серией после переноса"): return false
	if not await _stage(): return false
	var ticks := 0
	for i in 5:
		if not _press("Action") or not await _page("chapters"): return false
		var fight: Dictionary = screen.receipt
		if not _check(fight.wins == 1 and fight.last.stage == 124 and not fight.first, "одиночный повтор"): return false
		ticks += int(fight.ticks)
		for id in before:
			var gain := _gain(fight.last, id)
			if gain.is_empty(): return false
			before[id] = _sum(before[id], gain)
	if not await _yard_from_stage(): return false
	return _check(before == after and ticks == batch.ticks and await _values() == after,
			"серия должна дать ровно сумму действий пяти отдельных боёв")


func _reopen() -> bool:
	var expected := await _values()
	if not _check(not expected.is_empty() and expected["1"].sweep > 0 and expected["2"].brace_hit > 0,
			"оба личных счётчика после перезапуска"): return false
	if not await _copy("reopened.glstudio", true): return false
	var batch: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_folder.path_join("after.glstudio"))).body
	var singles: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_folder.path_join("reopened.glstudio"))).body
	if not _check(batch.skills == singles.skills and batch.chapter_battles == singles.chapter_battles,
			"книга и число боёв каждого героя после повторного открытия"): return false
	game.queue_free()
	await process_frame
	await process_frame
	if not await _start(true) or not await _copy("after.glstudio", false): return false
	if not _check(await _values() == expected, "перенос серии в новый каталог после перезапуска"): return false
	# В узкой панели проверяем уже трёхзначные счётчики ударов.
	root.size = WINDOWS[0]
	root.content_scale_factor = 1.25
	for frame in 5: await process_frame
	return await _school("1", "sweep") and await _school("2", "brace_hit")


func _run() -> void:
	if not await _start(): return
	var step := OS.get_cmdline_user_args()[1]
	if step == "play":
		if not await _first() or not await _defeat() or not await _prepare_party() or not await _party(): return
		if not await _trial() or not await _series(): return
	elif not await _reopen(): return
	game.queue_free()
	await process_frame
	await process_frame
	if not _check(true, "завершение"): return
	print("GL_CHAPTER_MASTERY_" + step.to_upper() + "_OK")
	quit()
