extends "res://verification/desktop_entry.gd"

# Автономные позы для QA. Не создаём кампанию и не читаем профиль.
const Page := preload("res://studio/chapters/page.gd")
const Outdoors := preload("res://studio/outdoors.gd")
const LEFT_TOP := Vector2(0.02, 0.02)
const RIGHT_BOTTOM := Vector2(0.98, 0.98)
const CENTER := Vector2(0.5, 0.5)


static func frame_chapter(page: Page) -> void:
	page.set_parallax(false)
	page.face.hide()
	page.board.show()
	# Размер игрового поля из Page без боковых подписей и данных кампании.
	var gutter := 12 if page.size.x < 1030 else 24
	var panel := 282 if page.size.x < 1030 else 356
	page.field.size = page.size - Vector2(3 * gutter + panel + 36, gutter + 209)
	page.field.position = ((page.size - page.field.size) * 0.5).floor()
	page.field.chart(0, 0, 1, 1, 0, [])
	page.set_parallax(true)


static func pose_chapter(page: Page, fraction: Vector2) -> void:
	var land := page.field.land
	var motion := InputEventMouseMotion.new()
	motion.position = land.get_global_transform_with_canvas() * (land.size * fraction)
	page._input(motion)
	page._parallax.advance(1.0)
	page.field.relief.look(page._parallax.shift)


static func frame_terrace(yard: Outdoors) -> void:
	yard.set_parallax(false)
	yard.set_place(1, true)
	yard.present_home({}, true)
	yard.set_weather(Outdoors.Weather.FAIR)
	yard.set_time(240.0)
	yard.frame_yard(Outdoors.yard_transform(1.0, yard.get_viewport_rect().size))
	yard.set_parallax(true)


