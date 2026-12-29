extends "res://verification/training_entry.gd"

# Одна подготовленная кампания и новая через обычное меню, только в изоляции I.
var _before: Array
var _source := {}
var _choice := -1
var _slot := -1
var _require_link := false


func _isolated(folder: String) -> bool:
	var home := OS.get_environment("HOME")
	if not home.begins_with("/private/tmp/gl-20261228-080050/pair_entry-") or not home.ends_with("/sandbox") \
			or home != home.simplify_path() or home != OS.get_environment("CFFIXED_USER_HOME") \
			or folder != home.path_join("gl-studio-pair_entry"):
		return false
	var work := DirAccess.open(home)
	var campaign := DirAccess.open(folder)
	var path := folder.path_join("r02-studio-v4")
	if work == null or campaign == null or work.is_link(folder) or campaign.is_link(path) \
			or not campaign.file_exists(".gl-test") or campaign.is_link(folder.path_join(".gl-test")):
		return false
	var profile := DirAccess.open(path)
	if profile == null or not profile.file_exists("studio-current.bin"):
		return false
	profile.include_hidden = true
	for name in profile.get_files() + profile.get_directories():
		if profile.is_link(path.path_join(name)):
			return false
	return true


func _balance() -> Array:
	var state: Dictionary = _game.snapshot
	return [state.hero_id,state.revision,state.gold,state.metal,state.runs.size()]


func _escape() -> void:
	for down in [true,false]:
		var event := InputEventKey.new()
		event.keycode = KEY_ESCAPE
		event.pressed = down
		root.push_input(event,true)


func _open_search() -> bool:
	if not _press(_home._buttons.progress) or not await _wait("progress"):
		return false
	if not _press(_progress._lesson._all) or not _press(_progress._skills.pairs_button):
		return false
	var pairs = _progress._pairs
	if not _press(pairs._tabs[1]):
		return false
	var group: Dictionary = _progress._view.pairs[1]
	_choice = -1
	for i in group.choices.size():
		if group.choices[i].id == "guard":
			_choice = i
			break
	if not _check(group.preset == 1 and _choice >= 0 and group.choices[_choice].get("missing_slot") == 3,
			"Второй набор должен допускать поиск обуви"):
		return false
	_slot = int(group.choices[_choice].missing_slot)
	return _press(pairs._choices[_choice]) and _press(pairs._apply)


func _select_source() -> bool:
	var targets = _progress._targets
	if not _check(targets.is_visible_in_tree() and targets._preset.selected == 1 and targets._slot.selected == _slot,
			"Не сохранены набор и место"):
		return false
	var selected := -1
	for i in targets._rows.size():
		var row: Dictionary = targets._rows[i]
		if (row.hero_id != _owner or row.preset != 1 or row.slot != _slot or row.previous_id != ""
				or not row.reason.is_empty() or row.key.is_empty() or row.percent <= 0):
			continue
		if _require_link and (row.route_id != 7 or row.difficulty != 0 or row.index != 1 or not row.repeat_reason.is_empty()):
			continue
		if selected < 0:
			selected = i
		if row.repeat_reason.is_empty():
			selected = i
			break
	if not _check(selected >= 0,"Нет подходящей цели второго набора"):
		return false
	_source = targets._rows[selected]
	targets._list.select(selected)
	targets._list.item_selected.emit(selected)
	return _check(_game.pending.is_empty() and _balance() == _before and targets._row.key == _source.key,
		"Осмотр не должен отправлять отряд или менять средства")


func _map_target() -> bool:
	if not _select_source() or not _press(_progress._targets._source) or not await _wait("map"):
		return false
	var target: Dictionary = _map._set_target
	var route: Dictionary = _map._routes[_map._selected]
	var index: int = _map._goal_index(route)
	return _check(_balance() == _before and index >= 0 and index == _source.index
			and target.get("hero_id") == _owner and target.preset == 1 and target.slot == _slot
			and target.previous_id == "" and target.reason == "" and not target.goal_key.is_empty()
			and route.id == _source.route_id and route.difficulty == _source.difficulty
			and route.loot[index].goal_key == target.goal_key,"Карта должна получить именно выбранную цель без отправки")


func _back_to_pair() -> bool:
	_escape()
	var pairs = _progress._pairs
	return _check(_game.pending.is_empty() and _balance() == _before and pairs.is_visible_in_tree()
			and pairs._preset == 1 and pairs._choice == _choice and pairs._choices[_choice].has_focus(),
			"Esc должен вернуть фокус к той же связке без расходов")


func _switch_campaign() -> bool:
	var pairs = _progress._pairs
	if not _press(pairs._back) or not _press(_progress._skills._back) or not _press(_progress._lesson._back):
		return false
	if not await _wait("home") or not _press(_home._buttons.saves) or not await _wait("saves"):
		return false
	var saves = _game.get_node("Saves")
	if not _check(saves._data.size() == 1 and saves._data[0].current,"Ожидалась единственная подготовленная запись"):
		return false
	var number: String = saves._data[0].number
	if not _press(saves._new):
		return false
	saves._guild.text = "Вторая"
	saves._founder.text = "Рен"
	if not _press(saves._create) or not await _wait("home") or not _press(_home._buttons.begin) or not await _wait("map"):
		return false
	if not _check(_game.snapshot.guild == "Вторая" and _map._set_target.is_empty() and _game._skill_goal.is_empty()
			and _progress._pair_return.is_empty() and _game._route_nodes.is_empty(),"Цель не должна перейти в новую кампанию"):
		return false
	if not _press(_map._back) or not await _wait("home") or not _press(_home._buttons.saves) or not await _wait("saves"):
		return false
	for i in saves._data.size():
		if saves._data[i].number == number and not saves._data[i].current:
			return _press(saves._buttons[i]) and _press(saves._open) and await _wait("home") and _check(_balance() == _before,"Исходная кампания изменилась")
	return _check(false,"Исходная запись не найдена")


