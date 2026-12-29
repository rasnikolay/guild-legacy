extends SceneTree

# godot --headless --audio-driver Dummy --path studio/client --script res://verification/yard_archery.gd
const Ranger := preload("res://actors/courtyard/ranger.gd")
const CLEAR := Vector3(1, 0, 0.4)
const CENTER := Vector2(174.19, -52.42)
const FPS := 240
var errors := preload("res://verification/desktop_entry.gd").Errors.new()


func _initialize() -> void:
	OS.add_logger(errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(errors)


func _expect(condition: bool, clue: String) -> void:
	if not condition and not errors.failed:
		push_error(clue)


func _pose(a: Ranger) -> Array:
	return [a.body, a.head, a.tail, a.cloak, a.bow, a.elbow, a.draw_elbow, a.fingers,
			a.top, a.bottom, a.string, a.arrow, a.arrow_alpha]


func _clock(a: Ranger) -> void:
	for t in [0.0, 4.2, 5.3, 12.5, 15.99]:
		a.sample(t, CLEAR, false)
		var ordinary := _pose(a)
		a.sample(t, CLEAR, false, CENTER)
		_expect(_pose(a) == ordinary, "До наложения и после отдыха прежняя поза должна сохраняться")
	a.sample(9.05, CLEAR, false, CENTER)
	var flying := _pose(a)
	_expect(a.arrow_alpha == 1.0, "При переходе прямо к полёту стрела должна быть видна")
	for cycle in [1, 2]:
		a.sample(9.05 + cycle * Ranger.CYCLE, CLEAR, false, CENTER)
		var practice := _pose(a)
		a.sample(9.05, CLEAR, false)
		_expect(_pose(a) == practice and a.arrow_alpha == 0.0,
				"Между выстрелами должны быть два обычных прицеливания без отдачи")
	a.sample(9.05 + 3 * Ranger.CYCLE, CLEAR, false, CENTER)
	_expect(_pose(a) == flying, "Новый цикл должен воспроизводить тот же выстрел")
	a.sample(9.05, CLEAR, false, Vector2.ZERO)
	var without := _pose(a)
	a.sample(9.05, CLEAR, false, CENTER)
	a.sample(9.05, CLEAR, false)
	_expect(_pose(a) == without and a.arrow_alpha == 0.0, "Уход цели должен сразу отменить выстрел")
	a.sample(0, CLEAR, true)
	var rest := _pose(a)
	a.sample(9.22, CLEAR, false, CENTER)
	a.sample(9.22, CLEAR, true, CENTER)
	_expect(_pose(a) == rest and a.arrow_alpha == 0.0, "В покое не должно остаться стрелы или отдачи")
	a.sample(9.05, CLEAR, false, CENTER)
	_expect(_pose(a) == flying, "Поза должна восстанавливаться по времени, без накопления стрел")


func _release(a: Ranger) -> void:
	a.sample(5.9, CLEAR, false, CENTER)
	var palm := Vector2(a.fingers.x, a.fingers.y)
	_expect(palm.distance_to(a._quiver() * Vector2(3.8, -8.3)) < 0.1,
			"Перед наложением рука должна коснуться оперения у колчана")
	a.sample(Ranger.RELEASE, CLEAR, false, CENTER)
	var drawn := a.string
	var tip := a.top * Ranger.NOCK
	a.sample(Ranger.LAUNCH, CLEAR, false, CENTER)
	var free := a.string.x - a.bow.origin.x
	_expect(a.string.x - drawn.x > 15 and (a.top * Ranger.NOCK).x - tip.x > 4
			and a.fingers.x < drawn.x, "На спуске тетива и плечи должны уйти вперёд без кисти")
	a.sample(Ranger.LAUNCH + 0.018, CLEAR, false, CENTER)
	_expect(a.string.x - a.bow.origin.x > free + 1, "Тетива должна чуть пройти за положение покоя")
	a.sample(Ranger.LAUNCH + 0.055, CLEAR, false, CENTER)
	_expect(a.string.x - a.bow.origin.x < free - 1, "Тетива должна вернуться к лучнику")
	a.sample(Ranger.LAUNCH + 0.5, CLEAR, false, CENTER)
	_expect(absf(a.string.x - a.bow.origin.x - free) < 0.05, "Колебания тетивы должны затихнуть")


func _joints(a: Ranger) -> void:
	var previous: Array[Vector2] = []
	for frame in int(Ranger.CYCLE * FPS) + 1:
		var t := frame / float(FPS)
		a.sample(t, CLEAR, false, CENTER)
		var near := Vector3(a.draw_shoulder.x, a.draw_shoulder.y, 0)
		_expect(is_equal_approx(a.shoulder.distance_to(a.elbow), Ranger.UPPER)
				and is_equal_approx(a.elbow.distance_to(a.bow.origin), Ranger.LOWER)
				and is_equal_approx(near.distance_to(a.draw_elbow), Ranger.UPPER)
				and is_equal_approx(a.draw_elbow.distance_to(a.fingers), Ranger.LOWER),
				"При спуске и возвращении обе руки должны сохранять длину · %s" % t)
		for limb: Transform2D in [a.top, a.bottom]:
			_expect(is_equal_approx((limb * Ranger.NOCK).distance_to(a.string), Ranger.HALF_STRING),
					"При колебании плеч длина тетивы должна сохраняться")
		var palm := Vector2(a.fingers.x, a.fingers.y)
		var joints: Array[Vector2] = [palm, Vector2(a.draw_elbow.x, a.draw_elbow.y), a.elbow, a.bow.origin]
		if not previous.is_empty():
			for i in joints.size():
				_expect(previous[i].distance_to(joints[i]) < 0.45,
						"Сустав %d должен двигаться плавно · %s" % [i, t])
		previous = joints
		if t >= Ranger.NOCKED and t <= Ranger.RELEASE:
			_expect(palm.is_equal_approx(a.string), "После наложения пальцы должны держать тетиву")
		if t >= Ranger.NOCKED and t < Ranger.LAUNCH:
			var nock := a.arrow.origin - a.arrow.x * Ranger.SHAFT
			_expect(nock.is_equal_approx(a.string), "Хвостовик должен оставаться на тетиве до схода")


func _path(a: Ranger, target: Vector2) -> void:
	a.sample(Ranger.LAUNCH, CLEAR, false, target)
	var start := a.arrow.origin
	var last := start
	_expect((start - a.arrow.x * Ranger.SHAFT).is_equal_approx(a.string),
			"В момент схода стрела должна продолжать движение тетивы")
	for i in range(1, 61):
		var u := i / 60.0
		a.sample(lerpf(Ranger.LAUNCH, Ranger.IMPACT, u), CLEAR, false, target)
		var tip := a.arrow.origin
		var lift := start.lerp(target, u).y - tip.y
		_expect(a.arrow_alpha == 1 and tip.x > last.x and a.arrow.x.dot(last.direction_to(tip)) > 0.999,
				"Стрела должна лететь остриём по ходу движения")
		_expect(lift >= -0.001 and lift < 6 and (i != 30 or lift > 1),
				"Траектория должна проходить чуть выше прямой")
		last = tip
	var arrival := a.arrow.get_rotation()
	for delay in [0.0, 0.02, 0.06, 0.58, 1.40]:
		a.sample(Ranger.IMPACT + delay, CLEAR, false, target)
		var turn := a.arrow.get_rotation() - arrival
		_expect(a.arrow.origin.is_equal_approx(target), "При колебании пера острие должно оставаться в центре")
		if delay == 0.02: _expect(turn > 0.04, "Оперение должно отклониться после касания")
		if delay == 0.06: _expect(turn < -0.02, "Оперение должно качнуться обратно")
		if delay >= 0.58: _expect(absf(turn) < 0.001, "Колебание должно быстро затухнуть")
	a.sample(11.25, CLEAR, false, target)
	_expect(a.arrow_alpha == 0, "При опускании лука мишень должна снова стать пустой")


func _run() -> void:
	var actor := Ranger.new()
	root.add_child(actor)
	_clock(actor)
	_release(actor)
	_joints(actor)
	_path(actor, CENTER)
	_path(actor, Vector2(137, -63))
	for t in [5.85, 6.10, 6.32, 8.60, 8.88, 8.90, 9.05, 9.22, 10.25, 11.25, 16.0]:
		actor.sample(t, CLEAR, false, CENTER)
		await process_frame
	_expect(not actor.is_processing() and actor.get_child_count() == 0,
			"Выстрел не должен создавать узлы и собственные часы")
	actor.free()
	if not errors.failed:
		print("GL_YARD_ARCHERY_OK")
	quit(1 if errors.failed else 0)
