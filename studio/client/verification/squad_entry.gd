extends SceneTree

# Один процесс, одна новая кампания. Только ключи и команды обычных экранов.
# Мост, расчёт времени, выдачу и сохранение вызывает сама основная сцена.
var _game
var _map
var _fight
var _deadline: int
var _solo: String
var _pair: String
var _paused: Array
var _owner: String
var _team: Array = []
var _initial_xp: Dictionary = {}
var _items: Array = []


func _initialize() -> void:
	_deadline = Time.get_ticks_msec() + 40000
	_run.call_deferred()


func _check(ok: bool, clue: String) -> bool:
	if not ok:
		push_error(clue)
		quit(1)
	return ok


func _isolated(folder: String) -> bool:
	var home := OS.get_environment("HOME")
	if not home.begins_with("/private/tmp/gl-20261228-080050/squad_entry-") or home.get_file() != "sandbox" \
			or home != home.simplify_path() or home != OS.get_environment("CFFIXED_USER_HOME") \
			or folder != home.path_join("gl-studio-squad_entry"):
		return false
	var sandbox := DirAccess.open(home)
	if sandbox == null or sandbox.is_link(folder):
		return false
	var directory := DirAccess.open(folder)
	if directory == null or directory.is_link(folder.path_join(".gl-test")):
		return false
	directory.include_hidden = true
	return directory.get_files() == PackedStringArray([".gl-test"]) and directory.get_directories().is_empty()


func _wait(page: String) -> bool:
	while Time.get_ticks_msec() < _deadline:
		await process_frame
		if _game.page == "blocked" or not _game.last_error.is_empty():
			break
		if not _game.pending.is_empty():
			OS.delay_msec(2)
		elif _game.page == page:
			return true
	return _check(false, "Не подтверждён экран " + page)


func _go(page: String) -> bool:
	_game._navigate(page)
	return await _wait(page)


func _speed(rate: int) -> bool:
	_fight._hud.speed_requested.emit(rate)
	if not _check(_game.pending == "set_run_tempo", "Нет записи личного темпа"):
		return false
	if not await _wait("fight"):
		return false
	return _check(_fight._speed == rate, "Не принят личный темп")


func _prepare() -> bool:
	if not _check(_game.snapshot.wins == "0" and _game.snapshot.runs.is_empty(), "Нужна новая кампания"):
		return false
	if not await _go("map"):
		return false
	_map._depart.pressed.emit()
	if not await _wait("fight") or not await _speed(4) or not await _wait("receipt"):
		return false
	if not _check(_game.snapshot.wins == "1", "Нет первой победы"):
		return false
	_game.get_node("Receipt")._gear.pressed.emit()
	if not await _wait("gear"):
		return false
	_game.get_node("Gear")._equip.pressed.emit()
	if not await _wait("gear") or not _check(_game.snapshot.attack == "8", "Не надета первая награда"):
		return false
	if not await _go("home") or not await _go("progress"):
		return false
	var progress = _game.get_node("Progress")
	for action in progress._view.skills.actions:
		if action.id == "training" and not action.key.is_empty():
			_game._send({"op":"skill_preview", "key":action.key})
			break
	if not _check(_game.pending == "skill_preview", "Нет доступного исследования") or not await _wait("progress"):
		return false
	_game._send({"op":"confirm", "key":progress._view.skill_offer.key})
	if not await _wait("progress") or not _check(_game.snapshot.yard.training and _game.snapshot.gold == "0",
			"Исследование не подтверждено"):
		return false
	if not await _go("home") or not await _go("map"):
		return false
	_owner = _map._company.heroes[0].id
	for i in 2:
		if not _check(not _map._company.recruits.is_empty(), "Нет приглашения"):
			return false
		var person: Dictionary = _map._company.recruits[0]
		_team.append(person.id)
		_map.party_requested.emit({"op":"company", "key":person.key})
		if not await _wait("map") or not _check(_map._company.heroes.size() == i + 2, "Не принят герой"):
			return false
	for hero in _map._company.heroes:
		_initial_xp[hero.id] = int(hero.experience)
	if not await _go("home") or not await _go("bag"):
		return false
	_items = _game.get_node("Bag")._rows.keys()
	return await _go("home")


func _depart(slots: Array) -> bool:
	if not await _go("map"):
		return false
	for route in _map._routes:
		if int(route.id) == 6 and int(route.difficulty) == 0 and not route.key.is_empty():
			_map.party_requested.emit({"op":"depart", "key":route.key, "slots":slots})
			if not await _wait("fight"):
				return false
			var run: Dictionary = _fight._view.run
			return _check(run.slots == slots and int(run.route_id) == 6 and int(run.difficulty) == 0
					and not run.get("repeat", false) and not run.get("away", false), "Неверное назначение")
	return _check(false, "Нет доступного пути для свободного состава")


