extends Control

signal close_requested()
signal choice_requested(token: String)

const SIZE := Vector2(1280, 720)
const IVORY := Color("f5ebd2")
const SILVER := Color("c2d4df")
const GOLD := Color("e9b875")
const MUTED := Color("91a8b7")
const COLUMN := 650.0
const WIDTH := 574.0

@onready var _stage: Control = $Stage
@onready var _light = $Stage/Light

var _heading: Label
var _hint: Label
var _previous: RichTextLabel
var _detail: RichTextLabel
var _notice: RichTextLabel
var _close: Button
var _confirm: Button
var _cards: Array[Button] = []
var _options: Array[Dictionary] = []
var _kind := ""
var _context := ""
var _selected := -1
var _waiting := false
var _error := ""


func _ready() -> void:
	resized.connect(_resize_stage)
	_resize_stage()
	_label(_stage, Rect2(64, 41, 360, 24), "В  П У Т И", 16, GOLD)
	_heading = _label(_stage, Rect2(62, 70, 574, 62), "", 39, IVORY)
	_close = _button(Rect2(1056, 40, 168, 48), "Закрыть   Esc", false)
	_close.pressed.connect(close_requested.emit)
	_panel(Rect2(56, 527, 535, 107))
	_label(_stage, Rect2(76, 539, 492, 23), "Предыдущее решение", 16, GOLD)
	_previous = _paragraph(Rect2(76, 568, 492, 57), 18, SILVER)
	_hint = _label(_stage, Rect2(64, 650, 540, 30), "", 15, SILVER)
	_panel(Rect2(COLUMN, 465, WIDTH, 219))
	_label(_stage, Rect2(674, 480, 520, 25), "Последствия", 17, GOLD)
	_detail = _paragraph(Rect2(674, 513, 527, 78), 18, IVORY)
	_notice = _paragraph(Rect2(674, 600, 271, 74), 16, Color("ffc19f"))
	_confirm = _button(Rect2(958, 609, 242, 54), "Подтвердить", true)
	_confirm.pressed.connect(_submit)
	_confirm.focus_entered.connect(_update_hint)
	_confirm.focus_exited.connect(_update_hint)
	visibility_changed.connect(_focus_first)
	_render()


func present(view: Dictionary) -> void:
	var kind := _field(view, "kind")
	var options := _read_options(kind, view.get("options"))
	# Повторное отображение того же предложения не снимает блокировку.
	if _waiting and kind == _kind and _same_tokens(options):
		return
	_kind = kind
	_options = options
	_context = _field(view, "previous")
	_selected = -1
	_waiting = false
	_error = ""
	if is_node_ready():
		_render()


func show_error(text: String) -> void:
	_waiting = false
	_error = text if not text.strip_edges().is_empty() else "Не удалось подтвердить выбор."
	if is_node_ready():
		_update_state()
		_focus_first()


func _field(data: Dictionary, key: String) -> String:
	var value: Variant = data.get(key)
	if value is String and not value.strip_edges().is_empty():
		return value
	return ""


func _read_options(kind: String, raw: Variant) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if kind not in ["paths", "effects"] or not raw is Array:
		return result
	if raw.size() != (2 if kind == "paths" else 3):
		return result
	var seen := {}
	for item in raw:
		if not item is Dictionary:
			return []
		var row := {}
		for key in ["token", "title", "summary", "consequence", "duration"]:
			row[key] = _field(item, key)
			if row[key] == "" and (key != "duration" or kind == "effects"):
				return []
		if seen.has(row.token):
			return []
		seen[row.token] = true
		result.append(row)
	return result


func _same_tokens(options: Array[Dictionary]) -> bool:
	if options.size() != _options.size():
		return false
	var tokens := {}
	for option in _options:
		tokens[option.token] = true
	for option in options:
		if not tokens.has(option.token):
			return false
	return true


func _render() -> void:
	for card in _cards:
		_stage.remove_child(card)
		card.queue_free()
	_cards.clear()
	_previous.text = _context if _context != "" else "Пока нет принятых решений."
	_previous.scroll_to_line(0)
	_heading.text = "Выберите направление" if _kind == "paths" else "Выберите усиление"
	if _options.is_empty():
		_heading.text = "Нет доступных вариантов"
	var centers := PackedFloat32Array()
	for i in _options.size():
		var bounds := Rect2(COLUMN, 119 + i * 114, WIDTH, 104)
		if _kind == "paths":
			bounds = Rect2(COLUMN, 145 + i * 150, WIDTH, 130)
		var card := _make_card(bounds, i, _options[i])
		_cards.append(card)
		centers.append(bounds.get_center().y)
	_light.set_stops(centers)
	_update_state()
	_focus_first()


func _focus_first() -> void:
	if not is_visible_in_tree():
		return
	if _cards.is_empty() or _waiting:
		_close.grab_focus()
	else:
		_cards[maxi(0, _selected)].grab_focus()


func _select(index: int) -> void:
	if _waiting or index < 0 or index >= _options.size():
		return
	_selected = index
	_error = ""
	_update_state()
	_confirm.grab_focus()


func _submit() -> void:
	if _waiting or _selected < 0:
		return
	var token: String = _options[_selected].token
	_waiting = true
	_error = ""
	_update_state()
	_close.grab_focus()
	choice_requested.emit(token)


