extends "res://verification/desktop_entry.gd"

# Прямой путь от центра, два ранга по два здоровья. Вклад уровня
# гильдии приходит отдельно и входит в сумму на карточке героя.
const NODE := 146
const RANKS := 2
const ORIGINAL := ["power_strike", "", "", "", ""]
const MOVED := ["", "", "", "", "power_strike"]

var _home
var _progress
var _circle
var _fight
var _hero: String
var _title: String
var _base_hp: int
var _expected_hp: int


func _health(snapshot: Dictionary) -> int:
	for person in snapshot.get("heroes", []):
		if person.id == _hero:
			return int(person.health)
	return -1


func _school() -> bool:
	_click(_home._entrances.school)
	if not await _page("progress"): return false
	var view: Dictionary = _progress._view
	return _check(view.hero_id == _hero and view.battle_set.hero == _hero
			and _progress._lesson._battle.is_visible_in_tree(), "Школа должна показать набор выбранного героя")


func _move_skill() -> bool:
	if not await _school(): return false
	_click(_progress._lesson._battle)
	await process_frame
	var book = _progress._battle_set
	if not _check(book.is_visible_in_tree() and book._draft == ORIGINAL and not book._clear.disabled,
			"до подтверждения в продолжении приём должен оставаться на первом месте"): return false
	_click(book._clear)
	_click(book._slots[4])
	await process_frame
	if not _check(book._book.cards.size() == 1 and book._book.cards[0].skill_id == "power_strike",
			"освобождённый приём должен вернуться в книгу"): return false
	_title = book._skills.power_strike.title
	_click(book._book.cards[0])
	_click(book._replace)
	if not _check(book._draft == MOVED and not book._confirm.disabled,
			"в черновике должно быть занято только пятое место"): return false
	_click(book._confirm)
	return true


func _continue_campaign() -> bool:
	if not await _move_skill() or not await _page("saves"): return false
	var saves = game.get_node("Saves")
	if not _check(saves._confirm.is_visible_in_tree() and not saves._preview.is_empty(),
			"первая запись должна предложить продолжение в отдельной копии"): return false
	_click(saves._confirm)
	if not await _page("home"): return false
	# Продолжение не повторяет команду из исходной кампании.
	if not await _move_skill() or not await _page("progress"): return false
	_base_hp = _health(game.snapshot)
	return _check(_base_hp > 0 and not _progress._battle_set.visible
			and _progress._view.battle_set.slots == MOVED, "игра должна принять новый порядок мест")


func _open_circle() -> bool:
	var button: Button = _progress._lesson._circle
	if not _check(button.is_visible_in_tree() and not button.disabled, "Круг должен открываться из Школы"):
		return false
	_click(button)
	if not await _page("progress"): return false
	return _check(_circle.is_visible_in_tree() and _circle._data.hero == _hero,
			"Круг должен показать прибавки того же героя")


func _learn() -> bool:
	if not await _open_circle(): return false
	var before: Dictionary = _circle._data
	var node: Dictionary = before.nodes[NODE]
	if not _check(int(node.rank) == 0 and int(before.current.health) == 0
			and before.locked.is_empty() and int(before.points) >= RANKS * int(node.cost),
			"на старте должны быть доступны два ранга здоровья"): return false
	_click(_circle._tiers[2])
	var orbit = _circle._orbit
	for frame in 20:
		if not orbit.in_motion(): break
		await process_frame
	if not _check(not orbit.in_motion() and orbit.factor >= 2.16, "должен включиться вид рангов"): return false
	var local: Vector2 = orbit._project(orbit._chart.nodes[NODE].at)
	if not _check(orbit._hit(local) == NODE, "узел должен быть виден на масштабе рангов"): return false
	var at: Vector2 = orbit.get_global_transform() * local
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = at
		event.global_position = at
		event.pressed = down
		root.push_input(event, true)
	await process_frame
	var card = _circle._card
	if not _check(_circle._chosen == NODE and not _circle._paths.is_empty() and _circle._paths[0].path == [NODE]
			and card._more.is_visible_in_tree(), "выбор должен открыть прямой путь к усилению"): return false
	_click(card._more)
	if not _check(_circle._quantity == RANKS and card._price == RANKS * int(node.cost)
			and not card._buy.disabled, "цена должна учитывать оба ранга выбранного узла"): return false
	_click(card._buy)
	if not _check(_circle._confirm.is_visible_in_tree() and not _circle._confirm.disabled,
			"путь должен требовать подтверждения"): return false
	_click(_circle._confirm)
	if not await _page("progress"): return false
	var learned: Dictionary = _circle._data
	var bonus := int(learned.current.health)
	if not _check(learned.hero == _hero and int(learned.nodes[NODE].rank) == RANKS
			and int(learned.points) == int(before.points) - RANKS * int(node.cost)
			and int(learned.attuned) == int(before.level) and bonus == RANKS * 2 + int(before.level),
			"Круг должен учесть оба ранга и прибавку уровня ровно один раз"): return false
	_expected_hp = _base_hp + bonus
	return await _back_from_circle()