func _point() -> Array:
	return [_fight._run_id, int(_fight._room), int(_fight._view.tick), int(_fight._view.hero_hp), int(_fight._speed)]


func _watch(id: String) -> bool:
	_game._observe(id)
	if not await _wait("fight"):
		return false
	return _check(_fight._run_id == id, "Камера не сменила отряд")


func _parallel() -> bool:
	if not await _depart([_owner, "", "", "", ""]) or not await _speed(0):
		return false
	_solo = _fight._run_id
	_paused = _point()
	_fight._leave()
	if not await _wait("home") or not await _depart([_team[0], _team[1], "", "", ""]):
		return false
	_pair = _fight._run_id
	if not _check(_pair != _solo and _game.snapshot.runs.size() == 2, "Не созданы два отдельных похода"):
		return false
	if not await _speed(4):
		return false
	var before := int(_fight._view.tick)
	if not await _watch(_solo) or not _check(_point() == _paused, "Пауза изменилась при смене камеры"):
		return false
	for i in 3:
		await physics_frame
	if not _check(_point() == _paused, "Камера продвинула остановленного героя") or not await _watch(_pair):
		return false
	if not _check(_fight._speed == 4 and int(_fight._view.tick) >= before + 12, "Фоновый отряд не продолжил бой"):
		return false
	return await _wait("receipt")


func _result(id: String, members: Array, count: int) -> bool:
	var receipt: Dictionary = _game.get_node("Receipt")._attempt
	var state: Dictionary = _game.snapshot
	if not _check(receipt.run_id == id and receipt.members.size() == members.size()
			and int(state.gold) == count * 6 and int(state.wins) == count + 1
			and state.runs.size() == 2 - count, "Изменились общая выдача или число походов"):
		return false
	if count == 1:
		var solo: Dictionary = state.runs[0]
		if not _check(solo.id == _solo and solo.paused and int(solo.room) == _paused[1]
				and int(solo.tick) == _paused[2], "В итог пары попало продвижение одиночки"):
			return false
	var find_id: String = receipt.find_id
	if not _check(not find_id.is_empty() and not _items.has(find_id), "Нет отдельной находки"):
		return false
	_items.append(find_id)
	var expected := members.duplicate()
	for member in receipt.members:
		if not _check(expected.has(member.hero_id) and int(member.xp) == 30, "Неверный личный опыт"):
			return false
		expected.erase(member.hero_id)
	var revision: String = state.revision
	_game._read_report(id)
	if not await _wait("receipt"):
		return false
	var again: Dictionary = _game.get_node("Receipt")._attempt
	if not _check(again.find_id == find_id and again.members == receipt.members
			and _game.snapshot.revision == revision and _game.snapshot.gold == state.gold, "Просмотр изменил итог"):
		return false
	if not await _go("home") or not await _go("bag"):
		return false
	var rows: Dictionary = _game.get_node("Bag")._rows
	if not _check(rows.size() == _items.size() and _items.all(func(item): return rows.has(item)),
			"Число вещей не совпало с числом побед"):
		return false
	if not await _go("home") or not await _go("map"):
		return false
	if not _check(_map._company.heroes.size() == 3, "Изменился состав гильдии"):
		return false
	for hero in _map._company.heroes:
		var gained := 30 if count == 2 or _team.has(hero.id) else 0
		if not _check(int(hero.experience) == _initial_xp[hero.id] + gained, "Опыт начислен не тем участникам"):
			return false
	return await _go("home")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not _check(DisplayServer.get_name() == "headless" and args.size() == 2 and args[1] == "check"
			and _isolated(args[0]), "Нужна новая изолированная папка с меткой"):
		return
	var scene := load("res://studio/main.tscn") as PackedScene
	_game = scene.instantiate()
	_game.muted = true
	_game.studio_root = args[0].path_join("r02-studio-v4")
	root.add_child(_game)
	_map = _game.get_node("Map")
	_fight = _game.get_node("Fight")
	if not await _wait("home") or not await _prepare() or not await _parallel():
		return
	if not await _result(_pair, _team, 1) or not await _watch(_solo):
		return
	if not _check(_point() == _paused, "Одиночка продвинулся до продолжения"):
		return
	if not await _speed(4) or not await _wait("receipt") or not await _result(_solo, [_owner], 2):
		return
	_game.queue_free()
	await process_frame
	await process_frame
	print("GL_SQUAD_ENTRY_CHECK_OK")
	quit(0)
