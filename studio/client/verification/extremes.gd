extends "res://verification/pages.gd"

# SceneTree и ввод через SubViewport из pages.gd. Родительские сценарии не запускаем.
# client/project.godot, adapter/src/gear_page.rs (SLOTS, LIMIT), r02/gear/gear.gd (PAGE).
const SIZE := Vector2i(1280, 720)
const SLOT_COUNT := 4
const LIMIT := 48
const ROWS := 4
# src/treasury.rs (Amount), adapter/src/progress.rs (тест точности опыта и уровня).
const MAX_U64 := "18446744073709551615"
const MAX_LEVEL_TEXT := "184467440737095517"

var _errors := InputErrors.new()


# Ошибка обработчика ввода может не прервать сам сценарий.
class InputErrors extends Logger:
	var failed := false

	func _log_error(_function, _file, _line, _code, _rationale, _editor_notify,
			error_type, _script_backtraces) -> void:
		if error_type != ERROR_TYPE_WARNING:
			failed = true


func _initialize() -> void:
	OS.add_logger(_errors)
	create_timer(12.0, true, false, true).timeout.connect(_timeout)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(_errors)


func _run() -> void:
	_viewport.size = SIZE
	_viewport.handle_input_locally = true
	root.add_child(_viewport)
	_viewport.notify_mouse_entered()
	for check in [_names, _stock, _panes]:
		_requests.clear()
		_closes = 0
		var completed: Variant = await check.call()
		_expect(completed == true and _closes == 0,
				"Сценарий %s должен завершиться без выхода" % check.get_method())
		_page.free()
	if _failed or _errors.failed:
		quit(1)
	else:
		print("GL_STUDIO_EXTREMES_OK")
		quit(0)


# Измеряем неподвижные области. Вложенный текст прокручивается внутри своей панели.
# В макетах R02 поля по бокам и снизу 32 px, между соседними вкладками минимум 8 px.
func _layout(obstacles: Array) -> void:
	var safe := Rect2(32, 16, SIZE.x - 64, SIZE.y - 48)
	var buttons: Array[Button] = []
	for button: Button in _page.find_children("*", "Button", true, false):
		if not button.is_visible_in_tree():
			continue
		var box := button.get_global_rect()
		_expect(box.has_area() and safe.encloses(box), "Выход за поля у %s" % button.name)
		for other in buttons:
			_expect(not box.grow(8).intersects(other.get_global_rect()),
					"Недостаточный отступ между %s и %s" % [button.name, other.name])
		for control: Control in obstacles:
			if control.is_visible_in_tree():
				_expect(not box.intersects(control.get_global_rect()),
						"Перекрытие %s и %s" % [button.name, control.name])
		buttons.append(button)


func _text_width(label: Label) -> float:
	var font := label.get_theme_font(&"font")
	return font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			label.get_theme_font_size(&"font_size")).x


func _full_label(label: Label, value: String) -> void:
	var box := label.get_global_rect()
	_expect(label.is_visible_in_tree() and label.text == value and box.has_area()
			and _page.get_global_rect().encloses(box),
			"Подпись %s должна содержать исходное значение и помещаться на экране" % label.name)
	if _text_width(label) > label.size.x:
		_expect(label.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING
				and label.tooltip_text == value and label.mouse_filter != Control.MOUSE_FILTER_IGNORE,
				"Для сокращённой подписи %s нужен полный текст в подсказке" % label.name)


