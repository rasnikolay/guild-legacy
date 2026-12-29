extends SceneTree

const Ranger := preload("res://actors/courtyard/ranger.gd")
const CLEAR := Vector3(1, 0, 0.4)
const FPS := 120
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
	var actor := Ranger.new()
	root.add_child(actor)
	_expect(not actor.is_processing(), "Часы двора должны быть единственным источником движения")
	_expect(Ranger.ATLAS.get_size() == Vector2(1000, 800), "Атлас должен сохранять масштаб рисунка")
	for frame in int(Ranger.CYCLE * FPS):
		var t := frame / float(FPS)
		actor.sample(t, CLEAR, false)
		_stance(actor)
		_arms(actor)
		_tension(actor, t)
		_sightline(actor, t)
	_continuity(actor)
	_phases(actor)
	_environment(actor)
	for t in [0.0, 4.2, 7.1, 8.6, 10.25, 12.5]:
		actor.sample(t, CLEAR, false)
		await process_frame
	actor.free()
	if not errors.failed:
		print("GL_YARD_RANGER_OK")
	quit(1 if errors.failed else 0)


func _stance(actor: Ranger) -> void:
	var crown := actor.head * Vector2(0, -11.0)
	_expect(crown.y <= -60 and crown.y >= -70, "Рост должен оставаться в пределах 60–70")
	for ankle: Vector2 in [Ranger.BACK_ANKLE, Ranger.FRONT_ANKLE]:
		var hip := actor.body.origin + Vector2(2.4 * signf(ankle.x), 0)
		var knee := Ranger._joint(ankle, hip, Ranger.SHIN, Ranger.THIGH)
		_expect(is_zero_approx(ankle.y + 3.2)
				and is_equal_approx(ankle.distance_to(knee), Ranger.SHIN)
				and is_equal_approx(knee.distance_to(hip), Ranger.THIGH),
				"При переносе веса обе подошвы должны оставаться на земле без растяжения ног")


func _arms(actor: Ranger) -> void:
	var near := Vector3(actor.draw_shoulder.x, actor.draw_shoulder.y, 0.0)
	_expect(is_equal_approx(actor.shoulder.distance_to(actor.elbow), Ranger.UPPER)
			and is_equal_approx(actor.elbow.distance_to(actor.bow.origin), Ranger.LOWER),
			"Дальняя рука должна сохранять хват рукояти")
	_expect(is_equal_approx(near.distance_to(actor.draw_elbow), Ranger.UPPER)
			and is_equal_approx(actor.draw_elbow.distance_to(actor.fingers), Ranger.LOWER),
			"Длины плеча и предплечья должны сохраняться при развороте локтя")


func _tension(actor: Ranger, t: float) -> void:
	for limb: Transform2D in [actor.top, actor.bottom]:
		_expect(is_equal_approx((limb * Ranger.NOCK).distance_to(actor.string), Ranger.HALF_STRING),
				"Обе половины тетивы должны сохранять длину")
	if t >= 3.55 and t <= 11.25:
		_expect(Vector2(actor.fingers.x, actor.fingers.y).is_equal_approx(actor.string),
				"Тетива должна оставаться под пальцами до опускания лука")


func _sightline(actor: Ranger, t: float) -> void:
	if (t >= 3.55 and t <= 5.35) or (t >= 7.94 and t <= 9.45):
		# Зрачок в группе профиля ranger.svg. Тетива проходит сбоку от глаза.
		var eye := actor.head * Vector2(4.1, -5.7)
		var line := Geometry2D.get_closest_point_to_segment(eye, actor.string, actor.top * Ranger.NOCK)
		_expect(eye.distance_to(line) > 1.15, "Тетива не должна перекрывать взгляд в обеих позах")


func _points(actor: Ranger) -> Array[Vector2]:
	return [actor.body.origin, actor.head.origin, actor.elbow, actor.bow.origin, actor.string,
			actor.top * Ranger.NOCK, actor.bottom * Ranger.NOCK, actor.tail * Vector2(-6, 10),
			actor.cloak * Vector2(-5, 26), Vector2(actor.fingers.x, actor.fingers.y),
			Vector2(actor.draw_elbow.x, actor.draw_elbow.y)]


func _continuity(actor: Ranger) -> void:
	actor.sample(0, CLEAR, false)
	var previous := _points(actor)
	for frame in range(1, int(Ranger.CYCLE * FPS) + 1):
		actor.sample(frame / float(FPS), CLEAR, false)
		var points := _points(actor)
		for i in points.size():
			_expect(points[i].distance_to(previous[i]) < 0.45,
					"У детали %d не должно быть скачка на кадре %d" % [i, frame])
		previous = points


func _phases(actor: Ranger) -> void:
	actor.sample(0.0, CLEAR, false)
	var rest := actor.bow.origin
	var hip := actor.body.origin
	var slack := actor.string.distance_to(rest)
	actor.sample(4.2, CLEAR, false)
	var feel := actor.string.distance_to(actor.bow.origin)
	_expect(feel > slack + 1.0 and actor.head.get_rotation() > 0.2,
			"При проверке герой должен смотреть вниз и слегка натянуть тетиву")
	actor.sample(8.6, CLEAR, false)
	_expect(actor.body.origin.x > hip.x + 1.0 and actor.bow.origin.y < rest.y - 10.0
			and actor.bow.origin.x > actor.string.x + 20.0
			and actor.string.distance_to(actor.head.origin) < 2.5
			and absf(actor.draw_elbow.y - actor.string.y) < 1.0,
			"При прицеливании вправо вес должен сместиться, а кисть дойти до щеки")
	actor.sample(12.5, CLEAR, false)
	_expect(actor.bow.origin.distance_to(rest) < 1.0 and actor.fingers.y > actor.body.origin.y,
			"После прицеливания герой должен опустить руки и вернуть лук в покой")


func _environment(actor: Ranger) -> void:
	actor.sample(8.6, CLEAR, true)
	var rest := _points(actor)
	var day := actor._tint
	actor.sample(4.2, Vector3(1, 1, -0.5), true)
	var rain := actor._tint
	actor.sample(12.5, Vector3(0, 0, 1), true)
	_expect(_points(actor) == rest, "Сниженное движение должно останавливать в том числе плащ и хвост")
	_expect(day.r > rain.r and rain.r > actor._tint.r and actor._tint.b > actor._tint.r,
			"В покое должны сохраняться дождевое затемнение и холодный свет ночи")
	actor.sample(8.6, CLEAR, false)
	_expect(_points(actor) != rest and actor._tint == day, "После снятия ограничения поза должна следовать часам двора")
