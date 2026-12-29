extends SceneTree

const Gallery := preload("res://studio/design/gallery.gd")
const Contract := preload("res://verification/design_contract.gd")
const UI := preload("res://studio/design/ui.gd")
const Forge := preload("res://r02/forge/forge.tscn")
const SIZES := [Vector2i(740,720),Vector2i(1280,720),Vector2i(1710,1040),Vector2i(725,620)]
const NAMES := ["elements","form","compare","catalog","cost","confirm"]
var view := SubViewport.new()
var failed := false
var sample := ""

class Errors extends Logger:
	var failed := false

	func _log_error(_fn, _file, _line, _code, _reason, _notify, kind, _traces) -> void:
		if kind != ERROR_TYPE_WARNING: failed = true

var errors := Errors.new()

func _initialize() -> void:
	OS.add_logger(errors)
	_run.call_deferred()

func _finalize() -> void:
	OS.remove_logger(errors)

func _expect(condition: bool, clue: String) -> void:
	if not condition:
		failed = true
		push_error(sample + " · " + clue)

func _run() -> void:
	create_timer(45).timeout.connect(func(): quit(1))
	var capture := OS.get_cmdline_user_args().has("capture")
	if capture:
		var home := OS.get_environment("HOME")
		if DisplayServer.get_name() == "headless" or not home.begins_with("/private/tmp/gl-") \
				or not OS.get_user_data_dir().begins_with(home + "/") or not root.unfocusable \
				or AudioServer.get_driver_name() != "Dummy":
			push_error("Для снимков нужны изолированный HOME и окно без фокуса.")
			quit(1)
			return
		DirAccess.make_dir_recursive_absolute("user://samples")
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.handle_input_locally = true
	view.size_2d_override_stretch = true
	root.add_child(view)
	view.notify_mouse_entered()
	for screen: Vector2i in SIZES:
		for zoom: float in [1.0,1.25]:
			if screen.x == 725 and zoom > 1: continue
			view.size = screen
			view.oversampling_override = zoom
			view.size_2d_override = Vector2i(Vector2(screen)/zoom)
			var gallery := Gallery.new()
			view.add_child(gallery)
			await _settle()
			for i in NAMES.size():
				sample = "%dx%d-%d-%s" % [screen.x,screen.y,roundi(zoom * 100),NAMES[i]]
				if i == 0:
					_check_controls(gallery.page)
					if capture: await _save()
					continue
				var dialog := gallery.show_case(i-1)
				if i == 1:
					var field := dialog.body.get_child(1) as LineEdit
					field.text = "Арина Север"
					field.text_changed.emit(field.text)
					field.deselect()
					field.caret_column = field.text.length()
				await _settle()
				var bounds := dialog.sheet.get_global_rect()
				_expect(Rect2(Vector2.ZERO,gallery.size).encloses(bounds), "Окно должно помещаться в рабочую область · dialog.gd")
				_expect(bounds.size.x <= dialog._limit, "Ширина окна · UI.FORM/CHOICE/LIST")
				_expect(dialog.scroll.get_h_scroll_bar().max_value <= bounds.size.x+1,
					"Содержимое не должно выходить по ширине · dialog.gd")
				_expect(dialog.is_ancestor_of(view.gui_get_focus_owner()), "Начальный фокус должен быть в окне")
				if dialog.cancel:
					var style := Contract.inspect_button(dialog.cancel,"primary" if i >= 4 else "normal")
					style.append_array(Contract.inspect_button(dialog.action,"danger" if i >= 4 else "primary"))
					_expect(style.is_empty()," · ".join(style))
					_expect(dialog.cancel.size.y == dialog.action.size.y and absf(dialog.cancel.size.x-dialog.action.size.x) <= 1,
						"Пара действий должна делить ширину поровну · dialog.actions")
				if i >= 4:
					_expect(dialog.cancel.has_focus(), "Опасная операция должна начинаться с отмены")
				_check_controls(dialog)
				if capture: await _save()
				dialog.close()
				await process_frame
				_expect(gallery.entries[i-1].has_focus(), "Выход должен вернуть фокус")
			var prefix := "%dx%d-%d" % [screen.x,screen.y,roundi(zoom * 100)]
			if screen.x != 725:
				await _supplies(gallery,prefix,zoom,capture)
				await _signs(gallery,prefix,capture)
				await _construction(gallery,prefix,capture)
			sample = prefix + "-room"
			var room := gallery.show_room(gallery.entries[0])
			await _settle()
			var issues := Gallery.Room.check(room.size,room.header.get_rect(),
				room.panorama.get_rect(),room.service.get_rect())
			_expect(issues.is_empty(), " · ".join(issues))
			_check_controls(room)
			var order := room.details.get_child(-1) as Button
			_expect(room.service.get_global_rect().encloses(order.get_global_rect()),
				"Интерьер · главное действие должно быть видно без прокрутки")
			if capture: await _save()
			gallery.free()
			if screen.x != 725: await _forge(prefix)
	failed = failed or errors.failed
	if not failed: print("DESIGN_GALLERY_OK 7 × 7 · 6 × (3 запаса + 3 вида двора + стройка + кузница)")
	quit(1 if failed else 0)