func _names() -> bool:
	_open(Progress)
	_page.choose_requested.connect(func(key: String): _requests.append(key))
	# src/campaign.rs, State::validate ограничивает оба имени 1024 байтами UTF-8.
	# Без пробелов и с пробелами, одинаковый размер при разном числе символов.
	var hero := "Ш".repeat(512)
	var guild := "Я Я ".repeat(170) + "ЮЮ"
	_expect(hero.to_utf8_buffer().size() == 1024 and guild.to_utf8_buffer().size() == 1024,
			"Оба имени должны достигать границы в байтах")
	var view := {
		"hero_name": hero, "guild_name": guild, "hero_level": MAX_LEVEL_TEXT,
		"experience": MAX_U64, "guild_level": "2", "fame": "1",
		"unlocks": ["Раздел А"], "hint": "Сравните варианты.", "current": "",
		"options": [
			{"key": "a", "effect": "Первый +1", "enabled": true},
			{"key": "b", "effect": "Второй +5", "enabled": true},
		],
	}
	_page.present(view)
	await _settle()
	var first: Button = _page.get_node("%Option0")
	var second: Button = _page.get_node("%Option1")
	var apply: Button = _page.get_node("%Apply")
	var experience: Label = _page.get_node("%Experience")
	var level: Label = _page.get_node("%HeroLevel")
	_full_label(_page.get_node("%HeroName"), hero)
	_full_label(_page.get_node("%GuildName"), guild)
	_expect(level.text.ends_with(MAX_LEVEL_TEXT) and experience.text.ends_with(MAX_U64),
			"Уровень и опыт должны сохраниться без округления")
	_full_label(level, level.text)
	_full_label(experience, experience.text)
	_layout([_page.get_node("%HeroName"), _page.get_node("%GuildName"), level, experience,
			_page.get_node("%Message"), _page.get_node("%Hint")])
	# Два разных выбора до завершения первой анимации, затем Enter на цифровом блоке.
	_click(first)
	_click(second)
	_expect(not first.button_pressed and second.button_pressed and apply.has_focus()
			and _page.get_node("%Next").text == view.options[1].effect and _requests.is_empty(),
			"Повторный выбор должен заменить сравнение без отправки")
	_key(KEY_KP_ENTER)
	_expect(_requests == ["b"], "Подтверждение должно передать последний выбор")
	view.hero_name = "А"
	view.guild_name = "Б"
	view.current = view.options[1].effect
	view.options[1].active = true
	view.options[1].enabled = false
	_page.present(view)
	await _settle()
	_expect(_page.get_node("%HeroName").tooltip_text == "А"
			and _page.get_node("%GuildName").tooltip_text == "Б" and first.has_focus(),
			"Короткие имена должны заменить старые подсказки, фокус должен пропустить активный вариант")
	return true


