extends Control

signal close_requested()

const Lane := preload("res://r02/trial/lane.gd")
const CONDITIONS := ["single", "group", "shield"]
const HIT_FIELDS := ["alive", "hp", "shield", "forecast", "hp_loss", "shield_loss",
	"hp_left", "shield_left"]

@onready var _tabs: Array[Button] = [$Board/Single, $Board/Group, $Board/Shield]
@onready var _before: Lane = $Board/Before
@onready var _after: Lane = $Board/After
@onready var _timeline: HSlider = $Board/Timeline
@onready var _back: Button = $Board/Back
@onready var _play: Button = $Board/Play
@onready var _replay: Button = $Board/Replay
@onready var _step: Button = $Board/Step
@onready var _beat: Timer = $Beat

var _view: Dictionary
var _condition := 0
var _index := 0
var _length := 0
var _closing := false


func _ready() -> void:
	$Board/Crest.texture = Lane.TARGET
	for i in _tabs.size():
		_style(_tabs[i])
		_tabs[i].pressed.connect(_select.bind(i))
	for button: Button in [_back, _play, _replay, _step]:
		_style(button, button == _play)
	_back.pressed.connect(_close)
	_replay.pressed.connect(_restart)
	_play.pressed.connect(_toggle)
	_step.pressed.connect(_advance)
	_beat.timeout.connect(_advance.bind(true))
	var track := _box(Color("#09141b"), Color("#47616b"))
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	_timeline.add_theme_stylebox_override(&"slider", track)
	_timeline.add_theme_stylebox_override(&"grabber_area", _box(Color("#b38451"), Lane.GOLD))
	_timeline.add_theme_stylebox_override(&"grabber_area_highlight", _box(Lane.GOLD, Lane.PAPER))
	_timeline.add_theme_stylebox_override(&"focus", _ring())
	_timeline.drag_started.connect(_pause)
	_timeline.value_changed.connect(_seek)
	visibility_changed.connect(_visibility)
	_refresh()


func present(view: Dictionary) -> void:
	_view = view.duplicate(true) if _valid(view) else {}
	_closing = false
	if is_node_ready():
		_refresh()


func _numbers(row: Variant, keys: Array) -> bool:
	if not row is Dictionary:
		return false
	for key in keys:
		var value: Variant = row.get(key)
		if not (value is float or value is int) or not is_finite(value) or value < 0:
			return false
		if value != int(value):
			return false
	return true


func _valid(view: Dictionary) -> bool:
	if view.get("mode") not in ["control", "candidate"]:
		return false
	var rows: Variant = view.get("scenarios")
	if not rows is Array or rows.size() != CONDITIONS.size():
		return false
	var sides := ["before", "after"]
	if not _numbers(view.get("attack"), sides) or not _numbers(view.get("start_hp"), sides):
		return false
	for side in sides:
		var title: Variant = view.get(side + "_label")
		if not title is String or title.is_empty():
			return false
	for i in CONDITIONS.size():
		var row: Variant = rows[i]
		if not row is Dictionary or row.get("id") != CONDITIONS[i]:
			return false
		if not row.get("label") is String or row.label.is_empty() or not _numbers(row.get("forecast"), sides):
			return false
		for side in sides:
			var run: Variant = row.get(side)
			if not _numbers(run, ["hits", "shield_hits"]) or run.shield_hits > run.hits:
				return false
			if not run.get("contacts") is Array or run.hits < 1 or run.hits != run.contacts.size():
				return false
			for hit in run.contacts:
				if not _numbers(hit, HIT_FIELDS):
					return false
	return true


func _refresh() -> void:
	_stop()
	var available := not _view.is_empty()
	$Board/Empty.visible = not available
	for node: Control in [_before, _after, _play, _step, _replay, _timeline, $Board/Hint, $Board/Counter]:
		node.visible = available
	for tab in _tabs:
		tab.visible = available
	if not available:
		$Board/Mode.text = ""
		_focus(_back)
		return
	var mode := "Учебные комплекты" if _view.mode == "control" else "Замена со склада"
	$Board/Mode.text = mode + "  ·  Без наград"
	for i in _tabs.size():
		_tabs[i].text = _view.scenarios[i].label
	_select(0)


func _select(index: int) -> void:
	_stop()
	_condition = index
	var row: Dictionary = _view.scenarios[index]
	for i in _tabs.size():
		_tabs[i].set_pressed_no_signal(i == index)
	_focus(_tabs[index])
	_before.setup(_view, row, "before")
	_after.setup(_view, row, "after")
	_length = maxi(int(row.before.hits), int(row.after.hits))
	# Изменение диапазона может сдвинуть ползунок и вызвать value_changed.
	_timeline.set_value_no_signal(1)
	_timeline.max_value = _length
	_timeline.tick_count = _length if _length <= 24 else 0
	_timeline.visible = _length > 1
	_restart()


