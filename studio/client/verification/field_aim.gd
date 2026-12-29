extends "res://verification/field_ranks.gd"

const Tracks := preload("res://r02/field/tracks.gd")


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


func _path(id: int) -> PackedVector2Array:
	var row: Dictionary = _field._tracks[id]
	return Tracks._path(row.origin, row.target, row.threat == "flank", row.radius)


func _paired(upper: Dictionary, lower: Dictionary) -> String:
	var pending: Dictionary = _field._tracks
	if (not pending.has_all([1,4]) or pending[1].landed or pending[4].landed
			or pending[1].target != pending[4].target or pending[1].target != _field._members[0].position):
		return "До шага 40 нужны два направления к одним ногам без отпечатков"
	var events := []
	for move in [upper,lower]:
		var strike: Dictionary = move.duplicate()
		strike.merge({"kind":"contact","tick":40,"raw_damage":4,"damage":3 if move.actor_id == 1 else 4,
			"blocked":1 if move.actor_id == 1 else 0,"hp":27 if move.actor_id == 1 else 23},true)
		events.append(strike)
	var packet := _snapshot(9,44,[],events)
	packet.heroes[0].hp = 23
	_field.present(packet)
	var landed: Dictionary = _field._tracks
	if (not landed.has_all([1,4]) or not landed[1].landed or not landed[4].landed
			or landed[1].action_id == landed[4].action_id or landed[1].target != landed[4].target
			or _path(1).size() != 2 or _path(4).size() != 2 or _path(1)[-1] == _path(4)[-1]):
		return "Два прямых следа должны разойтись у ног одного героя"
	return ""


func _lifetime(last: Dictionary, before: Dictionary, after: Dictionary) -> String:
	var rows: Dictionary = _field._tracks.duplicate(true)
	if (not rows.has_all([1,3]) or not rows[3].landed or not rows[1].landed
			or rows[3].victim_id != 102 or rows[1].victim_id != 0 or rows[3].target == rows[1].target
			or not is_equal_approx(rows[3].strength,20.0/28.0) or rows[1].strength != 1.0
			or _path(3).size() <= 2 or _path(1).size() != 2):
		return "Дуга должна угасать рядом со свежим прямым следом"
	var paused := last.duplicate(true)
	paused.run.paused = true
	_field.present(paused)
	_field.present(last)
	if _field._tracks != rows or _field._contacts.get_child_count() != 2:
		return "Пауза и повтор пакета не должны менять следы"
	for tick in range(60,85,4):
		var next := last.duplicate(true)
		next.tick = tick
		next.run.tick = tick
		next.events = []
		_field.present(next)
		if _field._tracks.has(3) != (tick < 76) or _field._tracks.has(1) != (tick < 84):
			return "Каждый след должен исчезнуть через 28 шагов своего показа"

	# Подмены на копиях проверяют привязку рисунка, не расчёт боя.
	_field.start(1,before,{})
	var changed := after.duplicate(true)
	changed.events[0].merge({"victim_id":101,"blocked":6,"damage":0,"hp":18},true)
	changed.heroes[2].hp = 18
	_field.present(changed)
	var stamp: Dictionary = _field._tracks.get(3,{})
	if (not stamp.get("landed",false) or stamp.victim_id != 101 or stamp.target != _field._members[101].position):
		return "Полный блок должен оставить след у фактического получателя"
	_field.start(1,changed,{})
	if _field._tracks.size() != 1 or not _field._tracks.has(1) or _field._tracks[1].landed:
		return "При входе из фона остаётся только текущий замах"
	var cancel := _cancel(changed.windups[0],49)
	_field.present(_snapshot(8,52,[],[cancel]))
	if not _field._tracks.is_empty():
		return "При срыве отпечаток не остаётся"
	var common := before.duplicate(true)
	common.room = 2
	common.run.room = 2
	_field.start(2,common,{})
	return "" if _field._tracks.is_empty() else "В общем зале особых следов нет"


func _directions() -> String:
	var upper := _start(1, 24, "pressure")
	var lower := _start(4, 24, "pressure")
	_field.start(1, _snapshot(9, 40, [upper,lower], []), {})
	if not _points(1, 0) or not _points(4, 0) or _field._contacts.get_child_count() != 0:
		return "Оба замаха должны смотреть на первого героя до контакта"

	var pair_error := _paired(upper,lower)
	if not pair_error.is_empty():
		return pair_error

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
	return _lifetime(last,before,after)


func _run() -> void:
	_field = preload("res://r02/field/field.tscn").instantiate()
	root.add_child(_field)
	var failure := _directions()
	if failure.is_empty():
		print("GL_FIELD_AIM_OK")
		print("GL_FIELD_TRACKS_OK")
	else:
		push_error(failure)
	quit(0 if failure.is_empty() else 1)
