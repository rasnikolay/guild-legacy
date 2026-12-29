extends Control

signal create_requested(founder: String, guild: String)
signal close_requested()

var _pending := false

@onready var _founder: LineEdit = %Founder
@onready var _guild: LineEdit = %Guild
@onready var _create: Button = %Create
@onready var _cancel: Button = %Cancel
@onready var _error: Label = %Error


func _ready() -> void:
	resized.connect(queue_redraw)
	for field: LineEdit in [_founder, _guild]:
		field.text_submitted.connect(_submit.unbind(1))
		field.text_changed.connect(_clear_error.unbind(1))
	_create.pressed.connect(_submit)
	_cancel.pressed.connect(_leave)
	if visible:
		present()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("101a22"))
	draw_set_transform(size * 0.5 + Vector2(0, -277))
	var brass := Color("dfbb7d")
	draw_arc(Vector2.ZERO, 15, 0, TAU, 64, Color("967950"), 1.5, true)
	draw_colored_polygon(PackedVector2Array([
		Vector2(0, -23), Vector2(4, -4), Vector2(20, 0), Vector2(4, 4),
		Vector2(0, 23), Vector2(-4, 4), Vector2(-20, 0), Vector2(-4, -4)
	]), brass)
	for side: int in [-1, 1]:
		draw_line(Vector2(36 * side, 0), Vector2(184 * side, 0), Color("786548"))
		draw_circle(Vector2(34 * side, 0), 2.5, brass)


func present() -> void:
	if _pending and visible:
		return
	show()
	_set_pending(false)
	_clear_error()
	_founder.text = "Радан"
	_guild.text = "Маяк"
	_focus(_founder)


func _focus(field: LineEdit) -> void:
	if is_visible_in_tree():
		field.grab_focus()
		field.select_all()


func _submit() -> void:
	if _pending or not is_visible_in_tree():
		return
	var founder := _founder.text.strip_edges()
	var guild := _guild.text.strip_edges()
	if founder.is_empty():
		_show_error("Введите имя основателя.", _founder)
		return
	if guild.is_empty():
		_show_error("Введите название гильдии.", _guild)
		return

	_clear_error()
	# Обработчик запроса может сразу вызвать show_error().
	_set_pending(true)
	create_requested.emit(founder, guild)


func _set_pending(value: bool) -> void:
	_pending = value
	_founder.editable = not value
	_guild.editable = not value
	_create.disabled = value
	_cancel.disabled = value
	_create.text = "Создаём…" if value else "Создать кампанию"
	focus_behavior_recursive = FOCUS_BEHAVIOR_DISABLED if value else FOCUS_BEHAVIOR_INHERITED


func show_error(message: String) -> void:
	_set_pending(false)
	_show_error(message, _founder)


func _show_error(message: String, field: LineEdit) -> void:
	_error.text = message
	_error.tooltip_text = message
	_focus(field)


func _clear_error() -> void:
	_error.text = ""
	_error.tooltip_text = ""


func _leave() -> void:
	if not _pending and is_visible_in_tree():
		close_requested.emit()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	# Обрабатываем Escape до того, как LineEdit завершит редактирование.
	if event.is_action(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		if event.is_action_pressed(&"ui_cancel"):
			_leave()
	elif _pending and event is InputEventKey:
		get_viewport().set_input_as_handled()
	elif event.is_echo() and event.is_action(&"ui_text_submit"):
		get_viewport().set_input_as_handled()
