extends Control

# Экран остаётся частью home. Отправка и чтение ответа принадлежат main.
const UI := preload("../design/ui.gd")
const Stock := preload("stock.gd")
const Landscape := preload("map.gd")
const Orders := preload("orders.gd")
const GuildOrders := preload("guild_orders.gd")

signal requested(request: Dictionary)
signal closed

enum Destination { NONE, ROSTER, RECALL, DEVELOPMENT, YARD, JOBS }

var _area := UI.column(0)
var _header := BoxContainer.new()
var _back := UI.button("")
var _heading := UI.label("Земли гильдии", "page")
var _jobs := UI.button("Заказы")
var _board: GuildOrders
var _wallet := {}
var _job := -1
var _job_count := 1
var _stock := Stock.new()
var _map := Landscape.new()
var _dock := BoxContainer.new()
var _summary := UI.row(UI.GAP)
var _title := UI.label("", "item")
var _status := UI.paragraph("", "note")
var _buttons := UI.row(UI.GAP)
var _guard := UI.button("Назначить", "primary")
var _recall := UI.button("Отозвать")
var _improve := UI.button("Развитие")
var _alert := UI.row()
var _warning := UI.paragraph("", "text", UI.WARN)
var _retry := UI.button("Обновить")
var _dialog: Orders
var _data := {}
var _index := -1
var _pending := ""
var _campaign := ""
var _after_refresh := Destination.NONE
var _active := Destination.NONE
var _timer := Timer.new()
var _window: Window
var _original_canvas: Vector2i

func _init() -> void:
	hide()
	name = "Lands"
	theme = UI.theme_for()

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_area)
	_area.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_bar(_header, SIDE_BOTTOM)
	var caption := UI.row(UI.INSET)
	_back.custom_minimum_size = Vector2(124, UI.HIT)
	_back.pressed.connect(_navigate.bind(Destination.YARD))
	caption.add_child(_back)
	caption.add_child(_heading)
	_jobs.custom_minimum_size = Vector2(108, UI.HIT)
	_jobs.pressed.connect(_navigate.bind(Destination.JOBS))
	caption.add_child(_jobs)
	_jobs.hide()
	_header.add_child(caption)
	_header.add_child(_stock)
	_area.add_child(_map)
	_map.selected.connect(_select)
	_bar(_dock, SIDE_TOP)
	_summary.size_flags_horizontal = SIZE_EXPAND_FILL
	_dock.add_child(_summary)
	for i in Stock.KEYS.size() + 2:
		_summary.add_child(Stock.icon(i, 36))
	var lines := UI.column(0)
	lines.size_flags_horizontal = SIZE_EXPAND_FILL
	lines.add_child(_title)
	lines.add_child(_status)
	_summary.add_child(lines)
	_dock.add_child(_buttons)
	_guard.pressed.connect(_navigate.bind(Destination.ROSTER))
	_recall.pressed.connect(_navigate.bind(Destination.RECALL))
	_improve.pressed.connect(_navigate.bind(Destination.DEVELOPMENT))
	for button in [_improve, _recall, _guard]:
		button.custom_minimum_size.x = 144
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		_buttons.add_child(button)
	_alert.add_child(_warning)
	_alert.add_child(_retry)
	_retry.custom_minimum_size.x = 120
	_retry.pressed.connect(_read.bind("retry"))
	_bar(_alert, SIDE_BOTTOM)
	_area.move_child(_alert.get_parent(), 1)
	_alert.get_parent().hide()
	add_child(_timer)
	_timer.one_shot = true
	_timer.timeout.connect(_refresh)
	resized.connect(_fit)
	visibility_changed.connect(_canvas)
	tree_exiting.connect(_restore_canvas)
	_fit()

# В реальной сцене Godot по умолчанию сохраняет пропорции 1280 × 720.
# Для карты нужны размеры самого окна с учётом пользовательского масштаба.
func _canvas() -> void:
	if not is_visible_in_tree():
		_restore_canvas()
		return
	if get_viewport() != get_window(): return
	if _window == null:
		_window = get_window()
		_original_canvas = _window.content_scale_size
		_window.size_changed.connect(_canvas)
	var canvas := _window.size.max(Vector2i(740, 720))
	if _window.content_scale_size != canvas:
		_window.content_scale_size = canvas