func _restart() -> void:
	_show_hit(0, true)


func _advance(auto_play := false) -> void:
	_show_hit(_index + 1, auto_play)


func _seek(value: float) -> void:
	_show_hit(int(value) - 1, false, false)


func _show_hit(index: int, auto_play: bool, animate := true) -> void:
	_pause()
	_index = clampi(index, 0, _length - 1)
	_timeline.set_value_no_signal(_index + 1)
	$Board/Counter.text = "Удар %d из %d" % [_index + 1, _length]
	var motion: bool = animate and is_visible_in_tree() and not _view.get("reduced_motion", false)
	_before.display(_index, motion)
	_after.display(_index, motion)
	var last := _index == _length - 1
	if last and (_step.has_focus() or _play.has_focus()):
		_focus(_replay)
	_step.disabled = last
	_play.disabled = last
	if auto_play and not last and is_visible_in_tree():
		_play.text = "Пауза"
		_beat.start()


func _toggle() -> void:
	if not _beat.is_stopped():
		_pause()
	else:
		_advance(true)


func _pause() -> void:
	_beat.stop()
	_play.text = "Пуск"


func _stop() -> void:
	_pause()
	_before.settle()
	_after.settle()


func _visibility() -> void:
	if not is_visible_in_tree():
		_stop()
	elif not _closing:
		_focus(_back if _view.is_empty() else _tabs[_condition])


func _close() -> void:
	if _closing:
		return
	_closing = true
	_stop()
	close_requested.emit()


func _focus(control: Control) -> void:
	if control.is_visible_in_tree():
		control.grab_focus()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _closing or not event is InputEventKey or not event.pressed:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null and not is_ancestor_of(focus):
		return
	if event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if not event.echo:
			_close()
		return
	if event.keycode == KEY_TAB:
		get_viewport().set_input_as_handled()
		var order: Array[Control] = []
		for item: Control in [_tabs[0], _tabs[1], _tabs[2], _timeline, _replay, _play, _step, _back]:
			if item.visible and not (item is Button and item.disabled):
				order.append(item)
		_focus(order[posmod(order.find(focus) + (-1 if event.shift_pressed else 1), order.size())])
		return
	if _view.is_empty():
		return
	match event.keycode:
		KEY_UP, KEY_DOWN:
			_select(posmod(_condition + (1 if event.keycode == KEY_DOWN else -1), _tabs.size()))
		KEY_LEFT, KEY_RIGHT:
			var next := clampi(_index + (1 if event.keycode == KEY_RIGHT else -1), 0, _length - 1)
			if next != _index:
				_show_hit(next, false, next > _index and not event.echo)
			else:
				_pause()
		_:
			return
	get_viewport().set_input_as_handled()


func _box(fill: Color, edge: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(1)
	return box


func _ring() -> StyleBoxFlat:
	var ring := _box(Color.TRANSPARENT, Lane.PAPER)
	ring.set_border_width_all(2)
	ring.set_expand_margin_all(4)
	ring.draw_center = false
	return ring


func _style(button: Button, primary := false) -> void:
	var ink := Color("#281d12")
	button.add_theme_font_size_override(&"font_size", 19)
	button.add_theme_color_override(&"font_color", ink if primary else Lane.PAPER)
	button.add_theme_color_override(&"font_hover_color", ink if primary else Color.WHITE)
	button.add_theme_color_override(&"font_pressed_color", Lane.GOLD)
	button.add_theme_color_override(&"font_hover_pressed_color", Lane.PAPER)
	button.add_theme_color_override(&"font_disabled_color", Color("#99acb1"))
	button.add_theme_stylebox_override(&"normal", _box(
		Color("#dfb676") if primary else Color("#182b35"),
		Color("#ffe1a6") if primary else Color("#617479")))
	button.add_theme_stylebox_override(&"hover", _box(
		Color("#f2ce90") if primary else Color("#29434e"), Lane.GOLD))
	button.add_theme_stylebox_override(&"pressed", _box(Color("#503822"), Lane.GOLD))
	button.add_theme_stylebox_override(&"hover_pressed", _box(Color("#62452b"), Lane.GOLD))
	button.add_theme_stylebox_override(&"disabled", _box(Color("#16242b"), Color("#35454c")))
	button.add_theme_stylebox_override(&"focus", _ring())
