extends "res://verification/personal_growth.gd"

# Прямой вход по P не должен добавлять тренировку в обратный путь.
const Portraits := preload("res://actors/portraits/portraits.gd")


func _exercise() -> void:
	var args := OS.get_cmdline_user_args()
	if not _check(DisplayServer.get_name() == "headless" and AudioServer.get_driver_name() == "Dummy"
			and OS.get_environment("HOME") == OS.get_environment("CFFIXED_USER_HOME")
			and args.size() == 1 and _allowed(args[0]), "Нужны отдельная тестовая папка и Dummy"): return
	_bridge = ClassDB.instantiate(&"GuildStudio")
	if _request("init", {"root":args[0].path_join("r02-studio-v4")}).is_empty(): return
	root.add_child(_screen)
	_screen.choose_requested.connect(func(key): _requests.append(key))
	_screen.skill_requested.connect(func(command): _selection.append(command))
	_screen.close_requested.connect(func(): _closed += 1)
	var first := _request("progress")
	if first.is_empty(): return
	await _open(first)
	_check(not _screen.get_node("%Current").is_visible_in_tree()
			and _screen.get_node("%Hint").text == first.view.hint,
			"Условие открытия не должно дублироваться строкой пустого бонуса")
	await _layouts()
	if _failed: return
	await _schools()
	_tap(KEY_ESCAPE)
	_check(_closed == 1 and not _screen._lesson.visible, "Esc после P должен вернуть в исходный раздел")
	_screen.hide()
	for i in 16:
		if _request("home").is_empty() or not _victory(): return
	var ready := _request("progress")
	if ready.is_empty(): return
	_screen.show()
	await _open(ready)
	_tap(KEY_ENTER)
	await _layouts()
	if _failed: return
	var effect: String = ready.view.options[0].effect
	_check(_screen._apply.accessibility_name.contains(effect), "Подтверждение должно называть выбранный эффект")
	await _schools()
	_check(_screen._buttons[0].button_pressed and _screen.get_node("%Next").text == effect
			and not _screen.shortcut_available(), "Черновик за школой должен оставаться у героя")
	_tap(KEY_ESCAPE)
	_check(_screen._buttons[0].has_focus() and _screen.shortcut_available(), "Esc должен отменить черновик")
	await _confirm_choice(effect)
	_complete = not _failed
	if _complete: print("GL_PERSONAL_LAYOUT_OK")


func _confirm_choice(effect: String) -> void:
	_click(_screen._buttons[0])
	_tap(KEY_ENTER)
	if not _check(_requests.size() == 1, "Enter должен подтвердить выбор один раз"): return
	_screen.show_error("Не удалось подтвердить выбор. Попробуйте снова.")
	_requests.clear()
	await _layouts()
	if not _check(_screen._apply.has_focus() and _screen._buttons[0].button_pressed,
			"После отказа фокус должен вернуться к повтору с прежним выбором"): return
	_tap(KEY_ENTER)
	if not _check(_requests.size() == 1, "Повтор должен дать одну команду"): return
	var changed := _request("choose", {"key":_requests.pop_front()})
	if changed.is_empty(): return
	_present(changed)
	await _settle()
	var current: Label = _screen.get_node("%Current")
	if not _check(current.is_visible_in_tree() and current.text == effect and _screen._buttons[0].disabled
			and _screen._buttons[1].has_focus(), "Ответ должен оставить на виду новый итог и доступную замену"): return
	await _layouts()


func _open(reply: Dictionary) -> void:
	_present(reply)
	await _settle()
	_screen.open_hero()
	await _settle()
	var sheet = _screen.get_node("Page")
	var hero: Dictionary = _screen.heroes.current
	_check(sheet.visible and sheet._frame.portrait == Portraits.get_portrait(int(hero.id))
			and sheet._frame.accessibility_name == _screen.get_node("%HeroName").text,
			"Портрет и подпись должны принадлежать выбранному герою")
	_check(_screen.get_node("%Weapon").text == hero.weapon and sheet._role_effect.text == hero.role.effect,
			"Оружие и описание роли должны приходить из снимка героя")


func _layouts() -> void:
	var page = _screen.get_node("Page")
	for width in [740, 1089, 1090, 1280]:
		for factor in [1.0, 1.25]:
			root.size = Vector2i(width, 720)
			root.content_scale_factor = factor
			await _settle()
			_geometry()
			for label in page.find_children("*", "Label", true, false):
				if not label.is_visible_in_tree() or label.text.is_empty(): continue
				_check(label.get_line_count() <= label.get_visible_line_count(), "Высота подписи " + label.name)
				var rect: Rect2 = root.get_final_transform() * label.get_global_rect()
				for button in page.get_children():
					if not button is Button or not button.visible or button.is_ancestor_of(label): continue
					_check(not rect.grow(-0.2).intersects(root.get_final_transform() * button.get_global_rect()),
							"Кнопка %s не должна перекрывать %s" % [button.name, label.name])
			_check(not page._frame.get_rect().intersects(page._guild_box), "Портрет не должен перекрывать гильдию")


func _schools() -> void:
	var entry := _screen.get_node("%Skills") as Button
	_click(entry)
	await _settle()
	var panel = _screen._schools
	_check(panel.visible and not panel.detailed and panel._flags[0].has_focus(), "Из листа должен открыться круг")
	_tap(KEY_ENTER)
	_check(panel.detailed and panel._rows[0].has_focus(), "Enter должен открыть школу")
	_tap(KEY_ESCAPE)
	_tap(KEY_ESCAPE)
	await _settle()
	_check(entry.has_focus() and _requests.is_empty() and _selection.is_empty(),
			"Просмотр школы должен вернуть фокус без отправки команды")
