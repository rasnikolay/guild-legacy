extends "res://verification/loot_route.gd"

# Только headless и пустой gl-studio-* с .gl-test. Используем обычную вылазку
# desktop_entry, затем повторно открываем выбранный клинок во дворе.
# GL_TEST_WIDE=1 выбирает оплату при 1280, GL_TEST_ZOOM=100 — ввод с клавиатуры при 100%.
# При любом запуске проходим осмотр и отмену во всех четырёх размерах.
# GL_FORGE_STORED=1 проверяет закреплённый клинок из первой вылазки вместо надетого.
const Room := preload("res://studio/design/room.gd")
var forge
var room
var keys: Array[String] = []


func _controls() -> bool:
	var shown: Array[Button] = []
	for b: Button in forge.find_children("*", "Button", true, false):
		if not b.is_visible_in_tree(): continue
		if not _check(Rect2(Vector2.ZERO,root.size).grow(1).encloses(_bounds(b)),
				"кнопка за краем окна " + b.text): return false
		if forge._message.is_visible_in_tree() and not _check(not _bounds(forge._message).intersects(_bounds(b)),
				"итог не должен перекрывать действия " + b.text): return false
		if forge._stock.visible and not _check(not _bounds(forge._stock).intersects(_bounds(b)),
				"запасы не должны перекрывать действия"): return false
		for other in shown:
			if not _check(not _bounds(b).intersects(_bounds(other)), "пересечение " + b.text + " / " + other.text): return false
		shown.append(b)
	return _check(root.gui_get_focus_owner() in forge._available(), "фокус должен быть на доступной кнопке")


func _body_click(spot: Button) -> void:
	var local: Rect2 = spot.object
	_mouse(root.get_final_transform() * (spot.global_position + local.get_center()))


func _look() -> bool:
	if not _tap(room.inspect): return false
	if not _check(forge._looking and not forge._review.is_visible_in_tree() and room.inspect.has_focus()
			and _bounds(room).size.x >= root.size.x - 1, "панорама без панели"): return false
	if not _controls(): return false
	if not _tap(room.closer): return false
	for i in 2: _key(KEY_EQUAL)
	if not _controls() or not _check(room.closer.disabled, "предел приближения"): return false
	_key(KEY_ESCAPE)
	if not _check(not forge._looking and room.inspect.has_focus() and game.page == "forge", "Esc закрывает только осмотр"): return false
	_key(KEY_SPACE)
	_key(KEY_TAB)
	_key(KEY_TAB)
	if not _check(room.bench.has_focus(), "с клавиатуры доступен верстак"): return false
	_key(KEY_ENTER)
	if not _check(not forge._looking and forge._salvage.has_focus(), "верстак возвращает к разбору"): return false
	if not _tap(room.inspect): return false
	_body_click(room.bench)
	if not _check(not forge._looking and forge._salvage.has_focus() and forge.current_mode() == "salvage"
			and forge._review.disabled and not forge._reason.is_empty(), "верстак показывает запрет для надетой вещи"): return false
	_body_click(room.smith)
	if not _check(forge._sharpen.has_focus() and forge.current_mode() == "sharpen", "кузнец открывает заточку"): return false
	_key(KEY_TAB)
	return _check(forge._salvage.has_focus(), "переход к разбору клавиатурой")


func _layers() -> bool:
	for pair in [[forge._alloy, forge._workshop], [forge._configure, forge._specialties]]:
		var button: Button = pair[0]
		var sheet: Control = pair[1]
		if not button.visible: continue
		if not _tap(button): return false
		if not _check(sheet.visible and sheet.is_ancestor_of(root.gui_get_focus_owner())
				and Rect2(Vector2.ZERO, root.size).grow(1).encloses(_bounds(sheet)), "границы и фокус услуги"): return false
		_key(KEY_ESCAPE)
		if not _check(not sheet.visible and button.has_focus(), "Esc должен вернуть фокус из услуги"): return false
	return true


