extends "order_sheet.gd"

const Sheet := preload("order_sheet.gd")
const Stock := preload("stock.gd")
const Icons := preload("../desktop/resources/icons.gd")
const Ledger := preload("../desktop/ledger.gd")

signal fulfilled(index: int, count: int)
signal resumed

var selected := -1
var quantity := 1
var choices := {}
var confirmation: Sheet
var refreshing := false
var _review_after_read := false
var _grid := GridContainer.new()
var _picker := UI.row(UI.TIGHT)
var _less := UI.button("−")
var _more := UI.button("+")
var _amount := UI.label("", "number")
var _maximum := UI.button("Максимум")
var _details := UI.column(UI.TIGHT)
var _notice := UI.paragraph("", "text", UI.GOOD)
var _recheck := UI.paragraph("", "text", UI.GOLD)
var _data := {}
var _wallet := {}

# Счётчики приходят как u64 в строках. Показываем точный прогноз без
# преобразования в float или переполнения знакового int движка.
static func balance(before: String, delta: String, spend := false) -> String:
	var result := ""
	var carry := 0
	for i in range(1, maxi(before.length(), delta.length()) + 1):
		var digit := int(before[-i]) if i <= before.length() else 0
		var change := int(delta[-i]) if i <= delta.length() else 0
		var value := digit + carry + (-change if spend else change)
		carry = -1 if value < 0 else 1 if value >= 10 else 0
		result = str(posmod(value, 10)) + result
	if carry < 0: return ""
	if carry > 0: return "1" + result
	return "0" if result.lstrip("0").is_empty() else result.lstrip("0")

static func available(data: Dictionary) -> bool:
	return data.get("orders") is Array and not data.orders.is_empty()

static func _currency(order: Dictionary) -> String:
	return "gold" if order.gold != "0" else "metal"

static func _max_count(order: Dictionary) -> int:
	if not order.can_fulfill: return 0
	# Старый адаптер разрешает только одиночную сдачу.
	var value: Variant = order.get("max_count", 1)
	if (value is int or value is float) and value >= 1 and value <= 96 and value == int(value):
		return int(value)
	return 0

# Цены и выплаты за один комплект ограничены моделью. Запасы и казна
# остаются десятичными строками, в том числе при расчёте остатка.
static func _total(unit: String, count: int) -> String:
	return unit if count == 1 else str(int(unit) * count)

static func _reward(order: Dictionary, count := 1) -> String:
	var key := _currency(order)
	return "%s +%s" % [Ledger.NAMES[key], Stock.amount(_total(order[key], count))]

func _resize() -> void:
	super._resize()
	content.add_theme_constant_override("separation", UI.INSET)

func present(area: Control, source: Button, data: Dictionary, wallet: Dictionary, index := -1, delivered := false, count := 1) -> void:
	open(area, source, "Заказы гильдии", UI.LIST)
	_grid.columns = 2
	for axis in ["h_separation", "v_separation"]:
		_grid.add_theme_constant_override(axis, UI.TIGHT)
	body.add_theme_constant_override("separation", UI.TIGHT)
	body.add_child(_grid)
	body.add_child(UI.rule())
	_build_picker()
	body.add_child(_details)
	body.add_child(_notice)
	_notice.hide()
	body.add_child(_recheck)
	_recheck.hide()
	actions("Проверить заказ", _review)
	cancel.text = "К карте"
	selected = index
	quantity = 1 if delivered else count
	update(data, wallet)
	if delivered:
		var order := _current()
		var key := _currency(order)
		var title := "Заказ сдан" if count == 1 else "Заказ сдан ×%d" % count
		_notice.text = "%s · %s · После сдачи %s" % [title, _reward(order, count), Stock.amount(wallet[key])]
		_notice.show()
	choices[selected].grab_focus()

func _build_picker() -> void:
	body.add_child(_picker)
	var label := UI.label("Комплекты", "control")
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	_amount.custom_minimum_size.x = 80
	_amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for node in [label, _less, _amount, _more, _maximum]:
		_picker.add_child(node)
	for button in [_less, _more, _maximum]:
		button.custom_minimum_size.y = UI.HIT
	_less.accessibility_name = "Уменьшить количество"
	_more.accessibility_name = "Увеличить количество"
	_less.tooltip_text = "Уменьшить количество · −"
	_more.tooltip_text = "Увеличить количество · +"
	_maximum.tooltip_text = "Все доступные комплекты · End"
	_less.pressed.connect(func(): _choose(quantity - 1))
	_more.pressed.connect(func(): _choose(quantity + 1))
	_maximum.pressed.connect(func(): _choose(_max_count(_current())))

