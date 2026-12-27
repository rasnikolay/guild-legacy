extends SceneTree

const TIMEOUT_MS := 3000

var _profiles
var _stage := "arguments"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3 or args[2] not in ["transfer", "restart"]:
		_fail()
		return
	# Only the launcher supplies both the absolute root and its unique temporary name.
	var directory := args[0]
	if (not directory.is_absolute_path() or "://" in directory
			or directory != OS.get_environment("GL_PROFILES_ROOT")
			or not args[1].begins_with("gl-profiles-") or args[1] != directory.get_file()):
		_fail()
		return
	_stage = "extension"
	if not ClassDB.class_exists(&"GuildProfiles"):
		_fail()
		return
	_profiles = ClassDB.instantiate(&"GuildProfiles")
	var source := directory.path_join("a")
	var destination := directory.path_join("b")
	var states: Dictionary
	if args[2] == "transfer":
		states = _transfer(source, destination, directory.path_join("transfer.glsave"))
	else:
		states = _restart(source, destination)
	if states.is_empty():
		_fail()
		return
	print("GL_PROFILES ", JSON.stringify(states))
	quit(0)


func _fail() -> void:
	print("GL_PROFILES_FAIL ", _stage)
	quit(1)


func _request(command: Dictionary, expect_ok: bool = true) -> Dictionary:
	if not _profiles.submit(command):
		return {}
	var deadline := Time.get_ticks_msec() + TIMEOUT_MS
	while Time.get_ticks_msec() < deadline:
		var reply: Dictionary = _profiles.poll()
		if reply.is_empty():
			OS.delay_msec(1)
			continue
		if reply.get("ok") != expect_ok or (not expect_ok and reply.get("error", "") == ""):
			return {}
		return reply
	_stage = "timeout"
	return {}


func _starter(path: String) -> Dictionary:
	var view := _request({"op": "init", "root": path})
	if view.is_empty() or view.slots.size() != 1 or view.current_id == "":
		return {}
	if view.slots[0].id != view.current_id or view.equipped.is_empty() or view.storage.is_empty():
		return {}
	return view


func _weapon(item: Dictionary) -> Array:
	# The command key belongs to one session and must not be compared across opens.
	return [item.name, item.damage, item.wide]


func _progress(view: Dictionary) -> Array:
	var storage := []
	for item in view.storage:
		storage.append(_weapon(item))
	return [view.guild, view.level, _weapon(view.equipped), storage]


func _state(view: Dictionary) -> Dictionary:
	if view.is_empty() or view.current_id == "" or view.equipped.is_empty():
		return {}
	return {"selected": view.current_id, "slots": view.slots, "progress": _progress(view)}


func _equip(view: Dictionary, item: Dictionary) -> Dictionary:
	var changed := _request({"op": "equip", "id": item.id})
	if changed.is_empty() or changed.current_id != view.current_id:
		return {}
	if _weapon(changed.equipped) != _weapon(item) or _weapon(item) == _weapon(view.equipped):
		return {}
	return changed


func _transfer(source: String, destination: String, path: String) -> Dictionary:
	_stage = "start_source"
	var first := _starter(source)
	if first.is_empty():
		return {}
	_stage = "equip_source"
	var saved := _equip(first, first.storage.front())
	if saved.is_empty():
		return {}
	var original := _state(saved)
	_stage = "export"
	if _request({"op": "export", "id": saved.current_id, "path": path}).is_empty():
		return {}

	_stage = "start_destination"
	var local := _starter(destination)
	if local.is_empty():
		return {}
	var imported := _import_once(path, saved, local)
	if imported.is_empty():
		return {}
	var changed := _switch_and_equip(imported, local)
	if changed.is_empty():
		return {}

	# The two roots also share local slot numbers. Returning to the source must
	# not revive a key issued there before export.
	_stage = "return_source"
	if _state(_request({"op": "init", "root": source})) != original:
		return {}
	if _request({"op": "equip", "id": saved.storage.back().id}, false).is_empty():
		return {}
	return {"source": original, "destination": _state(changed)}


func _import_once(path: String, saved: Dictionary, local: Dictionary) -> Dictionary:
	_stage = "preview"
	var preview := {"op": "preview", "path": path}
	var shown := _request(preview)
	if not shown.has("preview") or _state(shown) != _state(local):
		return {}
	if (shown.preview.guild != saved.guild or shown.preview.level != saved.level
			or shown.preview.revision != saved.slots[0].revision):
		return {}
	_stage = "cancel"
	var cancelled := _request({"op": "cancel"})
	if cancelled.has("preview") or _state(cancelled) != _state(local):
		return {}
	if _request({"op": "confirm"}, false).is_empty():
		return {}
	if _state(_request({"op": "list"})) != _state(local):
		return {}

	_stage = "confirm"
	if not _request(preview).has("preview"):
		return {}
	var imported := _request({"op": "confirm"})
	if imported.is_empty() or imported.has("preview") or imported.slots.size() != 2:
		return {}
	if (imported.current_id == "" or imported.current_id == local.current_id
			or not imported.slots.has(local.slots[0]) or _progress(imported) != _progress(saved)):
		return {}
	_stage = "repeated_confirm"
	if _request({"op": "confirm"}, false).is_empty():
		return {}
	var active := _request({"op": "list"})
	if _state(active) != _state(imported) or active.storage.is_empty():
		return {}
	return active


func _switch_and_equip(active: Dictionary, local: Dictionary) -> Dictionary:
	_stage = "switch_slots"
	var old_key: String = active.storage.back().id
	var other := _request({"op": "open", "id": local.current_id})
	if other.is_empty() or other.current_id != local.current_id or _progress(other) != _progress(local):
		return {}
	var reopened := _request({"op": "open", "id": active.current_id})
	if _state(reopened) != _state(active):
		return {}
	# No list/refresh between returning to the slot and submitting the delayed command.
	_stage = "stale_weapon"
	if _request({"op": "equip", "id": old_key}, false).is_empty():
		return {}
	var current := _request({"op": "list"})
	if _state(current) != _state(active):
		return {}
	_stage = "equip_copy"
	var changed := _equip(current, current.storage.back())
	if changed.is_empty() or not changed.slots.has(local.slots[0]):
		return {}
	return changed


func _restart(source: String, destination: String) -> Dictionary:
	# Observe init directly. Opening a slot here would mask a lost selection.
	_stage = "restore"
	var original := _state(_request({"op": "init", "root": source}))
	var selected := _state(_request({"op": "init", "root": destination}))
	if original.is_empty() or selected.is_empty():
		return {}
	return {"source": original, "destination": selected}
