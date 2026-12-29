extends "res://verification/pair_entry.gd"

# Повторное открытие одноразовой кампании I. Никаких команд подготовки.
const Reports := preload("res://studio/reports.gd")


func _compare_note(shift: Dictionary) -> bool:
	var list = _home.reports
	if not _check(is_instance_valid(list._note_button),"Нет проверенной строки сравнения"):
		return false
	if not _press(list._note_button) or not await _wait("map"):
		return false
	var panel = _map._places
	if not _check(panel.tasks.is_visible_in_tree() and panel.tasks.indices.size() == 2
			and _map._goal.is_empty() and _map._party.slots.size() == 5,"Ожидался осмотр без выбора"):
		return false
	for i in 2:
		var route: Dictionary = _map._routes[panel.tasks.indices[i]]
		var link: Dictionary = shift.compare[i]
		if not _check(route.id == link.route_id and route.difficulty == link.difficulty
				and route.grant_version == link.grant_version and panel.tasks.items[i] == link.index,
				"Сторона должна совпадать с точной ссылкой"):
			return false
	return true


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not _check(DisplayServer.get_name() == "headless" and args.size() == 2 and args[1] == "shift"
			and _isolated(args[0]),"Нужна одноразовая подготовленная кампания"):
		return
	var scene := load("res://studio/main.tscn") as PackedScene
	_game = scene.instantiate()
	_game.studio_root = args[0].path_join("r02-studio-v4")
	_game.muted = true
	root.add_child(_game)
	_home = _game.get_node("Home")
	_map = _game.get_node("Map")
	if not await _wait("home"):
		return
	var snapshot: Dictionary = _game.snapshot.duplicate(true)
	var shift := Reports.shift_in(snapshot.reports)
	if not _check(Reports.same_shift(snapshot,shift) and snapshot.runs.is_empty(),"Нужны два свежих итога"):
		return
	if not _press(_home._menu) or not _press(_home._buttons.receipt) or not await _compare_note(shift):
		return
	_escape()
	if not await _wait("home"):
		return
	if not _check(_home.reports.visible and is_instance_valid(_home.reports._note_button)
			and _home.reports._note_button.has_focus() and _game.snapshot.reports == snapshot.reports,
			"Esc к прежней строке без изменения итогов"):
		return
	if not await _compare_note(shift):
		return
	var slots: Array = _map._party.slots.duplicate()
	if not _press(_map._places.tasks.tabs[1]) or not _press(_map._places.choose) or not await _wait("map"):
		return
	var link: Dictionary = shift.compare[1]
	if not _check(_map.selection() == Vector2i(int(link.route_id),int(link.difficulty))
			and _map._goal_index(_map._routes[_map._selected]) == link.index and _map._party.slots == slots
			and Reports.same_shift(_game.snapshot,shift),"Только явный выбор Б при прежнем строе"):
		return
	for field in ["gold","metal","runs","reports","wins","revision","hero_id"]:
		if not _check(_game.snapshot.get(field) == snapshot.get(field),"Изменение данных при осмотре · "+field):
			return
	_game.queue_free()
	await process_frame
	await process_frame
	print("GL_SHIFT_ENTRY_OK")
	quit(0)
