extends SceneTree

const Scene := preload("res://r02/field/field.tscn")
const Field := preload("res://r02/field/field.gd")
var field: Field


func _initialize() -> void:
	_run.call_deferred()


func _frame(tick: int) -> Dictionary:
	return {"run":{"id":"1","cycle":1,"room":1,"scene_id":0,"route_id":0,
			"tick":tick,"speed":4,"paused":false}, "tick":tick, "finished":false, "selected":1,
			"heroes":[{"actor_id":0,"hero_id":"1","slot":0,"selected":1,"hp":28,"max_hp":30,
				"equipment":{"shapes":{"blade":"d"}}}],
			"targets":[{"id":1,"max_hp":18,"hp":18,"shield":0,"max_shield":0},
				{"id":2,"max_hp":18,"hp":8,"shield":0,"max_shield":0}],"events":[]}


func _peak(pair: bool) -> bool:
	var start := _frame(75)
	if not pair:
		start.targets[1].hp = 0
	start.windups = [{"kind":"started","attack":"power_strike","actor_id":0,"action_id":7,
			"victim_id":1,"victim_ids":[1,2],"tick":60,"contact_tick":76}]
	field.start(1,start,{})
	field._focus._select(0)
	var pulse := start.duplicate(true)
	pulse.erase("windups")
	pulse.tick = 79
	pulse.run.tick = 79
	pulse.targets[0].hp = 13
	pulse.targets[1].hp = 6 if pair else 0
	for id in [2,1]:
		pulse.events.append({"kind":"contact","attack":"power_strike","actor_id":0,"action_id":7,
				"victim_id":id,"tick":76,"start_tick":60,"damage":5 if id == 1 else (2 if pair else 0),
				"hp":pulse.targets[id-1].hp})
	field.present(pulse)
	await process_frame
	await process_frame
	if field._contacts.get_child_count() != 2 or field._hero._model.broad_cut != pair:
		return false
	for hit in field._contacts.get_children():
		if not hit.shown or hit._age != 0 or hit.fan != pair:
			return false
		if hit._path.is_empty() != (hit.victim_id == 2 and not pair):
			return false
		if not hit._path.is_empty() and not hit._path[-1].is_zero_approx():
			return false
	var paused := pulse.duplicate(true)
	paused.tick = 83
	paused.run.tick = 83
	paused.run.paused = true
	field.present(paused)
	field.present(pulse)
	if field._contacts.get_child_count() != 2 or field._focus._actor != 0:
		return false
	if field._contacts.get_child(1)._age != 0:
		return false
	paused.run.paused = false
	paused.events = []
	field.present(paused)
	for id in ([1,2] if pair else [1]):
		var victim := field._targets[id]
		if victim.position != victim.home or victim._model._motion().recoil <= 0:
			return false
	paused.tick = 87
	paused.run.tick = 87
	paused.events = [{"kind":"contact","attack":"counter","actor_id":1,"action_id":8,
			"victim_id":0,"tick":84,"start_tick":60,"damage":0,"hp":28,
			"blocked":2,"raw_damage":2,"brace_blocked":2}]
	field.present(paused)
	var block = field._contacts.get_child(-1)
	return block.stopped and block._absorbed and not block.fan


func _run() -> void:
	field = Scene.instantiate()
	root.add_child(field)
	for pair in [false,true]:
		if not await _peak(pair):
			push_error("Поле · контакт, опора и пауза · пара %s" % pair)
			quit(1)
			return
	print("STUDIO_CONTACT_WEIGHT_OK")
	quit()
