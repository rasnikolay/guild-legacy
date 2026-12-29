extends "res://verification/desktop_entry.gd"

const Form := preload("res://studio/founder_name.gd")
const HOME := {"founder":"Один", "founder_id":"1", "campaign_id":"17", "revision":"29", "rename_key":"a"}
var form: Form
var area := Control.new()
var source := Button.new()
var sent: Array[Dictionary] = []


func _open() -> void:
	form = Form.new()
	form.requested.connect(func(request): sent.append(request))
	form.start(area, source, HOME)
	form.receive("founder_name", {"ok":true, "page":"home", "home":HOME})


func _type(value: String) -> void:
	form.field.text = value
	form.field.text_changed.emit(value)


func _limits() -> bool:
	for value in ["", "\t\u00a0\u3000", "два\u001fслова", "два\u007fслова", "два\u009fслова", "Я".repeat(512) + "а"]:
		_type(value)
		if not _check(form.action.disabled and form._warning.visible, "Запрещённое имя"): return false
	_type("\u2009Один\u0085")
	if not _check(form.action.disabled and not form._warning.visible, "Совпадение после trim"): return false
	_type("\u2009" + "Я".repeat(512) + "\u2029")
	return _check(not form.action.disabled and form.field.counter.text == "1024 / 1024", "Предел в байтах UTF-8")


func _fit_window() -> bool:
	_type("и".repeat(513))
	for extent in [Vector2i(740, 720), Vector2i(1280, 720), Vector2i(1600, 900)]:
		for zoom in [1.0, 1.25]:
			root.size = extent
			root.content_scale_factor = zoom
			root.content_scale_size = Vector2i(Vector2(1280, 720) * zoom)
			for i in 5: await process_frame
			var screen := root.get_final_transform()
			var bounds := Rect2(Vector2.ZERO, Vector2(extent))
			var sheet := screen * form.sheet.get_global_rect()
			if not _check(bounds.encloses(sheet), "Видимость окна %s × %s" % [extent, zoom]): return false
			var boxes: Array[Rect2] = []
			for node: Control in [form.close_button, form._owner, form._hint, form.field, form._warning, form.cancel, form.action]:
				var rect := screen * node.get_global_rect()
				if not _check(sheet.encloses(rect), "Поле или действие за пределами формы"): return false
				for other in boxes:
					if not _check(not other.intersects(rect), "Пересечение полей или подсказок"): return false
				if node is Button or node is LineEdit:
					if not _check(rect.size.y >= 39, "Высота действия %s" % rect.size.y): return false
				boxes.append(rect)
			var scale := (screen * form.field.get_global_transform()).get_scale().x
			if not _check(scale >= 0.99 and form.field.get_theme_font_size("font_size") * scale >= 17,
					"Читаемость поля %s × %s" % [extent, zoom]): return false
			print("GL_NAME_FIT ", extent, " ", zoom, " ", sheet.size.round(), " ", boxes[3].size.round(), " ", boxes[6].size.round())
	return true


func _stale_key() -> bool:
	_type("  Два  слова\u3000")
	_key(KEY_ENTER)
	form.action.pressed.emit()
	_key(KEY_ESCAPE)
	if not _check(sent == [{"op":"founder_name"}, {"op":"rename_founder", "key":"a", "revision":"29",
			"campaign_id":"17", "name":"Два  слова"}], "Только одна запись по исходному ключу"): return false
	var updated := HOME.merged({"revision":"30", "rename_key":"b", "founder":"Другой"}, true)
	form.receive("rename_founder", {"ok":false, "page":"home", "home":updated, "error":"Срок подтверждения истёк."})
	if not _check(form._warning.visible and form._warning.text.contains("истёк") and form.field.has_focus()
			and form.field.text == "  Два  слова\u3000", "Сохранить черновик после отказа"): return false
	_key(KEY_ENTER)
	if not _check(sent.size() == 3 and sent.back() == {"op":"founder_name"}, "После отказа только чтение"): return false
	form.receive("founder_name", {"ok":true, "page":"home", "home":updated})
	if not _check(sent.size() == 3 and form._owner.text.contains(updated.founder) and form.field.text == "  Два  слова\u3000",
			"Новые данные без автоматического согласия"): return false
	_key(KEY_ENTER)
	return _check(sent.back() == {"op":"rename_founder", "key":"b", "campaign_id":"17", "revision":"30",
			"name":"Два  слова"}, "Явное сохранение по новому ключу")


func _run() -> void:
	root.add_child(area)
	area.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	area.add_child(source)
	source.grab_focus()
	_open()
	await process_frame
	if not _check(form.field.has_focus() and area.mouse_behavior_recursive == Control.MOUSE_BEHAVIOR_DISABLED,
			"Фокус внутри формы"): return
	if not _limits() or not await _fit_window() or not _stale_key(): return
	form.refresh_live(HOME)
	if not _check(form._warning.text.contains("Зал") and form.field.text == "  Два  слова\u3000", "Окончание зала"): return
	_key(KEY_ESCAPE)
	if not _check(sent.back() == {"op":"home"}, "Отмена без записи"): return
	form.finish()
	if not _check(source.has_focus(), "Возврат фокуса после отмены"): return
	_open()
	_type("Черновик")
	form.refresh_live(HOME.merged({"campaign_id":"18"}, true))
	if not _check(not form.visible and source.has_focus() and sent.back() == {"op":"founder_name"},
			"Чужая кампания закрывает форму без записи"): return
	print("GL_FOUNDER_NAME_OK")
	quit()
