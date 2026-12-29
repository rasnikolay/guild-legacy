extends Control
# Только редакторский стенд. Страницы работают на самостоятельных данных в памяти.

const PAGES := {
	"squad": ["Отряд", "Передать вещь, сохранить состав и провести встречу", preload("res://workshop/squad.tscn")],
	"party": ["Позиции", "Выбрать участников и проверить строй в бою", preload("res://r03/lineup/lineup.tscn")],
	"route": ["Развилки", "Продолжить путь после восстановления из записи", preload("res://r04/path/path.tscn")],
	"signals": ["Разбор боя", "Проследить предупреждение, решение и результат", preload("res://r05/signals/signals.tscn")],
	"groups": ["Два отряда", "Вмешаться в поход и проверить учёт времени", preload("res://r06/groups/groups.tscn")],
	"hours": ["Возвращение", "Проверить паузу, лимит и итог за время отсутствия", preload("res://r07/hours/hours.tscn")],
	"stock": ["Большой склад", "Проверить список перед разбором и вернуть вещь", preload("res://r08/review/review.tscn")],
	"policy": ["Тактика", "Посмотреть на выбор действий до смены плана", preload("res://r09/policy/policy.tscn")],
	"series": ["Тренировка отряда", "Сравнить две тактики и подтвердить серию побед", preload("res://r10/series/series.tscn")],
	"estate": ["План дома", "Приблизить комнату и примерить перестановку", preload("res://r11/estate/estate.tscn")],
}

var backend: Object
var menu := Control.new()
var host := Control.new()
var status := Label.new()
var note := Label.new()
var buttons: Dictionary = {}
var more: Button
var current := ""
var ticket := ""
var screen: Control
var view := {}
var failure := ""
var _back: Button


func _ready() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color("0d1921")
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_back = _button(self, "К списку", Rect2(40, 4, 140, 38), _close)
	more = _button(self, "Другой пример", Rect2(1044, 4, 192, 38), _next)
	_label(self, status, "", Rect2(200, 3, 826, 40), 17, Color("f6dcac"))
	add_child(host)
	host.position = Vector2(42, 46)
	host.size = Vector2(1280,720)
	host.scale = Vector2.ONE * (1196.0 / 1280.0)
	add_child(menu)
	menu.size = Vector2(1280,720)
	_label(menu, Label.new(), "Н А С Л Е Д И Е    Г И Л Ь Д И И", Rect2(118,50,850,30), 15, Color("ebc78a"))
	_label(menu, Label.new(), "Проверка игровых систем", Rect2(116,86,980,60), 38, Color("fff3db"))
	_label(menu, Label.new(), "Пробные данные хранятся до выхода из сценария.", Rect2(118,150,980,36), 19, Color("bed0d4"))
	var y := 190
	for code: String in PAGES:
		var spec: Array = PAGES[code]
		var button := _button(menu, spec[0], Rect2(120,y,264,44), open.bind(code))
		buttons[code] = button
		_label(menu, Label.new(), spec[1], Rect2(416,y,771,44), 20, Color("e4edeb"))
		y += 47
	_label(menu, note, "", Rect2(118,665,1080,45), 19, Color("aee3c9"))
	if ClassDB.class_exists(&"GuildWorkshop"):
		backend = ClassDB.instantiate(&"GuildWorkshop")
	else:
		failure = "Нужна библиотека с флагами engine,prototypes."
		for button: Button in buttons.values():
			button.disabled = true
	_close()


func _button(parent: Control, title: String, box: Rect2, callback: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.position = box.position
	button.size = box.size
	button.add_theme_font_size_override(&"font_size", 18)
	button.add_theme_color_override(&"font_color", Color("ffe6bf"))
	for key in ["normal","hover","pressed","focus"]:
		var skin := StyleBoxFlat.new()
		skin.bg_color = Color("192e37") if key == "normal" else Color("273e47")
		if key == "focus":
			skin.bg_color = Color.TRANSPARENT
		skin.border_color = Color("5b7376") if key == "normal" else Color("e1b976")
		skin.set_border_width_all(2 if key == "focus" else 1)
		skin.set_corner_radius_all(3)
		button.add_theme_stylebox_override(key, skin)
	parent.add_child(button)
	button.pressed.connect(callback)
	return button


func _label(parent: Control, label: Label, title: String, box: Rect2, points: int, color: Color) -> void:
	label.text = title
	label.position = box.position
	label.size = box.size
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.add_theme_font_size_override(&"font_size", points)
	label.add_theme_color_override(&"font_color", color)
	parent.add_child(label)


func _dispatch(command: Dictionary) -> Dictionary:
	var raw: String = backend.dispatch(JSON.stringify(command))
	var reply: Variant = JSON.parse_string(raw)
	if not reply is Dictionary:
		return {"ok":false, "error":"Не удалось прочитать ответ."}
	return reply


func _close() -> void:
	if backend != null:
		_dispatch({"op":"close"})
	if is_instance_valid(screen):
		screen.hide()
		screen.queue_free()
	screen = null
	host.hide()
	status.hide()
	more.hide()
	_back.hide()
	menu.show()
	var target: Button = buttons.get(current,buttons.party)
	if not target.disabled:
		target.grab_focus()
	note.text = failure if not failure.is_empty() else status.text
	note.tooltip_text = note.text
	ticket = ""
	current = ""
	view = {}


func open(code: String) -> void:
	if not current.is_empty() or not PAGES.has(code) or backend == null:
		return
	var reply := _dispatch({"op":"open","code":code})
	if not reply.get("ok",false):
		failure = reply.error
		note.text = failure
		return
	current = code
	menu.hide()
	_back.show()
	status.show()
	host.show()
	more.visible = code == "signals"
	screen = PAGES[code][2].instantiate()
	host.add_child(screen)
	screen.close_requested.connect(_close)
	match code:
		"squad": screen.action_requested.connect(_apply)
		"party": screen.apply_requested.connect(_party)
		"route": screen.choice_requested.connect(_send)
		"signals": pass
		_: screen.action_requested.connect(_send)
	_show_reply(reply)


func _party(keys: Array) -> void:
	_apply({"keys":keys})


func _next() -> void:
	_send("next")


func _send(key: String) -> void:
	_apply({"key":key})


func _apply(action: Dictionary) -> void:
	if ticket.is_empty() or screen == null:
		return
	_show_reply(_dispatch({"op":"apply","ticket":ticket,"action":action}))


func _show_reply(reply: Dictionary) -> void:
	if not reply.get("ok", false):
		failure = reply.error
		status.text = failure
		if current == "squad" and screen.page == "exchange" and not ticket.is_empty():
			# Подтверждение уже могло отозвать ключи даже при отказе записи.
			var fresh := _dispatch({"op":"refresh", "ticket":ticket})
			if fresh.get("ok",false):
				ticket = fresh.ticket
				view = fresh.view
				screen.present(view)
		if screen.has_method("show_error"):
			screen.show_error(failure)
		return
	failure = ""
	ticket = reply.ticket
	view = reply.view
	status.text = view.get("_status","")
	status.tooltip_text = status.text
	if view.get("_done",false):
		_close()
	else:
		screen.present(view)
