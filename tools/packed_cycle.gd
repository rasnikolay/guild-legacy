extends SceneTree

# Внешний сценарий для --main-pack. Оба процесса работают только в каталоге пробы.
const ROOT_PREFIX := "gl-cycle-"
const RECEIPT := "confirmed.json"
const TIMEOUT_MS := 60000
const FRAME_LIMIT := 12000

var _app
var _home
var _slot := ""
var _stage := "arguments"
var _deadline: int
var _frames := 0
var _done := false


func _initialize() -> void:
	_deadline = Time.get_ticks_msec() + TIMEOUT_MS
	process_frame.connect(_watchdog)
	_run.call_deferred()


func _watchdog() -> void:
	_frames += 1
	# В режиме --fixed-fps тысячи пустых кадров могут пройти до ответа
	# файлового потока. Ждём только реальный запрос, бой идёт своим шагом.
	if not _done and _home != null and (not _home._pending.is_empty()
			or (_app._route != null and _app._route._pending)):
		OS.delay_msec(1)
	if not _done and (_frames >= FRAME_LIMIT or Time.get_ticks_msec() >= _deadline):
		_stage += "_timeout"
		_fail()


func _fail() -> void:
	if not _done:
		_done = true
		print("GL_CYCLE_FAIL ", _stage)
		quit(1)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or args[1] not in ["play", "reopen"]:
		_fail()
		return
	var directory := args[0]
	_stage = "root"
	if not _prepare_root(directory, args[1] == "play"):
		_fail()
		return
	_stage = "extension"
	for type_name in [&"GuildRuntime", &"GuildProfiles", &"GuildBattle"]:
		if not ClassDB.class_exists(type_name):
			_fail()
			return
	_stage = "home"
	var scene := load("res://bootstrap/main.tscn") as PackedScene
	if scene == null:
		_fail()
		return
	_app = scene.instantiate()
	if _app == null or _app.get("profile_root") == null:
		_fail()
		return
	_app.profile_root = directory.path_join("profiles")
	_app.start_muted = true
	root.add_child(_app)
	_home = _app._home
	if _home == null or _home.profile_root != _app.profile_root or not await _menu_ready():
		_fail()
		return
	if args[1] == "play" and not await _play():
		_fail()
		return
	_stage = "confirm" if args[1] == "play" else "reopen"
	if not _confirmed(directory.path_join(RECEIPT), args[1] == "play"):
		_fail()
		return
	if not _done:
		_done = true
		print("GL_CYCLE_OK ", args[1])
		quit(0)


func _prepare_root(path: String, fresh: bool) -> bool:
	if (not path.begins_with("/") or "://" in path or path != path.simplify_path()
			or path != OS.get_environment("GL_CYCLE_ROOT")
			or not path.get_file().begins_with(ROOT_PREFIX) or path.get_file() == ROOT_PREFIX):
		return false
	# На macOS пускатель передаёт физический путь, включая /private для /var и /tmp.
	var base := DirAccess.open("/")
	var current := "/"
	for component in path.split("/", false):
		current = current.path_join(component)
		if base == null or base.is_link(current):
			return false
		base = DirAccess.open(current)
	var marker := path.path_join(".gl-test")
	if base == null or base.is_link(marker) or not FileAccess.file_exists(marker):
		return false
	base.include_hidden = true
	if fresh:
		return (base.get_files().size() == 1 and base.get_directories().is_empty()
				and base.make_dir("profiles") == OK)
	var profiles := path.path_join("profiles")
	var receipt := path.path_join(RECEIPT)
	return (not base.is_link(receipt) and FileAccess.file_exists(receipt)
			and base.get_files().size() == 2 and base.get_directories().size() == 1
			and not base.is_link(profiles) and _safe_profiles(profiles))


func _safe_profiles(path: String) -> bool:
	var profiles := DirAccess.open(path)
	if profiles == null:
		return false
	profiles.include_hidden = true
	var slots := profiles.get_directories()
	var files := profiles.get_files()
	if slots.size() != 2 or "current-slot" not in files:
		return false
	for file in files:
		if profiles.is_link(path.path_join(file)):
			return false
	for slot in slots:
		var folder := path.path_join(slot)
		if profiles.is_link(folder):
			return false
		var entry := DirAccess.open(folder)
		if entry == null:
			return false
		entry.include_hidden = true
		var contents := entry.get_files()
		if not entry.get_directories().is_empty() or "current.glsave" not in contents:
			return false
		for file in contents:
			if entry.is_link(folder.path_join(file)):
				return false
	return true


func _press(parent: Node, path: NodePath) -> bool:
	var button := parent.get_node_or_null(path) as Button
	if button == null or button.disabled or not button.is_visible_in_tree() or not button.can_process():
		return false
	button.pressed.emit()
	return true


func _menu_ready() -> bool:
	while not _home._pending.is_empty():
		await process_frame
	return (_home._menu.is_visible_in_tree() and _home._notice.text.is_empty()
			and not _home._state.get("current_id", "").is_empty())


