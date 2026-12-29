extends "res://verification/company_actors.gd"

# После подключения фабрики к полю. Условные события, без кампании и команд.
const Field := preload("res://studio/chapters/field.gd")
const FIELD_SIZE := Vector2i(816, 487) # поле при окне 1280 × 720
var field := Field.new()


func _line() -> void:
	view.size_2d_override = FIELD_SIZE
	view.size = FIELD_SIZE
	field.size = FIELD_SIZE
	view.add_child(field)
	field.set_process(false)
	await process_frame
	field.chart(0, 9, 10, 10, 1, [1, 2, 3])
	field.elapsed = 0.78
	field._process(0.0)
	_check(field.marching, "Отряд должен идти")
	for i in 3:
		_check_model(field.pieces.get_child(i), i + 1)
	await _pair("path")
	_check(is_equal_approx(field.elapsed, 0.78), "Оба масштаба должны показывать один шаг")
	if OS.get_cmdline_user_args().has("frames"):
		for tick in 105:
			field.elapsed = tick / 60.0
			field._process(0.0)
			await _save("path%03d" % tick, 1)

	var record := _sample()
	var original := record.duplicate(true)
	field.play(record, {"art":1})
	field.paused = true
	for id in [1, 2, 3]:
		_check_model(field.actors[id].unit, id)
	await _pair("fight")
	_seek(27)
	await _pair("prepare")
	_seek(40)
	_check(field.actors[3].pose == "strike" and field.actors[4].hp == 89, "Контакт по записи")
	await _pair("contact")
	_seek(68)
	_check(field.actors[3].pose == "hit" and field.actors[3].hp == 92, "Отклик по записи")
	await _pair("reaction")
	if OS.get_cmdline_user_args().has("frames"):
		for tick in 124:
			_seek(tick)
			await _save("fight%03d" % tick, 1)
	_check(record == original, "Просмотр не должен менять события и урон")


func _seek(tick: int) -> void:
	field.frame = tick
	field._simulate()


func _pair(label: String) -> void:
	for zoom: int in [1, 2]:
		view.size = FIELD_SIZE * zoom
		await _save(label, zoom)
	view.size = FIELD_SIZE


func _check_model(unit: Node2D, id: int) -> void:
	var expected := Company.make(id)
	_check(unit.get_script() == expected.get_script(), "Модель героя %d" % id)
	expected.free()


func _sample() -> Dictionary:
	var heroes := []
	for id in [3, 2, 1]:
		var kit := {"wide":false, "chest":false, "gloves":id == 3, "boots":id == 2,
				"shapes":{"blade":"b", "gloves":"j", "boots":"l"}}
		heroes.append({"hero_id":id, "actor_id":id, "hp":100, "max_hp":100, "equipment":kit})
	var events := []
	for row in [[3, 4, 8, 40, 89], [4, 3, 42, 65, 92], [2, 4, 72, 100, 79]]:
		events.append({"kind":"started", "actor_id":row[0], "victim_id":row[1],
				"tick":row[2], "contact_tick":row[3], "action_id":row[2], "attack":"basic"})
		events.append({"kind":"contact", "actor_id":row[0], "victim_id":row[1],
				"tick":row[3], "action_id":row[2], "hp":row[4]})
	return {"stage":1, "ticks":100, "heroes":heroes, "events":events,
			"targets":[{"id":4, "hp":100, "max_hp":100, "shield":0}]}