func _issue() -> bool:
	if _map._party.members().is_empty():
		if _map._single.is_visible_in_tree():
			if not _press(_map._single):
				return false
		else:
			if not _press(_map.get_node("%Company")) or not _press(_map._party._all_free) or not _press(_map._party._back):
				return false
		if not await _wait("map"):
			return false
	if not _press(_map._depart) or not await _wait("fight"):
		return false
	if _fight._speed != 4 and not await _speed(4):
		return false
	if not await _wait("receipt"):
		return false
	var receipt = _game.get_node("Receipt")
	var item: Dictionary = receipt._target
	if not _check(item.get("hero_id") == _owner and item.preset == 1 and item.slot == _slot
			and item.route_id == _source.route_id and item.difficulty == _source.difficulty
			and item.previous_id == "", "Итог должен сохранить адрес цели"):
		return false
	if item.id.is_empty():
		print("GL_PAIR_ENTRY_NO_LINK")
		return _check(not receipt._replace.visible,"Без находки замена недоступна")
	var after := _balance()
	if not _check(item.impact is Dictionary and not item.key.is_empty(),"Нет проверки ссылки на найденную вещь"):
		return false
	if not _press(receipt._replace) or not _check(receipt._impact._cancel.has_focus(),"Сначала фокус на отмене"):
		return false
	_escape()
	if not _check(_game.pending.is_empty() and _balance() == after and receipt._replace.has_focus(),"Отмена ссылки без расходов"):
		return false
	if not _press(receipt._replace) or not _press(receipt._impact._confirm) or not await _wait("progress"):
		return false
	var pairs = _progress._pairs
	var choice: Dictionary = _progress._view.pairs[1].choices[_choice]
	if not _check(pairs.is_visible_in_tree() and pairs._preset == 1 and pairs._apply.has_focus()
			and _game.snapshot.hero_id == _owner and choice.id == "guard" and item.id in choice.item_ids
			and not choice.has("missing_slot") and _game.snapshot.gold == after[2] and _game.snapshot.metal == after[3]
			and choice.sharpen.gold > 0 and choice.sharpen.metal > 0,"Вернуться к набору со ссылкой без заточки"):
		return false
	if not _check(pairs._detail.text.contains("Находка №" + item.id) and pairs._apply.text == "К заточке №" + item.id,
			"Подтвердить номер находки перед переходом в кузницу"):
		return false
	var linked := _balance()
	if not _press(pairs._apply) or not await _wait("forge"):
		return false
	var forge = _game.get_node("Forge")
	if not _check(forge._view.item_id == item.id and forge._review.visible and _balance() == linked,
			"Открыта проверка другой вещи или уже проведена заточка"):
		return false
	if not _press(forge._back) or not await _wait("progress"):
		return false
	if not _check(pairs.is_visible_in_tree() and pairs._choices[_choice].has_focus() and _balance() == linked
			and not pairs._detail.text.contains("Находка №"),"Отмена должна вернуть выбор без повтора сообщения"):
		return false
	print("GL_PAIR_ENTRY_LINK_OK")
	return true


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not _check(DisplayServer.get_name() == "headless" and args.size() == 2 and args[1] in ["check","link"]
			and _isolated(args[0]),"Нужна одноразовая подготовленная кампания"):
		return
	_require_link = args[1] == "link"
	var scene := load("res://studio/main.tscn") as PackedScene
	_game = scene.instantiate()
	_game.studio_root = args[0].path_join("r02-studio-v4")
	_game.muted = true
	root.add_child(_game)
	_home = _game.get_node("Home")
	_map = _game.get_node("Map")
	_fight = _game.get_node("Fight")
	_progress = _game.get_node("Progress")
	if not await _wait("home"):
		return
	_owner = _game.snapshot.hero_id
	_before = _balance()
	if not _check(_owner == "1" and _game.snapshot.runs.is_empty(),"Неверная начальная точка"):
		return
	if not await _open_search() or not _select_source() or not _back_to_pair():
		return
	if not _press(_progress._pairs._apply) or not await _map_target():
		return
	_escape()
	if not await _wait("progress"):
		return
	var row: Dictionary = _progress._targets._row
	if not _check(row.get("hero_id") == _owner and row.preset == 1 and row.slot == _slot
			and row.route_id == _source.route_id and row.difficulty == _source.difficulty and row.index == _source.index
			and row.version == _source.version and not row.key.is_empty(),"Карта должна вернуть к выбранному источнику"):
		return
	if not _back_to_pair() or not await _switch_campaign():
		return
	if not await _open_search() or not await _map_target() or not await _issue():
		return
	_game.queue_free()
	await process_frame
	await process_frame
	print("GL_PAIR_ENTRY_OK")
	quit(0)
