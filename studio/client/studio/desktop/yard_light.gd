extends RefCounted

## У кнопки одна шкала яркости. При смене направления продолжаем с текущего
## уровня. Геометрия, область нажатия и клавиатурная рамка остаются у кнопки.
const DURATION := 0.15
const PALE := Color("fff1bd")
var level := 0.0
var _phase := 0.0
var _button: Button
var _rim := StyleBoxFlat.new()


func _init(button: Button) -> void:
	_button = button
	button.set_meta(&"yard_light", self)
	button.visibility_changed.connect(_clear)


func _clear() -> void:
	_phase = 0.0
	level = 0.0


func advance(delta: float, reduced: bool, suspended: bool) -> void:
	var lit := not suspended and not _button.disabled and _button.is_visible_in_tree() \
			and _button.get_focus_mode_with_override() != Control.FOCUS_NONE \
			and (_button.has_focus() or _button.is_hovered())
	var target := 1.0 if lit else 0.0
	if _phase == target: return
	_phase = target if reduced or _button.disabled or suspended else move_toward(_phase, target, delta / DURATION)
	level = smoothstep(0.0, 1.0, _phase)
	_button.queue_redraw()


func paint(rect: Rect2) -> void:
	if level <= 0.0 or _button.disabled: return
	var unit := rect.size.y / 40.0
	_rim.set_border_width_all(maxi(1, roundi(unit)))
	_rim.set_corner_radius_all(roundi(5 * unit))
	_rim.bg_color = Color(1.0, 0.61, 0.16, 0.045 * level)
	_rim.border_color = Color(PALE, 0.92 * level)
	_rim.shadow_size = roundi(9 * unit)
	_rim.shadow_color = Color(1.0, 0.63, 0.17, 0.21 * level)
	_button.draw_style_box(_rim, rect)
	gleam(Vector2(rect.get_center().x, rect.position.y + unit * 0.5), rect.size.x * 0.72, unit)


func gleam(center: Vector2, width: float, unit: float) -> void:
	if level <= 0.0 or _button.disabled: return
	var reach := Vector2.RIGHT * width * 0.5
	var clear := Color(PALE, 0.0)
	_button.draw_polyline_colors(PackedVector2Array([center - reach, center, center + reach]),
			PackedColorArray([clear, Color(PALE, level), clear]), 1.6 * unit, true)
