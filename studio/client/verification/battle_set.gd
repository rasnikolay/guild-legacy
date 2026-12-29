extends SceneTree

# Самостоятельный сценарий без профиля, моста и запуска основной сцены.
const Screen := preload("res://r02/progress/battle_set.gd")
const TITLES := {
	"power_strike":"Мощный удар", "sweep":"Размах", "brace_hit":"Защитный удар",
	"cover":"Прикрытие", "sunder":"Пробой", "mend":"Лечение", "momentum":"Напор",
	"vigor":"Стойкость", "formation_guard":"Защита строя", "focus":"Сосредоточение",
}

var _screen := Screen.new()
var _book := _screen._book
var _sent: Array = []
var _closed := 0
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, clue: String) -> void:
	if not ok:
		push_error("Боевой набор · " + clue)
		_failed = true


func _data(slots := ["", "", "", "", ""]) -> Dictionary:
	var skills := []
	for id in TITLES:
		skills.append({"id":id, "title":TITLES[id], "passive":id in ["momentum", "vigor", "formation_guard", "focus"],
				"condition":"Условие " + TITLES[id], "effect":"Эффект " + TITLES[id]})
	return {"hero":"1", "name":"Ивар", "skills":skills, "slots":slots, "locked":"", "reduced_motion":true}


func _run() -> void:
	create_timer(30).timeout.connect(func(): quit(1))
	var host := Control.new()
	root.add_child(host)
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.add_child(_screen)
	_screen.closed.connect(func(): _closed += 1)
	_screen.submitted.connect(func(slots: Array): _sent.append(slots))
	root.notify_mouse_entered()
	_check(not _screen.visible, "Экран должен открываться только по запросу")
	await _geometry(host)
	await _first_skill()
	await _replacement()
	_empty_draft()
	_locked()
	_invalid()
	_warnings()
	await _long_book()
	if not _failed: print("GL_BATTLE_SET_OK")
	quit(1 if _failed else 0)


func _tap(key: Key, reverse := false) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.shift_pressed = reverse
		event.pressed = down
		root.push_input(event, true)


func _click(button: Button) -> void:
	var point := root.get_final_transform() * button.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = point
	root.push_input(motion, false)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		root.push_input(event, false)


func _geometry(host: Control) -> void:
	_screen.present(_data())
	for dims in [Vector2i(1280, 720), Vector2i(1710, 1040), Vector2i(1710, 1107)]:
		root.size = dims
		root.content_scale_size = Vector2i(roundi(720.0 * dims.x / dims.y), 720)
		for zoom in [1.0, 1.25]:
			root.content_scale_factor = zoom
			for frame in 3: await process_frame
			var bounds := host.get_global_rect().grow(1)
			_check(_screen.get_global_rect().grow(1).encloses(host.get_global_rect()),
					"Подложка должна закрывать весь холст")
			_check(_screen._slots.size() == 5 and _book.cards.size() == 10 and not _book._search.visible
					and not _book._scroll.get_v_scroll_bar().visible, "Десять навыков должны помещаться без прокрутки")
			var controls: Array[Control] = []
			controls.append_array(_screen._slots)
			controls.append_array(_book.cards)
			controls.append_array([_screen._before, _screen._after, _screen._back, _screen._clear, _screen._confirm])
			var boxes: Array[Rect2] = []
			for node: Control in controls:
				var rect := node.get_global_rect()
				_check(bounds.encloses(rect), "Действия и сравнение должны помещаться на холсте")
				for other in boxes:
					_check(not rect.grow(-0.2).intersects(other), "Элементы управления не должны перекрываться")
				boxes.append(rect)
			for card in _book.cards:
				_check(_book._scroll.get_global_rect().grow(1).encloses(card.get_global_rect())
						and card._mark.texture != null, "У каждой доступной карточки должен быть видимый знак")
	_screen.leave()


func _first_skill() -> void:
	var data := _data()
	data.skills = [data.skills[0], data.skills[0], {"id":"basic"}]
	_screen.present(data)
	await process_frame
	_check(_book.cards.size() == 1 and _book.cards[0].skill_id == "power_strike" and _screen._basic.is_visible_in_tree(),
			"Обычный удар должен быть отдельно от единственного изученного навыка")
	_check(_screen._slots[0].has_focus() and _screen._confirm.disabled, "Первое место должно получить фокус")
	_tap(KEY_TAB, true)
	_check(_screen._back.has_focus(), "Обратный обход должен оставаться внутри экрана")
	_tap(KEY_TAB)
	_tap(KEY_RIGHT)
	_tap(KEY_ENTER)
	_tap(KEY_DOWN)
	_tap(KEY_ENTER)
	_check(_screen._replace.has_focus() and _screen._confirm.disabled, "Enter должен открыть выбор для второго места")
	_tap(KEY_ENTER)
	_check(_screen._draft == ["", "power_strike", "", "", ""] and _book.cards.is_empty()
			and _screen._slots[1].has_focus(), "Навык должен занять только выбранное место и исчезнуть из книги")
	_screen.cancel()
	_check(_sent.is_empty() and _closed == 1 and not _screen.visible and data.slots == ["", "", "", "", ""],
			"Отмена должна сохранить входные данные без отправки")


