extends SceneTree

const TIMEOUT_MS := 10000
const SOURCE := "00000000000000000000000000000001"
const GUILD := "Янтарь"

var _stage := "arguments"
var _home
var _saves


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3 or args[2] not in ["recover", "restart", "missing", "damaged", "selection"]:
		_fail()
		return
	var directory := args[0]
	if (not directory.is_absolute_path() or "://" in directory
			or directory != directory.simplify_path() or directory != OS.get_environment("GL_RECOVERY_ROOT")
			or not args[1].begins_with("gl-recovery-") or args[1] != directory.get_file()):
		_fail()
		return
	var base := DirAccess.open(directory)
	var source := "profiles/" + SOURCE
	var backup := source + "/previous.glsave"
	if (base == null or base.is_link(directory) or base.is_link("profiles") or base.is_link(source)
			or base.is_link(backup) or not base.file_exists(backup) or base.file_exists(source + "/current.glsave")):
		_fail()
		return

	_stage = "extension"
	if not ClassDB.class_exists(&"GuildRuntime") or not ClassDB.class_exists(&"GuildProfiles"):
		_fail()
		return
	_stage = "init"
	var app = preload("res://bootstrap/main.tscn").instantiate()
	app.profile_root = directory.path_join("profiles")
	app.start_muted = true
	root.add_child(app)
	_home = app._home
	_saves = _home._saves
	if not await _finished("init") or not _home._menu.is_visible_in_tree():
		_fail()
		return
	if args[2] == "recover" and not await _recover():
		_fail()
		return
	if args[2] == "selection" and not await _failed_selection(base):
		_fail()
		return
	_stage = "active_copy"
	if not _active_copy():
		_fail()
		return
	if args[2] in ["missing", "damaged"]:
		_stage = args[2]
		if not await _unavailable_backup(args[2]):
			_fail()
			return
	print("GL_RECOVERY_OK ", args[2], " ", _home._state.current_id)
	quit(0)


func _fail() -> void:
	print("GL_RECOVERY_FAIL ", _stage)
	quit(1)


func _finished(op: String, expect_error := false) -> bool:
	if _home._pending != op:
		return false
	var deadline := Time.get_ticks_msec() + TIMEOUT_MS
	while not _home._pending.is_empty():
		if Time.get_ticks_msec() >= deadline:
			return false
		await process_frame
	return (_home._notice.text.is_empty()
			and _saves.get_node("%Error").is_visible_in_tree() == expect_error)


func _press(parent: Node, path: NodePath) -> bool:
	var button := parent.get_node_or_null(path) as Button
	if button == null or button.disabled or not button.is_visible_in_tree() or not button.can_process():
		return false
	button.pressed.emit()
	return true


func _only_backup() -> bool:
	var view: Dictionary = _home._state
	var profiles: String = _home.profile_root
	return (view.current_id.is_empty() and view.slots.size() == 1
			and view.slots[0].id == SOURCE and view.slots[0].revision == 0
			and DirAccess.get_directories_at(profiles) == PackedStringArray([SOURCE])
			and not FileAccess.file_exists(profiles.path_join("current-slot"))
			and DirAccess.get_files_at(profiles.path_join(SOURCE)) == PackedStringArray(["previous.glsave"]))


func _preview() -> bool:
	if not _press(_saves, "%Backup") or not await _finished("preview_backup"):
		return false
	var guild := _saves.get_node("%Guild") as Label
	var heading := _saves.get_node("%Heading") as Label
	return (_only_backup() and guild.is_visible_in_tree() and guild.text == GUILD
			and heading.is_visible_in_tree() and heading.text.to_lower().contains("резерв")
			and _saves.get_node("%Confirm").is_visible_in_tree()
			and _saves.get_node("%Cancel").is_visible_in_tree())


func _recover() -> bool:
	_stage = "catalog"
	if not _only_backup() or not _press(_home, "%Campaigns") or not await _finished("list"):
		return false
	if (not _saves.get_node("%Open").disabled or not _saves.get_node("%Export").disabled
			or _saves.get_node("%Stats").is_visible_in_tree()):
		return false
	_stage = "preview"
	if not await _preview():
		return false
	_stage = "cancel"
	if not _press(_saves, "%Cancel") or not await _finished("cancel"):
		return false
	if not _only_backup() or _saves.get_node("%Confirm").is_visible_in_tree():
		return false
	_stage = "preview_again"
	if not await _preview():
		return false
	_stage = "confirm"
	return _press(_saves, "%Confirm") and await _finished("confirm")


func _failed_selection(base: DirAccess) -> bool:
	_stage = "selection_preview"
	if not _only_backup() or not _press(_home, "%Campaigns") or not await _finished("list"):
		return false
	if not await _preview():
		return false
	# Только что созданный пустой каталог мешает переименовать файл выбора.
	# Запись самой копии проходит. Данные не подменяем.
	_stage = "selection_failure"
	if base.make_dir("profiles/current-slot") != OK:
		return false
	if not _press(_saves, "%Confirm") or not await _finished("confirm", true):
		return false
	_stage = "selection_catalog"
	if (not _saves.is_visible_in_tree() or not _home._state.current_id.is_empty()
			or _saves._rows.get_child_count() != 2 or _home._state.slots.size() != 2
			or not _saves.get_node("%Error").text.contains("Копия создана")
			or _saves.get_node("%Confirm").is_visible_in_tree()):
		return false
	_stage = "selection_reopen"
	if base.rename("profiles/current-slot", "empty-directory") != OK:
		return false
	for index in _home._state.slots.size():
		if _home._state.slots[index].id != SOURCE:
			_saves._rows.get_child(index).pressed.emit()
			return _press(_saves, "%Open") and await _finished("open")
	return false


func _unavailable_backup(reason: String) -> bool:
	var selected: String = _home._state.current_id
	if not _press(_home, "%Campaigns") or not await _finished("list"):
		return false
	if not _press(_saves, "%Backup") or not await _finished("preview_backup", true):
		return false
	var message: String = _saves.get_node("%Error").text
	var expected := "нет резервной копии" if reason == "missing" else "повреждена"
	return (message.contains(expected) and not _saves.get_node("%Confirm").is_visible_in_tree()
			and _saves.get_node("%Backup").has_focus() and not _saves.get_node("%Open").disabled
			and _home._state.current_id == selected)


func _active_copy() -> bool:
	var view: Dictionary = _home._state
	if (not _home._menu.is_visible_in_tree() or _saves.visible or _home._battle.disabled
			or view.current_id.is_empty() or view.current_id == SOURCE or view.slots.size() != 2
			or view.guild != GUILD or not _home.get_node("%Guild").text.contains(GUILD)
			or view.level != 1 or view.gold != 0 or view.encounter != 0 or not view.last.is_empty()
			or not view.storage.is_empty() or view.equipped.get("damage") != 3):
		return false
	var source_found := false
	var copy_found := false
	for row in view.slots:
		if row.id == SOURCE:
			source_found = row.revision == 0
		elif row.id == view.current_id:
			copy_found = row.guild == GUILD and row.revision == 2 and not row.requires_copy
	return source_found and copy_found
