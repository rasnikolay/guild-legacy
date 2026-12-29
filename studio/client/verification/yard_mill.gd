extends SceneTree

const Mill := preload("res://studio/desktop/yard/mill.gd")
const Daylight := preload("res://studio/daylight.gd")
var errors := preload("res://verification/desktop_entry.gd").Errors.new()


class Trace extends Mill:
	var points := PackedVector2Array()
	var drops := PackedVector2Array()
	var bounds := Rect2()

	func _stroke(at: Vector2, axis: Vector2, width: float, tone: Color) -> void:
		if tone.a <= 0.0: return
		points.append(at)
		var span := axis.abs() + axis.orthogonal().normalized().abs() * width
		var mark := Rect2((at - span / 2) * PIXEL, span * PIXEL)
		bounds = mark if not bounds.has_area() else bounds.merge(mark)

	func _drop(start: Vector2, speed: Vector2, duration: float, period: float, delay: float) -> void:
		var before := points.size()
		super._drop(start, speed, duration, period, delay)
		if points.size() > before: drops.append(points[before])

	func pose(seconds: float, reduced := false) -> void:
		points = PackedVector2Array()
		drops = PackedVector2Array()
		sample(seconds, Vector3(1, 0, 0), reduced)
		_draw()


func _initialize() -> void:
	OS.add_logger(errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(errors)


func _expect(condition: bool, clue: String) -> void:
	if not condition and not errors.failed: push_error(clue)


func _run() -> void:
	var trace := Trace.new()
	_channels(trace)
	_splash(trace)
	_clock(trace)
	trace.free()
	await _lighting()
	if not errors.failed: print("GL_YARD_MILL_OK")
	quit(1 if errors.failed else 0)


func _channels(trace: Trace) -> void:
	# Обмер по yard.png до масштабирования. Середина колеса сухая.
	var wet := [Rect2(1540, 380, 60, 90), Rect2(1630, 373, 32, 114),
			Rect2(1577, 491, 27, 31), Rect2(1611, 498, 29, 39)]
	var seen := [false, false, false, false]
	for frame in 360:
		trace.pose(240.0 + frame / 60.0)
		for point in trace.points:
			var on_water := false
			for i in wet.size():
				if wet[i].has_point(point):
					seen[i] = true
					on_water = true
			_expect(on_water and not Rect2(1575, 406, 53, 73).has_point(point),
					"Струя должна оставаться на воде у колеса · " + str(point))
	_expect(not seen.has(false), "На лопастях, в жёлобе и на обоих уступах должна двигаться вода")
	_expect(Rect2(1176, 282, 102, 132).encloses(trace.bounds),
			"Все мазки должны помещаться справа от кузницы · " + str(trace.bounds))


func _splash(trace: Trace) -> void:
	var path := PackedVector2Array()
	for instant in [240.38, 240.46, 240.54]:
		trace.pose(instant)
		_expect(not trace.drops.is_empty(), "После удара струи о камень должна отскочить капля")
		if not trace.drops.is_empty(): path.append(trace.drops[0])
	_expect(path.size() == 3 and path[0].x < path[1].x and path[1].x < path[2].x
			and path[0].y > path[1].y and path[1].y < path[2].y, "Капля должна описывать дугу")
	trace.pose(241.1)
	_expect(trace.drops.is_empty(), "Между всплесками не должно быть непрерывного потока брызг")


func _clock(trace: Trace) -> void:
	trace.pose(240.44)
	var first := trace.points
	trace.pose(240.52)
	_expect(first != trace.points, "Струи должны следовать времени двора")
	trace.pose(240.44)
	_expect(first == trace.points, "При перемотке должна повторяться та же фаза")
	for instant in [241.0, 2730.0]:
		trace.pose(instant, true)
		_expect(trace.points.is_empty(), "При снижении движения должна оставаться исходная картина")
	trace.pose(240.44)
	_expect(first == trace.points, "Возобновление должно вернуть фазу общих часов")


func _lighting() -> void:
	var mill := Mill.new()
	root.add_child(mill)
	_expect(not mill.is_processing() and not mill.is_physics_processing(), "У воды не должно быть отдельных часов")
	var sky := Daylight.new()
	for instant in [240.44, 800.0, 2730.0]:
		sky.seek(instant)
		mill.sample(sky.motion, sky.conditions, sky.reduced)
		await process_frame
		var day := sky.conditions.x * (1.0 - 0.54 * sky.conditions.y)
		_expect(mill.self_modulate.is_equal_approx(Color("6582a6").lerp(Color.WHITE, day)),
				"Вода должна получать освещение кузницы днём, ночью и в дождь")
	mill.free()
