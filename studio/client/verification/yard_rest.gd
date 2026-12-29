extends SceneTree

const Residents := preload("res://places/a/residents.gd")
const Picker := preload("res://r02/hero_picker.gd")
const Outdoors := preload("res://studio/outdoors.gd")
var failed := false
var yard := Residents.new()


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, clue: String) -> void:
	if not ok:
		failed = true
		push_error(clue)


static func sample(count: int, available := true) -> Array:
	var rows := []
	for i in count:
		rows.append({"hero_id":str(i + 1), "free":available, "brace_capacity":1,
				"equipment":{"wide":true, "boots":true, "shapes":{"blade":"d"}}})
	return rows


func _seek(seconds: float) -> void:
	yard.seek(seconds, Vector3(0.7, 0.6, 0.2), 0.7)


func _blades() -> Array[Vector2]:
	# Спутники вычисляют опору кисти и остриё при отрисовке.
	await process_frame
	await process_frame
	var points: Array[Vector2] = []
	for figure in yard._figures:
		if not figure.visible:
			continue
		points.append(figure.transform * figure.blade_base())
		points.append(figure.transform * figure.blade_tip())
	return points


func _neutral(count: int) -> void:
	for i in yard._figures.size():
		var figure := yard._figures[i]
		_check(figure.visible == (i < count), "Состав должен соответствовать снимку")
		if not figure.visible:
			continue
		var at := yard.transform * figure.position
		_check(at.is_equal_approx(Residents.PLACES[i]) and figure._action == "idle"
				and figure._phase == 0.0 and figure._forward.is_equal_approx(Residents.DIRECTIONS[i].normalized()),
				"В покое герой должен стоять на своей опоре в нейтральной позе")
		if figure.companion:
			var unit := figure.companion
			_check(unit.is_visible_in_tree() and unit._action == "idle" and unit._phase == 0.0,
					"Спутник должен оставить шаг и поставить обе ноги")


func _entry(count: int) -> void:
	var rows := sample(count)
	yard.reduced_motion = true
	yard.present(rows, true, 0.0, "1")
	_seek(0.0)
	_neutral(count)
	var before := await _blades()
	_check(before.size() == 2 * count, "У каждой видимой фигуры должны быть опоры клинка")
	_seek(80.5)
	_neutral(count)
	_check(before == await _blades(), "Кисть и оружие в покое не должны двигаться")
	_check(yard._chosen == 0 and yard._brace_capacity[0] == 1, "Выбор и засечка должны сохраниться")
	yard.reduced_motion = false
	yard.present(rows, false, 80.5, "1")
	_seek(80.5)
	_neutral(count)
	_seek(81.0)
	var after := await _blades()
	for i in count:
		_check(before[2 * i + 1].distance_to(after[2 * i + 1]) > 0.1,
				"После включения движения каждый герой должен снова дышать")


func _crossing() -> void:
	var rows := sample(3)
	yard.reduced_motion = true
	yard.present(rows, true, 0.0, "1")
	rows[0].free = false
	yard.present(rows, false, 1.0, "1")
	_seek(1.4)
	_check(not yard._figures[0].visible and yard._chosen == -1 and yard.threshold_weight() > 0.0,
			"При уходе должны исчезнуть фигура и выбор, но остаться тень порога")
	rows[0].free = true
	yard.present(rows, false, 2.0, "1")
	_seek(2.4)
	_neutral(3)
	var weight := yard.threshold_weight()
	_check(weight > 0.0 and yard._departures.is_empty(), "Возврат должен заменить уход")
	yard.forecourt = true
	_seek(2.4)
	for i in 3:
		_check(yard._figures[i].position == Residents.FORECOURT[i] and yard.threshold_weight() == 0.0,
				"В ближнем ракурсе должны остаться свои опоры без тени порога")
	yard.forecourt = false
	yard.reduced_motion = false
	yard.present(rows, false, 2.4, "1")
	_seek(2.4)
	_neutral(3)
	_check(weight == yard.threshold_weight(), "Настройка не должна сдвигать тень порога")
	_seek(3.3)
	_check(yard.threshold_weight() > weight and yard._figures[0]._action == "idle",
			"Тень должна продолжаться без повторного шага")
	_seek(4.0)
	_check(yard.threshold_weight() == 0.0 and yard._arrivals.is_empty(), "След должен погаснуть")


func _switch_in_stride() -> void:
	var rows := sample(3)
	yard.reduced_motion = true
	yard.present(rows, true, 0.0)
	_seek(0.0)
	var neutral := await _blades()
	yard.reduced_motion = false
	yard.present(sample(3, false), false, 0.5)
	yard.present(rows, false, 1.0)
	_seek(1.9)
	for i in 3:
		var figure := yard._figures[i]
		var travel := Residents.DIRECTIONS[i].normalized() * 64.0 * (1.0 - smoothstep(0, Residents.WALK, 0.9))
		_check(figure._action == "walk" and figure.position.is_equal_approx(yard._place(i) - travel),
				"При обычном движении должен сохраняться маршрут")
	await _blades()
	yard.reduced_motion = true
	yard.present(rows, false, 1.9)
	_seek(1.9)
	_neutral(3)
	var still := await _blades()
	_check(still == neutral, "После прерванного шага снаряжение должно вернуться в исходную позу")
	_seek(2.0)
	_check(still == await _blades(), "Переключение посреди шага должно сразу останавливать снаряжение")
	yard.reduced_motion = false
	yard.present(rows, false, 2.0)
	_seek(2.0)
	_neutral(3)
	_seek(2.1)
	for figure in yard._figures:
		_check(figure._action == "idle" and figure._phase > 0.0 and figure._phase < 0.1,
				"Дыхание должно плавно начаться из стойки")


func _landing() -> void:
	yard.reduced_motion = false
	yard.present(sample(3, false), true, 0.0)
	yard.present(sample(3), false, 1.0)
	var end := 1.0 + Residents.WALK
	_seek(end - 0.001)
	var before := await _blades()
	_seek(end + 1.0 / 30.0)
	var after := await _blades()
	_check(before.size() == 6 and after.size() == 6, "При завершении шага все три героя должны остаться во дворе")
	for i in before.size():
		_check(before[i].distance_to(after[i]) < 1.0,
				"На стыке последнего шага и дыхания не должно быть рывка кисти и клинка")


func _names() -> void:
	var host := Control.new()
	root.add_child(host)
	var picker := Picker.new()
	picker.mount(host, Rect2(0, 0, 360, 48), "home")
	var rows := sample(3)
	var home := {"heroes":[]}
	for row in rows:
		home.heroes.append({"id":row.hero_id, "name":"А", "level":"1", "attack":"5",
				"health":"30", "busy_reason":""})
	yard.reduced_motion = true
	for row in rows:
		home.hero_id = row.hero_id
		picker.present(home)
		yard.present(rows, false, 4.0, row.hero_id)
		_seek(4.0)
		_check(yard._chosen >= 0 and yard._figures[yard._chosen].person == row.hero_id
				and picker.accessibility_name.contains("№%s · А" % row.hero_id),
				"Доступное имя тёзки должно соответствовать выбранной фигуре")
	host.free()


func _run() -> void:
	root.add_child(yard)
	yard.scale = Vector2.ONE * Outdoors.FIGURE_SCALE
	yard.soften(CanvasGroup.new())
	await _entry(1)
	await _entry(3)
	_crossing()
	await _switch_in_stride()
	await _landing()
	_names()
	yard.free()
	if not failed:
		print("GL_YARD_REST_OK")
	quit(int(failed))