func _restore_canvas() -> void:
	if not is_instance_valid(_window): return
	_window.size_changed.disconnect(_canvas)
	_window.content_scale_size = _original_canvas
	_window = null

func _bar(content: Control, edge: int) -> void:
	var bar := PanelContainer.new()
	var frame := UI.box(Color("0e222e"), UI.BRONZE, 0)
	frame.set_corner_radius_all(0)
	frame.set_border_width(edge, 1)
	frame.content_margin_top = UI.GAP
	frame.content_margin_bottom = UI.GAP
	frame.content_margin_left = UI.INSET
	frame.content_margin_right = UI.INSET
	bar.add_theme_stylebox_override("panel", frame)
	bar.add_child(content)
	_area.add_child(bar)

func _fit() -> void:
	_stock.fit(size.x >= 1240)
	_header.vertical = size.x < (1100 if _jobs.visible else 1030)
	_heading.text = "Земли" if _jobs.visible and not _header.vertical and size.x < 1450 else "Земли гильдии"
	_header.add_theme_constant_override("separation", UI.TIGHT if _header.vertical else UI.BLOCK)
	_heading.theme = UI.theme_for(_header.vertical)
	_dock.vertical = size.x < 980
	_dock.add_theme_constant_override("separation", UI.TIGHT if _dock.vertical else UI.INSET)
	_buttons.size_flags_horizontal = SIZE_FILL if _dock.vertical else SIZE_SHRINK_END

func reset() -> void:
	_map.detail = -1
	_clear_jobs()
	if is_instance_valid(_dialog): _dialog.close()
	_timer.stop()
	hide()
	_data = {}
	_index = -1
	_pending = ""
	_campaign = ""
	_after_refresh = Destination.NONE
	_active = Destination.NONE

func _return_label(from_construction: bool) -> void:
	_back.text = "←  К стройке" if from_construction else "←  Во двор"
	_back.tooltip_text = "Вернуться к стройке" if from_construction else "Вернуться во двор"
	_back.accessibility_name = _back.tooltip_text

func return_to_world() -> void:
	_back.text = "←  К карте"
	_back.tooltip_text = "Вернуться к карте мира"
	_back.accessibility_name = _back.tooltip_text

func open(index := -1, from_construction := false) -> void:
	if visible: return
	_return_label(from_construction)
	_index = index if index in range(Stock.KEYS.size()) else -1
	_map.detail = _index
	_alert.get_parent().hide()
	_map.hide()
	_stock.hide()
	_dock.get_parent().hide()
	show()
	_back.grab_focus()
	_read("enter")

func _read(phase: String) -> void:
	if not _pending.is_empty(): return
	_pending = phase
	requested.emit({"op":"lands"})

func _write(order: Dictionary, phase := "") -> void:
	if not _pending.is_empty() or _data.is_empty() or _warning.is_visible_in_tree(): return
	_timer.stop()
	_pending = order.action if phase.is_empty() else phase
	requested.emit({"op":"land", "key":_data.key, "revision":_data.revision, "order":order})

func _finish() -> void:
	reset()
	closed.emit()

func _refresh() -> void:
	if is_instance_valid(_board):
		if is_instance_valid(_board.confirmation): return
		_board.refreshing = true
	if visible and not is_instance_valid(_dialog) and not _warning.is_visible_in_tree():
		_read("refresh")

# run_ack уже содержит снимок земель. Отдельное чтение сменило бы ключ.
# Если чтение уже в очереди, переход обработает его собственный ответ.
func sync_after_run(home: Dictionary) -> bool:
	if _data.is_empty() or _pending in ["enter", "refresh", "retry"] or _warning.is_visible_in_tree():
		return false
	var data: Dictionary = home.lands if home.get("lands") is Dictionary else {}
	if _campaign == home.get("campaign_id", "") and _data.key == data.get("key") and _data.revision == data.get("revision"):
		return false
	# Сохраняем назначение перехода, но не подтверждение и не выбранного героя.
	var focused := -1
	var cancel := false
	var close := false
	if is_instance_valid(_dialog):
		focused = _dialog._choices.find(get_viewport().gui_get_focus_owner())
		cancel = _dialog.cancel.has_focus()
		close = _dialog.close_button.has_focus()
	# После нажатия «Сдать заказ» окно уже закрыто, а приказ ещё в очереди.
	# Обычный обзор обновляем на месте, чтобы следующий зал не сбил фокус.
	var interrupted := _pending in ["fulfill", "fulfill_batch"]
	if is_instance_valid(_board) and is_instance_valid(_board.confirmation):
		interrupted = true
		_job_count = _board.quantity
		_board.close()
		_after_refresh = Destination.JOBS
	elif is_instance_valid(_dialog) or not _pending.is_empty():
		_after_refresh = _active
	_pending = "refresh"
	receive({"ok":true, "home":home})
	if interrupted and is_instance_valid(_board):
		_board.review_again()
	if is_instance_valid(_dialog):
		if cancel: _dialog.cancel.grab_focus()
		elif close: _dialog.close_button.grab_focus()
		elif focused >= 0 and focused < _dialog._choices.size() and not _dialog._choices[focused].disabled:
			_dialog._choices[focused].grab_focus()
	return true

