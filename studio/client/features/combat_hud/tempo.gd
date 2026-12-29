extends HBoxContainer

signal speed_requested(speed: int)

const SPEEDS := [1, 2, 4]
const GOLD := Color("ffda95")
const MUTED := Color("b4c6cc")
const MOTION := 0.14

@onready var _pause: Button = $Pause
@onready var _rates: Array[Button] = [$Normal, $Double, $Fast]

var _panel := StyleBoxFlat.new()
var _marker := StyleBoxFlat.new()
var _hover := StyleBoxFlat.new()
var _pressed := StyleBoxFlat.new()
var _motion: Tween
var _offset := 0.0
var _index := 0
var _speed := -1
var _finished := true


func _ready() -> void:
	_panel.bg_color = Color("101e26")
	_panel.set_corner_radius_all(10)
	_panel.set_border_width_all(1)
	_panel.border_color = Color("435459")
	_marker.set_corner_radius_all(6)
	_hover.set_corner_radius_all(6)
	_hover.bg_color = Color("ffffff1c")
	_pressed.set_corner_radius_all(6)
	_pressed.bg_color = Color("ffda953d")
	_pause.pressed.connect(_toggle)
	for i in _rates.size():
		var button := _rates[i]
		var rate: int = SPEEDS[i]
		button.accessibility_name = "Скорость ×%d" % rate
		button.pressed.connect(_select.bind(rate))
	for button: Button in [_pause, $Normal, $Double, $Fast]:
		button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		button.mouse_entered.connect(queue_redraw)
		button.mouse_exited.connect(queue_redraw)
		button.button_down.connect(queue_redraw)
		button.button_up.connect(queue_redraw)
	sort_children.connect(queue_redraw)


func present(speed: int, finished: bool, resume: int = 0) -> void:
	# Новые события боя не должны прерывать переход между скоростями.
	var next := SPEEDS.find(resume if speed == 0 else speed)
	if next < 0:
		next = _index
	if speed == _speed and finished == _finished and next == _index:
		return
	var initial := _speed == -1 or _finished
	_speed = speed
	_finished = finished
	var paused := speed == 0
	if next != _index or finished:
		if _motion:
			_motion.kill()
		_index = next
		if initial or finished or not is_visible_in_tree():
			_offset = _index
		else:
			_motion = create_tween().set_ignore_time_scale(true)
			_motion.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			_motion.tween_method(_move, _offset, float(_index), MOTION)

	_pause.disabled = finished
	var action := "Продолжить на ×%d" % SPEEDS[_index] if paused else "Пауза"
	_pause.accessibility_name = action
	_pause.tooltip_text = "" if finished else action + "  ·  Пробел"
	for i in _rates.size():
		var button := _rates[i]
		button.disabled = finished
		var verb := "Продолжить" if paused else "Скорость"
		button.tooltip_text = "" if finished else "%s ×%d  ·  %d" % [verb, SPEEDS[i], SPEEDS[i]]
		var selected := i == _index and not finished
		button.accessibility_name = "Скорость ×%d" % SPEEDS[i]
		if selected:
			button.accessibility_name += " после паузы" if paused else ", выбрана"
			button.add_theme_color_override(&"font_color", GOLD)
		else:
			button.remove_theme_color_override(&"font_color")
	queue_redraw()


func _toggle() -> void:
	if not _finished:
		speed_requested.emit(SPEEDS[_index] if _speed == 0 else 0)


func _select(value: int) -> void:
	if not _finished and value != _speed:
		speed_requested.emit(value)


func _move(value: float) -> void:
	_offset = value
	queue_redraw()


func _draw() -> void:
	if not is_node_ready():
		return
	draw_style_box(_panel, Rect2(Vector2.ZERO, size))
	var center := _pause.get_rect().get_center()
	var x := _pause.get_rect().end.x
	draw_line(Vector2(x, 12), Vector2(x, size.y - 12), Color("435459"))
	if not _finished:
		# На паузе метка сохраняет скорость возобновления.
		var rect := _rates[0].get_rect().grow(-4)
		rect.position.x += _offset * (_rates[1].position.x - _rates[0].position.x)
		_marker.bg_color = Color("403526") if _speed != 0 else Color("27353a")
		draw_style_box(_marker, rect)
		var bar := Vector2(rect.get_center().x, rect.end.y - 2)
		draw_line(bar - Vector2(9, 0), bar + Vector2(9, 0), GOLD, 2.0)
		for button: Button in [_pause, $Normal, $Double, $Fast]:
			if button.is_pressed():
				draw_style_box(_pressed, button.get_rect().grow(-4))
			elif button.is_hovered():
				draw_style_box(_hover, button.get_rect().grow(-4))

	draw_set_transform(center)
	if _speed == 0 and not _finished:
		draw_colored_polygon(PackedVector2Array([
			Vector2(-5, -8), Vector2(8, 0), Vector2(-5, 8)
		]), GOLD)
	else:
		var color := GOLD if _pause.is_hovered() else MUTED
		if _finished:
			color = Color("66777d")
		for left in [-6, 2]:
			draw_rect(Rect2(left, -7, 4, 14), color)