func _back_from_circle() -> bool:
	_key(KEY_ESCAPE)
	if not _check(_progress._lesson._circle.has_focus(), "из Круга нужно вернуться к уроку"): return false
	_key(KEY_ESCAPE)
	return await _page("home")


func _depart() -> bool:
	_click(_home._buttons.begin)
	if not await _page("map"): return false
	var map = game.get_node("Map")
	var party = map._party
	if not _check(party.members() == [_hero] and _health(party._snapshot) == _expected_hp
			and map._depart.is_visible_in_tree() and not map._depart.disabled,
			"на карте у отправляемого героя должно быть здоровье с прибавкой Круга"): return false
	_click(map._depart)
	if not await _page("fight"): return false
	var tick := int(_fight._view.tick)
	await physics_frame
	await physics_frame
	return _check(_fight.live and game.page == "fight" and int(_fight._view.tick) > tick,
			"настоящий бой должен продвинуться по часам игры")


func _in_battle() -> bool:
	var view: Dictionary = _fight._view
	var rows: Array = view.get("heroes", [])
	var row: Dictionary = view if rows.is_empty() else rows[0]
	var hud = _fight._party_hud
	if not _check(hud.is_visible_in_tree() and hud._heroes.size() == 1
			and hud._heroes[0].hero_id == _hero and int(view.hero_max) == _expected_hp
			and int(hud._heroes[0].max_hp) == _expected_hp,
			"боевой максимум здоровья героя должен совпасть с картой"): return false
	if not _check(row.get("build") is Dictionary and row.build.get("belt") is Array
			and row.get("slot_ticks") is Array, "боевой снимок должен содержать места и их таймеры"): return false
	var belt: Array = row.build.belt
	var ticks: Array = row.slot_ticks
	if not _check(belt.size() == 5 and ticks.size() == 5 and int(belt[4]) == 1 and int(ticks[4]) >= 0,
			"снимок боя должен содержать приём и его таймер на пятом месте"): return false
	var strip = hud._strips[0]
	if not _check(strip.is_visible_in_tree() and root.get_visible_rect().encloses(strip.get_global_rect()),
			"полоса должна быть видна в окне боя"): return false
	for i in 4:
		if not _check(int(belt[i]) == 0 and strip.describe(i) == "Пусто",
				"место %d должно оставаться пустым" % (i + 1)): return false
	var caption: String = strip.describe(4)
	var line := "5. " + caption
	var lines: PackedStringArray = strip.accessibility_description.split("\n")
	return _check(caption.begins_with(_title + " — ") and not caption.contains("неизвестно")
			and lines.size() >= 5 and lines[4] == line
			and strip.get_tooltip(strip.cell(4).get_center()).contains(line),
			"подсказка пятого значка и озвучивание должны называть перенесённый приём")


func _saved_choices() -> bool:
	# Набор и ранги снова читаем из развития. У самой вылазки есть свой снимок.
	if not await _school(): return false
	if not _check(_progress._view.battle_set.slots == MOVED,
			"после выхода из боя приём должен остаться на пятом месте"): return false
	if not await _open_circle(): return false
	var data: Dictionary = _circle._data
	if not _check(int(data.nodes[NODE].rank) == RANKS and _base_hp + int(data.current.health) == _expected_hp,
			"после выхода из боя Круг должен сохранить ранги и прибавку"): return false
	return await _back_from_circle()


func _reopen() -> bool:
	_key(KEY_SPACE)
	if not await _page("fight"): return false
	var run: String = _fight._run_id
	var tick := int(_fight._view.tick)
	if not _check(not run.is_empty() and _fight._speed == 0, "перед выходом нужна пауза"): return false
	_key(KEY_ESCAPE)
	if not await _page("home"): return false
	if not _check(game.snapshot.runs.size() == 1 and game.snapshot.runs[0].id == run
			and game.snapshot.runs[0].paused, "во дворе должна сохраниться та же вылазка на паузе"): return false
	if not await _saved_choices(): return false
	_click(_home._menu)
	await process_frame
	var button: Button = _home.runs.buttons[0]
	if not _check(button.is_visible_in_tree() and not button.disabled, "возврат через дела гильдии"): return false
	_click(button)
	if not await _page("fight"): return false
	if not _check(_fight._run_id == run and _fight._speed == 0 and int(_fight._view.tick) == tick,
			"наблюдение должно вернуться к тому же шагу вылазки"): return false
	return _in_battle()


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(home.begins_with("/private/tmp/gl-") and OS.get_environment("CFFIXED_USER_HOME") == home
			and OS.get_user_data_dir().begins_with(home + "/") and AudioServer.get_driver_name() == "Dummy"
			and OS.get_environment("GL_COLLECTION") == "test", "нужны изолированный HOME, Dummy и GL_COLLECTION=test"):
		return
	root.size = Vector2i(1710, 1040)
	if not await _start(): return
	_home = game.get_node("Home")
	_progress = game.get_node("Progress")
	_circle = _progress._circle
	_fight = game.get_node("Fight")
	_hero = game.snapshot.hero_id
	if not await _continue_campaign() or not await _learn(): return
	if not await _depart() or not _in_battle() or not await _reopen(): return
	print("GL_BATTLE_TRIP_OK")
	quit(0)
