extends "res://verification/personal_growth.gd"

# Тот же изолированный профиль и настоящий GuildStudio. Возврат с ключом
# из книги проходит через current_skill() так же, как в studio/main.gd.
const WINDOWS := [Vector2i(740,720), Vector2i(1280,720), Vector2i(1440,900), Vector2i(1920,1080)]
var _original: Vector2i

class WindowErrors extends Logger:
	var failed := false
	func _log_error(_function, _file, _line, code, reason, _editor_notify, _error_type, _script_backtraces) -> void:
		if "_sub_window_update" in str(code) + str(reason):
			failed = true

var _errors := WindowErrors.new()


func _exercise() -> void:
	OS.add_logger(_errors)
	var args := OS.get_cmdline_user_args()
	if not _check(DisplayServer.get_name() == "headless" and args.size() == 1 and _allowed(args[0]),
			"Нужен новый тестовый профиль"): return
	_bridge = ClassDB.instantiate(&"GuildStudio")
	if _request("init", {"root":args[0].path_join("r02-studio-v4")}).is_empty(): return
	_original = root.content_scale_size
	root.size = WINDOWS[0]
	root.content_scale_factor = 1.25
	root.add_child(_screen)
	_screen.skill_requested.connect(func(command): _selection.append(command))
	_screen.close_requested.connect(func(): _closed += 1)
	root.notify_mouse_entered()
	var first := _request("progress")
	if first.is_empty() or not _check(first.view.skills.get("schools",[]).size() == 5,
			"Нужна библиотека с группировкой умений"): return
	_present(first)
	await _settle()
	_training_geometry()
	_cycle()
	await _caption(first)
	await _refresh_circle()
	await _locked()
	if _failed or _request("home").is_empty() or not _victory(): return
	var ready := _request("progress")
	if ready.is_empty(): return
	_present(ready)
	await _settle()
	await _matrix()
	if _failed: return
	await _mismatch()
	if _failed: return
	await _opening()
	if _failed: return
	_cycle()
	await _equip("sweep", "secondary")
	if _failed: return
	await _equip("momentum", "passive")
	if _failed: return
	await _equip("brace_hit", "secondary")
	if _failed: return
	await _matrix()
	if _failed: return
	_tap(KEY_ESCAPE)
	_check(_closed == 1, "Окончательный возврат должен сработать один раз")
	_screen.hide()
	await _settle()
	_check(root.content_scale_size == _original, "При выходе нужно восстановить холст двора")
	_check(not _errors.failed, "Возврат с подсказкой не должен обновлять закрытое окно")
	_complete = not _failed
	if _complete: print("GL_SCHOOLS_OK")


func _cycle() -> void:
	var lesson = _screen._lesson
	lesson.focus_first()
	var start := root.gui_get_focus_owner()
	var count := 0
	for node in lesson.get_children():
		if node is Button and node.is_visible_in_tree() and not node.disabled:
			count += 1
	for reverse in [false,true]:
		var seen := []
		for i in count:
			seen.append(root.gui_get_focus_owner())
			for pressed in [true,false]:
				var key := InputEventKey.new()
				key.keycode = KEY_TAB
				key.shift_pressed = reverse
				key.pressed = pressed
				root.push_input(key,true)
			if i + 1 < count:
				_check(root.gui_get_focus_owner() not in seen, "Tab должен обходить все доступные действия")
		_check(start.has_focus() and lesson._schools in seen, "Tab и Shift+Tab должны замыкать обход через школы")
	_check(_selection.is_empty(), "Обход не должен запрашивать выбор")


func _caption(first: Dictionary) -> void:
	# Образец ширины подписи на копии. В профиль ничего не записываем.
	var sample := first.duplicate(true)
	sample.home.heroes[0].name = "Спутник 2"
	sample.view.hero_name = sample.home.heroes[0].name
	_present(sample)
	_click(_screen._lesson._schools)
	await _settle()
	var panel = _screen._schools
	_layout()
	_click(panel._circle.enter)
	await _settle()
	_check(panel._name.text == "Спутник 2" and panel._level.text == "Уровень " + sample.view.hero_level
			and panel._name.is_visible_in_tree() and panel._level.is_visible_in_tree()
			and _fits(panel._name) and _fits(panel._level)
			and not panel._name.get_rect().intersects(panel._level.get_rect())
			and panel._name.mouse_filter != Control.MOUSE_FILTER_IGNORE
			and panel._name.tooltip_text.contains(panel._level.text), "Должны читаться полное имя спутника и уровень")
	var motion := InputEventMouseMotion.new()
	motion.position = root.get_final_transform() * panel._name.get_global_rect().get_center()
	root.push_input(motion, false)
	await create_timer(0.9).timeout
	_check(root.gui_get_hovered_control() == panel._name and not root.get_embedded_subwindows().is_empty(),
		"При наведении на имя должна появляться полная подпись")
	_tap(KEY_ESCAPE)
	_tap(KEY_ESCAPE)
	_present(first)
	await _settle()