static func pose_terrace(yard: Outdoors, fraction: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = yard.get_viewport_rect().size * fraction
	yard._input(motion)
	# Не продвигаем часы погоды и фазу отражения между кадрами.
	yard._terrace.advance(1.0)


func _run() -> void:
	var yard: Outdoors = preload("res://studio/outdoors.tscn").instantiate()
	var page := Page.new()
	page.hide()
	root.add_child(yard)
	root.add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for wh in [Vector2i(1710, 1040), Vector2i(1710, 1107)]:
		for ratio in [1.0, 1.25]:
			root.size = wh
			root.content_scale_factor = ratio
			yard.show()
			await process_frame
			await process_frame
			frame_terrace(yard)
			if not _terrace_camera(yard) or not _terrace_exit(yard): return
			yard.hide()
			page.show()
			await process_frame
			await process_frame
			frame_chapter(page)
			if not _chapter_pose(page) or not _chapter_supports(page): return
			if not _chapter_exit(page): return
	if not _check(not errors.failed, "Отрисовка фона должна завершиться без ошибок"): return
	print("GL_SCENERY_PARALLAX_OK")
	quit(0)


func _terrace_camera(yard: Outdoors) -> bool:
	var far: ShaderMaterial = yard.get_node("B/Distance").material
	var base: Node2D = yard.get_node("B/Structure")
	var fabric: Node2D = yard.get_node("B/Fabric")
	for zoom in [0.8, 1.0, 2.0]:
		yard.set_parallax(false)
		var view := Outdoors.yard_transform(zoom, yard.get_viewport_rect().size)
		yard.frame_yard(view)
		yard.set_parallax(true)
		var support := base.global_transform
		var cloth := fabric.global_transform
		pose_terrace(yard, RIGHT_BOTTOM)
		var right := yard._terrace.shift
		var pixels := (root.get_final_transform() * view).basis_xform(right * Outdoors.Geometry.FRAME)
		if not _check(pixels.is_equal_approx(Vector2(12, 4)) and far.get_shader_parameter(&"parallax") == right,
				"Даль террасы должна соблюдать экранный предел при каждом увеличении"): return false
		pose_terrace(yard, LEFT_TOP)
		if not _check(yard._terrace.shift.is_equal_approx(-right) and yard._parallax.shift == Vector2.ZERO
				and support == base.global_transform and cloth == fabric.global_transform,
				"Смена края не должна смещать опоры или включать двор"): return false
		pose_terrace(yard, CENTER)
		var moved := view
		moved.origin -= Vector2(16, 8)
		yard.frame_yard(moved)
		yard.advance(0.04)
		if not _check(yard._terrace.shift.x > 0 and yard._terrace.shift.x < right.x
				and yard.transform == moved, "Камера должна плавно сдвинуть даль относительно опор"): return false
		yard.frame_yard(view)
		yard.advance(1.0)
		if not _check(yard._terrace.shift == Vector2.ZERO, "Возврат камеры должен убрать смещение"): return false
	return true


func _terrace_exit(yard: Outdoors) -> bool:
	pose_terrace(yard, LEFT_TOP)
	var extreme := yard._terrace.shift.length()
	yard.set_place(0)
	yard.advance(0.08)
	if not _check(not yard.is_processing_input() and yard._terrace.shift.length() < extreme
			and yard._terrace.shift != Vector2.ZERO, "При уходе с террасы сдвиг должен плавно гаснуть"): return false
	yard.advance(1.0)
	yard.set_place(1)
	yard.advance(0.08)
	pose_terrace(yard, RIGHT_BOTTOM)
	yard.advance(1.0)
	if not _check(yard._terrace.shift == Vector2.ZERO and yard.is_processing_input(),
			"Переход не должен запоминать старый указатель"): return false
	pose_terrace(yard, RIGHT_BOTTOM)
	yard.set_reduced_motion(true)
	pose_terrace(yard, LEFT_TOP)
	if not _check(not yard.is_processing_input() and yard._terrace.shift == Vector2.ZERO,
			"Снижение движения должно немедленно остановить террасу"): return false
	yard.set_reduced_motion(false)
	pose_terrace(yard, RIGHT_BOTTOM)
	yard.hide()
	yard.show()
	yard.advance(1.0)
	return _check(yard._terrace.shift == Vector2.ZERO, "После скрытия терраса должна открыться без сдвига")


func _chapter_pose(page: Page) -> bool:
	var land := page.field.land
	var material := land.material as ShaderMaterial
	var marks: Array[Rect2] = []
	for b: Button in page.field.layer.get_children():
		marks.append(b.get_global_rect())
	var goal := page.field.goal
	var at := land.get_global_transform_with_canvas() * (land.size * RIGHT_BOTTOM)
	page._point_parallax(at)
	page._parallax.advance(0.02)
	var first := page._parallax.shift
	page._parallax.advance(1.0)
	var rest := page._parallax.shift
	var frame := root.get_final_transform() * land.get_global_transform_with_canvas()
	if not _check(first.x > 0 and first.x < rest.x and first.y > 0 and first.y < rest.y
			and frame.basis_xform(rest * land.size).is_equal_approx(Vector2(8, 3)),
			"Панорама должна плавно дойти до экранного предела"): return false
	page._parallax.advance(1.0)
	if not _check(page._parallax.shift == rest and material.get_shader_parameter(&"parallax") == rest,
			"В покое фон не должен дрейфовать"): return false
	pose_chapter(page, LEFT_TOP)
	if not _check(page._parallax.shift.is_equal_approx(-rest) and page.field.goal == goal,
			"Обратное движение не должно менять цель"): return false
	for b: Button in page.field.layer.get_children():
		if not _check(marks[b.get_index()] == b.get_global_rect(), "Области нажатия должны оставаться на месте"): return false
	pose_chapter(page, CENTER)
	return _check(page._parallax.shift == Vector2.ZERO, "В центре должен быть исходный рисунок")


func _chapter_supports(page: Page) -> bool:
	var field := page.field
	var material := field.land.material as ShaderMaterial
	var band: Vector2 = material.get_shader_parameter(&"still_band")
	var top := band.x * field.size.y
	var bottom := band.y * field.size.y
	for point in field.land.trail.curve.get_baked_points():
		var y: float = point.y * field.land.stretch().y
		if not _check(y >= top and y <= bottom, "Все изгибы пути должны лежать в неподвижной полосе"): return false
	for b: Button in field.layer.get_children():
		if not _check(b.position.y >= top and b.get_rect().end.y <= bottom,
				"Полоса должна целиком защищать кнопки"): return false
	return _check(band.x > 0.16 and band.y < 0.84, "С обеих сторон пути должно оставаться место для движения")


func _chapter_exit(page: Page) -> bool:
	pose_chapter(page, RIGHT_BOTTOM)
	page.set_parallax(false)
	pose_chapter(page, LEFT_TOP)
	if not _check(page._parallax.shift == Vector2.ZERO, "Переключатель должен вернуть исходную панораму"): return false
	page.set_parallax(true)
	pose_chapter(page, RIGHT_BOTTOM)
	pose_chapter(page, Vector2(1.05, 0.5))
	if not _check(page._parallax.shift == Vector2.ZERO, "При уходе за поле фон должен вернуться в центр"): return false
	pose_chapter(page, RIGHT_BOTTOM)
	page.hide()
	pose_chapter(page, LEFT_TOP)
	return _check(page._parallax.shift == Vector2.ZERO, "Скрытая панорама не должна сохранять сдвиг")
