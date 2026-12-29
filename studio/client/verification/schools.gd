extends "res://verification/personal_growth.gd"

# Тот же изолированный профиль и настоящий GuildStudio. Возврат с ключом
# из книги проходит через current_skill() так же, как в studio/main.gd.
const WINDOWS := [Vector2i(740,720), Vector2i(1280,720), Vector2i(1440,900), Vector2i(1920,1080)]
var _original: Vector2i


func _exercise() -> void:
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
	_complete = not _failed
	if _complete: print("GL_SCHOOLS_OK")


func _locked() -> void:
	var lesson = _screen._lesson
	var book = _screen._skills
	var panel = _screen._schools
	_click(lesson._schools)
	await _settle()
	if not _check(panel.visible and panel.selected == "training" and panel._flags[0].has_focus(),
			"Вход до первой победы с фокусом на первой школе"): return
	var action: Dictionary = lesson._actions.training
	_check(not action.available and not action.reason.is_empty() and panel._detail.text.contains(action.reason)
		and panel._price.text.contains("5 золота") and panel._price.text.contains("2 металла"),
		"До победы должны быть видны причина отказа и цена")
	_click(panel._open)
	await _settle()
	_check(book.visible and book.selected == "training" and book._preview.disabled,
		"Ссылка должна вести к условию без возможности оплаты")
	_click(book._preview)
	_tap(KEY_ESCAPE)
	await _settle()
	_check(panel.visible and panel._rows[0].has_focus(), "Возврат к открытию из книги")
	_tap(KEY_ESCAPE)
	await _settle()
	_check(lesson._schools.has_focus() and _selection.is_empty(), "Возврат из школ без запроса")


func _layout() -> void:
	var panel = _screen._schools
	var window := Rect2(Vector2.ZERO, root.size).grow(0.5)
	var boxes: Array[Rect2] = []
	for b in panel._flags + panel._rows + [panel._open, panel._back, panel._detail]:
		if not b.is_visible_in_tree(): continue
		var rect: Rect2 = root.get_final_transform() * b.get_global_rect()
		_check(window.encloses(rect.grow(4)) and rect.size.y >= 39.9, "Поля и размер кнопки " + b.name)
		for other in boxes:
			_check(not rect.grow(7.9).intersects(other), "Кнопки должны оставлять место для фокуса " + b.name)
		boxes.append(rect)
		for child in b.get_children():
			if child is Label:
				_check(child.get_visible_line_count() >= child.get_line_count()
					and child.get_line_count() <= 2 and b.get_global_rect().grow(0.2).encloses(child.get_global_rect()),
					"Высота подписи " + child.text)
				if child.autowrap_mode == TextServer.AUTOWRAP_OFF:
					_check(_fits(child), "Ширина подписи " + child.text)
	for label in [panel._title, panel._price, panel._heading]:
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
				_click(panel._flags[i])
				await process_frame
				_layout()
				var group: Dictionary = panel._groups[i]
				_check(panel.selected == group.study and panel._flags[i].button_pressed, "Школа открывает свои условия")
				for k in group.ids.size():
					_click(panel._rows[k])
					var row: Dictionary = panel._actions[group.ids[k]]
					_check(panel.selected == row.id and panel._title.text == row.title and panel._detail.text.contains(row.effect)
							and panel._rows[k].get_child(0).texture != null, "Умение, значок и эффект из одной строки")
			_click(panel._flags[0])
			_click(panel._rows[2])
			_click(panel._open)
			await _settle()
			_check(book.visible and book.selected == "brace_hit" and root.content_scale_size == _original
					and _selection.is_empty(), "Одна карточка без оплаты на исходном холсте")
			if book._pin.visible:
				_click(book._pin, true)
				_check(_selection.is_empty(), "Двойной щелчок по переходу не должен назначить цель")
			_tap(KEY_ESCAPE)
			await _settle()
			_check(panel._rows[2].has_focus() and panel.selected == "brace_hit", "Фокус на том же приёме")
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
	_check(panel._rows[0].has_focus(), "Вниз ведёт к условиям изучения")
	_tap(KEY_RIGHT)
	_tap(KEY_ENTER)
	await _settle()
	if not _check(book._preview.has_focus() and book.selected == "training", "Выбран просмотр цены"): return
	_tap(KEY_ENTER)
	var preview := await _answer("skill_preview")
	if preview.is_empty(): return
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
	_check(paid.view.skills.training and paid.home.gold == "0" and paid.home.metal == "0"
			and book._preview.disabled, "Одно списание 5 и 2 без повторной оплаты")
	_tap(KEY_ESCAPE)
	await _settle()
	_check(panel.visible and panel._price.text == "Открыто для гильдии" and panel._rows[0].has_focus(),
		"После оплаты в школах видно изученное действие")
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
	var index: int = panel._groups[0].ids.find(id)
	_click(panel._rows[index])
	_click(panel._open)
	await _settle()
	if not _check(book.selected == id and book._preview.has_focus(), "Переход к выбранному умению"): return
	_click(book._preview)
	var preview := await _answer("skill_preview")
	if preview.is_empty(): return
	_check(preview.view.skill_offer.gold == 0 and preview.view.skill_offer.metal == 0,
		"Выбор героя должен быть бесплатным")
	book._commit.grab_focus()
	_tap(KEY_ENTER)
	_tap(KEY_ENTER)
	var result := await _answer("confirm")
	if result.is_empty(): return
	_check(result.view.skills[slot] == id and result.home.gold == "0" and result.home.metal == "0",
		"Герой должен получить выбранное умение без оплаты")
	_tap(KEY_ESCAPE)
	await _settle()
	_check(panel.selected == id and panel._rows[index].has_focus()
			and panel._current.text.contains(panel._actions[id].title), "В школах видно применённое умение героя")
	_tap(KEY_ESCAPE)
	_check(_screen._lesson._schools.has_focus(), "Возврат к прежнему входу")
