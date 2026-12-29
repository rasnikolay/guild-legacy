extends SceneTree

# Экран получает снимки галереи. Ответ на каждое действие подаём вручную.
const Screen := preload("res://studio/construction/construction.gd")
const Preview := preload("res://studio/construction/preview.gd")
const Worksite := preload("res://studio/construction/worksite.gd")
var _sample := Preview.new()
var _screen := Screen.new()
var _room := _screen.room
var _sent: Array[Dictionary] = []
var _errors := preload("res://verification/desktop_entry.gd").Errors.new()


func _initialize() -> void:
	OS.add_logger(_errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(_errors)


func _check(ok: bool, clue: String) -> void:
	if not ok and not _errors.failed: push_error("Таймер стройки · " + clue)


func _run() -> void:
	create_timer(20).timeout.connect(func(): quit(1))
	root.add_child(_sample)
	_sample.reset()
	root.add_child(_screen)
	_screen.requested.connect(func(request: Dictionary): _sent.append(request))
	root.notify_mouse_entered()
	_hammer()
	for dims in [Vector2i(1710, 1040), Vector2i(1710, 1107)]:
		root.size = dims
		for zoom in [1.0, 1.25]:
			root.content_scale_factor = zoom
			for index in 2:
				await _exercise(index)
				if _errors.failed:
					quit(1)
					return
	print("GL_WORK_CLOCK_OK")
	quit()


func _hammer() -> void:
	var image := Image.new()
	_check(image.load_svg_from_string(Worksite.HAMMER) == OK, "Значок должен загружаться без импорта")
	var gold := 0
	for y in image.get_height():
		for x in image.get_width():
			var pixel := image.get_pixel(x, y)
			if pixel.a > 0.8 and pixel.r > 0.8 and pixel.g > 0.55 and pixel.b < pixel.g:
				gold += 1
	_check(gold > 50 and _room.site.seconds.icon != null
			and _room.site.seconds.icon.get_size() == Vector2(image.get_size()), "На таймере нужен золотой молоток")


func _reply(index: int, left: int, writable := true) -> void:
	_sample._generation += 1
	_sample.remaining[index] = left
	_sample.built[index] = left == 0
	var home := _sample.snapshot()
	if not writable:
		home.lands.works[index].can_assist = false
		home.lands.works[index].reason = "Запись недоступна."
	_check(_screen.receive({"ok":true, "home":home}, true), "Экран должен принять снимок")
	_screen._timer.stop()
	_sent.clear()
	for frame in 3: await process_frame


func _click(button: Button) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = button.get_global_rect().get_center()
		event.global_position = event.position
		event.pressed = pressed
		root.push_input(event, true)


func _clock(button: Button, index: int, left: int) -> void:
	var time := "%d с" % left
	_check(button.is_visible_in_tree() and button.text == time and button.icon == _room.site.seconds.icon
			and button.tooltip_text.is_empty() and button.accessibility_name == Preview.NAMES[index] + " · " + time,
			"На отсчёте должны остаться только молоток и время")
	var copies := 0
	for node in _room.find_children("*", "Control", true, false):
		if (node is Button or node is Label) and node.is_visible_in_tree() and time in node.text:
			copies += 1
	_check(copies == 1 and not _room.hint.visible, "Остаток не должен повторяться в панели")


func _one_order(index: int) -> void:
	var data := _screen._data
	_check(_sent == [{"op":"land", "key":data.key, "revision":data.revision,
			"order":{"action":"assist", "index":index}}] and _screen._taps == 0,
			"Одно нажатие должно отправить один приказ с текущим ключом")


func _exercise(index: int) -> void:
	_sample.remaining = [0, 0]
	_sample.built = [false, false]
	_screen.open(index)
	await _reply(index, 17)
	var clock := _room.site.seconds
	var action := _room.action
	_clock(clock, index, 17)
	_check(_room.panorama.get_global_rect().encloses(clock.get_global_rect())
			and _room.service.get_global_rect().encloses(action.get_global_rect()),
			"Обе цели должны помещаться в своих областях")
	_check(action.is_visible_in_tree() and action.icon == clock.icon and action.text.is_empty()
			and action.tooltip_text.is_empty() and action.accessibility_name.contains(Preview.NAMES[index]),
			"Кнопка панели должна сохранить доступное имя без второй подписи")
	_click(clock)
	_one_order(index)
	_check(clock.text == "17 с", "До ответа время не должно меняться")
	await _reply(index, 16)
	_clock(clock, index, 16)
	_click(action)
	_one_order(index)
	await _reply(index, 15)
	_click(_room.tabs[1 - index])
	for frame in 3: await process_frame
	_clock(_room.tabs[index], index, 15)
	_check(not clock.visible and action.icon == null, "На другом участке не должно быть молотка текущей работы")
	_click(_room.tabs[index])
	for frame in 3: await process_frame
	_check(_sent.is_empty() and _room.tabs[index].icon == null, "Возврат к стройке не должен отдавать приказ")
	_clock(clock, index, 15)
	_screen._read()
	await _reply(index, 15, false)
	_click(clock)
	_click(action)
	_check(clock.disabled and action.disabled and _sent.is_empty() and _room.hint.text == "Запись недоступна.",
			"Запрет записи должен блокировать обе цели и сохранять причину")
	_screen._read()
	await _reply(index, 1)
	action.grab_focus()
	for i in 3:
		var key := InputEventKey.new()
		key.keycode = KEY_SPACE
		key.pressed = i < 2
		key.echo = i == 1
		root.push_input(key, true)
	_one_order(index)
	await _reply(index, 0)
	_check(not clock.visible and not action.visible and _room.site.marker.visible,
			"После завершения отсчёт и кнопка должны исчезнуть")
	_screen.reset()