func _refresh_circle() -> void:
	var panel = _screen._schools
	_click(_screen._lesson._schools)
	_tap(KEY_RIGHT)
	var school: String = panel.selected
	panel._circle.enter.grab_focus()
	_screen.begin_refresh()
	_check(not _screen.shortcut_available() and panel._circle.enter.disabled, "Переходы должны ждать чтения")
	var reply := _request("progress")
	if reply.is_empty(): return
	_screen.refresh_live(reply.home, reply.view)
	await _settle()
	_check(not panel.detailed and panel.selected == school and panel._flags[1].button_pressed
			and panel._circle.enter.has_focus() and not panel._circle.enter.disabled,
			"Чтение должно сохранить героя, печать и фокус в центре круга")
	_tap(KEY_ESCAPE)
	await _settle()


func _book_geometry() -> void:
	var book = _screen._skills
	var window := Rect2(Vector2.ZERO, root.size).grow(0.5)
	var transform := root.get_final_transform()
	var boxes: Array[Rect2] = []
	for node in book.get_children() + book._study.get_children():
		if not node.is_visible_in_tree() or not (node is Button or node is Label or node is RichTextLabel):
			continue
		var area: Rect2 = transform * node.get_global_rect()
		var factor: float = (transform * node.get_global_transform()).get_scale().x
		var field := "normal_font_size" if node is RichTextLabel else "font_size"
		_check(factor * node.get_theme_font_size(field) >= 15.99, "Размер текста " + node.name)
		_check(window.encloses(area), "Границы карточки " + node.name)
		if node is Button:
			_check(area.size.y >= 39.9 and area.size.x >= 39.9, "Область нажатия " + node.name)
		if node is Label:
			_check(node.get_visible_line_count() >= node.get_line_count(), "Высота текста " + node.name)
		for other in boxes:
			_check(not area.grow(-0.2).intersects(other), "Пересечение в карточке " + node.name)
		boxes.append(area)
	_check(book._study.visible and _screen._saved_canvas == _original, "Книга должна помнить холст перед входом")
	_check(book._back.tooltip_text == "К школам · Esc" and book._back.accessibility_name == book._back.tooltip_text,
			"Подсказка и доступное имя должны вести к школам")


func _hover_back() -> void:
	var book = _screen._skills
	_hover(book._back)
	await create_timer(0.9).timeout
	_check(root.gui_get_hovered_control() == book._back and not root.get_embedded_subwindows().is_empty(),
		"На возврате должна появиться подсказка")
	_tap(KEY_ESCAPE)
	await _settle()
	_check(root.get_embedded_subwindows().is_empty() and not _errors.failed, "Esc должен закрыть подсказку вместе с книгой")


