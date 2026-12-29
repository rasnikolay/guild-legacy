extends Control

signal close_requested()

const CANVAS := Vector2(1280, 720)
const STEPS := ["Сигнал", "Окно решения", "Итог"]
const GOLD := Color("efc384")
const IVORY := Color("f7edda")
const SILVER := Color("c2d5df")
const INK := Color("0d1d25")

@onready var _stage: Control = $Stage
@onready var _trace = $Stage/Field/Trace
@onready var _report: RichTextLabel = $Stage/Report

var _serif := SystemFont.new()
var _tabs: Array[Button] = []
var _back: Button
var _next: Button
var _close: Button
var _view := {}
var _index := 0
var _closing := false


func _ready() -> void:
	_serif.font_names = PackedStringArray(["Georgia", "Times New Roman", "serif"])
	_report.get_v_scroll_bar().focus_mode = FOCUS_NONE
	_label("Разбор боя", Rect2(51, 22, 355, 60), 38, IVORY, true)
	for i in STEPS.size():
		var tab := _button("Step%d" % (i + 1), Rect2(466 + 264 * i, 28, 250, 50), _select.bind(i))
		_tabs.append(tab)
	_close = _button("Close", Rect2(36, 636, 188, 54), _request_close)
	_close.text = "Закрыть   Esc"
	_label("←  →   Моменты      Tab   Фокус      ↑  ↓   Текст", Rect2(258, 636, 510, 54), 16, SILVER)
	_back = _button("Previous", Rect2(800, 636, 184, 54), _previous)
	_back.text = "Назад"
	_next = _button("Next", Rect2(1000, 636, 244, 54), _advance)
	_style(_next, true)
	resized.connect(_fit)
	visibility_changed.connect(_visibility)
	_fit()
	_render()
	_visibility()


func present(view: Dictionary) -> void:
	_view = view.duplicate(true) if _valid(view) else {}
	_index = 0
	_closing = false
	if is_node_ready():
		_render()
		_visibility()


func _valid(view: Dictionary) -> bool:
	var frames: Variant = view.get("frames")
	if not frames is Array or frames.size() != STEPS.size():
		return false
	if not view.get("phase") is String or not view.get("hint") is String:
		return false
	if not view.get("reduced_motion") is bool:
		return false
	for frame in frames:
		if not frame is Dictionary:
			return false
		for key in ["label", "explanation", "response", "shape"]:
			if not frame.get(key) is String:
				return false
		if frame.shape not in ["lane", "area"]:
			return false
		var target: Variant = frame.get("target")
		if not (target is int or target is float):
			return false
		if not (target >= 1 and target <= 5 and target == int(target)):
			return false
		var slots: Variant = frame.get("slots")
		if not slots is Array or slots.size() != 5:
			return false
		for occupant in slots:
			if not occupant is String:
				return false
	return true


func _fit() -> void:
	var ratio := minf(size.x / CANVAS.x, size.y / CANVAS.y)
	_stage.scale = Vector2.ONE * ratio
	_stage.position = (size - CANVAS * ratio) * 0.5


func _visibility() -> void:
	var active := is_visible_in_tree() and not _closing
	set_process_input(active)
	if active:
		(_close if _view.is_empty() else _next).grab_focus()
	else:
		_trace.stop()
		var owner_control := get_viewport().gui_get_focus_owner()
		if owner_control != null and is_ancestor_of(owner_control):
			owner_control.release_focus()


func _request_close() -> void:
	if _closing or not is_visible_in_tree():
		return
	_closing = true
	_visibility()
	close_requested.emit()


func _previous() -> void:
	_select(_index - 1)


func _advance() -> void:
	_select((_index + 1) % STEPS.size())


func _select(step: int) -> void:
	if _closing or not is_visible_in_tree() or _view.is_empty():
		return
	if step < 0 or step >= STEPS.size() or step == _index:
		return
	var move_focus := step == 0 and _back.has_focus()
	var tab_focus := _tabs[_index].has_focus()
	_index = step
	_render()
	if move_focus:
		_next.grab_focus()
	elif tab_focus:
		_tabs[_index].grab_focus()


func _input(event: InputEvent) -> void:
	if _closing or not is_visible_in_tree() or not event is InputEventKey or not event.pressed:
		return
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null and not is_ancestor_of(focused):
		return
	if event.alt_pressed or event.ctrl_pressed or event.meta_pressed:
		return
	match event.keycode:
		KEY_ESCAPE, KEY_LEFT, KEY_RIGHT, KEY_HOME, KEY_END, KEY_UP, KEY_DOWN, KEY_PAGEUP, KEY_PAGEDOWN:
			get_viewport().set_input_as_handled()
		_:
			return
	var bar := _report.get_v_scroll_bar()
	match event.keycode:
		KEY_UP, KEY_DOWN:
			bar.value += -36.0 if event.keycode == KEY_UP else 36.0
		KEY_PAGEUP, KEY_PAGEDOWN:
			bar.value += -bar.page if event.keycode == KEY_PAGEUP else bar.page
		_:
			if event.echo:
				return
			match event.keycode:
				KEY_ESCAPE: _request_close()
				KEY_LEFT: _previous()
				KEY_RIGHT: _select(_index + 1)
				KEY_HOME: _select(0)
				KEY_END: _select(2)