func _input(event: InputEvent) -> void:
	if _picker.is_visible_in_tree() and not is_instance_valid(confirmation) and event is InputEventKey \
			and event.pressed and not event.is_command_or_control_pressed() and not event.alt_pressed:
		match event.keycode:
			KEY_MINUS, KEY_KP_SUBTRACT: _choose(quantity - 1)
			KEY_PLUS, KEY_EQUAL, KEY_KP_ADD: _choose(quantity + 1)
			KEY_HOME: _choose(1)
			KEY_END: _choose(_max_count(_current()))
			_:
				super._input(event)
				return
		get_viewport().set_input_as_handled()
		return
	super._input(event)

func _choose(count: int) -> void:
	if not _picker.is_visible_in_tree() or is_instance_valid(confirmation): return
	count = clampi(count, 1, _max_count(_current()))
	if count == quantity: return
	cancel_pointer()
	_review_after_read = false
	quantity = count
	_draw_orders()

func _current() -> Dictionary:
	for order in _data.orders:
		if int(order.index) == selected: return order
	return {}

func review_again(reason := "Зал завершён.") -> void:
	explain_rejection(reason + " Проверьте заказ заново.")

func explain_rejection(reason: String) -> void:
	_notice.hide()
	_recheck.text = "Заказ не сдан. " + reason
	_recheck.show()
	choices[selected].grab_focus()

func update(data: Dictionary, wallet: Dictionary) -> void:
	var review := _review_after_read
	_review_after_read = false
	refreshing = false
	var interrupted := is_instance_valid(confirmation)
	if interrupted: confirmation.close()
	_data = data
	_wallet = wallet
	if _current().is_empty():
		selected = int(data.orders[0].index)
		quantity = 1
	var reduced := quantity > maxi(1, _max_count(_current()))
	if reduced:
		quantity = 1
		cancel_pointer()
	if choices.keys() != data.orders.map(func(order): return int(order.index)):
		for child in _grid.get_children():
			_grid.remove_child(child)
			child.queue_free()
		choices.clear()
		for order in data.orders:
			var button := UI.button("")
			button.size_flags_horizontal = SIZE_EXPAND_FILL
			button.accessibility_name = order.name
			var fields := UI.row(UI.TIGHT)
			var title := UI.label(order.name, "control")
			title.size_flags_horizontal = SIZE_EXPAND_FILL
			fields.add_child(title)
			fields.add_child(Icons.icon(_currency(order), 24))
			fields.add_child(UI.label("+" + Stock.amount(order[_currency(order)]), "number", UI.GOLD))
			var pad := UI.inset(fields, UI.TIGHT)
			button.add_child(pad)
			pad.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
			for child in button.find_children("*", "Control", true, false):
				child.mouse_filter = MOUSE_FILTER_IGNORE
			button.pressed.connect(_select.bind(int(order.index)))
			_grid.add_child(button)
			choices[int(order.index)] = button
	_draw_orders()
	if reduced: review_again("Количество изменилось.")
	elif interrupted: review_again("Условия изменились.")
	elif review and not action.disabled: _review()

func _select(index: int) -> void:
	if not visible or is_instance_valid(confirmation): return
	_review_after_read = false
	if selected != index:
		_recheck.hide()
		quantity = 1
	selected = index
	_notice.hide()
	_draw_orders()

