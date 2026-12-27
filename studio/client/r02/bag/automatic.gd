extends Control

signal requested(request: Dictionary)
signal closed()

const GOLD := Color("f1c986")
const LIGHT := Color("f7efde")
const SOFT := Color("b8ced1")
const GREEN := Color("9ce3b9")
const KEYS := ["gray", "green", "blue"]
const COLORS := [Color("c6cfd3"), GREEN, Color("96caff")]
const NAMES := ["Серые", "Зелёные", "Синие"]
const OPTIONS := ["Оставлять", "Разбирать", "Разбирать, кроме комплектов"]
const PAGE := 5

var _enabled := CheckBox.new()
var _menus: Array[OptionButton] = []
var _back: Button
var _trial: Button
var _confirm: Button
var _prev: Button
var _next: Button
var _balance: Label
var _heading: Label
var _hint: Label
var _notice: Label
var _pages: Label
var _list := Control.new()
var _history: Array = []
var _recent: Array = []
var _offer: Dictionary = {}
var _record := ""
var _page := 0
var _history_page := 0
var _pending := false
var _operation := ""


func _ready() -> void:
	set_anchors_preset(PRESET_CENTER)
	offset_left = -640
	offset_right = 640
	offset_top = -360
	offset_bottom = 360
	var bag = get_parent()
	bag._label(self, Rect2(36, 16, 580, 50), 32, GOLD).text = "Авторазбор"
	_balance = bag._label(self, Rect2(660, 20, 350, 44), 21, LIGHT)
	_back = bag._button(self, Rect2(1036, 20, 208, 44), "В сумку   Esc", leave)
	_enabled.text = "Разбирать новую добычу"
	_enabled.add_theme_font_size_override("font_size", 19)
	bag._place(self, _enabled, Rect2(36, 92, 394, 46))
	for i in KEYS.size():
		var y := 158 + 98 * i
		bag._label(self, Rect2(36, y, 394, 30), 18, COLORS[i]).text = NAMES[i]
		var menu := OptionButton.new()
		menu.accessibility_name = NAMES[i]
		for option in OPTIONS:
			menu.add_item(option)
		bag._place(self, menu, Rect2(36, y + 34, 394, 46))
		_menus.append(menu)
	_hint = bag._label(self, Rect2(36, 448, 394, 128), 17, SOFT)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_trial = bag._button(self, Rect2(36, 600, 394, 54), "Проверить правила", _preview)
	_heading = bag._label(self, Rect2(464, 88, 780, 52), 21, GOLD)
	bag._place(self, _list, Rect2(464, 150, 780, 430))
	_prev = bag._button(self, Rect2(464, 600, 50, 54), "‹", _turn.bind(-1))
	_pages = bag._label(self, Rect2(528, 600, 152, 54), 17, SOFT)
	_next = bag._button(self, Rect2(684, 600, 50, 54), "›", _turn.bind(1))
	_confirm = bag._button(self, Rect2(748, 600, 496, 54), "", _commit)
	_notice = bag._label(self, Rect2(36, 658, 1208, 58), 17, LIGHT)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func open(view: Dictionary, recent: Array = []) -> void:
	_recent = recent.duplicate()
	_page = 0
	_history_page = 0
	_operation = ""
	_record = ""
	_offer = {}
	show()
	present(view)


func present(view: Dictionary) -> void:
	_pending = false
	_balance.text = "Металл   %s" % view.metal
	_history = view.history
	if not _recent.is_empty():
		_history = _history.filter(func(row: Dictionary): return row.id in _recent)
	_offer = view.get("sort_offer", {})
	if _operation.is_empty() or _operation == "sort_confirm":
		_enabled.set_pressed_no_signal(view.rules.automatic)
		for i in _menus.size():
			_menus[i].select(int(view.rules[KEYS[i]]))
	if _offer.is_empty():
		_page = _history_page
		_record = ""
	else:
		_page = 0
	_render()
	_notice.text = view.message if _offer.is_empty() else _offer.message
	_back.grab_focus()


func show_error(message: String) -> void:
	_pending = false
	_offer = {}
	_record = ""
	_page = _history_page
	_render()
	_notice.text = message
	_back.grab_focus()