func _shift_page(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.shift_pressed = true
		event.pressed = down
		_viewport.push_input(event, true)


func _stock() -> bool:
	_open(Gear)
	_page.page_requested.connect(func(_slot: int, _index: int): _requests.append("page"))
	_page.trial_requested.connect(func(key: String): _requests.append(key))
	var slots := []
	for slot in SLOT_COUNT:
		var items := []
		for row in LIMIT:
			var id := str(1 + slot * LIMIT + row)
			var item := _item(id, "k" + id, true)
			item.can_trial = true
			items.append(item)
		var worn := _item(str(1000 + slot), "w%d" % slot, false)
		worn.note = ""
		slots.append({"worn": worn, "items": items, "start": 0, "total": LIMIT})
	# У последнего места есть продолжение. По r02/gear/README.md в таком случае
	# Shift+PgDn должен прокручивать автоматический текстовый вид, не меняя часть.
	var last: Dictionary = slots.back()
	last.total += 1
	var target: Dictionary = last.items.back()
	target.name = "Длинное название для сравнения в последней строке"
	target.short = "Образец"
	target.condition = "Условие применения с дополнительным пояснением"
	target.detail = "Строка описания\n".repeat(12) + "Конец описания"
	_page.present({"slots": slots, "reduced_motion": true})
	await _settle()
	var bar: VScrollBar = _page.get_node("Board/Scroll")
	var details: ScrollContainer = _page.get_node("Board/Details")
	var description: Label = details.get_node("Text")
	_key(KEY_PAGEDOWN)
	_expect(_focused_item(str(ROWS + 1)) and bar.value == 1,
			"На полном списке без продолжения PgDn должен сдвинуть выбор на четыре строки")
	_key(KEY_LEFT)
	for i in SLOT_COUNT - 1:
		_key(KEY_DOWN)
	_key(KEY_RIGHT)
	_expect(bar.visible and bar.max_value == LIMIT and bar.page == ROWS and bar.value == 0,
			"У другого места должен быть свой начальный диапазон")
	bar.value = bar.max_value
	_expect(bar.value == LIMIT - ROWS and _focused_item(str(SLOT_COUNT * LIMIT - ROWS + 1)),
			"Прокрутка до конца должна выбрать первую строку последней четвёрки")
	for i in ROWS - 1:
		_key(KEY_DOWN)
	await _settle()
	var focus := _viewport.gui_get_focus_owner()
	_expect(focus is Button and focus.tooltip_text.begins_with(target.name)
			and details.visible and target.name in description.text and target.detail in description.text,
			"Последняя строка должна раскрыть полное имя и описание")
	_layout([bar, details, _page.get_node("Board/Notice")])
	_shift_page(KEY_PAGEDOWN)
	await _settle()
	_expect(details.scroll_vertical > 0 and _viewport.gui_get_focus_owner() == focus
			and bar.value == LIMIT - ROWS and _requests.is_empty(),
			"Прокрутка описания не должна менять выбор или запрашивать продолжение")
	_shift_page(KEY_PAGEUP)
	_key(KEY_TAB)
	_key(KEY_TAB)
	_expect(details.scroll_vertical == 0 and _action("Испытать").has_focus(),
			"Из подробностей должно быть доступно второе действие выбранной вещи")
	_key(KEY_SPACE)
	_expect(_requests == [target.key], "Пробел должен передать ключ последней строки")
	return true


func _visible_cell(pane: ScrollContainer, value: String) -> bool:
	for label: Label in pane.find_children("*", "Label", true, false):
		if label.is_visible_in_tree() and label.text == value:
			return pane.get_global_rect().encloses(label.get_global_rect()) \
					and (_text_width(label) <= label.size.x or label.get_line_count() > 1)
	return false


func _panes() -> bool:
	_open(Forge)
	_page.confirm_requested.connect(func(token: String): _requests.append(token))
	# src/forge.rs (PRICES), adapter/src/smith.rs (forecast). Длинные суммы
	# переключают r02/forge/details.gd из таблицы в вертикальное представление.
	var offer := _offer("t1")
	offer.resources = [
		["Золото", MAX_U64, "3", "18446744073709551612"],
		["Металл", "2", "2", "0"],
	]
	offer.stats = [["Ступень", "+0", "+1"], ["Параметр", "4", "5"], ["Итог", "10", "11"]]
	offer.note = "Расчёт завершён"
	var view := {
		"name": "Образец А", "quality": "А", "details": "На складе",
		"property": "Условие применения\n".repeat(14) + "Конец условия",
		"sharpen": offer, "salvage": {"allowed": false, "reason": "Недоступно"},
		"reduced_motion": true,
	}
	_page.present(view)
	await _settle()
	var left: ScrollContainer = _page.get_node("Item/Scroll")
	var right: ScrollContainer = _page.get_node("Forecast/Scroll")
	var review: Button = _page.get_node("Review")
	var confirm: Button = _page.get_node("Confirm")
	var fixed := review.get_global_rect()
	_layout([left, right, _page.get_node("Message")])
	_expect(left.scroll_vertical == 0 and right.scroll_vertical == 0
			and left.get_global_rect().end.x < right.get_global_rect().position.x,
			"Панели должны открыться в начале и не перекрываться")
	_key(KEY_PAGEDOWN)
	await _settle()
	var offset := right.scroll_vertical
	_expect(offset > 0 and left.scroll_vertical == 0,
			"PgDn должен прокручивать только правую панель")
	_shift_page(KEY_PAGEDOWN)
	await _settle()
	_expect(left.scroll_vertical > 0 and right.scroll_vertical == offset,
			"Shift+PgDn должен прокручивать только левую панель")
	# Не требуем одновременной видимости всего содержимого ScrollContainer.
	# Проверяем достижимость последней строки и точных значений в конце таблицы.
	for i in 3:
		_key(KEY_PAGEDOWN)
		_shift_page(KEY_PAGEDOWN)
	await _settle()
	_expect(_visible_cell(left, offer.consequence) and _visible_cell(right, offer.note),
			"В конце прокрутки должны быть видны обе последние строки")
	_expect(_visible_cell(right, MAX_U64) and _visible_cell(right, offer.resources[0][3])
			and _visible_cell(right, "0"), "Остатки и исходная сумма должны быть видны без потери цифр")
	_expect(review.get_global_rect() == fixed and not review.disabled,
			"Прокрутка не должна смещать или блокировать кнопку просмотра")
	_click(review)
	_layout([left, right, _page.get_node("Message")])
	_expect(confirm.visible and not confirm.disabled and _requests.is_empty(),
			"После прокрутки должно быть доступно подтверждение")
	_click(confirm)
	_expect(_requests == [offer.token], "Кнопка должна подтвердить просмотренное предложение")
	return true
