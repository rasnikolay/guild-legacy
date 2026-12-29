extends "res://verification/lands.gd"

const Board := preload("res://studio/lands/guild_orders.gd")
const WALLET := {"gold":"18446744073709551599", "metal":"87"}
var board: Board
var origin: Button
var section: Control
var fulfilled: Array[int] = []

# Значения учебные и намеренно отличаются от наград и цен в модели.
static func offers() -> Dictionary:
	var data := fixture()
	data.orders = []
	for plot in data.plots:
		plot.level = 1
	data.plots[4].level = 0
	for i in 4:
		var price := ["0","0","0","0","0","0"]
		var deficit := price.duplicate()
		price[0 if i < 2 else 3] = "11"
		var second := [1, 2, 4, 5][i] as int
		price[second] = "61" if i == 2 else "13"
		if i == 2: deficit[second] = "9"
		data.orders.append({"index":i, "name":["Кузница", "Обоз", "Поставка", "Ювелирный заказ"][i],
			"gold":"0" if i == 0 else "9", "metal":"3" if i == 0 else "0",
			"completed":"0", "cost":price, "deficit":deficit, "can_fulfill":i != 2,
			"reason":"Завершите улучшения двух участков заказа." if i == 2 else ""})
	return data

func _run() -> void:
	create_timer(15).timeout.connect(func(): quit(1))
	_check(not Board.available(fixture()), "Старый снимок не должен предлагать заказы")
	_check(Board.balance("18446744073709551599", "9") == "18446744073709551608", "Точная выплата")
	_check(Board.balance("10000000000000000000", "1", true) == "9999999999999999999", "Точный остаток")
	_check(Board.balance("19", "19", true) == "0", "Последняя единица")
	view.handle_input_locally = true
	view.size_2d_override_stretch = true
	root.add_child(view)
	var host := Control.new()
	view.add_child(host)
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	section = Control.new()
	host.add_child(section)
	section.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	origin = Lands.UI.button("Заказы")
	section.add_child(origin)
	for width in [740, 1280]:
		for factor: float in [1.0, 1.25]:
			view.size = Vector2i(width, 720)
			view.size_2d_override = Vector2i(Vector2(view.size) / factor)
			sample = "%d × 720, %d%%" % [width, roundi(factor*100)]
			for frame in 3: await process_frame
			await _overview()
			await _review()
			await _payment()
	if not failed: print("GL_LAND_ORDERS_OK")
	quit(1 if failed else 0)

func _open(index: int, paid := false) -> void:
	board = Board.new()
	board.fulfilled.connect(func(i): fulfilled.append(i))
	board.present(section, origin, offers(), WALLET, index, paid)

func _layout(sheet: Control) -> void:
	for frame in 6: await process_frame
	var bounds := Rect2(Vector2.ZERO, section.size)
	_check(bounds.encloses(sheet.sheet.get_global_rect()), "Диалог в окне")
	_check(sheet.scroll.get_v_scroll_bar().max_value <= sheet.scroll.size.y + 1, "Действия без прокрутки")
	for item in sheet.content.find_children("*", "Control", true, false):
		if not item.is_visible_in_tree() or not (item is Button or item is Label): continue
		_check(sheet.sheet.get_global_rect().grow(1).encloses(item.get_global_rect()), "Границы " + item.name)
		if item is Label:
			_check(item.get_visible_line_count() >= item.get_line_count(), "Перенос строки")
		if item is Button:
			_check(item.size.y >= 40, "Высота кнопки")

func _overview() -> void:
	_open(2)
	await _layout(board)
	_check(board.choices[2].has_focus() and board.action.disabled, "Недоступный заказ можно изучить")
	_check(_text(board).contains("Не хватает 9") and _text(board).contains("Серебряный рудник"), "Нужны участок и дефицит")
	board.choices[1].grab_focus()
	_key(KEY_ENTER)
	var next := offers()
	next.key = "fresh"
	next.plots[0].stock = "120"
	board.update(next, WALLET)
	_check(board.selected == 1 and board.choices[1].has_focus() and _text(board).contains("Останется 109"),
		"Пополнение должно сохранить выбор и фокус, обновить остаток")
	_escape()
	_check(origin.has_focus(), "Выход возвращает фокус")
	await process_frame

func _text(sheet: Control) -> String:
	var result := ""
	for label in sheet.find_children("*", "Label", true, false):
		if label.is_visible_in_tree(): result += label.text + "\n"
	return result

func _review() -> void:
	_open(1)
	board.refreshing = true
	board.action.pressed.emit()
	_check(not is_instance_valid(board.confirmation), "Нельзя подтвердить старый снимок")
	board.update(offers(), WALLET)
	var review := board.confirmation
	await _layout(review)
	_check(review.cancel.has_focus() and _text(review).contains(Lands.Stock.amount("18446744073709551608")),
		"Проверка суммы до подтверждения")
	_escape()
	_check(board.action.has_focus() and fulfilled.is_empty(), "Esc должен отменить без оплаты")
	board.action.pressed.emit()
	var invalid := board.confirmation
	board.update(offers(), WALLET)
	invalid.action.pressed.emit()
	_check(fulfilled.is_empty() and not is_instance_valid(board.confirmation), "Прежнее подтверждение недействительно")
	board.close()
	await process_frame

func _mouse(at: Vector2, down: bool, twice := false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.double_click = twice
	event.position = at
	view.push_input(event, true)

func _payment() -> void:
	_open(3)
	board.action.pressed.emit()
	await _layout(board.confirmation)
	var confirm := board.confirmation.action
	var at := confirm.get_global_rect().get_center()
	_mouse(at, true)
	var motion := InputEventMouseMotion.new()
	motion.position = at + Vector2(32,0)
	view.push_input(motion, true)
	_mouse(at, false)
	_mouse(at, true, true)
	_mouse(at, false)
	_check(fulfilled.is_empty(), "Протягивание и двойной щелчок не должны подтверждать")
	_mouse(at, true)
	_mouse(at, false)
	confirm.pressed.emit()
	_check(fulfilled == [3], "Одно подтверждение должно сдать ровно один заказ")
	fulfilled.clear()
	_open(3, true)
	await _layout(board)
	_check(board.choices[3].has_focus() and _text(board).contains("Заказ сдан"), "После оплаты нужен результат и фокус")
	board.close()
	await process_frame