func _render() -> void:
	var reviewing := not _offer.is_empty()
	_enabled.disabled = reviewing
	for menu in _menus:
		menu.disabled = reviewing
	_trial.visible = not reviewing
	_confirm.visible = reviewing
	_back.text = "Отмена   Esc" if reviewing else "В сумку   Esc"
	_hint.text = "Сначала проверьте правила на содержимом сумки. Существующие вещи останутся на месте. Для них доступен ручной разбор."
	if not reviewing:
		_heading.text = ("Находки похода" if not _recent.is_empty() else "Отчёт") + " · возврат до следующей отправки"
	elif _record.is_empty():
		_heading.text = "Проба на сумке · к разбору %d · металл +%d" % [int(_offer.count), int(_offer.metal)]
		_confirm.text = "Сохранить для новой добычи" if _enabled.button_pressed else "Сохранить и выключить авторазбор"
		_hint.text = "Защищённые вещи остаются в сумке. Если сведений для решения недостаточно, вещь тоже остаётся."
	else:
		_heading.text = "Возврат · стоимость %d ед. металла" % int(_offer.metal)
		_confirm.text = "Вернуть вещь за %d ед. металла" % int(_offer.metal)
		_hint.text = "В сумку вернётся тот же экземпляр с прежней заточкой. Изменения правил не сохранятся."
	_draw_page()


func _turn(step: int) -> void:
	_page += step
	_draw_page()


func _draw_page() -> void:
	var bag = get_parent()
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	var history := _offer.is_empty()
	var rows: Array = _history if history else _offer.rows
	var pages := maxi(1, ceili(float(rows.size()) / PAGE))
	_page = clampi(_page, 0, pages - 1)
	_prev.disabled = _page == 0
	_next.disabled = _page == pages - 1
	_pages.text = "Стр. %d / %d" % [_page + 1, pages]
	if rows.is_empty():
		var empty: Label = bag._label(_list, Rect2(0, 0, 772, 80), 18, SOFT)
		empty.text = "Автоматически разобранных вещей пока нет." if history else "В сумке пока нет вещей для пробы."
		if history and not _recent.is_empty():
			empty.text = "В отчёте нет доступных записей по последним находкам этого похода."
		return
	var start := _page * PAGE
	for i in range(start, mini(start + PAGE, rows.size())):
		var row: Dictionary = rows[i]
		var panel := Panel.new()
		panel.add_theme_stylebox_override("panel", bag._box(Color("172d36"), Color("48636b")))
		bag._place(_list, panel, Rect2(0, (i - start) * 86, 780, 80))
		var title: Label = bag._label(panel, Rect2(14, 4, 540, 30), 18, LIGHT)
		title.text = "%s   ·   №%s" % [row.title, row.id]
		title.tooltip_text = title.text
		title.mouse_filter = MOUSE_FILTER_PASS
		var reason: Label = bag._label(panel, Rect2(14, 34, 540, 43), 15, SOFT)
		reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		reason.text = row.reason
		reason.tooltip_text = row.reason
		reason.mouse_filter = MOUSE_FILTER_PASS
		if history:
			var price := int(row.metal)
			var button: Button = bag._button(panel, Rect2(562, 15, 204, 50),
				"Вернуть за %d" % price, _restore.bind(row.id))
			button.disabled = row.returned or not row.reason.is_empty()
			if row.returned:
				button.text = "Возвращено"
			if row.reason.is_empty():
				reason.text = "Получено металла +%d" % price
		else:
			var action: Label = bag._label(panel, Rect2(562, 15, 204, 50), 17, GREEN if row.keep else GOLD)
			action.text = "Оставить" if row.keep else "Разобрать  %s" % row.value
			if not _record.is_empty():
				action.text = "Металл  %s" % row.value


func _preview() -> void:
	if _pending or not _offer.is_empty():
		return
	_record = ""
	_history_page = _page
	var request := {"op":"sort_preview", "automatic":_enabled.button_pressed}
	for i in _menus.size():
		request[KEYS[i]] = _menus[i].selected
	_send(request)


func preview_return(id: String) -> void:
	for i in _history.size():
		var entry: Dictionary = _history[i]
		if entry.id == id:
			_page = floori(float(i) / PAGE)
			_draw_page()
			if not entry.returned and entry.reason.is_empty():
				_restore(id)
			return
	_notice.text = "Срок возврата истёк. Проверьте отчёт."


func _restore(id: String) -> void:
	if _pending or not _offer.is_empty():
		return
	_record = id
	_history_page = _page
	_send({"op":"sort_return", "id":id})


func _commit() -> void:
	if not _pending and not _offer.is_empty():
		_send({"op":"sort_confirm", "key":_offer.key})


func _send(request: Dictionary) -> void:
	_operation = request.op
	_pending = true
	requested.emit(request)


func leave() -> void:
	if _pending:
		return
	for menu in _menus:
		if menu.get_popup().visible:
			return
	if _offer.is_empty():
		hide()
		closed.emit()
	else:
		_send({"op":"bag"})
