extends SceneTree

const Standards := preload("res://studio/desktop/yard/standards.gd")
var errors := preload("res://verification/desktop_entry.gd").Errors.new()


class Probe extends "res://places/a/yard.gd":
	var feet := PackedVector2Array()
	var heights := PackedFloat32Array()
	var flags: Array[PackedVector2Array] = []

	func _cloth_shadow(cloth: PackedVector2Array, base: Vector2, height := 0.0) -> void:
		feet.append(base)
		heights.append(height)
		flags.append(cloth)
		super._cloth_shadow(cloth, base, height)

	func _draw() -> void:
		feet.clear()
		heights.clear()
		flags.clear()
		var shade := Color("6582a6").lerp(Color.WHITE, _sun * (1.0 - 0.54 * _rain))
		draw_set_transform(Vector2.ZERO, 0, Vector2.ONE * 0.56)
		Standards.paint(self, shade, _time, _wind, _rain)


func _initialize() -> void:
	OS.add_logger(errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(errors)


func _expect(condition: bool, clue: String) -> void:
	if not condition and not errors.failed: push_error(clue)


func _run() -> void:
	var yard := Probe.new()
	root.add_child(yard)
	var calm := await _frame(yard, 0.0, Vector3(1, 0, 0))
	_anchors(yard)
	if not errors.failed:
		var night := await _frame(yard, 800.0, Vector3(0.035, 0, 0))
		_expect(calm == night, "В покое смена света и времени не должна менять складки")
		await _wave(yard)
		await _gust(yard, calm)
		_silhouette()
		_insignia()
		_badge()
	yard.free()
	if not errors.failed: print("GL_YARD_STANDARDS_OK")
	quit(1 if errors.failed else 0)


func _frame(yard: Probe, seconds: float, sky: Vector3) -> Array[PackedVector2Array]:
	yard.set_environment(seconds, sky)
	await process_frame
	await process_frame
	return yard.flags.duplicate()


func _anchors(yard: Probe) -> void:
	_expect(yard.feet == PackedVector2Array([Vector2(801, 251), Vector2(849, 260)])
			and yard.heights == PackedFloat32Array([89, 89]),
			"У двух теней должны сохраниться опоры и высота древка")
	for i in yard.flags.size():
		var flag := yard.flags[i]
		_expect(flag[0] == yard.feet[i] + Vector2(2, -83) and flag[-1] == yard.feet[i] + Vector2(2, -48),
				"Оба края должны крепиться к прежнему древку")
	_expect(yard.get_child_count() == 0 and not yard.is_processing(),
			"Вымпелы должны пользоваться общими часами двора")


func _wave(yard: Probe) -> void:
	var before := await _frame(yard, 240.0, Vector3(1, 0, 0.24))
	var after := await _frame(yard, 240.8, Vector3(1, 0, 0.24))
	_expect(before.size() == 2 and after.size() == 2 and before[0] != after[0] and before[1] != after[1],
			"При постоянном ветре оба полотна должны следовать часам двора")


func _gust(yard: Probe, calm: Array[PackedVector2Array]) -> void:
	var dry := await _frame(yard, 1.0, Vector3(1, 0, 1))
	var wet := await _frame(yard, 1.0, Vector3(0.31, 0.94, 1))
	_expect(dry.size() == 2 and wet.size() == 2, "Ветер и дождь не должны менять число вымпелов")
	if errors.failed: return
	var tip := Standards.STEPS
	for i in 2:
		var rest := calm[i][tip]
		var damp := wet[i][tip].distance_to(rest)
		_expect(damp > 0 and damp < dry[i][tip].distance_to(rest),
				"При том же порыве намокшая ткань должна отклоняться слабее")
	_expect(dry[0][tip] - calm[0][tip] != dry[1][tip] - calm[1][tip],
			"Порыв должен добираться до второго вымпела с задержкой")


func _silhouette() -> void:
	for frame in 90:
		var cloth := Standards._outline(Vector2.ZERO, frame * TAU / 90, 1.0)
		_expect(cloth[0] == Vector2.ZERO and cloth[-1] == Vector2(0, 35),
				"На ветру крепления не должны смещаться")
		for j in range(1, Standards.STEPS + 1):
			var top := cloth[j]
			var bottom := cloth[-1 - j]
			_expect(top.x > cloth[j - 1].x and bottom.x > cloth[-j].x and top.y < bottom.y,
					"Складки не должны выворачивать полотно")
			_expect(top.x <= 38 and bottom.x <= 43 and top.y >= -2 and bottom.y <= 38,
					"Свободный край должен оставаться в пределах старого вымпела")


func _insignia() -> void:
	var original := Standards.Yard.DRILL.get_image()
	var patch := Standards._insignia.get_image()
	_expect(patch != null and patch.has_mipmaps(), "В общем плане нужны уменьшенные копии знака")
	if errors.failed: return
	var frame := Rect2i(Vector2i.ZERO, original.get_size())
	_expect(patch.get_size() == original.get_size()
			and patch.get_region(frame).get_data() == original.get_region(frame).get_data(),
			"Нашивка должна сохранять исходный знак целиком")


func _badge() -> void:
	for frame in 90:
		var cloth := Standards._outline(Vector2.ZERO, frame * TAU / 90, 1.0)
		var previous := 0.0
		for j in range(Standards.MARGIN, Standards.STEPS - Standards.MARGIN + 1):
			var center := Standards._badge_center(cloth, j)
			_expect(center.x > previous and Geometry2D.is_point_in_polygon(center - Standards.HALF_BADGE, cloth)
					and Geometry2D.is_point_in_polygon(center + Standards.HALF_BADGE, cloth),
					"Знак должен оставаться целиком на ткани без переворота и выхода за вырез")
			previous = center.x