func receive(answer: Dictionary) -> bool:
	if not visible or answer.get("page", "home") != "home":
		reset()
		return false
	# Нельзя подтвердить уже открытую смету или выбор поверх нового снимка.
	if is_instance_valid(_dialog): _dialog.close()
	_timer.stop()
	var phase := _pending
	_pending = ""
	var destination := _after_refresh
	_after_refresh = Destination.NONE
	var home: Dictionary = answer.home if answer.get("home") is Dictionary else {}
	var data: Dictionary = home.lands if home.get("lands") is Dictionary else {}
	var fresh: bool = data.get("key") is String and data.get("revision") is String \
		and data.get("plots") is Array and data.plots.size() == Stock.KEYS.size()
	var ok: bool = answer.get("ok", false) and fresh
	# При отказе всей партии адаптер возвращает новый ключ и остатки.
	# Повторное чтение снова сменило бы ключ. Возвращаемся к выбору.
	var rejected: bool = not ok and phase == "fulfill_batch" and fresh and not data.has("error") \
		and home.get("campaign_id", "") == _campaign and data.key != _data.key \
		and GuildOrders.available(data) and home.get("gold") is String and home.get("metal") is String
	var usable := ok or rejected
	_alert.get_parent().visible = not usable
	for button in [_improve, _recall, _guard]:
		button.disabled = not usable
	if not usable:
		_warning.text = answer.get("error", data.get("error", "Не удалось обновить земли."))
	if fresh:
		var campaign: String = home.get("campaign_id", "")
		if not _campaign.is_empty() and _campaign != campaign:
			_map.detail = -1
			_return_label(false)
			_clear_jobs()
			_active = Destination.NONE
			_index = -1
			destination = Destination.NONE
			phase = ""
		elif destination == Destination.RECALL and _index >= 0 \
				and _data.plots[_index].guard != data.plots[_index].guard:
			destination = Destination.NONE
		_campaign = campaign
		_data = data
		_wallet = {"gold":home.get("gold"), "metal":home.get("metal")}
		_jobs.visible = GuildOrders.available(data) and _wallet.gold is String and _wallet.metal is String
		if not _jobs.visible: _clear_jobs()
		_fit()
		_render()
	_jobs.disabled = not usable
	if not usable:
		if is_instance_valid(_board): _board.close()
		_retry.grab_focus()
		return true
	if is_instance_valid(_board):
		_board.update(_data, _wallet)
		_schedule()
		return true
	match phase:
		"fulfill", "fulfill_batch":
			_open_jobs(ok)
			if rejected:
				_board.explain_rejection(answer.get("error", "Проверьте количество и цену заново."))
			return true
		"retry":
			if _active == Destination.JOBS and _jobs.visible:
				_navigate(Destination.JOBS)
				return true
			if _index >= 0: _map.marks[_index].grab_focus()
			else: _back.grab_focus()
		"enter":
			_write({"action":"settle"}, "arrive")
			return true
		"leave":
			_finish()
			return true
		"join":
			_navigate(Destination.ROSTER)
			return true
		"refresh":
			if destination != Destination.NONE:
				_navigate(destination)
				if not _pending.is_empty() or is_instance_valid(_dialog): return true
		_:
			if _index >= 0: _map.marks[_index].grab_focus()
			else: _back.grab_focus()
	_schedule()
	return true

func _schedule() -> void:
	for plot in _data.plots:
		if plot.remaining_secs > 0:
			_timer.start(1)
			return
	if _data.plots.any(func(plot): return plot.guard != ""):
		_timer.start(5)