func _render() -> void:
	var empty := _view.is_empty()
	var ring: Array[Button] = []
	for i in STEPS.size():
		var selected := not empty and i == _index
		var tab := _tabs[i]
		tab.text = "%02d    %s" % [i + 1, STEPS[i]]
		tab.disabled = empty
		_style(tab, selected)
		if not empty:
			ring.append(tab)
	_back.disabled = empty or _index == 0
	_next.disabled = empty
	_next.text = "Сначала" if _index == 2 else "Далее   →"
	ring.append(_close)
	if not _back.disabled:
		ring.append(_back)
	if not empty:
		ring.append(_next)
	for i in ring.size():
		ring[i].focus_previous = ring[i].get_path_to(ring[i - 1])
		ring[i].focus_next = ring[i].get_path_to(ring[(i + 1) % ring.size()])
	_report.clear()
	_report.get_v_scroll_bar().value = 0.0
	if empty:
		_trace.display({}, 0, true)
		_line("Нет записи для разбора", 24, IVORY, true)
		return
	var frame: Dictionary = _view.frames[_index]
	_trace.display(frame, _index, _view.reduced_motion or not is_visible_in_tree())
	var number := int(frame.target)
	var person: String = frame.slots[number - 1]
	var directed: bool = frame.shape == "lane"
	var marker := "Цель" if directed else "Отметка"
	_line(_view.phase, 16, GOLD)
	_line(frame.label, 27, IVORY, true)
	_line("Дорожка" if directed else "Область · оба ряда", 18, SILVER)
	_line("%s  ·  №%d  ·  %s" % [marker, number, "Свободно" if person.is_empty() else person], 18, IVORY)
	_line(frame.explanation, 18, SILVER, false, true)
	if _index == 2:
		_answer("Было доступно", _view.frames[1].response)
		_answer("Что сделали", frame.response)
		_answer("Подсказка", _view.hint)
	else:
		_answer("Доступный ответ" if _index == 1 else "Ответ", frame.response)


func _answer(title: String, body: String) -> void:
	if body.strip_edges().is_empty():
		return
	_line(title, 16, GOLD, false, true)
	_line(body, 18, IVORY)


func _line(value: String, points: int, color: Color, serif := false, gap := false) -> void:
	if value.is_empty():
		return
	if _report.get_total_character_count() > 0:
		_report.newline()
		if gap:
			_report.push_font_size(6)
			_report.add_text(" ")
			_report.pop()
			_report.newline()
	if serif:
		_report.push_font(_serif)
	_report.push_font_size(points)
	_report.push_color(color)
	_report.add_text(value)
	_report.pop()
	_report.pop()
	if serif:
		_report.pop()


func _label(value: String, rect: Rect2, points: int, color: Color, serif := false) -> void:
	var label := Label.new()
	label.position = rect.position
	label.size = rect.size
	label.text = value
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", color)
	if serif:
		label.add_theme_font_override("font", _serif)
	_stage.add_child(label)


func _button(id: String, rect: Rect2, action: Callable) -> Button:
	var button := Button.new()
	button.name = id
	button.position = rect.position
	button.size = rect.size
	button.focus_mode = FOCUS_ALL
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", 18)
	button.pressed.connect(action)
	_stage.add_child(button)
	_style(button, false)
	return button


func _box(fill: Color, edge: Color, width := 1) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(width)
	box.set_corner_radius_all(4)
	return box


func _style(button: Button, primary: bool) -> void:
	var fill := Color("e3b978") if primary else INK
	var edge := GOLD if primary else Color("506572")
	button.add_theme_stylebox_override("normal", _box(fill, edge))
	button.add_theme_stylebox_override("hover", _box(fill.lightened(0.1), GOLD))
	button.add_theme_stylebox_override("pressed", _box(fill.darkened(0.12), IVORY))
	button.add_theme_stylebox_override("disabled", _box(INK, Color("32424b")))
	var outline := _box(Color.TRANSPARENT, IVORY, 2)
	outline.set_expand_margin_all(4.0)
	button.add_theme_stylebox_override("focus", outline)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, INK if primary else IVORY)
	button.add_theme_color_override("font_disabled_color", Color("879ba4"))
