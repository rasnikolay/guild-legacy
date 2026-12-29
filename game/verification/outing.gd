extends SceneTree

const TIMEOUT_MS := 10000

var _app
var _home
var _stage := "arguments"
var _slot := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3 or args[2] not in ["depart", "restart"]:
		_fail()
		return
	var directory := args[0]
	if (not directory.is_absolute_path() or "://" in directory
			or directory != directory.simplify_path() or directory != OS.get_environment("GL_OUTING_ROOT")
			or not args[1].begins_with("gl-outing-") or args[1] != directory.get_file()):
		_fail()
		return
	var base := DirAccess.open(directory)
	if base == null or base.is_link(directory):
		_fail()
		return
	if args[2] == "depart":
		if base.make_dir("profiles") != OK:
			_fail()
			return
	elif not base.dir_exists("profiles") or base.is_link("profiles"):
		_fail()
		return

	_stage = "extension"
	if not ClassDB.class_exists(&"GuildRuntime") or not ClassDB.class_exists(&"GuildProfiles"):
		_fail()
		return
	_stage = "home"
	_app = preload("res://bootstrap/main.tscn").instantiate()
	_app.profile_root = directory.path_join("profiles")
	_app.start_muted = true
	root.add_child(_app)
	_home = _app._home
	if not await _menu_ready():
		_fail()
		return
	if not await _play(args[2] == "restart"):
		_fail()
		return
	print("GL_OUTING_OK ", args[2], " ", _slot)
	quit(0)


func _fail() -> void:
	print("GL_OUTING_FAIL ", _stage)
	quit(1)


func _press(parent: Node, path: NodePath) -> bool:
	var button := parent.get_node_or_null(path) as Button
	if button == null or button.disabled or not button.is_visible_in_tree() or not button.can_process():
		return false
	button.pressed.emit()
	return true


func _menu_ready() -> bool:
	var deadline := Time.get_ticks_msec() + TIMEOUT_MS
	while not _home._pending.is_empty():
		if Time.get_ticks_msec() >= deadline:
			return false
		await process_frame
	return (_home._menu.is_visible_in_tree() and _home._notice.text.is_empty()
			and not _home._state.get("current_id", "").is_empty())


func _at(view: Dictionary, encounter: int) -> bool:
	# Новая кампания, начало вылазки и первая победа дают по одной записи.
	if (view.current_id != _slot or view.encounter != encounter or view.slots.size() != 2
			or view.gold != 0 or not view.storage.is_empty() or not view.last.is_empty()):
		return false
	for row in view.slots:
		if row.id == _slot:
			return row.revision == encounter + 1
	return false


func _enter(encounter: int) -> bool:
	var deadline := Time.get_ticks_msec() + TIMEOUT_MS
	while _app._route != null and Time.get_ticks_msec() < deadline:
		var route = _app._route
		if not route._pending and route._state.encounter == encounter:
			var battle = route._battle
			if not _at(route._state, encounter) or not battle.is_physics_processing():
				return false
			if battle._speed != 4:
				if not _press(battle, "Interface/HUD/Top/Tempo/Fast") or battle._speed != 4:
					return false
			# Во время прохода точка уже сохранена, но сам бой ещё не начался.
			while battle._tick <= 0:
				if Time.get_ticks_msec() >= deadline:
					return false
				await physics_frame
				if _app._route == null:
					return false
			return (not battle._state.finished and not _home.visible
					and battle.get_node("Interface/HUD").is_visible_in_tree())
		await physics_frame
	return false


func _play(restart: bool) -> bool:
	if restart:
		_stage = "restore"
		_slot = _home._state.current_id
		if not _at(_home._state, 2) or _home._battle.text != "Продолжить":
			return false
	else:
		_stage = "create"
		var initial: String = _home._state.current_id
		if not _press(_home, "%CreateCampaign") or not _press(_home._new_campaign, "%Create"):
			return false
		if not await _menu_ready():
			return false
		_slot = _home._state.current_id
		if _slot == initial or not _at(_home._state, 0):
			return false

	_stage = "depart"
	if not _press(_home, "%Battle"):
		return false
	if not restart:
		_stage = "first_encounter"
		if not await _enter(1):
			return false
	_stage = "second_encounter"
	if not await _enter(2):
		return false
	if restart:
		return true

	_stage = "return_home"
	if not _press(_app._route._battle, "Interface/Back") or not await _menu_ready():
		return false
	return (_app._route == null and _at(_home._state, 2) and _home._battle.text == "Продолжить")