func _draw_orders() -> void:
	for order in _data.orders:
		var index := int(order.index)
		var button: Button = choices[index]
		button.theme_type_variation = UI.button_variant("selected" if index == selected else "normal")
		button.accessibility_description = _reward(order) + " · " + ("Выбран" if index == selected else order.reason)
	for child in _details.get_children():
		_details.remove_child(child)
		child.queue_free()
	var order := _current()
	var limit := _max_count(order)
	var focus := get_viewport().gui_get_focus_owner()
	_picker.visible = limit > 1
	_amount.text = "%d из %d" % [quantity, limit]
	_less.disabled = quantity <= 1
	_more.disabled = quantity >= limit
	if focus in [_less, _more, _maximum] and (not _picker.visible or focus.disabled):
		choices[selected].grab_focus()
	var payout := UI.row(UI.TIGHT)
	payout.add_child(UI.label(order.name + (" ×%d" % quantity if quantity > 1 else ""), "item"))
	payout.add_child(Icons.icon(_currency(order), 28))
	payout.add_child(UI.label(_reward(order, quantity), "control", UI.GOLD))
	var count := UI.paragraph("Сдано · " + Stock.amount(order.completed), "note")
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	payout.add_child(count)
	_details.add_child(payout)
	for plot in _data.plots:
		var i := int(plot.index)
		if order.cost[i] == "0": continue
		var row := UI.row(UI.TIGHT)
		row.add_child(Stock.icon(i, 32))
		var land := UI.column(0)
		land.size_flags_horizontal = SIZE_EXPAND_FILL
		land.add_child(UI.paragraph(plot.resource_name, "control"))
		var state := "Улучшено" if plot.level > 0 else "Улучшите участок"
		if plot.remaining_secs > 0: state = "Ещё %d с" % plot.remaining_secs
		land.add_child(UI.paragraph("%s · %s" % [plot.name, state], "note", UI.GOOD if plot.level > 0 else UI.MUTED))
		row.add_child(land)
		var figures := UI.column(0)
		var cost := _total(order.cost[i], quantity)
		var price := UI.label("Есть %s · Нужно %s" % [Stock.amount(plot.stock), Stock.amount(cost)], "number")
		price.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		figures.add_child(price)
		var enough: bool = order.deficit[i] == "0"
		var amount := balance(plot.stock, cost, true) if enough else str(order.deficit[i])
		var rest := UI.label(("Останется " if enough else "Не хватает ") + Stock.amount(amount), "note", UI.GOOD if enough else UI.WARN)
		rest.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		figures.add_child(rest)
		row.add_child(figures)
		_details.add_child(row)
	if limit == 0:
		_details.add_child(UI.paragraph(order.reason, "text", UI.WARN))
	action.disabled = limit < quantity

func _review() -> void:
	if not visible or action.disabled or is_instance_valid(confirmation): return
	if refreshing:
		_review_after_read = true
		return
	_recheck.hide()
	var order := _current()
	confirmation = Sheet.new()
	confirmation.open(self, action, "Сдать заказ?", UI.CHOICE)
	var title: String = order.name if quantity == 1 else "%s · Комплектов %d" % [order.name, quantity]
	confirmation.body.add_child(UI.label(title, "item", UI.GOLD))
	for plot in _data.plots:
		var cost: String = order.cost[int(plot.index)]
		if cost != "0":
			_change(plot.key, plot.resource_name, plot.stock, _total(cost, quantity), true)
	confirmation.body.add_child(UI.rule())
	var key := _currency(order)
	_change(key, Ledger.NAMES[key], _wallet[key], _total(order[key], quantity), false)
	var caption := "Сдать заказ" if quantity == 1 else "Сдать заказ ×%d" % quantity
	confirmation.actions(caption, _submit.bind(confirmation))
	confirmation.closed.connect(_cancel_review)

func _change(key: String, title: String, before: String, amount: String, spend: bool) -> void:
	var row := UI.row(UI.TIGHT)
	row.add_child(Icons.icon(key, 28))
	var labels := UI.column(0)
	labels.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(labels)
	labels.add_child(UI.label(title + ("  −" if spend else "  +") + Stock.amount(amount), "control", UI.INK if spend else UI.GOLD))
	var values := "%s  →  %s" % [Stock.amount(before), Stock.amount(balance(before, amount, spend))]
	labels.add_child(UI.paragraph(values, "number"))
	confirmation.body.add_child(row)

func _cancel_review() -> void:
	confirmation = null
	resumed.emit()

func _submit(review: Sheet) -> void:
	if not visible or review != confirmation or not is_instance_valid(review) or review.action.disabled or refreshing: return
	confirmation.action.disabled = true
	close()
	fulfilled.emit(selected, quantity)

func close() -> void:
	if is_instance_valid(confirmation): confirmation.close()
	super.close()
