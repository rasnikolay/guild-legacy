extends SceneTree

# Изолированная проверка поля. Только синтетические снимки в памяти.
var _field
var _focus


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if (DisplayServer.get_name() != "headless" or args.size() != 2 or args[1] != "observation"
			or not args[0].is_absolute_path() or not FileAccess.file_exists(args[0].path_join(".gl-test"))):
		quit(1)
		return
	_run.call_deferred()


func _team(count: int) -> Dictionary:
	var heroes := []
	for i in count:
		var id := str([3,1,2,4,5][i])
		heroes.append({"hero_id":id, "name":"А", "actor_id":0 if i == 0 else 100+i,
				"build":{"hero_id":id, "secondary":[null,"cover","sweep","mend","sunder"][i]},
				"equipment":{"shapes":{"blade":["a","d","f","g","c"][i]}},
				"slot":i, "selected":1, "hp":30, "max_hp":30})
	var targets := []
	for i in 5:
		targets.append({"id":i+1, "max_hp":18, "hp":18, "shield":0, "max_shield":0})
	return {"run":{"id":"1","cycle":1,"room":2,"scene_id":2,"route_id":2,
			"tick":83,"speed":4,"paused":false}, "tick":83, "finished":false, "selected":1,
			"heroes":heroes, "targets":targets, "events":[]}


func _formation(count: int) -> bool:
	var team := _team(count)
	_field.start(2, team, {})
	for row: Dictionary in team.heroes:
		_focus._move(1)
		var hero = _field._members[row.actor_id]
		if _focus._actor != row.actor_id or hero.hero_id != row.hero_id:
			return false
		if _focus._badge._id != ["swordsman","guard","sweeper","healer","breaker"][row.slot]:
			return false
		var badge: Rect2 = _focus._badge.get_rect()
		var grip: Vector2 = hero.position + hero._model.transform * hero._model.blade_base()
		if not Rect2(0,80,1280,540).encloses(badge) or badge.has_point(grip):
			return false
		if _focus._pick(grip) != row.actor_id or _focus._pick(badge.get_center()) != row.actor_id:
			return false
		if hero._model._blade_trim != hero._model.BLADE_TRIM[row.equipment.shapes.blade]:
			return false
	team.heroes.back().build.hero_id = "99"
	_focus.present(team)
	return not _focus._badge.visible


func _contact() -> bool:
	var team := _team(3)
	_field.start(2, team, {})
	_focus._select(0)
	team.tick = 87
	team.run.tick = 87
	team.events = [{"kind":"contact","attack":"cover","tick":84,"start_tick":75,
			"actor_id":101,"action_id":7,"victim_id":1,"damage":3,"hp":15,"cover_ids":[0]}]
	team.targets[0].hp = 15
	_field.present(team)
	if _field._contacts.get_child_count() != 1:
		return false
	var hit = _field._contacts.get_child(0)
	if _focus.muted(hit) or hit.actor_id != 101 or hit.action_id != 7:
		return false
	_focus._select(102)
	if not _focus.muted(hit):
		return false
	_focus._select(101)
	_field.present(team)
	if _focus.muted(hit) or _field._contacts.get_child_count() != 1:
		return false
	_field._members[101].down = true
	_focus.present(team)
	if _focus._actor != -1 or _focus._badge.visible:
		return false
	_focus._select(0)
	team.run.cycle = 2
	_field.start(2, team, {})
	return _focus._actor == -1 and not _focus._badge.visible and _field._contacts.get_child_count() == 0


func _absorption() -> bool:
	var team := _team(3)
	_field.start(2, team, {})
	_focus._select(101)
	team.tick = 87
	team.run.tick = 87
	team.events = [{"kind":"contact","attack":"counter","tick":84,"start_tick":72,
			"actor_id":1,"action_id":9,"victim_id":0,"damage":0,"hp":30,
			"blocked":2,"raw_damage":2,"cover_blocked":2,"cover_actor_id":101,"cover_action_id":7}]
	_field.present(team)
	if _field._contacts.get_child_count() != 1:
		return false
	var hit = _field._contacts.get_child(0)
	if _focus.muted(hit) or not hit.stopped or hit.actor_id != 1:
		return false
	_focus._select(102)
	return _focus.muted(hit)


func _run() -> void:
	var scene := load("res://r02/field/field.tscn") as PackedScene
	_field = scene.instantiate()
	root.add_child(_field)
	_focus = _field._focus
	for count in [2,3,5]:
		if not _formation(count):
			push_error("Поле и знак при составе %d" % count)
			quit(1)
			return
	if not _contact():
		push_error("Связь контакта с участниками и сброс")
		quit(1)
		return
	if not _absorption():
		push_error("Поглощение и источник удара")
		quit(1)
		return
	print("STUDIO_FIELD_OBSERVATION_OK")
	quit()