func _update_state() -> void:
	for i in _cards.size():
		var card := _cards[i]
		var chosen := i == _selected
		card.disabled = _waiting
		card.get_node("Mark").visible = chosen
		var edge := GOLD if chosen else Color("506677")
		var fill := Color("372c24f5") if chosen else Color("101e29f5")
		var surface := _box(fill, edge, 2 if chosen else 1)
		card.add_theme_stylebox_override("normal", surface)
		card.add_theme_stylebox_override("disabled", surface)
	_light.highlight(_selected)
	_update_hint()
	_confirm.disabled = _waiting or _selected < 0
	_confirm.text = "Ожидаем ответ…" if _waiting else "Подтвердить"
	_notice.text = _error
	_notice.scroll_to_line(0)
	if _options.is_empty():
		_detail.text = "Сейчас выбор не требуется. Можно закрыть окно."
	elif _selected < 0:
		_detail.text = "Выберите вариант, чтобы узнать последствия. Решение можно изменить до подтверждения."
	else:
		var row := _options[_selected]
		_detail.text = row.title + "  ·  " + row.summary + "\n" + row.consequence
		if row.duration != "":
			_detail.text += "\n" + row.duration
	_detail.scroll_to_line(0)


func _update_hint() -> void:
	_hint.text = "↑ ↓   Перейти       Enter   Выбрать       Tab   Сменить фокус"
	if _selected >= 0 and _confirm.has_focus():
		_hint.text = "↑   К вариантам       Enter   Подтвердить       Esc   Закрыть"
	if _options.is_empty() or _waiting:
		_hint.text = "Esc   Закрыть"


func _unhandled_key_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close_requested.emit()
	elif event.keycode >= KEY_1 and event.keycode <= KEY_3 and not _waiting:
		var index: int = event.keycode - KEY_1
		if index < _options.size() and not event.is_command_or_control_pressed() and not event.alt_pressed:
			get_viewport().set_input_as_handled()
			_select(index)
	elif event.keycode == KEY_PAGEUP or event.keycode == KEY_PAGEDOWN:
		var paragraph := _detail
		if event.shift_pressed:
			paragraph = _previous
		elif _error != "":
			paragraph = _notice
		var bar := paragraph.get_v_scroll_bar()
		bar.value += bar.page * (1 if event.keycode == KEY_PAGEDOWN else -1)
		get_viewport().set_input_as_handled()


func _make_card(bounds: Rect2, index: int, row: Dictionary) -> Button:
	var card := _button(bounds, "", false)
	card.pressed.connect(_select.bind(index))
	card.accessibility_name = row.title + ". " + row.summary + " " + row.duration
	card.tooltip_text = row.title + "\n" + row.summary
	var y := (bounds.size.y - (84 if row.duration != "" else 60)) * 0.5
	var number := _label(card, Rect2(15, 0, 54, bounds.size.y), str(index + 1), 23, GOLD)
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label(card, Rect2(86, y, 427, 33), row.title, 22, IVORY)
	_label(card, Rect2(86, y + 34, 458, 26), row.summary, 17, SILVER)
	if row.duration != "":
		_label(card, Rect2(86, y + 60, 458, 24), row.duration, 15, GOLD)
		card.tooltip_text += "\n" + row.duration
	var mark := _label(card, Rect2(WIDTH - 48, 10, 40, 36), "◆", 19, GOLD)
	mark.name = "Mark"
	var frame := Line2D.new()
	frame.position = Vector2(42, bounds.size.y * 0.5)
	frame.points = PackedVector2Array([Vector2(0, -30), Vector2(23, 0), Vector2(0, 30), Vector2(-23, 0), Vector2(0, -30)])
	frame.width = 1.5
	frame.default_color = Color("ac8652")
	frame.antialiased = true
	card.add_child(frame)
	return card


func _box(fill: Color, edge: Color, border: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(border)
	style.set_corner_radius_all(4)
	return style


func _button(bounds: Rect2, caption: String, warm: bool) -> Button:
	var button := Button.new()
	button.position = bounds.position
	button.size = bounds.size
	button.text = caption
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", 18)
	button.add_theme_color_override("font_color", IVORY)
	button.add_theme_color_override("font_disabled_color", MUTED)
	button.add_theme_stylebox_override("normal", _box(Color("844226") if warm else Color("101e29"), GOLD if warm else MUTED, 1))
	button.add_theme_stylebox_override("hover", _box(Color("a6562d") if warm else Color("223744"), GOLD, 2))
	button.add_theme_stylebox_override("pressed", _box(Color("493126"), GOLD, 2))
	button.add_theme_stylebox_override("disabled", _box(Color("18222b"), Color("40505c"), 1))
	var focus := _box(Color.TRANSPARENT, Color("b0edff"), 2)
	focus.set_expand_margin_all(4)
	button.add_theme_stylebox_override("focus", focus)
	_stage.add_child(button)
	return button


func _panel(bounds: Rect2) -> void:
	var panel := Panel.new()
	panel.position = bounds.position
	panel.size = bounds.size
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _box(Color("0b151ffa"), Color("495964"), 1))
	_stage.add_child(panel)


func _label(parent: Control, bounds: Rect2, caption: String, font_size: int, tint: Color) -> Label:
	var label := Label.new()
	label.position = bounds.position
	label.size = bounds.size
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", tint)
	label.add_theme_color_override("font_shadow_color", Color("070b11"))
	label.add_theme_constant_override("shadow_offset_y", 2)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.max_lines_visible = 1
	label.text = caption
	parent.add_child(label)
	return label


func _paragraph(bounds: Rect2, font_size: int, tint: Color) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.position = bounds.position
	label.size = bounds.size
	label.add_theme_font_size_override("normal_font_size", font_size)
	label.add_theme_color_override("default_color", tint)
	label.bbcode_enabled = false
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stage.add_child(label)
	return label


func _resize_stage() -> void:
	var factor := minf(size.x / SIZE.x, size.y / SIZE.y)
	_stage.scale = Vector2.ONE * factor
	_stage.position = (size - SIZE * factor) * 0.5
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("080f17"))
