extends "res://studio/design/dialog.gd"

signal requested(request: Dictionary)

# Считаем байты после такого же trim, как в адаптере. Пробелы внутри имени значимы.
class NameField extends "res://studio/design/field.gd":
	static var edges := RegEx.create_from_string("^[\\p{Z}\\x09-\\x0D\\x85]+|[\\p{Z}\\x09-\\x0D\\x85]+$")
	static var controls := RegEx.create_from_string("[\\x00-\\x1F\\x7F-\\x9F]")

	func normalized() -> String:
		return edges.sub(text, "", true)

	func _count(_value: String) -> void:
		var count := normalized().to_utf8_buffer().size()
		counter.text = "%d / %d" % [count, limit]
		counter.add_theme_color_override("font_color", UI.WARN if count > limit else UI.MUTED)

	func problem() -> String:
		var value := normalized()
		if value.is_empty():
			return "Введите имя."
		if controls.search(value):
			return "Уберите управляющие символы из имени."
		if value.to_utf8_buffer().size() > limit:
			return "Сократите имя до 1024 байт UTF-8."
		return ""


var field := NameField.new("Новое имя основателя", "", 1024)
var _owner := UI.label("", "item")
var _hint := UI.paragraph("Имя изменится во всех классах. До 1024 байт UTF-8.", "text", UI.MUTED)
var _warning := UI.paragraph("", "text", UI.WARN)
var _campaign := ""
var _founder_id := ""
var _current := ""
var _ticket := {}
var _pending := ""
var _reason := ""


func start(area: Control, source: Button, home: Dictionary) -> void:
	_campaign = home.campaign_id
	_founder_id = home.founder_id
	open(area, source, "Сменить имя")
	mouse_force_pass_scroll_events = false
	get_window().size_changed.connect(_fit)
	_owner.clip_text = true
	_owner.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_owner.mouse_filter = MOUSE_FILTER_PASS
	body.add_theme_constant_override("separation", UI.TIGHT)
	for node in [_owner, _hint, field, _warning]:
		body.add_child(node)
	actions("Сохранить", _submit)
	_show_owner(home.founder)
	field.text = _current
	field.text_changed.connect(_validate)
	field.text_submitted.connect(func(_value): _submit())
	_request({"op":"founder_name"})


func _show_owner(value: String) -> void:
	_current = value
	_owner.text = "Основатель №%s · %s" % [_founder_id, value]
	_owner.tooltip_text = _owner.text


func _resize() -> void:
	super._resize()
	for side in ["top", "bottom", "left", "right"]:
		_margin.add_theme_constant_override("margin_" + side, UI.INSET)
	content.add_theme_constant_override("separation", UI.INSET)


func _fit() -> void:
	# Двор вписывает весь холст 1280 × 720 даже в окно шириной 740.
	var pixel := get_viewport().get_final_transform().get_scale().x
	var height := _margin.get_combined_minimum_size().y
	var fit := minf((size.x - UI.BLOCK) / _limit, (size.y - UI.BLOCK) / maxf(height, 1))
	var factor := clampf(get_window().content_scale_factor / pixel, 1, maxf(1, fit))
	sheet.scale = Vector2.ONE * factor
	sheet.size = Vector2(_limit, minf(height, size.y - UI.BLOCK))
	sheet.position = ((size - sheet.size * factor) / 2).round()


func _validate(_text := "") -> void:
	var waiting := not _pending.is_empty()
	field.editable = not waiting
	cancel.disabled = waiting
	close_button.disabled = waiting
	var problem := field.problem()
	_warning.text = _reason if not _reason.is_empty() else problem
	_warning.visible = not _warning.text.is_empty()
	field.accessibility_description = " ".join([_owner.text, _hint.text, _warning.text])
	action.text = "Проверить заново" if not _reason.is_empty() else "Сохранить"
	action.disabled = waiting or (_reason.is_empty() and (
		_ticket.is_empty() or not problem.is_empty() or field.normalized() == _current))


func _request(request: Dictionary) -> void:
	_pending = request.op
	_ticket = {}
	_validate()
	requested.emit(request)


func _submit() -> void:
	if not visible or action.disabled or not _pending.is_empty():
		return
	if not _reason.is_empty():
		_request({"op":"founder_name"})
	elif not _ticket.is_empty() and field.problem().is_empty() and field.normalized() != _current:
		_request(_ticket.merged({"op":"rename_founder", "name":field.normalized()}))


func _stale(message: String) -> void:
	_ticket = {}
	_pending = ""
	_reason = message
	_validate()
	field.grab_focus()


func _same(home: Dictionary) -> bool:
	return home.get("campaign_id") == _campaign and home.get("founder_id") == _founder_id


# true оставляет форму открытой. Смена кампании и возврат во двор проходят штатно.
func receive(op: String, answer: Dictionary) -> bool:
	if op != _pending or op == "home" or answer.get("page") != "home":
		return false
	var home: Dictionary = answer.home if answer.get("home") is Dictionary else {}
	if not home.is_empty() and not _same(home):
		return false
	if not answer.get("ok", false):
		_stale(answer.get("error", "Не удалось изменить имя. Проверьте данные заново."))
		return true
	if op == "rename_founder" and home.get("founder") == field.normalized():
		return false
	if op != "founder_name" or not _same(home) or not home.get("founder") is String \
			or not home.get("rename_key") is String or home.rename_key.is_empty() \
			or not home.get("revision") is String or home.revision.is_empty():
		_stale("Не удалось подтвердить имя. Проверьте данные заново.")
		return true
	var first := _reason.is_empty()
	_pending = ""
	_reason = ""
	_ticket = {"key":home.rename_key, "campaign_id":_campaign, "revision":home.revision}
	_show_owner(home.founder)
	if first:
		field.text = _current
	_validate()
	field.grab_focus()
	if first:
		field.select_all()
	return true


func refresh_live(home: Dictionary) -> void:
	if not _same(home):
		finish()
	elif _pending not in ["home", "founder_name"]:
		_stale("Зал завершён. Проверьте имя заново перед сохранением.")


func close() -> void:
	if visible and _pending.is_empty():
		_request({"op":"home"})


func finish() -> void:
	_ticket = {}
	super.close()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if not _pending.is_empty() or (event is InputEventKey and event.echo and event.keycode in [KEY_ENTER, KEY_KP_ENTER]) \
			or (event is InputEventMouseButton and event.double_click and event.pressed):
		get_viewport().set_input_as_handled()
		return
	super._input(event)