func _locked() -> void:
	var lesson = _screen._lesson
	var book = _screen._skills
	var panel = _screen._schools
	_check(_screen.shortcut_available(), "Обычное развитие должно разрешать переход")
	_click(lesson._schools)
	await _settle()
	if not _check(panel.visible and panel.selected == "training" and panel._flags[0].has_focus(),
			"Вход до первой победы с фокусом на первой школе"): return
	var action: Dictionary = lesson._actions.training
	_check(panel._circle.reason.text == action.reason and panel._circle.enter.text == "Как открыть" and not panel.detailed and _screen.shortcut_available(),
		"Круг должен показывать условие без открытия книги")
	_tap(KEY_LEFT)
	_check(panel._flags[-1].has_focus(), "Стрелка влево должна обходить круг")
	_tap(KEY_RIGHT)
	_tap(KEY_ENTER)
	await _settle()
	_check(panel.detailed and not _screen.shortcut_available(), "Enter должен открыть знамёна и оставить выход по уровням")
	_check(not action.available and not action.reason.is_empty() and panel._detail.text.contains(action.reason)
		and panel._price.text.contains("5 золота") and panel._price.text.contains("2 металла"),
		"До победы должны быть видны причина отказа и цена")
	_click(panel._open)
	await _settle()
	_check(not _screen.shortcut_available(), "Из карточки нельзя уйти прямым переходом")
	_check(book.visible and book.selected == "training" and book._preview.disabled,
		"Ссылка должна вести к условию без возможности оплаты")
	_book_geometry()
	_click(book._preview)
	await _hover_back()
	_check(panel.visible and panel._rows[0].has_focus(), "Возврат к открытию из книги")
	_hover(panel._rows[1])
	var move: Dictionary = lesson._actions.sweep
	_check(panel._detail.text.contains(move.effect) and panel._detail.text.contains(move.condition)
		and panel._price.text == "Бесплатно", "Наведение должно объяснить именно этот приём")
	_hover(panel._rows[0])
	_check(panel._title.text == "Как открыть" and panel._price.text.contains("5 золота"),
		"После наведения должна вернуться цена выбранной строки")
	panel._rows[0].grab_focus()
	_tap(KEY_DOWN)
	_check(panel._rows[1].has_focus() and panel.selected == "sweep" and panel._detail.text.contains(move.effect)
		and panel._price.text == "Бесплатно", "Стрелка вниз должна показать приём без оплаты")
	_tap(KEY_DOWN)
	_tap(KEY_ENTER)
	await _settle()
	_check(book.visible and book.selected == "sweep" and book._preview.disabled, "Из фокуса должен открыться нужный приём")
	_tap(KEY_ESCAPE)
	await _settle()
	_check(panel._rows[1].has_focus() and panel.selected == "sweep", "Возврат после просмотра приёма")
	_click(panel._open)
	_click(book._study.catalog)
	await _settle()
	_check(book.visible and not book._study.visible and book.selected == "sweep" and root.content_scale_size == _original,
		"Переход в полную книгу должен вернуть исходный холст без оплаты")
	await _hover_back()
	_tap(KEY_ESCAPE)
	_check(not panel.detailed and panel._flags[0].has_focus(), "Esc должен вернуть фокус на печать")
	_tap(KEY_ESCAPE)
	await _settle()
	_check(lesson._schools.has_focus() and _selection.is_empty(), "Возврат из школ без запроса")


func _layout() -> void:
	var panel = _screen._schools
	var window := Rect2(Vector2.ZERO, root.size).grow(0.5)
	var boxes: Array[Rect2] = []
	for b in panel._flags + panel._rows + panel._heroes + [panel._circle.enter, panel._open, panel._back, panel._detail]:
		if not b.is_visible_in_tree(): continue
		var rect: Rect2 = root.get_final_transform() * b.get_global_rect()
		_check(window.encloses(rect.grow(4)) and rect.size.y >= 39.9, "Поля и размер кнопки " + str([b.name,rect]))
		for other in boxes:
			_check(not rect.grow(7.9).intersects(other), "Кнопки должны оставлять место для фокуса " + str([b.name,rect,other]))
		boxes.append(rect)
		for child in b.get_children():
			if child is Label:
				_check(child.get_visible_line_count() >= child.get_line_count()
					and child.get_line_count() <= 2 and b.get_global_rect().grow(0.2).encloses(child.get_global_rect()),
					"Высота подписи " + child.text)
				if child.autowrap_mode == TextServer.AUTOWRAP_OFF:
					_check(_fits(child), "Ширина подписи " + child.text)
	for label in [panel._title, panel._price, panel._heading, panel._circle.title, panel._level,
			panel._count, panel._role, panel._stats, panel._circle.reason, panel._name, panel._balance]:
		if not label.is_visible_in_tree(): continue
		var area: Rect2 = root.get_final_transform() * label.get_global_rect()
		_check(window.encloses(area) and label.get_visible_line_count() >= label.get_line_count(),
				"Подпись должна помещаться на экран " + label.text)
		for other in boxes:
			_check(not other.grow(-0.2).intersects(area), "Подпись должна быть свободна " + str([label.text,area,other]))
		boxes.append(area)
		if label == panel._circle.reason: continue
		_check(_fits(label), "Заголовок и цена должны читаться целиком " + label.text)


func _fits(label: Label) -> bool:
	return label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
		label.get_theme_font_size("font_size")).x <= label.size.x


