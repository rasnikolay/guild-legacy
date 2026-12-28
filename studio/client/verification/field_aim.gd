extends "res://verification/field_ranks.gd"


# Модель по scenarios::clock и approach_tests. Места [1,2,3,–,–].
# Номера действий и исходные ОЗ условные. Повторного расчёта боя нет.
func _snapshot(route: int, tick: int, pending: Array, events: Array) -> Dictionary:
	var frame := _frame(tick, 2, events, pending)
	frame.run.room = 1
	frame.room = 1
	frame.run.route_id = route
	frame.run.scene_id = route
	frame.run.difficulty = 0
	frame.run.slots = ["1","2","3","",""]
	frame.targets[0].id = 3 if route == 8 else 1
	frame.targets[1].id = 1 if route == 8 else 4
	for i in [1,2]:
		frame.heroes.append({"actor_id":100+i,"hero_id":str(i+1),"slot":i,"selected":1,
			"hp":18,"max_hp":18,"equipment":{}})
	return JSON.parse_string(JSON.stringify(frame))


func _points(source: int, victim: int) -> bool:
	var enemy = _field._targets[source]
	var hero = _field._members[victim]
	return (enemy._intent != null and enemy._intent.visible and enemy._intent.seat == hero.slot
		and enemy._intent.emblem == hero.emblem and hero._targeted
		and enemy.charge_aim.is_equal_approx(hero.position - enemy.position))


func _directions() -> String:
	var upper := _start(1, 24, "pressure")
	var lower := _start(4, 24, "pressure")
	_field.start(1, _snapshot(9, 40, [upper,lower], []), {})
	if not _points(1, 0) or not _points(4, 0) or _field._contacts.get_child_count() != 0:
		return "Оба замаха должны смотреть на первого героя до контакта"

	var flank := _start(3, 26, "flank")
	# Обход длится 20 шагов. В снимке 44 контакт на 46 ещё впереди.
	flank.contact_tick = 46
	flank.victim_id = 102
	var direct := _start(1, 38, "pressure")
	var before := _snapshot(8, 44, [flank,direct], [])
	_field.start(1, before, {})
	if not _points(3, 102) or not _points(1, 0) or _field._members[101]._targeted:
		return "После входа обход и прямой замах должны указывать на разных героев"
	var first := flank.duplicate()
	first.merge({"kind":"contact","tick":46,"raw_damage":6,"damage":6,"hp":12},true)
	var after := _snapshot(8, 48, [direct], [first])
	after.heroes[2].hp = 12
	_field.present(after)
	_field.present(after)
	if not _points(1, 0) or _field._members[102]._targeted or _field._contacts.get_child_count() != 1:
		return "Остаётся один замах и один подтверждённый контакт"
	var next := _snapshot(8, 52, [direct], [])
	next.heroes[2].hp = 12
	_field.present(next)
	if not _points(1, 0) or _field._contacts.get_child_count() != 1:
		return "Оставшийся замах не должен повторять обход"
	var second := direct.duplicate()
	second.merge({"kind":"contact","tick":54,"raw_damage":2,"damage":2,"hp":28},true)
	var last := _snapshot(8, 56, [], [second])
	last.heroes[2].hp = 12
	last.heroes[0].hp = 28
	_field.present(last)
	var hits := {}
	for hit in _field._contacts.get_children():
		hits[hit.actor_id] = [hit.tick,hit.victim_id,hit.hp_loss]
	if hits != {3:[46,102,6],1:[54,0,2]} or _field._members[0]._targeted:
		return "Потери должны остаться у своих получателей"
	return ""


func _run() -> void:
	_field = preload("res://r02/field/field.tscn").instantiate()
	root.add_child(_field)
	var failure := _directions()
	if failure.is_empty():
		print("GL_FIELD_AIM_OK")
	else:
		push_error(failure)
	quit(0 if failure.is_empty() else 1)
