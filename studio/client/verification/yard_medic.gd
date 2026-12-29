extends SceneTree

const Medic := preload("res://actors/courtyard/medic.gd")
const Daylight := preload("res://studio/daylight.gd")
const DAY: Vector3 = Daylight.PRESETS[Daylight.Weather.FAIR - 1]
const NIGHT: Vector3 = Daylight.PRESETS[Daylight.Weather.NIGHT - 1]
var actor := Medic.new()
var errors := preload("res://verification/desktop_entry.gd").Errors.new()


func _initialize() -> void:
	OS.add_logger(errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(errors)


func _expect(condition: bool, clue: String) -> void:
	if not condition and not errors.failed:
		push_error(clue)


func _run() -> void:
	root.add_child(actor)
	_placement()
	_arms()
	_linen()
	_glasses()
	_still()
	for t in [0.0, 2.3, 3.8, 4.12, 4.8, 6.3, 8.3]:
		actor.sample(t, DAY, false)
		await process_frame
	actor.free()
	if not errors.failed:
		print("GL_YARD_MEDIC_OK")
	quit(1 if errors.failed else 0)


func _placement() -> void:
	_expect(not actor.is_processing() and not actor.is_physics_processing()
			and not actor.is_processing_input(), "Время и ввод должны остаться у двора")
	var anchor := Transform2D(0.0, Vector2(-0.67, 0.67), 0.0, Vector2(321, 240))
	actor.transform = anchor
	actor.sample(0, DAY, false)
	var head := Medic.MODEL * (actor._head * Vector2(781, 202))
	var sole := Medic.MODEL * Vector2(814, 866)
	_expect(sole.is_zero_approx() and -head.y >= 62 and -head.y <= 66,
			"Подошвы должны опираться на локальный ноль при высоте от 62 до 66")
	actor.sample(6.3, DAY, false)
	_expect(actor.transform == anchor, "Поправка очков не должна менять опору фигуры")


func _arms() -> void:
	var previous: Array[Vector2] = []
	for frame in range(int(Medic.CYCLE * 120) + 1):
		actor.sample(frame / 120.0, DAY, false)
		var pin := Vector2(Medic.FOREARM, 0)
		_expect((actor._upper * Medic.ELBOW).distance_to(actor._forearm.origin) < 0.001
				and (actor._forearm * pin).distance_to(actor._hand.origin) < 0.001,
				"Локоть и кисть должны сопровождать свёрток без растяжения")
		_expect((actor._sleeve * Medic.FAR_ELBOW).distance_to(actor._far_arm * pin) < 0.001
				and actor._palm.origin == actor._far_arm.origin, "Дальняя рука должна сгибаться в локте")
		_expect((actor._hand * Medic.HOLD).distance_to(actor._roll.origin) < 0.001,
				"Бинт не должен проскальзывать через пальцы")
		var points: Array[Vector2] = [actor._hand.origin, actor._forearm.origin,
				actor._roll.origin, actor._palm * Medic.PALM_EDGE, actor._specs * Medic.RIM]
		for i in previous.size():
			_expect(points[i].distance_to(previous[i]) * Medic.UNIT < 0.55,
					"Между соседними кадрами движение должно быть непрерывным, кадр %d" % frame)
		previous = points


func _linen() -> void:
	for start in [0.0, 11.2, 21.3]:
		actor.sample(start, DAY, false)
		var rest := actor._roll.origin
		actor.sample(start + 2.3, DAY, false)
		_expect(actor._roll.origin.y < rest.y - 15.0 and actor._head.get_rotation() > 0.25,
				"Проверяя бинты, Марта должна приподнять свёрток и склонить голову")
		actor.sample(start + 4.8, DAY, false)
		# Внутренняя часть передней стенки сумки и габариты рулона на medic.svg.
		var pocket := Rect2(701, 524, 93, 57)
		var roll := actor._bag.affine_inverse() * actor._roll * Rect2(-45, -24, 90, 48)
		_expect(pocket.encloses(roll), "На глубине сумки передний борт должен скрывать свёрток целиком")
		actor.sample(start + 9.1, DAY, false)
		_expect(actor._roll.origin.distance_to(rest) < 10, "После укладки руки должны вернуться к работе")


func _glasses() -> void:
	for t in [5.95, 6.12, 6.3, 6.55]:
		actor.sample(t, DAY, false)
		var palm := actor._palm * Medic.PALM_EDGE
		var rim := actor._specs * Medic.RIM
		_expect(palm.distance_to(rim) < 0.001, "Ребро ладони должно касаться оправы во время поправки")
	actor.sample(6.3, DAY, false)
	var adjusted := actor._head.affine_inverse() * actor._specs
	_expect(adjusted.origin.y < -3.9, "Ладонь должна приподнять оправу относительно лица")


func _still() -> void:
	actor.sample(0, DAY, true)
	var rest := [actor._body, actor._head, actor._eyes, actor._specs, actor._scarf, actor._bag,
			actor._roll, actor._hand, actor._palm]
	var sun := actor._light
	for t in [1.4, 3.8, 4.8, 6.3, 8.3, 17.0]:
		actor.sample(t, NIGHT, true)
		_expect(rest == [actor._body, actor._head, actor._eyes, actor._specs, actor._scarf, actor._bag,
				actor._roll, actor._hand, actor._palm], "При снижении движения поза должна быть неподвижна")
	_expect(actor._light.b > actor._light.r and actor._light.get_luminance() < sun.get_luminance(),
			"При снижении движения фигура должна сохранять ночное освещение")