func _matrix() -> void:
	var lesson = _screen._lesson
	var panel = _screen._schools
	var book = _screen._skills
	var hero := _screen.get_node("%Skills") as Button
	for dims in WINDOWS:
		for zoom in [1.0,1.25]:
			root.size = dims
			root.content_scale_factor = zoom
			await _settle()
			_training_geometry()
			_click(lesson._other)
			await _settle()
			hero.grab_focus()
			_tap(KEY_ENTER)
			await _settle()
			if not _check(panel.visible and panel._portrait.accessibility_name.contains(_screen._view.hero_name)
					and hero.text == "Школы", "Лист героя должен открывать его школы"): return
			_layout()
			for i in panel._groups.size():
				panel._flags[i].grab_focus()
				await process_frame
				_layout()
				var group: Dictionary = panel._groups[i]
				_check(panel.selected == group.study and panel._flags[i].button_pressed, "Школа открывает свои условия")
				_click(panel._circle.enter)
				await process_frame
				_layout()
				_check(panel.detailed and panel._portrait.texture != null and panel._rows[0].has_focus(),
						"Из центра круга должны открыться портрет и знамёна выбранной школы")
				for k in group.ids.size():
					_click(panel._rows[k])
					var row: Dictionary = panel._actions[group.ids[k]]
					var title_ok: bool = panel._rows[0].text == group.title if k == 0 else panel._title.text == row.title
					var icon = panel._rows[0].get_child(0) if k == 0 else panel._mark
					_check(panel.selected == row.id and title_ok and panel._detail.text.contains(row.effect)
							and icon.is_visible_in_tree() and icon.texture != null, "Умение, значок и эффект из одной строки")
					_layout()
				_tap(KEY_ESCAPE)
				_check(panel._flags[i].has_focus() and not panel.detailed, "Возврат к той же печати")
			_click(panel._flags[0])
			_click(panel._rows[2])
			var school_canvas := root.content_scale_size
			_click(panel._open)
			await _settle()
			_check(book.visible and book.selected == "brace_hit" and root.content_scale_size == school_canvas
					and _selection.is_empty(), "Одна карточка без оплаты на холсте школы")
			_book_geometry()
			if book._pin.visible:
				_click(book._pin, true)
				_check(_selection.is_empty(), "Двойной щелчок по переходу не должен назначить цель")
			if dims == WINDOWS[0] and zoom == 1.25:
				await _hover_back()
			else:
				_tap(KEY_ESCAPE)
			await _settle()
			_check(panel._rows[2].has_focus() and panel.selected == "brace_hit", "Фокус на том же приёме")
			_click(panel._back)
			await _settle()
			_check(panel._flags[0].has_focus(), "Кнопка возврата должна вести к кругу")
			_click(panel._back)
			await _settle()
			_check(hero.has_focus() and root.content_scale_factor == zoom, "Восстановление листа героя")
			_tap(KEY_ESCAPE)
			_check(lesson._other.has_focus() and _selection.is_empty(), "Восстановление входа в развитие")
			if _failed: return
			print("schools: ", dims, " @ ", zoom, " training=", lesson._training)


func _answer(op: String) -> Dictionary:
	if not _check(_selection.size() == 1 and _selection[0].op == op, "Единственный запрос " + op):
		return {}
	var reply := _request(op, _selection.pop_front())
	if reply.is_empty(): return {}
	_screen.heroes.present(reply.home)
	_screen.present(reply.view, reply.home, _screen.current_skill())
	await _settle()
	return reply


func _mismatch() -> void:
	# Неверная цена существует только в копии ответа для интерфейса.
	var panel = _screen._schools
	var book = _screen._skills
	_click(_screen._lesson._schools)
	_click(panel._circle.enter)
	_click(panel._open)
	await _settle()
	_click(book._preview)
	if not _check(_selection.size() == 1 and _selection[0].op == "skill_preview", "Запрос цены"): return
	var reply := _request("skill_preview", _selection.pop_front())
	if reply.is_empty(): return
	var changed: Dictionary = reply.view.duplicate(true)
	changed.skill_offer.gold += 1
	_screen.present(changed, reply.home, _screen.current_skill())
	_check(not book._commit.visible and book._refresh and _selection.is_empty(),
		"Несовпадающая цена должна отменить подтверждение")
	_click(book._preview)
	var fresh := await _answer("progress")
	if fresh.is_empty(): return
	_check(not fresh.view.skills.training and fresh.home.gold == "5" and fresh.home.metal == "2",
		"Неверная цена не должна менять казну")
	_tap(KEY_ESCAPE)
	_tap(KEY_ESCAPE)
	_tap(KEY_ESCAPE)
	await _settle()


