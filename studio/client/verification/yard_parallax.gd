extends "res://verification/yard_camera.gd"

const Parallax := preload("res://studio/desktop/yard/parallax.gd")
const Residents := preload("res://places/a/residents.gd")
const PARTY := {"yard":{"heroes":[{"hero_id":"1", "free":true}]}}
const CORNERS := [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]
var _planes := Parallax.Planes.new()
var _layer: Parallax
var _depth: Sprite2D


func _run() -> void:
	var studio := Node.new()
	home.name = "Home"
	studio.add_child(yard)
	studio.add_child(home)
	root.add_child(studio)
	home.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	home.requested.connect(func(op): commands.append(op))
	home.present(VIEW, true)
	yard.present_home(PARTY, true)
	_layer = yard._parallax
	_depth = yard.get_node("A/Depth")
	_planes.build()
	_check_surface()
	_check_supports()
	for window in [Vector2i(1710, 1040), Vector2i(1710, 1107)]:
		root.size = window
		for factor in [1.0, 1.25]:
			root.content_scale_factor = factor
			await process_frame
			await process_frame
			home._center(1.0)
			home._process(1.0)
			yard.set_parallax(true)
			_check_pointer()
			_check_camera()
			_check_controls()
			_check_edges()
			yard.set_parallax(false)
			if errors.failed:
				quit(1)
				return
	_check_reset()
	_check_menu()
	if not errors.failed:
		print("GL_YARD_PARALLAX_OK")
	quit(1 if errors.failed else 0)


