extends SceneTree

# Модельные снимки поля. Без профиля, запуска боя и команд адаптеру.
var _field


func _initialize() -> void:
	if DisplayServer.get_name() != "headless":
		quit(1)
		return
	_run.call_deferred()


func _frame(tick: int, count: int, events: Array, windups: Array) -> Dictionary:
	var targets := []
	for i in count:
		targets.append({"id":i+1, "hp":18, "max_hp":18, "max_shield":4 if count == 1 else 0,
			"shield":4 if count == 1 and tick <= 24 else 0})
	return JSON.parse_string(JSON.stringify({"run":{"id":"8","attempt_id":"81","cycle":1,"room":2,
		"scene_id":2,"route_id":2,"tick":tick,"speed":4,"paused":false},
		"tick":tick,"room":2,"finished":false,"selected":1,"heroes":[{"actor_id":0,"hero_id":"1",
		"slot":0,"selected":1,"hp":30,"max_hp":30,"equipment":{}}],
		"targets":targets,"events":events,"windups":windups}))


func _start(id: int, tick: int, threat: String) -> Dictionary:
	return {"kind":"started","attack":"counter","actor_id":id,"action_id":10+id,"victim_id":0,
		"tick":tick,"start_tick":tick,"contact_tick":tick + (28 if threat == "heavy" else 16),
		"threat":threat,"phase":"opening"}


func _cancel(action: Dictionary, tick: int) -> Dictionary:
	var event := action.duplicate()
	event.kind = "interrupted"
	event.tick = tick
	event.reason = "stagger"
	return event


func _ranks() -> bool:
	var front := _start(2, 20, "pressure")
	var rear := _start(5, 24, "flank")
	_field.start(2, _frame(20, 5, [], []), {})
	_field.present(_frame(24, 5, [front], [front]))
	if _field._targets[2]._model.rank_lift != -1.0 or _field._targets[5]._model.rank_lift != 0.0:
		return false
	var both := _frame(28, 5, [rear], [front,rear])
	_field.present(both)
	var first = _field._targets[2]
	var second = _field._targets[5]
	if (first._model.rank_lift != -1.0 or second._model.rank_lift != 1.0
			or first._model._phase <= second._model._phase or second._model._phase <= 0.0):
		return false
	for id in [1,3,4]:
		var neighbor = _field._targets[id]
		if neighbor.position != neighbor.home or neighbor._model.rank_lift != 0.0:
			return false
	var paused := both.duplicate(true)
	paused.run.paused = true
	var pose := [first.position, second.position, first._model._phase, second._model._phase]
	_field.present(paused)
	_field.present(both)
	if pose != [first.position, second.position, first._model._phase, second._model._phase]:
		return false
	var after := _frame(32, 5, [_cancel(front, 29)], [rear])
	_field.present(after)
	if first._model.rank_lift != 0.0 or second._model.rank_lift != 1.0:
		return false
	# При возврате события старого пакета игнорируются.
	after.events = [front]
	_field.start(2, after, {})
	return (not _field._motions.has(2) and _field._targets[2]._model.rank_lift == 0.0
		and _field._targets[5]._model.rank_lift == 1.0 and _field._contacts.get_child_count() == 0)


func _heavy() -> bool:
	var heavy := _start(1, 20, "heavy")
	_field.start(2, _frame(20, 1, [], []), {})
	var actor = _field._targets[1]
	var model = actor._model
	if not actor.is_heavy() or not model._guard or model.overhand:
		return false
	_field.present(_frame(24, 1, [heavy], [heavy]))
	if not model._guard or not model.overhand:
		return false
	_field.present(_frame(28, 1, [], [heavy]))
	if actor._model != model or model._guard or not model.overhand or model._action != "windup":
		return false
	_field.present(_frame(32, 1, [_cancel(heavy, 29)], []))
	return not model.overhand and not model._guard and _field._contacts.get_child_count() == 0


func _run() -> void:
	_field = preload("res://r02/field/field.tscn").instantiate()
	root.add_child(_field)
	if not _ranks():
		push_error("Передний и задний ряды должны следовать только собственным замахам")
	elif not _heavy():
		push_error("Верхний удар должен пережить потерю щита и исчезнуть при срыве")
	else:
		print("GL_FIELD_RANKS_OK")
		quit(0)
		return
	quit(1)