func _play() -> bool:
	_stage = "create"
	var initial: String = _home._state.current_id
	if not _press(_home, "%CreateCampaign") or not _press(_home._new_campaign, "%Create"):
		return false
	if not await _menu_ready():
		return false
	_slot = _home._state.current_id
	if _slot == initial or not _before_reward(_home._state, 0):
		return false
	var original: Dictionary = _home._state.equipped
	_stage = "depart"
	if not _press(_home, "%Battle"):
		return false
	for room in [1, 2, 3]:
		_stage = "room_%d" % room
		if not await _enter(room):
			return false
		if room == 1 and not await _pause_and_resume(_app._route._battle):
			return false

	_stage = "summary"
	while _app._route != null and not _app._route._summary.is_visible_in_tree():
		await process_frame
	if _app._route == null:
		return false
	var view: Dictionary = _app._route._state
	var summary: Control = _app._route._summary
	if (view.current_id != _slot or not _awarded(view) or view.equipped.id != original.id
			or view.storage[0].id != view.last.weapon.id or view.storage[0].id == original.id
			or summary.get_node("%Title").text != "Победа"
			or not summary.get_node("%Gold").is_visible_in_tree()
			or summary.get_node("%Gold").text != "Золото  +%d" % view.gold
			or not summary.get_node("%WeaponName").is_visible_in_tree()
			or summary.get_node("%WeaponName").text != view.storage[0].name):
		return false
	_stage = "equipment"
	if not _press(summary, "%Equipment"):
		return false
	await process_frame
	await process_frame
	var page = _home._equipment
	var parent := page.get_parent() as Control
	if (_app._route != null or not page.is_visible_in_tree() or _home._menu.visible
			or parent == null or not parent.get_global_rect().has_area()
			or page.get_global_rect() != parent.get_global_rect()):
		return false
	_stage = "selection"
	var rows: Control = page.get_node("%Rows")
	if rows.get_child_count() != 1:
		return false
	var row := rows.get_child(0) as Button
	if (row == null or not row.is_visible_in_tree() or row.disabled or not row.has_focus()
			or not row.button_pressed or page._selected_id != view.storage[0].id):
		return false
	_stage = "equip"
	if not _press(page, "%Equip") or _home._pending != "equip":
		return false
	while not _home._pending.is_empty():
		await process_frame
	var changed: Dictionary = _home._state
	return (changed.current_id == _slot and _awarded(changed) and changed.gold == view.gold
			and changed.equipped.id == view.storage[0].id and changed.storage[0].id == original.id
			and page.is_visible_in_tree() and not page._pending
			and page.get_node("%EquippedName").text == changed.equipped.name)


func _before_reward(view: Dictionary, room: int) -> bool:
	return (view.current_id == _slot and view.slots.size() == 2 and view.encounter == room
			and view.last.is_empty() and view.gold == 0 and view.storage.is_empty())


func _enter(room: int) -> bool:
	while _app._route != null:
		var route = _app._route
		if route._summary.visible:
			return false
		if not route._pending and route._state.encounter == room:
			var battle = route._battle
			if not _before_reward(route._state, room) or not battle.is_physics_processing():
				return false
			if room == 1 and not _press(battle, "Interface/HUD/Top/Tempo/Fast"):
				return false
			if battle._speed != 4:
				return false
			# Отрицательные шаги относятся к переходу между залами.
			while battle._tick <= 0:
				await physics_frame
				if _app._route == null:
					return false
			return (battle._room == room and not battle._state.finished
					and not _home.visible and battle.get_node("Interface/HUD").is_visible_in_tree())
		await physics_frame
	return false


func _pause_and_resume(battle) -> bool:
	_stage = "pause"
	var tempo: Control = battle.get_node("Interface/HUD/Top/Tempo")
	var tick: int = battle._tick
	if not _press(tempo, "Pause") or battle._speed != 0:
		return false
	for frame in 3:
		await physics_frame
		if battle._tick != tick:
			return false
	_stage = "resume"
	if not _press(tempo, "Pause") or battle._speed != 4:
		return false
	await physics_frame
	return battle._tick == tick + 4


func _awarded(view: Dictionary) -> bool:
	return (view.encounter == 0 and view.slots.size() == 2 and view.storage.size() == 1
			and view.last.get("victory", false) and view.last.elapsed_ticks > 0
			and view.last.experience > 0 and view.gold > 0 and view.gold == view.last.gold
			and not view.last.weapon.is_empty())


func _weapon(item: Dictionary) -> Array:
	# Ключ команды действует только до следующего открытия кампании.
	return [item.name, item.damage, item.wide]


func _confirmed(path: String, fresh: bool) -> bool:
	var view: Dictionary = _home._state
	if (not _awarded(view) or view.equipped.id != view.last.weapon.id
			or view.storage[0].id == view.equipped.id
			or _weapon(view.equipped) != _weapon(view.last.weapon)):
		return false
	var record := JSON.stringify([view.current_id, view.gold, view.last.experience,
			view.last.elapsed_ticks, _weapon(view.equipped), _weapon(view.storage[0])])
	if fresh:
		var base := DirAccess.open(path.get_base_dir())
		if base == null or base.is_link(path) or FileAccess.file_exists(path):
			return false
		var output := FileAccess.open(path, FileAccess.WRITE)
		if output == null:
			return false
		output.store_string(record)
		output.close()
	var saved := FileAccess.open(path, FileAccess.READ)
	return (saved != null and saved.get_length() == record.to_utf8_buffer().size()
			and saved.get_as_text() == record)
