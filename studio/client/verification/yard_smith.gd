extends SceneTree

const Outdoors := preload("res://studio/outdoors.gd")
const Yard := preload("res://places/a/yard.gd")
const Smith := preload("res://places/a/smith.gd")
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
	create_timer(10.0).timeout.connect(quit.bind(1))
	var smith := Smith.new()
	_grasp(smith)
	_impacts(smith)
	_sparks(smith)
	_seams(smith)
	smith.free()
	for painted in [true, false]:
		await _yard(painted)
	if not errors.failed:
		print("GL_YARD_SMITH_OK")
	quit(1 if errors.failed else 0)


func _grasp(smith: Smith) -> void:
	for frame in 576:
		smith.pose(frame / 120.0)
		_expect(is_equal_approx(smith.shoulder.distance_to(smith.elbow), Smith.UPPER)
				and is_equal_approx(smith.elbow.distance_to(smith.hammer.origin), Smith.FOREARM),
				"Рука должна доставать до рукояти без растяжения")
		_expect((smith.tongs * Smith.JAW).is_equal_approx(Vector2(-4.3, 1))
				and (smith.tongs * Vector2(-18.5, 0)).is_equal_approx(smith.grip),
				"При смене хвата губки клещей должны оставаться на заготовке")


func _impacts(smith: Smith) -> void:
	var contacts := 0
	var touching := false
	var previous := Vector2.ZERO
	for frame in 576:
		var t := frame / 120.0
		smith.pose(t)
		var face := smith.hammer * Smith.FACE
		_expect(face.y <= 0.0001, "Молот не должен проходить сквозь металл")
		_expect(frame == 0 or face.distance_to(previous) < 3.0,
				"У бойка не должно быть скачка между соседними кадрами")
		previous = face
		if face.is_zero_approx() and not touching:
			contacts += 1
			_expect(smith.has_sparks(), "Искры должны появиться на первом кадре контакта")
		touching = face.is_zero_approx()
		var age := t - (1.08 if t < 1.6 else 2.68)
		_expect(smith.has_sparks() == (age >= 0.0 and age < 0.31),
				"Искры должны погаснуть до следующего замаха")
	_expect(contacts == 2, "За 4,8 секунды должно быть два удара")
	for instant in [1.08, 2.68]:
		smith.pose(instant - 0.26)
		var start := smith.body.origin
		smith.pose(instant + 0.02)
		_expect((smith.hammer * Smith.FACE).is_zero_approx() and smith.body.origin.x > start.x,
				"При ударе вес должен переместиться к наковальне")
		smith.pose(instant + 0.16)
		_expect((smith.hammer * Smith.FACE).y < -4, "После удара молот должен отскочить")


func _sparks(smith: Smith) -> void:
	# Обмер металлической головки из smith.svg в координатах рукояти.
	var head := Rect2(11.9, -5.4, 8.5, 10.6).grow(Smith.SPARK_RADIUS)
	for instant in [1.16, 2.76]:
		smith.pose(instant)
		var clear := 0
		for stride: Vector2 in Smith.SPARKS:
			var point := smith.spark_position(stride)
			if point.y < 0 and not head.has_point(smith.hammer.affine_inverse() * point):
				clear += 1
		_expect(clear >= 4, "При отскоке искры должны разлетаться за границы бойка")


func _seams(smith: Smith) -> void:
	for join in [1.6, 4.8]:
		smith.pose(join - 0.0001)
		var before := [smith.body, smith.neck, smith.hammer, smith.tongs]
		smith.pose(join + 0.0001)
		var after := [smith.body, smith.neck, smith.hammer, smith.tongs]
		for i in before.size():
			_expect(before[i].is_equal_approx(after[i]), "На стыке замахов поза должна быть непрерывной")


func _yard(painted: bool) -> void:
	var scene: Outdoors = preload("res://studio/outdoors.tscn").instantiate()
	scene.painted_yard = painted
	root.add_child(scene)
	scene.present_home({"forge":true}, true)
	var yard: Yard = scene.get_node("Yard")
	var smith := yard._smith
	var strike := Vector2(1417, 441) * Vector2(1280, 720) / Vector2(1672, 940) if painted else Yard.ORIGIN + Yard.ANVIL
	var hearth := Vector2(1459, 426) * Vector2(1280, 720) / Vector2(1672, 940) if painted else Yard.HEARTH
	for zoom in [0.8, 2.0]:
		scene.set_zoom(zoom)
		scene.set_time(241.10)
		await process_frame
		var point := smith.hammer * Smith.FACE
		_expect(smith.to_global(point).is_equal_approx(scene.to_global(strike))
				and smith.to_global(smith.hearth).is_equal_approx(scene.to_global(hearth)),
				"Молот и огонь должны сохранять привязку к рисунку при масштабировании")
		_expect(smith.global_scale.x * 2.0 * Smith.SPARK_RADIUS > 1.0,
				"Даже на 80% диаметр искры должен быть больше единицы холста")
	scene.set_time(0.4)
	var pose := smith.hammer
	var stamp := yard._time
	scene.advance(1.0 / 120)
	_expect(yard._time == stamp and smith.hammer != pose,
			"Молот должен двигаться и между обновлениями остального двора")
	scene.present_home({"forge":true, "reduced_motion":true})
	pose = smith.hammer
	var heat := smith._seconds
	scene.advance(1.0)
	_expect(pose == smith.hammer and heat == smith._seconds,
			"При снижении движения мастер и пламя должны замереть")
	scene.present_home({"forge":false})
	_expect(not smith.visible, "На закрытой кузнице мастер не должен работать")
	scene.free()