func _opening() -> void:
	var lesson = _screen._lesson
	var panel = _screen._schools
	var book = _screen._skills
	root.size = WINDOWS[0]
	await _settle()
	_click(lesson._schools)
	await _settle()
	_tap(KEY_DOWN)
	_check(panel._circle.enter.has_focus(), "Вниз ведёт к центру круга")
	_tap(KEY_ENTER)
	_check(panel._rows[0].has_focus(), "Открытие школы должно показать условия изучения")
	_tap(KEY_RIGHT)
	_tap(KEY_ENTER)
	await _settle()
	if not _check(book._preview.has_focus() and book.selected == "training", "Выбран просмотр цены"): return
	_book_geometry()
	_tap(KEY_ENTER)
	var preview := await _answer("skill_preview")
	if preview.is_empty(): return
	for dims in WINDOWS:
		for zoom in [1.0,1.25]:
			root.size = dims
			root.content_scale_factor = zoom
			await _settle()
			_book_geometry()
			_check(book._study._price.text.contains("5") and book._study._price.text.contains("2")
				and book._preview.has_focus(), "Фокус отмены и полная цена должны пережить смену масштаба")
	root.size = WINDOWS[0]
	await _settle()
	_check(not _screen.shortcut_available(), "Из подтверждения нельзя уйти прямым переходом")
	_check(preview.home.gold == "5" and preview.home.metal == "2" and book._preview.has_focus()
		and book._commit.text == "Открыть первые умения", "Проверка цены без списания с фокусом на отмене")
	_tap(KEY_ESCAPE)
	var canceled := await _answer("progress")
	if canceled.is_empty(): return
	_check(canceled.home.gold == "5" and canceled.home.metal == "2" and not canceled.view.skills.training
		and book.visible and not book._commit.visible, "Отмена должна сохранить казну и ту же карточку")
	_click(book._preview)
	var fresh := await _answer("skill_preview")
	if fresh.is_empty(): return
	_check(fresh.view.skill_offer.key != preview.view.skill_offer.key, "Повторная проверка должна обновить ключ")
	_click(book._commit, true)
	_check(_selection.is_empty(), "Продолжение двойного нажатия не должно оплатить открытие")
	_click(book._commit)
	_click(book._commit)
	var paid := await _answer("confirm")
	if paid.is_empty(): return
	_book_geometry()
	_check(paid.view.skills.training and paid.home.gold == "0" and paid.home.metal == "0"
			and book._preview.disabled, "Одно списание 5 и 2 без повторной оплаты")
	_tap(KEY_ESCAPE)
	await _settle()
	_check(panel.visible and panel._price.text == "Открыто для гильдии" and panel._rows[0].has_focus(),
		"После оплаты в школах видно изученное действие")
	_tap(KEY_ESCAPE)
	_tap(KEY_ESCAPE)
	_check(lesson._training and lesson._schools.has_focus(), "Возврат к открытым умениям")
	_click(lesson._cards[1])
	_click(lesson._schools)
	_tap(KEY_ESCAPE)
	_check(lesson._selected == "brace_hit" and lesson._cards[1].button_pressed and _selection.is_empty(),
		"Просмотр школ не должен заменить выбранный для примерки приём")


func _equip(id: String, slot: String) -> void:
	var panel = _screen._schools
	var book = _screen._skills
	_click(_screen._lesson._schools)
	await _settle()
	_click(panel._circle.enter)
	var index: int = panel._groups[0].ids.find(id)
	_click(panel._rows[index])
	_click(panel._open)
	await _settle()
	if not _check(book.selected == id and book._preview.has_focus(), "Переход к выбранному умению"): return
	_book_geometry()
	_click(book._preview)
	var preview := await _answer("skill_preview")
	if preview.is_empty(): return
	_book_geometry()
	_check(preview.view.skill_offer.gold == 0 and preview.view.skill_offer.metal == 0,
		"Выбор героя должен быть бесплатным")
	book._commit.grab_focus()
	_tap(KEY_ENTER)
	_tap(KEY_ENTER)
	var result := await _answer("confirm")
	if result.is_empty(): return
	_book_geometry()
	_check(result.view.skills[slot] == id and result.home.gold == "0" and result.home.metal == "0",
		"Герой должен получить выбранное умение без оплаты")
	_tap(KEY_ESCAPE)
	await _settle()
	_check(panel.selected == id and panel._rows[index].has_focus()
			and panel._current.text.contains(panel._actions[id].title), "В школах видно применённое умение героя")
	_tap(KEY_ESCAPE)
	_tap(KEY_ESCAPE)
	_check(_screen._lesson._schools.has_focus(), "Возврат к прежнему входу")
