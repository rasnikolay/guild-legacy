extends "res://verification/profiles.gd"

const MAX_REVISION := 9223372036854775807


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3 or args[2] not in ["copy", "limit", "reward"]:
		_fail()
		return
	var directory := args[0]
	if (not directory.is_absolute_path() or "://" in directory
			or directory != directory.simplify_path()
			or directory != OS.get_environment("GL_LEGACY_ROOT")
			or not args[1].begins_with("gl-legacy-") or args[1] != directory.get_file()):
		_fail()
		return
	_stage = "extension"
	if not ClassDB.class_exists(&"GuildProfiles"):
		_fail()
		return
	_profiles = ClassDB.instantiate(&"GuildProfiles")
	var init := {"op": "init", "root": directory.path_join("profiles")}
	var passed := false
	match args[2]:
		"copy": passed = _copy_both(init)
		"limit": passed = _reject_write(init)
		"reward": passed = _award_with_max_id(init)
	if not passed:
		_fail()
		return
	print("GL_LEGACY_OK ", args[2])
	quit(0)


func _slot(view: Dictionary, id: String) -> Dictionary:
	for row in view.get("slots", []):
		if row.id == id:
			return row
	return {}


func _copy_both(init: Dictionary) -> bool:
	_stage = "legacy_list"
	var view := _request(init)
	if view.is_empty() or view.current_id != "" or view.slots.size() != 2:
		return false
	var first := _slot(view, "%032x" % 1)
	var second := _slot(view, "%032x" % 2)
	if (first.is_empty() or second.is_empty() or not first.requires_copy or not second.requires_copy
			or first.revision != 2 or not (second.revision is int) or second.revision != MAX_REVISION):
		return false
	for source in [first, second]:
		var version := "v1" if source == first else "v2"
		_stage = "preview_" + version
		var shown := _request({"op": "open", "id": source.id})
		if (shown.get("preview") != source or not (shown.preview.revision is int)
				or shown.current_id != view.current_id or shown.slots != view.slots):
			return false
		_stage = "confirm_" + version
		var saved := _request({"op": "confirm"})
		if (saved.is_empty() or saved.has("preview") or saved.current_id == ""
				or not _slot(view, saved.current_id).is_empty()
				or saved.slots.size() != view.slots.size() + 1):
			return false
		for row in view.slots:
			if not saved.slots.has(row):
				return false
		var active := _slot(saved, saved.current_id)
		if (active.is_empty() or active.requires_copy or not (active.revision is int)
				or active.revision != source.revision or saved.guild != source.guild
				or saved.level != source.level or saved.equipped.is_empty()):
			return false
		_stage = "resume_" + version
		view = _request(init)
		if _state(view) != _state(saved):
			return false
	return true


func _reject_write(init: Dictionary) -> bool:
	_stage = "restore_limit"
	var view := _request(init)
	if view.is_empty() or view.storage.is_empty() or view.equipped.is_empty():
		return false
	var active := _slot(view, view.current_id)
	if (active.is_empty() or active.requires_copy or not (active.revision is int)
			or active.revision != MAX_REVISION):
		return false
	_stage = "equip_limit"
	var reply := _request({"op": "equip", "id": view.storage.front().id}, false)
	if reply.get("error") != "Достигнут предел записей кампании.":
		return false
	_stage = "resume_limit"
	return _state(_request(init)) == _state(view)


func _award_with_max_id(init: Dictionary) -> bool:
	_stage = "high_id_copy"
	var listing := _request(init)
	var source := _slot(listing, "%032x" % 2)
	if source.is_empty() or not source.requires_copy or source.revision != 7:
		return false
	if _request({"op": "open", "id": source.id}).get("preview") != source:
		return false
	var saved := _request({"op": "confirm"})
	if saved.is_empty() or saved.current_id == source.id or saved.storage.size() != 8:
		return false
	var view := _request({"op": "begin"})
	for room in range(1, 4):
		_stage = "high_id_room_%d" % room
		if view.get("encounter") != room or not view.has("battle") or not _victory(view.battle):
			return false
		view = _request({"op": "finish", "battle": view.battle})
	_stage = "high_id_reward"
	if (view.is_empty() or view.current_id != saved.current_id or view.encounter != 0
			or not view.last.get("victory", false) or view.gold != 5 or view.storage.size() != 9
			or _weapon(view.equipped) != _weapon(saved.equipped)
			or _weapon(view.last.weapon) != _weapon(view.storage.back())):
		return false
	_stage = "high_id_reload"
	var reopened := _request(init)
	return (_state(reopened) == _state(view) and reopened.gold == view.gold
			and _weapon(reopened.last.weapon) == _weapon(view.last.weapon))


func _victory(battle) -> bool:
	for _pulse in range(3600):
		for event in battle.pulse(4):
			if event.kind == "finished":
				return event.outcome == "victory"
	return false