func _render() -> void:
	_stock.show()
	_map.show()
	_dock.get_parent().show()
	_stock.present(_data.plots)
	_map.present(_data.plots, _index)
	_buttons.visible = _index >= 0
	for i in Stock.KEYS.size() + 2:
		_summary.get_child(i).visible = i == (_index if _index >= 0 else Stock.SHIELD)
	if _index < 0:
		var count := 0
		for plot in _data.plots:
			if plot.guard != "": count += 1
		_title.text = "Под охраной · %d из %d" % [count, _data.plots.size()]
		_status.text = "Выберите землю. Первый караул закрепит её за гильдией и начнёт добычу."
		return
	var plot: Dictionary = _data.plots[_index]
	_title.text = "%s · %s" % [plot.name, plot.resource_name]
	_status.text = "В запасе %s" % Stock.amount(plot.stock)
	if plot.guard == "":
		_status.text += "   ·   При охране +%s/мин" % plot.base_rate
	else:
		_status.text += "   ·   +%s/мин   ·   Защитник · %s" % [plot.rate, plot.guard_name]
	_guard.text = "Назначить" if plot.guard == "" else "Заменить"
	_recall.visible = plot.guard != ""
	_improve.text = "Развитие · %d с" % plot.remaining_secs if plot.remaining_secs > 0 else "Развитие · ур. %d" % plot.level

func _select(index: int) -> void:
	if _pending not in ["", "refresh"]: return
	_after_refresh = Destination.NONE
	_index = index
	_render()
	if not _guard.disabled: _guard.grab_focus()

func _orders() -> Orders:
	_timer.stop()
	_dialog = Orders.new()
	_dialog.ordered.connect(_write)
	_dialog.closed.connect(_orders_closed)
	return _dialog

func _orders_closed() -> void:
	_dialog = null
	_schedule()

func _clear_jobs() -> void:
	if is_instance_valid(_board): _board.close()
	_jobs.hide()
	_wallet = {}
	_job = -1
	_job_count = 1

func _open_jobs(delivered := false) -> void:
	if not _jobs.visible or _jobs.disabled: return
	_board = GuildOrders.new()
	_board.closed.connect(_jobs_closed)
	_board.resumed.connect(_schedule)
	_board.fulfilled.connect(_fulfill)
	_board.present(_area, _jobs, _data, _wallet, _job, delivered, _job_count)
	_job_count = 1
	_schedule()

func _jobs_closed() -> void:
	_job = _board.selected
	_board = null
	if not _warning.is_visible_in_tree(): _active = Destination.NONE
	_schedule()

func _fulfill(index: int, count: int) -> void:
	_active = Destination.JOBS
	_job_count = count
	var order := {"action":"fulfill", "index":index}
	if count > 1:
		order = {"action":"fulfill_batch", "index":index, "count":count}
	_write(order)

func _navigate(destination: Destination) -> void:
	if not is_visible_in_tree() or is_instance_valid(_dialog) or is_instance_valid(_board): return
	# Чтение меняет ключ. Запоминаем только переход, без приказа,
	# выбранного спутника или цены. Окно построим по новому ответу.
	if _pending == "refresh":
		_after_refresh = destination
		return
	if not _pending.is_empty(): return
	_active = destination
	if destination == Destination.JOBS:
		_open_jobs()
		return
	if destination == Destination.YARD:
		if _data.is_empty() or _warning.is_visible_in_tree():
			_finish()
		else:
			_write({"action":"settle"}, "leave")
		return
	if _index < 0 or _warning.is_visible_in_tree(): return
	var plot: Dictionary = _data.plots[_index]
	match destination:
		Destination.ROSTER:
			_orders().roster(_area, _guard, _data, plot)
		Destination.RECALL:
			if plot.guard != "": _orders().recall(_area, _recall, plot)
		Destination.DEVELOPMENT:
			_orders().development(_area, _improve, _data.plots, plot)

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or is_instance_valid(_dialog) or is_instance_valid(_board): return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if event.echo or _pending not in ["", "refresh"]: return
		if _index >= 0 and not _data.is_empty() and _map.detail < 0:
			var previous := _index
			_after_refresh = Destination.NONE
			_index = -1
			_render()
			_map.marks[previous].grab_focus()
		else:
			_navigate(Destination.YARD)