func _replacement() -> void:
	_closed = 0
	var data := _data(["power_strike", "sweep", "brace_hit", "cover", "sunder"])
	_screen.present(data)
	for frame in 2: await process_frame
	_check(_screen._active.text.ends_with("5") and _book.cards.size() == 5,
			"Все пять мест могут занимать активные навыки")
	_click(_book.cards[2])
	_check(_screen._before.get_parsed_text().contains("Условие Мощный удар")
			and _screen._after.get_parsed_text().contains("Эффект Стойкость")
			and _screen._draft == data.slots, "Сравнение должно показать переданные условие и эффект без замены")
	_click(_screen._replace)
	_click(_screen._slots[4])
	_click(_screen._clear)
	_book.cards[0].pressed.emit()
	_screen.cancel()
	var expected := ["vigor", "sweep", "brace_hit", "cover", ""]
	_check(_screen.visible and _screen._slots[4].has_focus() and _screen._draft == expected and _sent.is_empty(),
			"Отмена выбора должна сохранить предыдущие правки в черновике")
	_screen._confirm.pressed.emit()
	_screen._confirm.pressed.emit()
	_screen.cancel()
	_check(_screen.visible and _sent == [expected] and _screen._confirm.disabled,
			"До ответа весь набор должен отправиться один раз")
	_screen.show_error("Нужно обновить выбор")
	_check(_screen._confirm.has_focus() and not _screen._confirm.disabled and _screen._draft == expected
			and _screen._notice.text == "Нужно обновить выбор", "Отказ должен вернуть черновик и подтверждение")
	_tap(KEY_ENTER)
	_screen.leave()
	_check(_sent == [expected, expected] and _closed == 0 and not _screen.visible,
			"Повтор после отказа должен отправить тот же набор, выход родителя не должен вызвать closed")


func _empty_draft() -> void:
	_sent.clear()
	var data := _data(["power_strike", "", "", "", ""])
	data.skills = [data.skills[0]]
	_screen.present(data)
	_screen._clear.pressed.emit()
	_screen._confirm.pressed.emit()
	_check(_sent == [["", "", "", "", ""]] and _screen._basic.is_visible_in_tree()
			and data.slots[0] == "power_strike", "Можно отправить пять пустых мест, сохранив обычный удар")
	_screen.leave()


func _locked() -> void:
	_sent.clear()
	var data := _data(["power_strike", "", "", "", ""])
	data.locked = "Герой занят"
	_screen.present(data)
	_book.cards[0].pressed.emit()
	_screen._replace.pressed.emit()
	_screen._clear.pressed.emit()
	_screen._confirm.pressed.emit()
	_check(_screen._draft == data.slots and _screen._notice.text == data.locked and _sent.is_empty(),
			"У занятого героя должны быть доступны только просмотр и выход")


func _invalid() -> void:
	for slots in [["sweep", "sweep", "", "", ""], ["basic", "", "", "", ""], ["", "", "", "", "", ""]]:
		_screen.present(_data(slots))
		_check(_screen._confirm.disabled and not _screen._locked.is_empty(),
				"Некорректный снимок не должен разрешать запись")


func _warnings() -> void:
	var data := _data(["power_strike", "sweep", "vigor", "focus", ""])
	data.reserve = "brace_hit"
	data.reaction = true
	_screen.present(data)
	_screen._clear.pressed.emit()
	_check(_screen._warning().is_empty(), "Снятие мощного удара не должно отключить резерв или реакцию")
	_screen._slots[1].pressed.emit()
	_screen._clear.pressed.emit()
	_check(_screen._notice.text == "Отключатся резерв и реакция." and not _screen._confirm.disabled,
			"Смена первого приёма должна предупредить о потере обоих правил до подтверждения")
	for id in ["momentum", "brace_hit"]:
		_screen.present(data)
		_screen._slots[4 if id == "momentum" else 3].pressed.emit()
		for card in _book.cards:
			if card.skill_id == id:
				card.pressed.emit()
				break
		_screen._replace.pressed.emit()
		_check(_screen._notice.text == "Отключится резерв.", "Занятое место или выбранный приём должны отключать резерв")


func _search(text: String) -> void:
	_book._search.text = text
	_book._search.text_changed.emit(text)


func _long_book() -> void:
	var data := _data()
	data.skills = []
	for i in 60:
		data.skills.append({"id":"test_%d" % i, "title":"Запись %02d" % i, "passive":i % 2 == 1,
				"condition":"Условие", "effect":"Пример %02d" % i, "school":"Образец"})
	_screen.present(data)
	for frame in 3: await process_frame
	_check(_book.cards.size() == 60 and _book._search.visible, "Длинная книга должна открывать поиск")
	_book.cards[0].grab_focus()
	_tap(KEY_END)
	await process_frame
	_check(_book.cards[59].has_focus() and _book._scroll.scroll_vertical > 0,
			"End должен прокрутить сетку до последнего навыка")
	_tap(KEY_ENTER)
	_search("пример 59")
	_check(_book.cards.size() == 1 and _book.cards[0].button_pressed, "Поиск по эффекту должен сохранить выбор")
	_book._filters[1].pressed.emit()
	_check(_book.cards.is_empty() and _book._empty.visible and _book._found.text == "Найдено 0",
			"При несовпадении фильтра книга должна показать нулевой результат")
	_book._filters[2].pressed.emit()
	_search("Запись 59")
	_check(_book.cards.size() == 1 and _book.cards[0].skill_id == "test_59"
			and _screen._after.get_parsed_text().contains("Образец"), "Поиск по названию должен вернуть тот же выбор")
	_screen._replace.pressed.emit()
	_check(_screen._draft == ["test_59", "", "", "", ""] and _sent.is_empty(),
			"Выбор из длинной книги должен изменить только черновик")