func _point(fraction: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = root.get_final_transform() * (camera.frame * fraction)
	event.global_position = event.position
	root.push_input(event)


func _neutral() -> bool:
	return _layer.shift == Vector2.ZERO and not _layer.visible and _depth.self_modulate == Color.WHITE


func _check_pointer() -> void:
	var view := camera.view
	_point(Vector2(0.51, 0.49))
	yard.advance(1.0)
	_expect(_neutral(), "В центре мелкое движение мыши не должно двигать фон")
	_point(Vector2(0.98, 0.98))
	yard.advance(0.02)
	var first := _layer.shift
	yard.advance(1.0)
	var right := _layer.shift
	_expect(first.x > 0 and first.x < right.x and first.y > 0 and first.y < right.y,
			"Планы должны следовать за мышью плавно")
	_expect(_layer.visible and _layer.texture == _depth.texture and _depth.self_modulate.a == 0
			and _layer.material.get_shader_parameter(&"shift") == right,
			"Должна отображаться одна и та же панорама с заданным сдвигом")
	yard.advance(1.0)
	_expect(_layer.shift == right, "При неподвижном указателе не должно быть дрейфа")
	_point(Vector2(0.02, 0.02))
	yard.advance(1.0)
	_expect(_layer.shift.is_equal_approx(-right) and camera.view == view and yard.transform == view,
			"Оба края должны давать симметричный отклик без движения камеры")
	_point(Vector2.ONE * 0.5)
	yard.advance(1.0)
	_expect(_neutral(), "При возврате в центр должен остаться исходный рисунок")


func _check_camera() -> void:
	camera.pan(Vector2(2, 1))
	yard.advance(1.0)
	_expect(_layer.shift.x > 0 and _layer.shift.y > 0,
			"При движении камеры вдаль горы должны отставать от площади")
	camera.zoom(1.0, true)
	yard.advance(1.0)
	_expect(_neutral(), "Возврат камеры должен убрать смещение планов")


func _check_controls() -> void:
	_point(Vector2(0.98, 0.98))
	yard.advance(1.0)
	_sign()
	var store := home._entrances.store
	var point := store.get_global_rect().get_center()
	_button(point, true, MOUSE_BUTTON_WHEEL_UP)
	_button(point, false, MOUSE_BUTTON_WHEEL_UP)
	home._process(1.0)
	_expect(is_equal_approx(home._zoom, 1.1), "Колесо над вывеской должно менять масштаб один раз")
	var door := camera.view * store.door
	_button(door, true)
	_button(door, false)
	_expect(camera.travel == Panorama.Travel.IN, "Щелчок по двери должен начинать вход")
	_key(KEY_ESCAPE, true)
	_key(KEY_ESCAPE, false)


func _check_edges() -> void:
	var hero: Node2D = yard.get_node("Residents")._figures[0]
	for zoom in [0.8, 1.0, 2.0]:
		home._center(zoom)
		home._process(1.0)
		for corner: Vector2 in CORNERS:
			camera.pan((corner * 2.0 - Vector2.ONE) * Panorama.FRAME)
			_point(corner)
			yard.advance(1.0)
			var image := root.get_final_transform() * _depth.global_transform
			var pixels := image.basis_xform(_layer.shift).abs()
			_expect(pixels.x <= 16.01 and pixels.y <= 6.01, "Приближение не должно усиливать качание")
			_expect((image * _depth.get_rect()).grow(1).encloses(Rect2(Vector2.ZERO, root.size)),
					"В углах полотно должно полностью закрывать окно")
			_expect(hero.global_position.distance_to(camera.view * Residents.PLACES[0]) < 0.002,
					"Стопы должны оставаться на том же камне")
			for sign in home._entrances.buildings:
				_expect((sign.position + sign.anchor).distance_to(camera.view * sign.door) < 0.002,
						"Вывеска должна указывать на свой вход при любом положении камеры")


func _check_reset() -> void:
	yard.set_parallax(true)
	_point(Vector2.ONE * 0.02)
	yard.advance(0.03)
	_expect(not _neutral(), "Движение должно начаться перед отключением")
	yard.set_parallax(false)
	_expect(_neutral() and not yard.parallax_enabled, "Отключение должно сразу убирать сдвиг")
	yard.set_parallax(true)
	_point(Vector2.ONE * 0.98)
	yard.advance(0.03)
	yard.set_reduced_motion(true)
	_expect(_neutral() and yard.parallax_enabled, "Снижение движения должно сохранить выбор игрока")
	_point(Vector2.ONE * 0.02)
	camera.pan(Vector2(-4, -4))
	yard.advance(1.0)
	_expect(_neutral(), "Указатель и камера не должны обходить снижение движения")
	yard.set_reduced_motion(false)
	_point(Vector2.ONE * 0.98)
	yard.advance(1.0)
	yard.present_home({"reduced_motion":true})
	_expect(_neutral(), "Снижение движения из снимка должно сразу останавливать планы")
	yard.present_home(PARTY)
	_point(Vector2.ONE * 0.02)
	yard.advance(1.0)
	yard.hide()
	camera.pan(Vector2(-2, -2))
	yard.show()
	yard.advance(1.0)
	_expect(_neutral(), "После другого экрана не должно оставаться старой позы")
	yard.set_place(1, true)
	_point(Vector2.ONE * 0.98)
	yard.advance(1.0)
	_expect(_neutral() and yard._terrace.shift != Vector2.ZERO, "На террасе должна двигаться только её даль")
	yard.set_place(0)
	yard.advance(1.0)
	_expect(_neutral() and yard.is_processing_input(), "Двор должен открыться в нейтральной позе")


func _check_menu() -> void:
	_point(Vector2.ONE * 0.02)
	yard.advance(1.0)
	home.hide()
	_point(Vector2.ONE * 0.98)
	yard.advance(1.0)
	_expect(_neutral() and not yard.is_processing_input(), "Двор под настройками не должен следить за мышью")
	home.show()
	_point(Vector2.ONE * 0.5)
	yard.advance(1.0)
	_expect(_neutral() and yard.is_processing_input(), "Центр после настроек должен учитывать размеры холста двора")


# Проверяем данные, переданные в вершинный шейдер, без чтения кадра с GPU.
func _check_surface() -> void:
	for corner: Vector2 in CORNERS:
		var limit := (corner * 2.0 - Vector2.ONE) * Parallax.MAX_SHIFT
		var moved := _planes._points.duplicate()
		for i in moved.size():
			moved[i] += limit * _planes._weights[i]
			var p := moved[i]
			_expect(p.x >= 0 and p.x <= 1672 and p.y >= 0 and p.y <= 940,
					"Вершина не должна выходить за край картины")
		var total := 0.0
		var indices := _planes._indices
		for i in range(0, indices.size(), 3):
			var a := moved[indices[i]]
			var b := moved[indices[i + 1]]
			var c := moved[indices[i + 2]]
			var area := (b - a).cross(c - a) * 0.5
			_expect(area > 0, "При предельном сдвиге план не должен складываться")
			total += area
		_expect(absf(total - 1672.0 * 940.0) < 1.0, "Полотно должно оставаться цельным")


func _weight(pixel: Vector2) -> Vector2:
	var points := _planes._points
	var weights := _planes._weights
	var indices := _planes._indices
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		var triangle := Transform2D(points[b] - points[a], points[c] - points[a], points[a])
		var uv := triangle.affine_inverse() * pixel
		if uv.x >= -0.0001 and uv.y >= -0.0001 and uv.x + uv.y <= 1.0001:
			return weights[a] * (1.0 - uv.x - uv.y) + weights[b] * uv.x + weights[c] * uv.y
	return Vector2.INF


func _check_supports() -> void:
	var far := _weight(Vector2(517, 84))
	var mid := _weight(Vector2(520, 208))
	var near := _weight(Vector2(523, 780))
	_expect(far.x > mid.x and mid.x > 0 and near.x < 0 and far.y > mid.y and mid.y > 0 and near.y < 0,
			"Горы, холмы и ближний берег должны идти с разной скоростью по обеим осям")
	for sign in home._entrances.buildings:
		_expect(_weight(sign.door / _depth.scale).is_zero_approx(), "Рисунок под входом должен быть неподвижным")
	for point: Vector2 in Outdoors.SkyLayer.YARD_FIRES + Residents.PLACES:
		_expect(_weight(point / _depth.scale).is_zero_approx(), "Опоры жителей и огней не должны сдвигаться")
