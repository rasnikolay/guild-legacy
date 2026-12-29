extends SceneTree

const Field := preload("res://r02/field/field.gd")
const Scene := preload("res://r02/field/field.tscn")
var field: Field
var failed := false


func _initialize() -> void:
	_check.call_deferred()


func _frame(tick: int) -> Dictionary:
	return {"run":{"id":"1","cycle":1,"room":1,"scene_id":0,"route_id":0,
			"tick":tick,"speed":4,"paused":false}, "tick":tick, "finished":false, "selected":1,
		"heroes":[{"actor_id":0,"hero_id":"1","slot":0,"selected":1,"hp":30,"max_hp":30,
			"equipment":{"shapes":{"blade":"d"}}}],
		"targets":[{"id":1,"max_hp":18,"hp":18,"shield":0,"max_shield":0},
			{"id":2,"max_hp":18,"hp":18 if tick < 19 else 8,"shield":0,"max_shield":0}],
		"events":[]}


func _windup(tick: int, id: int) -> Dictionary:
	return {"kind":"started","attack":"counter","actor_id":2,"victim_id":0,"victim_ids":[0],
		"action_id":id,"threat":"pressure","tick":tick,"start_tick":tick,"contact_tick":tick+20}


func _pair() -> Dictionary:
	var frame := _frame(19)
	var stop := _windup(8,6)
	stop.merge({"kind":"interrupted","tick":16,"reason":"stagger","by_action_id":7,"by_actor_id":0},true)
	frame.events = [stop, {"kind":"contact","attack":"power_strike","actor_id":0,"victim_id":2,
		"action_id":7,"tick":16,"contact_tick":16,"start_tick":0,"damage":10,"hp":8,
		"target_id":2,"shield_loss":0,"shield":0}]
	return frame


func _check() -> void:
	field = Scene.instantiate()
	root.add_child(field)
	var entry := _frame(15)
	entry.windups = [_windup(8,6)]
	for key in ["by_actor_id","by_action_id","actor_id","tick","reason"]:
		field.start(1,entry,{})
		var wrong := _pair()
		wrong.events[0][key] = "death" if key == "reason" else 17
		field.present(wrong)
		_expect(field._interruptions.is_empty(),"Не должно быть срыва при несовпадении " + key)
	field.start(1,entry,{})
	field.present(_pair())
	await process_frame
	await process_frame
	if not field._interruptions.has(2):
		_expect(false,"Срыв до контакта в одном пакете должен отметить вторую цель")
		quit(1)
		return
	var mark := field._interruptions[2]
	var blade := field._hero.position + field._hero.reach()
	_expect(field._targets[2].ring_selected and not field._targets[1].ring_selected
		and field._targets[1]._selected and blade.distance_to(field._targets[2].impact_point()) < 50,
		"Клинок и кольцо должны остаться у второй цели при выборе первой")
	_expect(field._hall.visible and not field._dungeon.visible, "В первом зале должна быть одна панорама")
	var light: float = field._hall._time
	_expect(mark.drawn and mark.emblem == field._hero.emblem and field._contacts.get_child_count() == 1,
		"Знак должен принадлежать герою без второго контакта")
	var paused := _frame(23)
	paused.run.paused = true
	field.present(paused)
	field.present(_pair())
	_expect(light == field._hall._time, "Повтор и пауза не должны двигать свет")
	_expect(mark.pulses == 0 and field._contacts.get_child_count() == 1,"Пауза и повтор пакета не должны обновлять контакт")
	for tick in range(23,59,4):
		field.present(_frame(tick))
	_expect(field._contacts.get_child_count() == 0 and field._interruptions.has(2),
		"На ×4 отметка должна пережить след оружия")
	field.present(_frame(59))
	_expect(field._interruptions.is_empty(),"Отметка должна исчезнуть за десять импульсов")
	field.start(1,entry,{})
	var reversed := _pair()
	reversed.events.reverse()
	field.present(reversed)
	_expect(field._interruptions.has(2),"Порядок событий не должен менять адресата")
	var next := _frame(23)
	next.events = [_windup(20,8)]
	field.present(next)
	_expect(field._interruptions.is_empty(),"Новый замах должен погасить срыв")
	field.start(1,entry,{})
	field.present(_pair())
	var other := _frame(15)
	other.run.id = "2"
	other.heroes[0].hero_id = "2"
	field.start(1,other,{})
	_expect(field._interruptions.is_empty(),"Метка не должна переходить в другой отряд")
	_second_move()
	var arrival := _frame(0)
	arrival.run.room = 2
	field.cross_to(2,arrival,{})
	field.cross_at(0)
	_expect(field._hall.visible and field._hall.position.x == -1280 and field._dungeon.visible,
		"При переходе первый зал должен уходить влево")
	field.cross_at(Field.PASSAGE_TICKS)
	_expect(not field._hall.visible and field._dungeon.visible, "Панорама входа не должна оставаться во втором зале")
	field.free()
	quit(1 if failed else 0)


func _second_move() -> void:
	for move: String in ["basic","sweep","brace_hit"]:
		var entry := _frame(75)
		entry.heroes[0].hp = 28
		var attack := {"kind":"started","attack":move,"actor_id":0,"victim_id":1,
			"victim_ids":[1,2] if move == "sweep" else [1],"tick":60,"action_id":10,"contact_tick":76}
		entry.windups = [attack]
		field.start(1,entry,{})
		var frame := _frame(79)
		frame.targets[0].hp = 13
		frame.heroes[0].hp = 25
		for id in attack.victim_ids:
			if id == 2:
				frame.targets[1].hp = 6
			frame.events.append({"kind":"contact","attack":move,"actor_id":0,"victim_id":id,
				"action_id":10,"start_tick":60,"tick":76,"contact_tick":76,
				"damage":5 if id == 1 else 2,"hp":frame.targets[id-1].hp})
		frame.events.append({"kind":"contact","attack":"counter","actor_id":1,"victim_id":0,
			"action_id":11,"tick":76,"contact_tick":76,"start_tick":56,"damage":3,"hp":25})
		field.present(frame)
		var hits := field._contacts.get_children()
		_expect(hits[0].fan == (move == "sweep") and hits.size() == attack.victim_ids.size()+1,
			"Только два подтверждённых попадания должны разветвлять след")
		_expect(not hits.back()._absorbed,"Одновременный удар не должен получать будущую защиту")
		if move == "brace_hit":
			var later := _frame(83)
			later.heroes[0].hp = 24
			later.targets[0].hp = 13
			later.events = [{"kind":"contact","attack":"counter","actor_id":2,"victim_id":0,
				"action_id":12,"tick":80,"start_tick":60,"contact_tick":80,
				"damage":1,"hp":24,"raw_damage":3,"blocked":2,"brace_blocked":2}]
			field.present(later)
			_expect(field._contacts.get_child(-1)._absorbed,"Подтверждённый блок должен появиться на следующем попадании")


func _expect(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		failed = true