func _details() -> bool:
	for button in forge._available():
		if not _check(not button.text.to_lower().contains("трениров"), "заточка без выбора тренировки"): return false
	if not _tap(forge._card): return false
	if not _controls(): return false
	if not _check(forge._reading and forge._close_info.has_focus() and forge._item.visible,
			"полная карточка выбранной вещи"): return false
	_key(KEY_ESCAPE)
	if not _check(forge._card.has_focus() and not forge._item.visible and keys.is_empty(),
			"Esc возвращает к вещи без оплаты"): return false
	if not _tap(room.smith): return false
	_key(KEY_TAB)
	_key(KEY_TAB)
	return _check(forge._review.has_focus(), "после возврата доступна проверка заточки")


func _review() -> bool:
	_key(KEY_ENTER)
	if not _check(forge.current_mode() == "salvage", "вкладка разбора"): return false
	if not _tap(room.smith): return false
	var review_box := _bounds(forge._review)
	if not _tap(forge._review) or not _controls(): return false
	if not _check(not review_box.intersects(_bounds(forge._confirm)),
			"подтверждение не должно появляться под первым нажатием"): return false
	if not _check(forge._back.has_focus() and forge._confirm.visible, "подтверждение начинается на отмене"): return false
	# Отпустили за границей кнопки без промежуточного MouseMotion.
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = _bounds(forge._confirm if down else forge._back).get_center()
		event.global_position = event.position
		event.pressed = down
		root.push_input(event, false)
	_key(KEY_ESCAPE)
	return _check(forge._review.has_focus() and not forge._confirm.visible and keys.is_empty(),
		"смешанный жест и отмена не должны проводить оплату")


func _pay() -> bool:
	var offer: Dictionary = forge._offer
	var before := int(game.snapshot.revision)
	_key(KEY_ENTER)
	_key(KEY_TAB)
	if not _check(forge._confirm.has_focus(), "Tab приводит к подтверждению"): return false
	if is_equal_approx(root.content_scale_factor, 1.0):
		_key(KEY_ENTER)
	elif not _tap(forge._confirm):
		return false
	_mouse(_bounds(forge._confirm).get_center(), true)
	_mouse(_bounds(forge._confirm).get_center())
	if not _check(forge._confirm.disabled and keys == [offer.token], "один запрос при повторе"): return false
	if not await _page("forge"): return false
	if OS.get_environment("GL_FORGE_CAPTURE") == "1":
		var file := FileAccess.open("user://forge-paid.dat", FileAccess.WRITE)
		file.store_var(forge._view)
		file.close()
	if not _check(forge._amounts.size() == 3 and forge._amounts[0] == game.snapshot.gold
			and forge._amounts[1] == game.snapshot.metal,
			"запасы в шапке после оплаты"): return false
	return _check(int(game.snapshot.revision) == before + 1 and forge._view.confirmed_token == offer.token
		and game.snapshot.gold == offer.resources[0][3] and game.snapshot.metal == offer.resources[1][3]
		and forge._review.disabled and forge._message.text == offer.summary, "одна оплата по показанной цене и итог")


func _choose_spare(gear) -> bool:
	for row in gear._rows:
		if not row.visible or row._item.get("slot") != 0: continue
		var id: String = row._item.id
		if not _tap(row) or not _tap(gear._trial) or not await _page("trial"): return false
		_key(KEY_ESCAPE)
		if not await _page("gear"): return false
		if not _check(gear.selected_item_id() == id and gear._worn().id != id,
				"после испытания должен быть выбран свободный клинок"): return false
		if not _tap(gear._pin) or not await _page("gear"): return false
		return _check(gear.selected_item_id() == id and gear._chosen().pinned, "находка должна быть закреплена")
	return _check(false, "в сумке должна быть награда вылазки")


func _quote_fits(spare: bool, paid: bool) -> bool:
	var pane: ScrollContainer = forge._forecast
	var frame := pane.get_global_rect()
	if not _check(not pane.get_v_scroll_bar().visible and pane.scroll_vertical == 0,
			"прогноз цены и нехватки должен помещаться без прокрутки"): return false
	var expected: Array = [forge._offer.note]
	if spare:
		expected.append(forge._offer.worn)
		expected.append(forge._offer.context)
	if paid:
		for row in forge._offer.resources:
			expected.append(row[2])
			expected.append(row[3])
		if not _check(forge._review.disabled and not forge._confirm.visible and forge._receipt.get_line_count() == 1,
				"итог в одну строку без повторной оплаты"): return false
	for label: Label in pane.find_children("*", "Label", true, false):
		if not label.is_visible_in_tree(): continue
		if not _check(frame.encloses(label.get_global_rect()), "текст за краем прогноза " + label.text): return false
		expected.erase(label.text)
	return _check(expected.is_empty(), "в прогнозе нужны сравнение, цены и пояснение " + str(expected))