func _settle() -> void:
	for frame in 6: await process_frame

func _check_controls(area: Control) -> void:
	for node in area.find_children("*","Control",true,false):
		if not node.is_visible_in_tree() or not (node is Label or node is Button): continue
		var minimum: Vector2 = node.get_combined_minimum_size()
		var rect: Rect2 = node.get_global_rect()
		_expect(rect.size.x >= minimum.x and rect.size.y >= minimum.y, "%s · минимальный размер" % node.name)
		if node is Button:
			_expect(rect.size.y >= UI.HIT, "%s · цель от UI.HIT" % node.name)
		var parent := node.get_parent()
		while parent != area:
			if parent is ScrollContainer:
				var clip: Rect2 = parent.get_global_rect()
				_expect(rect.position.x >= clip.position.x - 1 and rect.end.x <= clip.end.x + 1,
					"%s · проверьте ширину строки в %s" % [node.name,parent.name])
			parent = parent.get_parent()

func _save() -> void:
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	_expect(image.get_size() == view.size, "Размер снимка должен совпадать с окном")
	_expect(image.save_png("user://samples/" + sample + ".png") == OK, "Ошибка записи снимка")

func _tap(button: Button) -> void:
	var point := button.get_global_rect().get_center()
	for down in [true,false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.global_position = point
		event.pressed = down
		view.push_input(event,true)

func _key(code: Key) -> void:
	for down in [true,false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		view.push_input(event,true)

func _supplies(gallery: Gallery, prefix: String, zoom: float, capture: bool) -> void:
	sample = prefix + "-stock"
	gallery.yard.grab_focus()
	_key(KEY_ENTER)
	await _settle()
	var scene := gallery.get_child(-1) as Gallery.Supplies
	_expect(scene != null, "Панель двора должна открыться по Enter")
	if scene == null: return
	var bar := scene.bar
	var requests := []
	bar.land_requested.connect(func(index): requests.append(index))
	for i in scene.CASES.size():
		sample = prefix + "-stock-" + str(i)
		_tap(scene.options.get_child(i))
		await _settle()
		_strip_geometry(scene,zoom)
		_expect(scene.summary.get_theme_font_size("font_size") == 16 and scene.note.get_theme_font_size("font_size") == 14,
			"Подпись и пояснение должны сохранять 16/14")
		_expect(not bar.rates.gold.visible and bar.rates.gold.text.is_empty(), "Золото без ставки не должно показывать 0/мин")
		_expect(bar.lands.text == "Земли" and bar.all.text == "Все ресурсы", "Постоянные входы должны совпадать с двором")
		if capture: await _save()
		if i == 0:
			_expect(bar.guard_count.text == "В карауле 1" and bar.busy_count.text == "Занято 1" and bar.free_count.text == "Свободно 1",
				"Караул должен учитываться в занятости один раз")
			_expect(bar.amounts.alloy.visible and bar.data.stocks.alloy == "4", "Открытый сплав должен иметь запас")
			_expect(bar.cells.wood.visible and bar.rates.wood.text == "+12/мин", "У леса должна быть ненулевая ставка")
			_tap(bar.cells.wood)
			await _settle()
			_expect(requests == [0] and scene.lands.visible and scene.lands._index == 0 and scene.lands._map.detail == 0,
				"Ячейка должна открыть свой участок")
			_land_geometry(scene.lands)
			_key(KEY_ESCAPE)
			_expect(not scene.lands.visible and bar.lands.has_focus(), "Esc из участка возвращает к кнопке земель")
		elif i == 1:
			_expect(bar.guard_count.text == "В карауле 0" and not bar.rates.wood.visible,
				"Без караула должна исчезнуть ставка, но не известный счётчик")
			_expect(bar.planned.alloy.visible and not bar.amounts.alloy.visible and "Закрыто" in bar.cells.alloy.accessibility_name,
				"Закрытый сплав должен показывать причину вместо числа")
		else:
			_expect(not bar.guard_count.visible and bar.free_count.text == "Свободно —", "Пропуск данных нельзя выдавать за ноль")
		bar.lands.grab_focus()
		_key(KEY_ENTER)
		await _settle()
		_expect(requests[-1] == -1 and scene.lands.visible and scene.lands._index == -1,
			"Кнопка «Земли» должна открывать обзор даже без данных")
		if i == 2: _expect(scene.lands._retry.has_focus(), "При отсутствии данных нужен путь к обновлению")
		else: _land_geometry(scene.lands)
		_key(KEY_ESCAPE)
		_expect(bar.lands.has_focus(), "После выхода нужен фокус на «Земли»")
		_tap(bar.all)
		await _settle()
		_expect(scene.ledger.visible and scene.ledger.back.has_focus(), "«Все ресурсы» должны открыть ведомость")
		if i == 0:
			_expect("В карауле 1" in scene.ledger.body.get_parsed_text(), "В компактном режиме караул доступен в списке")
		if i == 1:
			_expect("Закрыто" in scene.ledger.body.get_parsed_text(), "Причина закрытия доступна и вне полосы")
			# Вторая ячейка после закрепления ссылается на участок № 2, а не на позицию в полосе.
			scene.ledger._choose(scene.ledger.Ledger.NAMES.keys().find("wheat")+1)
			_tap(scene.ledger._pin)
		_key(KEY_ESCAPE)
		_expect(not scene.ledger.visible and bar.all.has_focus(), "Возврат к ведомости должен сохранить источник")
		if i == 1:
			_expect(bar.cells.wheat.visible and bar.order()[1] == "wheat", "Закреплённая ячейка должна остаться на полосе")
			_tap(bar.cells.wheat)
			_expect(requests[-1] == 2 and scene.lands._index == 2, "Индекс участка должен приходить из home.lands.plots")
			_key(KEY_ESCAPE)
			_key(KEY_ESCAPE)
			_expect(bar.lands.has_focus(), "Из закреплённой ячейки фокус должен вернуться на «Земли»")
	_key(KEY_ESCAPE)
	await _settle()
	_expect(gallery.yard.has_focus(), "Возврат из образца должен восстановить фокус в галерее")

func _signs(gallery: Gallery, prefix: String, capture: bool) -> void:
	sample = prefix + "-signs"
	gallery.signs.grab_focus()
	_key(KEY_ENTER)
	await _settle()
	var scene := gallery.get_child(-1) as Gallery.Signs
	_expect(scene != null, "Образец вывесок должен открыться через Enter")
	if scene == null: return
	_expect(scene.doors.store.has_focus(), "Первый фокус на складе")
	_key(KEY_ENTER)
	_expect(scene.note.text == "Склад", "Enter должен выбрать вход без перехода в игру")
	var screen := Rect2(Vector2.ZERO,scene.size)
	for i in scene.WEATHER.size():
		sample = prefix + "-signs-" + str(i)
		if i: _tap(scene.weather)
		await _settle()
		_expect(scene.panorama.weather == scene.WEATHER[i], "Переключите освещение реальной панорамы")
		for control: Control in [scene.weather, scene.back, scene.zoom, scene.note]:
			_expect(screen.encloses(control.get_global_rect()), "Пульт образца должен быть видим")
		for button: Button in scene.doors.buildings:
			var rect := button.get_global_rect()
			_expect(screen.encloses(rect) and not rect.intersects(scene.weather.get_global_rect()),
				"Образец не должен заслонять " + button.text)
			_tap(button)
			_expect(scene.note.text == button.text and button.has_focus(), "Щелчок по вывеске " + button.text)
		if capture: await _save()
	_key(KEY_ESCAPE)
	await _settle()
	_expect(gallery.signs.has_focus(), "Esc должен вернуть фокус к образцу вывесок")

func _construction(gallery: Gallery, prefix: String, capture: bool) -> void:
	sample = prefix + "-construction"
	gallery.building.grab_focus()
	_key(KEY_ENTER)
	await _settle()
	var scene := gallery.get_child(-1) as Gallery.Construction
	_expect(scene != null, "Образец строительства должен открыться через Enter")
	if scene == null: return
	var room := scene.room
	var issues := Gallery.Room.check(room.size,room.header.get_rect(),
		room.panorama.get_rect(),room.service.get_rect())
	_expect(issues.is_empty(), " · ".join(issues))
	for i in 2:
		_tap(room.tabs[i])
		await _settle()
		_expect(room.heading.text == scene.NAMES[i], "Вкладка должна выбирать показанную работу")
		_expect(room.service.get_global_rect().encloses(room.action.get_global_rect()),
			"Цена и действие должны быть видны вместе")
		_expect(room.panorama.get_global_rect().encloses(room.site.marker.get_global_rect()),
			"Место стройки должно оставаться в панораме")
		if capture:
			sample = prefix + "-site-" + str(i)
			await _save()
	_tap(room.action)
	await _settle()
	_expect(scene.confirmation.cancel.has_focus(), "Оплата стройки должна начинаться с отмены")
	_expect(Rect2(Vector2.ZERO,room.size).encloses(scene.confirmation.sheet.get_rect()), "Смета за краем окна")
	_tap(scene.confirmation.action)
	await _settle()
	_expect(room.site.seconds.visible and room.site.is_processing() and scene.amounts == [3,0],
		"Вместе с оплатой должны появиться леса с обратным отсчётом")
	_expect(room.panorama.get_global_rect().encloses(room.site.seconds.get_global_rect())
			and room.service.get_global_rect().encloses(room.action.get_global_rect()),
		"Счётчик и помощь должны быть видны вместе")
	if capture:
		sample = prefix + "-working"
		await _save()
	_key(KEY_ESCAPE)
	await _settle()
	_expect(gallery.building.has_focus(), "Выход со стройки должен вернуть фокус в галерею")

func _land_geometry(screen: Gallery.Supplies.Lands) -> void:
	var header: Rect2 = screen._header.get_parent().get_global_rect()
	var map := screen._map.get_global_rect()
	var dock: Rect2 = screen._dock.get_parent().get_global_rect()
	_expect(map.position.y >= header.end.y and map.end.y <= dock.position.y and map.size.x == screen.size.x,
		"Земли · панорама между шапкой и действиями должна занимать всю ширину")
	var occupied: Array[Rect2] = []
	for mark: Button in screen._map.marks:
		var expected := screen._map.detail < 0 or mark==screen._map.marks[screen._map.detail]
		_expect(mark.is_visible_in_tree()==expected, "Земли · в деталях видна только выбранная метка, на карте все")
		if not expected: continue
		var rect := mark.get_global_rect()
		_expect(map.encloses(rect) and rect.size.y >= UI.HIT, "Земли · метка не должна уходить за край")
		for other in occupied:
			_expect(not rect.intersects(other), "Земли · метки не должны перекрываться")
		occupied.append(rect)
	for button in [screen._guard,screen._recall,screen._improve]:
		if button.is_visible_in_tree():
			_expect(dock.encloses(button.get_global_rect()), "Земли · действие за краем панели")

func _strip_geometry(scene: Gallery.Supplies, zoom: float) -> void:
	var bar := scene.bar
	var visible := Rect2(Vector2.ZERO,scene.size)
	var actual := bar.get_global_rect()
	_expect(visible.grow(1).encloses(actual) and absf(actual.size.x - scene.size.x) < 1,
		"Полоса должна занимать ширину двора")
	_expect(bar.size == Vector2(1280,88), "Панель должна сохранять размер холста двора")
	for node in [scene.back,scene.options,scene.summary,scene.note]:
		_expect(visible.encloses(node.get_global_rect()) and not actual.intersects(node.get_global_rect()),
			"Элементы управления примером должны помещаться под полосой")
	var previous := Rect2()
	var count := 0
	for button: Button in bar.buttons():
		if not button.visible: continue
		var rect := button.get_global_rect()
		_expect(actual.encloses(rect) and not previous.intersects(rect) and rect.size.y * zoom >= 39.99,
			"Границы целей полосы · " + button.name)
		if button in bar.cells.values(): count += 1
		previous = rect
		var regions: Array[Rect2] = []
		for child in button.get_children():
			if not child is Control or not child.visible: continue
			var bounds: Rect2 = child.get_rect()
			for region in regions:
				_expect(not region.intersects(bounds.grow(-1)), "Пересечение в ячейке " + button.name)
			regions.append(bounds)
			if child is Label and child.visible:
				_expect(rect.grow(1).encloses(child.get_global_rect()) and bar._width(child, child.text) <= child.size.x + 1,
					"Подпись должна помещаться · " + button.name)
	_expect(count >= (10 if view.size.x == 1710 else 8 if view.size.x == 1280 else 2), "Потеря видимых ячеек")
	_expect(bar.lands.get_theme_font_size("font_size") == roundi(16*bar.unit) and
		bar.titles.gold.get_theme_font_size("font_size") == ceili(14*bar.unit), "Роли полосы должны масштабироваться от 16/14")
	_expect(bar.guard_count.visible == (bar.unit <= 1.35 and not bar.guard_count.text.is_empty()), "Караул · компактное состояние")

func _forge(prefix: String) -> void:
	sample = prefix + "-forge"
	var forge = Forge.instantiate()
	view.add_child(forge)
	forge.present({"id":"1","item_id":"1","owner_id":"1","name":"Меч","quality":"Серый",
		"details":"Урон 5","rank":"+0","property":"","reduced_motion":true,
		"sharpen":{"allowed":true,"token":"preview","summary":"Заточка до +1","confirm":"Применить",
			"consequence":"Обычный удар станет сильнее.","limit":"Предел +3",
			"resources":[["Золото","3","5","2"],["Металл","2","2","0"]],"stats":[["Обычный удар","5","6"]]}})
	await _settle()
	var issues := Gallery.Room.check(forge.size,forge._head.get_rect(),forge._room.get_rect(),forge._desk.get_rect())
	_expect(issues.is_empty()," · ".join(issues))
	var action: Button = forge._review
	var quote: Control = forge.get_node("Forecast")
	var gap := action.position.y - quote.get_rect().end.y
	_expect(action.visible and not action.disabled and forge._desk.get_rect().encloses(action.get_rect()),
		"Главное действие кузницы должно быть доступно в панели услуг")
	_expect(gap >= 0 and gap <= UI.BLOCK, "Смета и главное действие кузницы разошлись · layout.gd")
	forge.free()
