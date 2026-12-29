extends "res://verification/desktop_layout.gd"

# Точки на исходном yard.png, независимо от размеров кнопок и их областей.
const SOURCE := Vector2(1672, 940)
const PAINT := {
	"tavern":[Vector2(1152, 299), Vector2(1148, 390)], # дверь и ступени
	"bag":[Vector2(937, 418), Vector2(861, 396), Vector2(879, 325)], # мешки, окно и крыша
	"gear":[Vector2(1454, 420), Vector2(1414, 465)], # горн и наковальня
	"chapters":[Vector2(1155, 800), Vector2(1078, 791), Vector2(1230, 789)], # арка и стойки
}
var camera := home._panorama


func _point(pixel: Vector2) -> Vector2:
	return camera.view * (pixel * Geometry.FRAME / SOURCE)


func _move(point: Vector2, held := false) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = root.get_final_transform() * point
	motion.global_position = motion.position
	if held: motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(motion)


func _building(op: String) -> void:
	var sign: Button = doors.actions[op]
	var center: Vector2 = PAINT[op][0]
	camera.pan((_point(center) - camera.frame * 0.5) / 32.0)
	for pixel: Vector2 in PAINT[op]:
		var point := _point(pixel)
		# Вблизи ворот их вывеска у нижней кромки может попасть поверх лестницы.
		if op == "tavern" and doors.gate.get_global_rect().has_point(point):
			_hit(point, "chapters")
			camera.pan(Vector2(0, 3))
			point = _point(pixel)
		_move(point)
		_expect(root.gui_get_hovered_control() == sign and sign.is_hovered()
				and sign.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND and sign.text in sign.accessibility_name,
				"наведение на %s должно выделять %s при %s × %s, масштаб %s" % [
					pixel, op, root.size, root.content_scale_factor, home._zoom])
		_hit(point, op)
	_hit(sign.get_global_rect().get_center(), op)
	sent.clear()
	_key(KEY_ENTER)
	_expect(sent == [op], "клавиатура и фасад должны открывать один вход " + op)


func _drag(op: String) -> void:
	var point := _point(PAINT[op][0])
	var before := camera.view
	var delta := Vector2(21, 0) if before.origin.x < -24 else Vector2(-21, 0)
	sent.clear()
	_mouse(point, true)
	_move(point + delta, true)
	_expect(camera.view != before, "за дверь можно перетаскивать двор " + op)
	_move(point, true)
	_mouse(point, false)
	_expect(sent.is_empty() and camera.view.is_equal_approx(before), "возврат мыши не должен открывать " + op)
	_mouse(point, true)
	_mouse(point, false, true)
	_expect(sent.is_empty(), "отмена на двери " + op)
	_mouse(point, true)
	_mouse(point + delta, false)
	_expect(sent.is_empty(), "смещение при отпускании без промежуточного кадра " + op)


func _paving() -> void:
	home._center(1.0)
	home._process(1.0)
	var sign := doors.store.get_global_rect()
	_hit(Vector2(sign.get_center().x, sign.end.y + 3), "bag")
	sent.clear()
	for pixel in [Vector2(1150, 521), Vector2(1140, 451), Vector2(930, 475), Vector2(1299, 349)]:
		var point := _point(pixel)
		_move(point)
		_expect(root.gui_get_hovered_control() == home, "фон должен оставаться свободным " + str(pixel))
		_mouse(point, true)
		_mouse(point, false)
	_expect(sent.is_empty(), "нажатие на мостовой не должно открывать здание")


func _blocked() -> void:
	var point := _point(PAINT.bag[0])
	sent.clear()
	home.set_busy(true)
	_mouse(point, true)
	_mouse(point, false)
	home.set_busy(false)
	_expect(sent.is_empty(), "занятый двор не принимает нажатие")
	home.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	_mouse(point, true)
	_mouse(point, false)
	home.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	_expect(sent.is_empty(), "модальное окно не пропускает нажатие к двери")
	home._open_sheet()
	_move(point)
	_expect(not doors.visible and root.gui_get_hovered_control() != doors.store, "меню перекрывает склад")
	_mouse(point, true)
	home._close_sheet()
	_mouse(point, false)
	_expect(sent.is_empty(), "отпускание после закрытия меню не открывает склад")
	_mouse(point, true)
	_key(KEY_F2)
	_key(KEY_ESCAPE)
	_mouse(point, false)
	_expect(sent.is_empty(), "открытие карточки прерывает нажатие на дверь")
	home._switch_place()
	_mouse(point, true)
	_mouse(point, false)
	_expect(sent.is_empty(), "на террасе входы скрыты")
	home._switch_place()


func _moved_door() -> void:
	var point := _point(PAINT.bag[0])
	sent.clear()
	_mouse(point, true)
	camera.pan(Vector2(0.5, 0))
	_mouse(point, false)
	_expect(sent.is_empty(), "движение фасада под неподвижной мышью отменяет нажатие")
	_hit(_point(PAINT.bag[0]), "bag")


func _run() -> void:
	UI.apply(home)
	root.add_child(home)
	home.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	home.requested.connect(func(op): sent.append(op))
	home.present(VIEW, true)
	for width in [1280, 740]:
		root.size = Vector2i(width, 720)
		for factor in [1.0, 1.25]:
			root.content_scale_factor = factor
			await process_frame
			for zoom in [0.8, 1.0, 1.25, 2.0]:
				home._center(zoom)
				home._process(1.0)
				for op: String in PAINT:
					_building(op)
					_drag(op)
			_paving()
			_blocked()
			_moved_door()
	var early := VIEW.duplicate()
	early.forge = false
	home.present(early, true)
	_expect(doors.smith.text == "Снаряжение", "подпись до кузницы")
	_building("gear")
	if not failed and not errors.failed:
		print("GL_YARD_BUILDINGS_OK")
	quit(1 if failed or errors.failed else 0)
