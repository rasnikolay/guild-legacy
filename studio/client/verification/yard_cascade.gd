extends SceneTree

const Cascade := preload("res://studio/desktop/yard/cascade.gd")
const Parallax := preload("res://studio/desktop/yard/parallax.gd")
const Planes := preload("res://studio/desktop/yard/parallax_planes.gd")
const Daylight := preload("res://studio/daylight.gd")
# Обмер исходного yard.png. Два рукава выше порога, два ниже.
const CHANNELS := [
	Rect2(506, 642, 31, 30), Rect2(525, 640, 45, 31),
	Rect2(522, 666, 17, 38), Rect2(540, 666, 35, 62),
]
var errors := preload("res://verification/desktop_entry.gd").Errors.new()
var sky := Daylight.new()
var canvas := Node2D.new()
var shift := Vector2.ZERO


func _initialize() -> void:
	OS.add_logger(errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(errors)


func _expect(value: bool, clue: String) -> void:
	if not value and not errors.failed:
		push_error(clue)


func _run() -> void:
	# В покое даже первый вызов не должен готовить дорожки или начинать рисунок.
	Cascade.paint(canvas, sky, true, Parallax.MAX_SHIFT)
	_expect(Cascade._strands.is_empty(), "В покое должна остаться только вода панорамы")
	Cascade._prepare()
	_routes()
	_parallax()
	_flow()
	_spray()
	_light()
	root.add_child(canvas)
	canvas.draw.connect(_paint)
	for height in [1040, 1107]:
		root.size = Vector2i(1710, height)
		for t in [240.32, 241.46, 242.43, 242.91]:
			shift = Parallax.MAX_SHIFT if t < 242.0 else -Parallax.MAX_SHIFT
			sky.seek(t)
			canvas.queue_redraw()
			await process_frame
	if not errors.failed:
		print("GL_YARD_CASCADE_OK")
	quit(1 if errors.failed else 0)


func _paint() -> void:
	Cascade.paint(canvas, sky, false, shift)


func _routes() -> void:
	var index := 0
	for channel in CHANNELS.size():
		for _lane in int(Cascade.COUNT[channel]):
			var strand := Cascade._strands[index]
			index += 1
			for i in range(Cascade.STEPS + 1):
				var u := float(i) / Cascade.STEPS
				var p := strand.point(u, Vector2.ZERO)
				_expect(CHANNELS[channel].has_point(p), "Блик должен остаться в русле · " + str(p))
				if channel == 3 and p.y > 690:
					_expect(p.x > 549, "Правая струя должна огибать разделяющий потоки камень")
				for delta in [Parallax.MAX_SHIFT, -Parallax.MAX_SHIFT]:
					var local := strand.point(u, delta) * Cascade.PIXEL
					_expect(Cascade.BOUNDS.has_point(local), "Граница отсечения должна включать обе струи")
	_expect(index == Cascade._strands.size(), "Дорожки не должны дублироваться")
	var lip := Vector2(543, 669) * Cascade.PIXEL
	_expect(lip.distance_to(Vector2(415.69, 512.43)) < 0.1,
			"Порог под мостом должен совпадать с рисунком на холсте 1280 × 720")


# Сверяемся с треугольниками, которые реально получает шейдер параллакса.
func _mesh_weight(planes: Planes, p: Vector2) -> Vector2:
	for i in range(0, planes._indices.size(), 3):
		var a := planes._indices[i]
		var b := planes._indices[i + 1]
		var c := planes._indices[i + 2]
		var start := planes._points[a]
		var basis := Transform2D(planes._points[b] - start, planes._points[c] - start, start)
		var uv := basis.affine_inverse() * p
		if uv.x >= -0.0001 and uv.y >= -0.0001 and uv.x + uv.y <= 1.0001:
			return planes._weights[a] * (1.0 - uv.x - uv.y) + planes._weights[b] * uv.x + planes._weights[c] * uv.y
	return Vector2.INF


func _parallax() -> void:
	var planes := Planes.new()
	planes.build()
	for p: Vector2 in [Vector2(509, 646), Cascade.ROCK, Vector2(531, 684),
			Vector2(534, 701), Vector2(558, 714), Vector2(569, 715), Cascade.IMPACT]:
		_expect(_mesh_weight(planes, p).distance_to(Cascade._weight(p)) < 0.001,
				"Поток должен следовать за своей частью берега · " + str(p))
	var stream := Cascade._strands[-1]
	var origin := stream.point(1, Vector2.ZERO)
	var target := origin + _mesh_weight(planes, origin) * Parallax.MAX_SHIFT
	_expect(target.distance_to(stream.point(1, Parallax.MAX_SHIFT)) < 0.01,
			"Сдвиг в пикселях рисунка должен применяться до пересчёта в координаты двора")


func _flow() -> void:
	var stream := Cascade._strands[-1]
	var high := stream.point(0.3, shift).y - stream.point(0.1, shift).y
	var low := stream.point(0.9, shift).y - stream.point(0.7, shift).y
	_expect(high > 0.0 and low > high * 2.0, "За одинаковое время ниже порога вода должна проходить дальше")
	var t := 240.32
	var phase := stream.phase(t)
	_expect(is_equal_approx(phase, stream.phase(t + 1.0 / stream.rate))
			and not is_equal_approx(phase, stream.phase(t + 0.08)),
			"Блик должен двигаться и возвращаться в свою фазу после полного прохода")


func _spray() -> void:
	var v: Vector2 = Cascade.DROPS[0]
	var rise := Cascade._drop(Cascade._age(240.18, Cascade.FIRST), v)
	var peak := Cascade._drop(Cascade._age(240.32, Cascade.FIRST), v)
	var fall := Cascade._drop(Cascade._age(240.44, Cascade.FIRST), v)
	_expect(rise.z > 0 and fall.z > 0 and rise.y > peak.y and peak.y < fall.y
			and rise.x < peak.x and peak.x < fall.x, "Брызга должна подниматься и опускаться по дуге")
	for start in [Cascade.FIRST, Cascade.SECOND, Cascade.EXTRA]:
		_expect(Cascade._age(240.9, start) > 0.46, "Между порциями брызг должна быть пауза")
		_expect(Cascade._drop(Cascade._age(240.9, start), v) == Vector3.ZERO,
				"Капли не должны зависать после падения")


func _light() -> void:
	sky.set_weather(Daylight.Weather.FAIR)
	sky.seek(240.32)
	var noon := Cascade._foam(sky)
	sky.set_weather(Daylight.Weather.NIGHT)
	sky.seek(240.32)
	var night := Cascade._foam(sky)
	sky.set_weather(Daylight.Weather.SHOWER)
	sky.seek(240.32)
	var wet := Cascade._foam(sky)
	_expect(noon.get_luminance() > wet.get_luminance() and wet.get_luminance() > night.get_luminance(),
			"Струи должны следовать освещению двора")
