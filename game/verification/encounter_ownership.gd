extends SceneTree

const ROOT_PREFIX := "gl-ownership-"
const TIMEOUT_MS := 3000
const PULSE_LIMIT := 3600
const STALE_RESULT := "Результат устарел. Откройте текущую встречу заново."

var _profiles
var _stage := "arguments"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not _fresh_root(args[0]):
		_fail()
		return
	_stage = "extension"
	if not ClassDB.class_exists(&"GuildProfiles") or not ClassDB.class_exists(&"GuildBattle"):
		_fail()
		return
	_profiles = ClassDB.instantiate(&"GuildProfiles")
	if not _check_ownership(args[0].path_join("profiles")):
		_fail()
		return
	print("GL_OWNERSHIP_OK")
	quit(0)


func _fresh_root(path: String) -> bool:
	if (not path.is_absolute_path() or "://" in path or path != path.simplify_path()
			or not path.get_file().begins_with(ROOT_PREFIX) or path.get_file() == ROOT_PREFIX):
		return false
	var directory := DirAccess.open(path)
	var marker := path.path_join(".gl-test")
	if directory == null or directory.is_link(path) or directory.is_link(marker):
		return false
	directory.include_hidden = true
	if (not FileAccess.file_exists(marker)
			or directory.get_files().size() != 1 or not directory.get_directories().is_empty()):
		return false
	# Reserve a new root exclusively, even if two invocations saw the same marker.
	return directory.make_dir("profiles") == OK


func _fail() -> void:
	print("GL_OWNERSHIP_FAIL ", _stage)
	quit(1)


func _request(command: Dictionary) -> Dictionary:
	if not _profiles.submit(command):
		return {}
	var deadline := Time.get_ticks_msec() + TIMEOUT_MS
	while Time.get_ticks_msec() < deadline:
		var reply: Dictionary = _profiles.poll()
		if not reply.is_empty():
			return reply
		OS.delay_msec(1)
	_stage += "_timeout"
	return {}


func _at(view: Dictionary, id: String, revision: int, encounter: int) -> bool:
	return (view.get("ok") == true and view.get("current_id") == id
			and view.get("encounter") == encounter and view.get("slots", []).size() == 1
			and view.slots[0].id == id and view.slots[0].revision == revision)


func _complete(battle) -> bool:
	for _pulse in range(PULSE_LIMIT):
		for event in battle.pulse(4):
			if event.kind == "finished":
				return event.outcome == "victory"
	return false


func _reject_stale(battle) -> bool:
	var reply := _request({"op": "finish", "battle": battle})
	return reply.get("ok") == false and reply.get("error") == STALE_RESULT


func _check_ownership(path: String) -> bool:
	_stage = "init"
	var initial := _request({"op": "init", "root": path})
	var id: String = initial.get("current_id", "")
	if id.is_empty() or initial.get("slots", []).size() != 1:
		return false
	var revision: int = initial.slots[0].revision
	if not _at(initial, id, revision, 0):
		return false

	_stage = "begin"
	var first := _request({"op": "begin"})
	if not _at(first, id, revision + 1, 1) or not first.has("battle"):
		return false
	_stage = "configure"
	if first.battle.configure(10, 9, [{"id": 1, "hp": 2, "damage": 1}]):
		return false

	_stage = "resume"
	var resumed := _request({"op": "begin"})
	# The equipped weapon's opaque command key changes with the session generation.
	if (not _at(resumed, id, revision + 1, 1) or not resumed.has("battle")
			or resumed.battle == first.battle or resumed.equipped.id == first.equipped.id):
		return false
	_stage = "outcome_a"
	if not _complete(first.battle):
		return false
	_stage = "stale_a"
	if not _reject_stale(first.battle):
		return false
	# With no preview pending, cancel returns the current view without retiring B.
	_stage = "unchanged"
	if not _at(_request({"op": "cancel"}), id, revision + 1, 1):
		return false

	_stage = "outcome_b"
	if not _complete(resumed.battle):
		return false
	_stage = "finish_b"
	var saved := _request({"op": "finish", "battle": resumed.battle})
	if not _at(saved, id, revision + 2, 2):
		return false
	_stage = "repeat_b"
	if not _reject_stale(resumed.battle):
		return false
	_stage = "reload"
	return _at(_request({"op": "list"}), id, revision + 2, 2)
