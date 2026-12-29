extends SceneTree

const Warden := preload("res://actors/courtyard/warden.gd")
const Daylight := preload("res://studio/daylight.gd")
const FAIR: Vector3 = Daylight.PRESETS[Daylight.Weather.FAIR - 1]
const SHOWER: Vector3 = Daylight.PRESETS[Daylight.Weather.SHOWER - 1]
const BROW := 22.75
const HEM := Vector2(88, 686)
const TOUCH := Vector2(345, 536)
const GATE := Transform2D(Vector2(-0.67, 0), Vector2(0, 0.67), Vector2(1032, 482))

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
	actor.transform = GATE
	_service()
	_wipe()
	_wind()
	_joints()
	_still()
	for height in [1040, 1107]:
		root.size = Vector2i(1710, height)
		for time in [21.0, 22.0, BROW, 23.8, 24.1, 25.6]:
			actor.sample(time, SHOWER, false)
			await process_frame
	actor.free()
	if not errors.failed:
		print("GL_YARD_WARDEN_WEATHER_OK")
	quit(1 if errors.failed else 0)


func _pose() -> Array:
	return [actor._body, actor._skirt, actor._head, actor._face, actor._eyes, actor._earring,
			actor._cape, actor._ribbon, actor._upper, actor._forearm, actor._shield,
			actor._sleeve, actor._bracer, actor._palm, actor._fingers, actor._hand_in_front]


func _service() -> void:
	# Сравниваем при одинаковом ветре, чтобы сохранить обычное колыхание ткани.
	var dry := Vector3(SHOWER.x, 0.0, SHOWER.z)
	for t in [0.0, 3.8, 7.7, 8.5, 8.88, 9.7, 11.9, 17.4, 19.3, 20.8, 25.6, 26.0]:
		actor.sample(t, dry, false)
		var duty := _pose()
		actor.sample(t, SHOWER, false)
		_expect(_pose() == duty, "Дождь не должен вытеснять обычные жесты в фазе %s" % t)
	for t in [21.6, BROW, 23.8, 24.8]:
		actor.sample(t, FAIR, false)
		_expect(not actor._hand_in_front and absf(actor._head.get_rotation()) < 0.02
				and (actor._palm * Warden.FAR_WRIST).distance_to(Warden.FAR_WRIST) < 8.0,
				"В ясную погоду рука должна остаться опущенной")


func _wipe() -> void:
	actor.sample(BROW, FAIR, false)
	var rest := actor.to_global(Warden.MODEL * (actor._fingers * TOUCH))
	actor.sample(BROW, SHOWER, false)
	var held := _pose()
	var hand := actor._fingers * TOUCH
	var start := actor._face.affine_inverse() * hand
	_expect(actor._hand_in_front and start.distance_to(Vector2(213, 164)) < 12.0
			and actor._head.get_rotation() > 0.33 and actor._eyes < 0.5,
			"При наклоне головы пальцы должны прикрыть глаза поверх лица")
	_expect(rest.y - actor.to_global(Warden.MODEL * hand).y > 17.0,
			"В масштабе ворот подъём кисти должен менять силуэт")
	actor.sample(23.8, SHOWER, false)
	_expect(actor._eyes < 0.01, "При вытирании лица должно сохраниться моргание")
	actor.sample(24.1, SHOWER, false)
	var end := actor._face.affine_inverse() * (actor._fingers * TOUCH)
	_expect(end.x > start.x + 30.0 and absf(end.y - start.y) < 16.0,
			"Ладонь должна провести по линии глаз до края лица")
	actor.sample(Warden.CYCLE + BROW, SHOWER, false)
	_expect(held == _pose(), "Повторная выборка через цикл должна вернуть ту же позу")
	var sky := Daylight.new()
	sky.seek(104.0 * Warden.CYCLE + BROW)
	actor.sample(sky.motion, sky.conditions, sky.reduced)
	_expect(actor._hand_in_front and (actor._fingers * TOUCH).distance_to(
			actor._face * Vector2(213, 164)) < 12.0, "Дождь в автоматической погоде должен вызывать жест")


func _wind() -> void:
	actor.sample(BROW, Vector3(SHOWER.x, SHOWER.y, 0), false)
	var calm := actor._cape * HEM
	actor.sample(BROW, SHOWER, false)
	var edge := actor._cape * HEM
	_expect(edge.x < calm.x - 120.0 and edge.y < calm.y - 35.0,
			"При том же дожде порыв должен вынести край плаща из-за щита")


func _joints() -> void:
	var previous := Vector2.ZERO
	var front := false
	var changes := 0
	for frame in range(601):
		actor.sample(20.75 + frame / 120.0, SHOWER, false)
		_expect(actor.transform == GATE and actor._shield == Transform2D.IDENTITY
				and (actor._upper * Warden.SHOULDER).distance_to(actor._body * Warden.SHOULDER) < 0.001
				and (actor._upper * Warden.ELBOW).distance_to(actor._forearm * Warden.ELBOW) < 0.001
				and (actor._forearm * Warden.WRIST).distance_to(actor._shield * Warden.WRIST) < 0.001,
				"Веста должна удерживать поставленный на камни щит, не сдвигаясь от ворот")
		_expect((actor._cape * Warden.NECK).distance_to(actor._body * Warden.NECK) < 0.001
				and (actor._head * Warden.NECK).distance_to(actor._body * Warden.NECK) < 0.001,
				"При наклоне плащ и голова должны следовать за корпусом")
		var elbow := actor._sleeve * Warden.FAR_ELBOW
		_expect((actor._sleeve * Warden.FAR_SHOULDER).distance_to(actor._body * Warden.FAR_SHOULDER) < 0.001
				and elbow.distance_to(actor._bracer * Warden.FAR_ELBOW) < 0.001
				and (actor._bracer * Warden.FAR_WRIST).distance_to(actor._palm * Warden.FAR_WRIST) < 0.001
				and (actor._palm * Warden.KNUCKLE).distance_to(actor._fingers * Warden.KNUCKLE) < 0.001,
				"Свободная рука должна оставаться связной от плеча до пальцев")
		var point := Warden.MODEL * (actor._fingers * TOUCH)
		_expect(frame == 0 or point.distance_to(previous) < 0.85, "Пальцы не должны перескакивать между позами")
		previous = point
		if front != actor._hand_in_front:
			_expect(elbow.x > 360, "При смене слоя предплечье должно находиться сбоку от корпуса")
			front = actor._hand_in_front
			changes += 1
	_expect(changes == 2 and not front, "За один жест кисть должна выйти вперёд и вернуться")


func _still() -> void:
	actor.sample(0.0, FAIR, true)
	var rest := _pose()
	for t in [21.3, BROW, 23.8, 24.1, 25.5]:
		actor.sample(t, SHOWER, false)
		actor.sample(t, SHOWER, true)
		_expect(rest == _pose(), "Режим «Меньше движения» должен сразу вернуть исходную стойку")
