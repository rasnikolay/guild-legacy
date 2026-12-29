extends "res://verification/desktop_layout.gd"

const Light := preload("res://studio/desktop/yard_light.gd")
const CLEAR := Vector2(640, 500)


func _move(point: Vector2, held := false) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = root.get_final_transform() * point
	motion.global_position = motion.position
	if held: motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(motion)


func _advance(seconds: float) -> void:
	home._process(seconds)
	doors._process(seconds)


func _hover(button: Button) -> void:
	root.gui_release_focus()
	_move(CLEAR)
	_advance(0.18)
	var light: Light = button.get_meta(&"yard_light")
	var rect := button.get_global_rect()
	_move(rect.get_center())
	_advance(0.07)
	_expect(button.is_hovered() and light.level > 0 and light.level < 1, "плавный вход " + button.name)
	var first := light.level
	_move(CLEAR)
	_advance(0.03)
	_expect(light.level > 0 and light.level < first, "разворот без скачка " + button.name)
	_move(rect.get_center())
	_advance(0.13)
	_expect(light.level == 1 and button.get_global_rect() == rect, "подсветка без сдвига " + button.name)
	button.grab_focus()
	_move(CLEAR)
	_advance(0.18)
	_expect(light.level == 1, "фокус сохраняет свет при уходе мыши " + button.name)
	root.gui_release_focus()
	_advance(0.07)
	_expect(light.level > 0 and light.level < 1, "плавный уход " + button.name)
	_advance(0.11)
	_expect(light.level == 0 and button.get_global_rect() == rect, "возврат к исходному виду " + button.name)


func _construction() -> void:
	var sign := doors.construction
	var caption: Rect2 = sign.board.expanded()
	var tip := Vector2(caption.end.x - 4, caption.get_center().y)
	var hit := sign._has_point(tip)
	_move(sign.get_global_rect().get_center())
	_advance(0.18)
	await create_timer(0.9).timeout
	_expect(sign.caption == "Стройка" and sign.light.level == 1 and sign._has_point(tip) == hit,
			"имя на табличке не должно расширять область нажатия")
	_expect(sign.accessibility_description.contains("Дом") and sign.accessibility_description.contains("Башня"),
			"обе постройки доступны для озвучивания")
	for popup in root.get_embedded_subwindows():
		_expect(not (popup is PopupPanel and popup.visible), "над стройкой не должно быть окна подсказки")


func _between_buttons() -> void:
	home.set_process(true)
	doors.set_process(true)
	var previous: Button = doors.construction
	for button: Button in [doors.store, home._settings]:
		_move(button.get_global_rect().get_center())
		await create_timer(0.23).timeout
		var before: Light = previous.get_meta(&"yard_light")
		var current: Light = button.get_meta(&"yard_light")
		_expect(root.gui_get_hovered_control() == button and before.level == 0 and current.level == 1,
				"при переходе между кнопками свет должен следовать за мышью " + button.name)
		previous = button
	home.set_process(false)
	doors.set_process(false)


func _drag() -> void:
	var point := home._panorama.view * Warehouse.DOOR
	_move(point)
	_advance(0.18)
	_expect(doors.store.light.level == 1, "при наведении на дверь светится её вывеска")
	_mouse(point, true)
	_move(point + Vector2(26, 0), true)
	_advance(0.04)
	_expect(doors.store.light.level == 0, "перетаскивание прерывает подсветку")
	_mouse(point + Vector2(26, 0), false)
	_expect(sent.is_empty(), "перетаскивание не отдаёт команду")


func _reduced(data: Dictionary) -> void:
	var quiet := data.duplicate(true)
	quiet.reduced_motion = true
	quiet.lands.works[0].remaining_secs = 12
	home.present(quiet, true)
	_move(CLEAR)
	doors.construction.grab_focus()
	_advance(0.001)
	_expect(doors.construction.light.level == 1, "при снижении движения фокус виден сразу")
	var previous := doors.construction.accessibility_description
	doors.site._received -= 1000
	_advance(0.001)
	_expect(previous != doors.construction.accessibility_description and doors.construction.tooltip_text.is_empty()
			and doors.construction.caption.ends_with(" с"), "отсчёт доступен без всплывающей подсказки")
	home._settings.grab_focus()
	_advance(0.001)
	var light: Light = home._settings.get_meta(&"yard_light")
	_expect(doors.construction.light.level == 0 and light.level == 1, "фокус сразу переходит на инструмент")
	home.set_busy(true)
	_advance(0.001)
	_expect(light.level == 0, "отключённый инструмент не подсвечивается")


func _run() -> void:
	UI.apply(home)
	root.add_child(home)
	home.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	home.requested.connect(func(op): sent.append(op))
	# Двигаем шкалу вручную, независимо от частоты кадров headless.
	home.set_process(false)
	doors.set_process(false)
	var data := VIEW.duplicate()
	data.lands = {"works":[{"index":0,"name":"Дом","built":false,"remaining_secs":0},
			{"index":1,"name":"Башня","built":false,"remaining_secs":0}]}
	for width in [1280, 740]:
		root.size = Vector2i(width, 720)
		root.content_scale_factor = 1.0 if width == 1280 else 1.25
		await process_frame
		home.present(data, true)
		home._center(1.0)
		_advance(1.0)
		for sign in doors.buildings:
			_expect(sign.tooltip_text.is_empty() and not sign.accessibility_name.is_empty()
					and not sign.accessibility_description.is_empty(), "доступное имя без подсказки " + sign.name)
			_hover(sign)
		for tool: Button in [home._buttons.saves, home._about, home._lands, home._menu, home._stocks,
				home._settings, home._weather, home._place]:
			_expect(not tool.tooltip_text.is_empty() and not tool.tooltip_text.contains("\n"), "краткая подпись " + tool.name)
			_hover(tool)
		await _construction()
		await _between_buttons()
		_drag()
		_reduced(data)
	if not failed and not errors.failed:
		print("GL_YARD_LIGHT_OK")
	quit(1 if failed or errors.failed else 0)
