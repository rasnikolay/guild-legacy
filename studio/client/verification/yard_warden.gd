extends SceneTree

const Warden := preload("res://actors/courtyard/warden.gd")
const Daylight := preload("res://studio/daylight.gd")
const DAY: Vector3 = Daylight.PRESETS[Daylight.Weather.FAIR - 1]
const NIGHT: Vector3 = Daylight.PRESETS[Daylight.Weather.NIGHT - 1]
var errors := preload("res://verification/desktop_entry.gd").Errors.new()
var actor := Warden.new()


func _initialize() -> void:
	OS.add_logger(errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(errors)


func _expect(value: bool, clue: String) -> void:
	if not value and not errors.failed:
		push_error(clue)


func _run() -> void:
	root.add_child(actor)
	_placement()
	_grasp()
	_signal()
	_light()
	_still()
	for t in [0.0, 3.8, 7.7, 8.5, 8.88, 19.3]:
		actor.sample(t, DAY, false)
		await process_frame
	actor.free()
	if not errors.failed:
		print("GL_YARD_WARDEN_OK")
	quit(1 if errors.failed else 0)


func _placement() -> void:
	_expect(not actor.is_processing() and not actor.is_physics_processing()
			and not actor.is_processing_input(), "Фигура должна получать время только от двора")
	var anchor := Transform2D(0.0, Vector2(1.45, 1.45), 0.0, Vector2(360, 285))
	actor.transform = anchor
	actor.sample(0, DAY, false)
	var head := Warden.MODEL * (actor._head * Vector2(175, 101))
	var ground := Warden.MODEL * Vector2(208, 866)
	_expect(ground.is_zero_approx() and -head.y >= 60 and -head.y <= 70,
			"Подошвы должны опираться на локальный ноль при высоте от 60 до 70")
	actor.sample(8.5, DAY, false)
	_expect(actor.transform == anchor, "Жест не должен смещать фигуру относительно ворот")
	actor.scale = Vector2(-0.67, 0.67)
	var mirrored := actor.transform
	actor.sample(8.88, DAY, false)
	var palm := actor.to_global(Warden.MODEL * (actor._palm * Warden.FAR_WRIST))
	_expect(actor.transform == mirrored and palm.x < actor.global_position.x,
			"Справа от ворот отражённая фигура должна подзывать влево")


func _grasp() -> void:
	var previous := Vector2.ZERO
	for frame in range(int(Warden.CYCLE * 120) + 1):
		actor.sample(frame / 120.0, DAY, false)
		var elbow := actor._upper * Warden.ELBOW
		var grip := actor._forearm * Warden.WRIST
		_expect(elbow.distance_to(actor._forearm * Warden.ELBOW) < 0.001
				and grip.distance_to(actor._shield * Warden.WRIST) < 0.001,
				"При переносе щита не должны расходиться кисть и локоть")
		var tip := Warden.MODEL * (actor._shield * Warden.SHIELD_TIP)
		_expect(tip.y <= 0.001, "Остриё щита не должно проходить под мостовую")
		var hand := Warden.MODEL * (actor._palm * Warden.FAR_WRIST)
		_expect(frame == 0 or hand.distance_to(previous) < 0.65,
				"При смене позы свободная рука должна двигаться без скачков")
		previous = hand
	actor.sample(0, DAY, false)
	_expect(previous.distance_to(Warden.MODEL * (actor._palm * Warden.FAR_WRIST)) < 0.001,
			"В конце цикла рука должна вернуться в исходное положение")


func _signal() -> void:
	actor.sample(0.0, DAY, false)
	var rest := actor._body
	var eyes := actor._face * Vector2(213, 164)
	actor.sample(1.0, DAY, false)
	_expect(actor._body != rest, "При спокойном дыхании плечи должны подниматься")
	actor.sample(3.8, DAY, false)
	_expect((actor._face * Vector2(213, 164)).x < eyes.x - 12,
			"При оглядке взгляд должен уходить в сторону площади")
	actor.sample(8.5, DAY, false)
	var extended := actor._palm * Warden.FAR_WRIST
	_expect(extended.x > 430 and extended.y < 340,
			"Свободная рука должна указывать вправо на уровне плеча")
	actor.sample(8.88, DAY, false)
	var inviting := actor._palm * Warden.FAR_WRIST
	_expect(inviting.x < extended.x and inviting.y < extended.y,
			"При подзывающем движении ладонь должна приподняться к себе")


func _light() -> void:
	actor.sample(0, DAY, false)
	var sun := actor._light
	actor.sample(0, Vector3(DAY.x, 0.7, DAY.z), false)
	var wet := actor._light
	actor.sample(0, NIGHT, false)
	_expect(sun.get_luminance() > wet.get_luminance() and wet.get_luminance() > actor._light.get_luminance()
			and actor._light.b > actor._light.r, "Осадки и ночной свет должны менять тон одежды")
	actor.sample(1.0, DAY, false)
	var ribbon := actor._ribbon
	actor.sample(1.0, Vector3(DAY.x, DAY.y, 0.9), false)
	_expect(ribbon != actor._ribbon and actor._light == sun,
			"Ветер должен отклонять ленту, сохраняя свет")


func _still() -> void:
	actor.sample(0, DAY, true)
	var rest := [actor._head, actor._face, actor._eyes, actor._body, actor._cape, actor._ribbon,
			actor._shield, actor._palm, actor._fingers]
	for t in [1.0, 3.02, 4.0, 8.5, 9.7, 19.0]:
		actor.sample(t, NIGHT, true)
		_expect(rest == [actor._head, actor._face, actor._eyes, actor._body, actor._cape, actor._ribbon,
				actor._shield, actor._palm, actor._fingers],
				"При снижении движения ветер и время не должны менять позу")