func _run() -> void:
	if not await _start(): return
	var home = game.get_node("Home")
	if not await _forge(home): return
	var pay_width := 1280 if OS.get_environment("GL_TEST_WIDE") == "1" else 740
	var pay_scale := 1.0 if OS.get_environment("GL_TEST_ZOOM") == "100" else 1.25
	await _resize(pay_width, pay_scale)
	var original := root.content_scale_size
	if not _tap(home._entrances.smith) or not await _page("gear"): return
	var gear = game.get_node("Gear")
	if not _tap(gear._slots[0]): return
	var spare := OS.get_environment("GL_FORGE_STORED") == "1"
	if spare and not await _choose_spare(gear): return
	var item: String = gear._chosen().id
	if not _tap(gear._forge) or not await _page("forge"): return
	forge = game.get_node("Forge")
	if not _check(forge._back.text.ends_with("К снаряжению"), "подпись обратного пути к вещи"): return
	if OS.get_environment("GL_FORGE_CAPTURE") == "1":
		var capture_home := OS.get_environment("HOME")
		if not _check(capture_home.begins_with("/private/tmp/gl-") and OS.get_user_data_dir().begins_with(capture_home + "/"),
				"снимок только в отдельном HOME"): return
		var file := FileAccess.open("user://forge-room.dat", FileAccess.WRITE)
		file.store_var(forge._view)
		file.close()
	room = forge._room
	forge.confirm_requested.connect(func(token: String): keys.append(token))
	var initial: Dictionary = game.snapshot.duplicate(true)
	for width in [1280, 740]:
		for scale in [1.0, 1.25]:
			await _resize(width, scale)
			var problems := Room.check(forge.size, forge._head.get_rect(), room.get_rect(), forge._desk.get_rect())
			if not _check(problems.is_empty(), ", ".join(problems)): return
			if not _quote_fits(spare, false): return
			if not _check(root.content_scale_size == root.size and root.content_scale_factor == scale,
					"кузница должна использовать высоту окна при выбранном масштабе"): return
			if not _controls() or not _layers() or not _look() or not _review(): return
			if not _check(game.snapshot == initial and forge._view.id == item and game.pending == "",
					"осмотр и проверка должны сохранять вещь и ресурсы"): return
	await _resize(pay_width, pay_scale)
	if not _details(): return
	if not await _pay(): return
	for width in [740, 1280]:
		for scale in [1.0, 1.25]:
			await _resize(width, scale)
			if not _quote_fits(spare, true): return
			var heading: Label = forge.get_node("Forecast").find_child("ForecastHeading", true, false)
			if not _check(heading.get_line_count() == 1, "следующая ступень должна быть видна целиком"): return
			if not _controls(): return
			if not _check(forge._receipt.is_visible_in_tree() and not _bounds(forge._receipt).intersects(_bounds(forge.get_node("Pick"))),
					"результат заточки должен оставаться рядом с вещью"): return
	await _resize(pay_width, pay_scale)
	_key(KEY_ESCAPE)
	if not await _page("gear"): return
	var selected: Dictionary = gear._chosen() if spare else gear._worn()
	if not _check(selected.id == item and selected.rank == "+1", "возврат к заточенной вещи"): return
	if spare and not _check(gear._worn().id != item and selected.pinned, "заточка не меняет владельца и закрепление"): return
	if not await _return_to(home._entrances.smith): return
	if not _check(root.content_scale_size == original and is_equal_approx(root.content_scale_factor, pay_scale),
			"возврат холста и сохранение масштаба"): return
	print("GL_FORGE_ROOM_OK ", pay_width, " × 720, ", pay_scale)
	quit(0)
