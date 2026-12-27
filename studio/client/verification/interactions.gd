extends "res://verification/pages.gd"

# Обе страницы остаются в одном дереве до конца обратного перехода.
var _inventory
var _workshop
var _errors := InputErrors.new()


# Ошибка в обработчике сигнала может не прервать сам сценарий.
class InputErrors extends Logger:
	var failed := false

	func _log_error(_function, _file, _line, _code, _rationale, _editor_notify,
			error_type, _script_backtraces) -> void:
		if error_type != ERROR_TYPE_WARNING:
			failed = true


class EscapeProbe extends Node:
	var received := false

	func _unhandled_input(event: InputEvent) -> void:
		if event is InputEventKey and event.keycode == KEY_ESCAPE and event.pressed:
			received = true


func _initialize() -> void:
	OS.add_logger(_errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(_errors)


func _run() -> void:
	create_timer(12.0).timeout.connect(_timeout)
	_viewport.size = Vector2i(1280, 720)
	_viewport.handle_input_locally = true
	root.add_child(_viewport)
	_viewport.notify_mouse_entered()
	_open(Forge)
	_workshop = _page
	_workshop.hide()
	_workshop.confirm_requested.connect(func(token: String): _requests.append("confirm/" + token))
	_open(Gear)
	_inventory = _page
	_inventory.equip_requested.connect(func(key: String): _requests.append("equip/" + key))
	_inventory.forge_requested.connect(func(key: String): _requests.append("forge/" + key))
	_inventory.pin_requested.connect(func(key: String, _pinned: bool): _requests.append("pin/" + key))
	for check in [_replace, _enter_forge, _confirm, _return_to_stock, _denied_bonus]:
		_requests.clear()
		_closes = 0
		var completed: Variant = await check.call()
		_expect(completed == true, "Сценарий %s должен завершиться полностью" % check.get_method())
	if not _failed and not _errors.failed:
		print("GL_STUDIO_INPUT_OK")
		quit(0)
	else:
		quit(1)


func _focused(button: Button) -> bool:
	return button != null and button.is_visible_in_tree() and not button.disabled \
			and _viewport.gui_get_focus_owner() == button


func _replace() -> bool:
	_inventory.present(_slots({}, [_item("А", "k1", true)]))
	await _settle()
	_key(KEY_ENTER)
	var equip := _action("Надеть")
	_expect(_focused(equip) and _requests.is_empty(), "Первый Enter должен выбрать замену")
	_inventory.present(_slots({}, [_item("А", "k2", true)]))
	_expect(_focused(equip) and _requests.is_empty(), "Обновление не должно само отправлять замену")
	_key(KEY_ENTER)
	_expect(_requests == ["equip/k2"], "Первое подтверждение должно отправить свежий ключ")
	_key(KEY_ENTER)
	_expect(equip.disabled and _requests == ["equip/k2"],
			"Два подтверждения после обновления должны отправить только свежий ключ")
	_pending_exit(["equip/k2"])
	_expect(not _workshop.get_node("Back").disabled, "Скрытая кузница не должна получить выход")
	return true


func _stock_view(key: String) -> Dictionary:
	var item := _item("А", key, false)
	item.can_pin = false
	return _slots({}, [item])


func _enter_forge() -> bool:
	_inventory.present(_stock_view("k3"))
	await _settle()
	_expect(_focused_item("А"), "После открытия фокус должен быть на строке склада")
	_key(KEY_TAB)
	_expect(_focused(_action("В кузницу")), "Tab должен пропустить недоступные действия")
	_key(KEY_ENTER)
	_expect(_requests == ["forge/k3"] and _closes == 0, "Должен уйти один запрос на вход")
	_inventory.hide()
	var probe := EscapeProbe.new()
	_viewport.add_child(probe)
	_key(KEY_ESCAPE)
	_expect(probe.received, "Esc должен пройти мимо скрытых страниц до необработанного ввода")
	probe.free()
	_expect(_closes == 0 and _requests == ["forge/k3"], "Скрытые страницы не должны реагировать на Esc")
	return true


func _workshop_view(token: String) -> Dictionary:
	return {
		"name": "Вещь А", "quality": "А", "details": "Проба", "property": "",
		"sharpen": _offer(token), "salvage": {"allowed": false, "reason": "Запрет"},
		"reduced_motion": true,
	}


func _confirm() -> bool:
	_page = _workshop
	_workshop.show()
	_workshop.present(_workshop_view("t1"))
	await _settle()
	var back: Button = _workshop.get_node("Back")
	var review: Button = _workshop.get_node("Review")
	var confirm: Button = _workshop.get_node("Confirm")
	_expect(_focused(back), "При входе фокус должен перейти на выход из кузницы")
	_click(review)
	_expect(_focused(back) and confirm.visible and not confirm.disabled,
			"Перед подтверждением фокус должен оставаться на отмене")
	_key(KEY_ESCAPE)
	_expect(_focused(review) and not confirm.visible and _closes == 0 and _requests.is_empty(),
			"Esc должен отменить просмотр без выхода и отправки")
	_key(KEY_ENTER)
	_key(KEY_TAB)
	_expect(_focused(confirm), "Tab должен выбрать подтверждение")
	_workshop.present(_workshop_view("t2"))
	_expect(_focused(back) and not confirm.visible and _requests.is_empty(),
			"Обновление должно сбросить открытое подтверждение")
	_click(review)
	_expect(confirm.visible and not confirm.disabled and _requests.is_empty(),
			"Новое предложение должно требовать отдельного подтверждения")
	_click(confirm)
	_expect(_requests == ["confirm/t2"], "Первый щелчок должен отправить свежий ключ")
	_click(confirm)
	_expect(confirm.disabled and _requests == ["confirm/t2"],
			"Два щелчка должны подтвердить только новое предложение и только один раз")
	_pending_exit(["confirm/t2"])
	_expect(back.disabled, "Выход должна обработать именно кузница")
	_workshop.hide()
	return true


func _return_to_stock() -> bool:
	_page = _inventory
	_inventory.show()
	_inventory.present(_stock_view("k4"))
	await _settle()
	_expect(_focused(_action("В кузницу")), "Фокус должен вернуться на кнопку входа со склада")
	_key(KEY_ENTER)
	_expect(_requests == ["forge/k4"] and _closes == 0,
			"Возврат должен сохранить выбранную вещь и обновить ключ входа")
	_inventory.hide()
	return true


func _denied_bonus() -> bool:
	_open(Progress)
	_page.choose_requested.connect(func(key: String): _requests.append("choose/" + key))
	_page.present({"options": [{"key": "p1", "effect": "А", "enabled": true}]})
	await _settle()
	var option: Button = _page.get_node("%Option0")
	var apply: Button = _page.get_node("%Apply")
	_key(KEY_ENTER)
	_expect(_focused(apply) and option.button_pressed, "Выбор должен открыть подтверждение")
	_page.present({"options": [{"key": "p2", "effect": "А", "enabled": false}]})
	_click(option)
	_click(apply)
	_expect(option.disabled and not option.button_pressed and apply.disabled and _requests.is_empty(),
			"Запрет до подтверждения должен исключить отправку старого и нового выбора")
	return true
