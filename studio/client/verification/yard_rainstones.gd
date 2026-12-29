extends SceneTree

const Stones := preload("res://studio/desktop/yard/rainstones.gd")
const PANORAMA := preload("res://studio/desktop/yard/yard.png")
# Свободная кладка слева, у подножия лестницы, справа, перед воротами и на мосту.
# Между участками остаются роза ветров, парапет, башни и порог.
const PAVING: Array[Rect2] = [
	Rect2(511, 360, 284, 96), Rect2(777, 342, 192, 26), Rect2(965, 359, 176, 94),
	Rect2(605, 435, 371, 40), Rect2(838, 638, 98, 64),
]
var errors := preload("res://verification/desktop_entry.gd").Errors.new()
var drawn := false


func _initialize() -> void:
	OS.add_logger(errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(errors)


func _expect(condition: bool, clue: String) -> void:
	if not condition and not errors.failed:
		push_error(clue)


func _run() -> void:
	_weather()
	_joints()
	_lamps()
	_impact()
	_density()
	_bounds()
	var canvas := Node2D.new()
	root.add_child(canvas)
	canvas.draw.connect(_render.bind(canvas), CONNECT_ONE_SHOT)
	canvas.queue_redraw()
	await process_frame
	await process_frame
	_expect(drawn and not canvas.is_processing() and canvas.get_child_count() == 0,
			"Мостовая должна рисоваться без дополнительных узлов и часов")
	canvas.free()
	if not errors.failed:
		print("GL_YARD_RAINSTONES_OK")
	quit(1 if errors.failed else 0)


func _weather() -> void:
	_expect(Stones._levels(1, 0, 0, false) == Vector3.ZERO, "На сухом камне не должно быть следов дождя")
	var shower := Stones._levels(0.31, 0.94, 1, false)
	var still := Stones._levels(0.31, 0.94, 1, true)
	_expect(shower.z > 0 and still == Vector3(shower.x, shower.y, 0),
			"Меньше движения должно убирать рябь, сохраняя мокрую кладку и свет")
	var after := Stones._levels(0.31, 0, 0.6, false)
	_expect(after.z == 0 and after.x > 0 and after.y > 0 and after.y < shower.y,
			"После дождя швы и отблески должны оставаться без новых капель")
	var drying := Stones._levels(0.31, 0, 0.08, false)
	_expect(drying.x > 0 and drying.y == 0, "Швы должны высыхать последними")


func _joints() -> void:
	var image := PANORAMA.get_image()
	_expect(image != null, "Должна загрузиться панорама для сверки швов")
	if image == null: return
	var pixel := Vector2(image.get_size()) / Vector2(1280, 720)
	for line in Stones._joints:
		for point in line:
			_expect(_paved(point), "Мокрые швы должны оставаться на брусчатке")
		var center := Vector2i(line[2] * pixel)
		var stone := 0.0
		for offset: Vector2i in [Vector2i(3, 0), Vector2i(0, 3)]:
			stone = maxf(stone, (image.get_pixelv(center + offset).get_luminance()
					+ image.get_pixelv(center - offset).get_luminance()) * 0.5)
		_expect(stone - image.get_pixelv(center).get_luminance() > 0.025,
				"Середина мазка должна лежать в тёмном шве на yard.png · " + str(center))


func _lamps() -> void:
	var noon := Stones._levels(1.0, 0, 1, false)
	var night := Stones._levels(0.04, 0, 1, false)
	_expect(night.y > noon.y and noon.x == night.x, "Ночью отражения фонарей должны быть заметнее")
	for glint in Stones.GLINTS:
		var center := Vector2(glint.x, glint.y)
		var lit := false
		for pool in Stones.LIGHT:
			if pool.has_point(center):
				lit = true
		_expect(lit and _paved(center), "Блик должен попадать в свет на камне · " + str(center))


func _impact() -> void:
	var early := Stones._wave(0, 0.07, 1)
	var peak := Stones._wave(0, 0.25, 1)
	var late := Stones._wave(0, 0.50, 1)
	_expect(early.z > 0 and early.z < peak.z and peak.z < late.z and late.w < peak.w
			and Stones._wave(0, Stones.LIFETIME, 1) == Vector4.ZERO,
			"Волна должна расширяться и гаснуть до исчезновения")
	var calm := Stones._oval(early, 0, false)
	var gust := Stones._oval(peak, 1, false)
	_expect(calm.origin == gust.origin and gust.y.x > calm.y.x and gust.y.y < 0.4 * gust.x.x,
			"Ветер должен отклонять короткую ось овала без сдвига точки удара")
	_expect(Stones._wave(0, 0.07, 1) == early, "Перемотка должна возвращать прежнюю волну")


func _density() -> void:
	var drizzle := 0
	var shower := 0
	for step in 57:
		var time := step * Stones.INTERVAL + 0.22
		if Stones._wave(step, time, 0.18).w > 0: drizzle += 1
		if Stones._wave(step, time, 0.94).w > 0: shower += 1
	_expect(drizzle > 0 and drizzle < shower, "При слабом дожде всплески должны быть реже")
	_expect(Stones.MAX_ACTIVE <= 5 and Stones.MAX_ACTIVE * Stones.INTERVAL >= Stones.DELAY + Stones.LIFETIME,
			"Не более пяти одновременных волн должны успевать погаснуть")


func _paved(point: Vector2) -> bool:
	for area in PAVING:
		if area.has_point(point): return true
	return false


func _bounds() -> void:
	for step in range(-Stones.MAX_ACTIVE, Stones.SITES.size() * 3):
		var time := step * Stones.INTERVAL + 0.57
		var wave := Stones._wave(step, time, 1)
		var oval := Stones._oval(wave, 1, step % 2 == 0)
		for point in oval * (Stones._crest + Stones._trough):
			_expect(_paved(point), "Волна должна оставаться на мостовой · " + str(point))


func _render(canvas: Node2D) -> void:
	var before := canvas.transform
	Stones.paint(canvas, 240.0, 0.99, 0, 0.2, 0, false)
	Stones.paint(canvas, 2730.5, 0.31, 0.94, 0.90, 1, false)
	Stones.paint(canvas, 2730.5, 0.31, 0.94, 0.90, 1, true)
	Stones.paint(canvas, 2890.0, 0.31, 0, 0.4, 0.6, false)
	_expect(canvas.transform == before and canvas.modulate == Color.WHITE,
			"Мостовая не должна менять положение и цвет остальных деталей")
	drawn = true
