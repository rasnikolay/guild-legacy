extends Button

const TRAVEL_TIME := 0.15
const TRACK_SIZE := Vector2(42, 22)
const RIGHT_INSET := 16.0

var _track := StyleBoxFlat.new()
var _motion: Tween
var _target := false
var _amount := 0.0


func _ready() -> void:
	_track.set_corner_radius_all(int(TRACK_SIZE.y / 2))
	_track.set_border_width_all(1)
	toggled.connect(_animate)
	visibility_changed.connect(_sync)
	_sync()


func _sync() -> void:
	if _motion:
		_motion.kill()
		_motion = null
	_target = button_pressed
	_amount = 1.0 if _target else 0.0


func _animate(muted: bool) -> void:
	if not is_visible_in_tree():
		_sync()
		return
	if _motion:
		_motion.kill()
	_target = muted
	_motion = create_tween().set_ignore_time_scale(true)
	_motion.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_motion.tween_method(_set_amount, _amount, 1.0 if muted else 0.0, TRAVEL_TIME)


func _set_amount(value: float) -> void:
	_amount = value
	queue_redraw()


func _draw() -> void:
	# set_pressed_no_signal обновляет кнопку без сигнала toggled.
	if _target != button_pressed:
		_sync()

	var origin := Vector2(size.x - RIGHT_INSET - TRACK_SIZE.x, (size.y - TRACK_SIZE.y) / 2)
	_track.bg_color = Color("#0a141b").lerp(Color("#74552d"), _amount)
	_track.border_color = Color("#667980").lerp(Color("#e1b572"), _amount)
	draw_style_box(_track, Rect2(origin, TRACK_SIZE))

	var radius := TRACK_SIZE.y / 2
	var center := origin + Vector2(lerpf(radius, TRACK_SIZE.x - radius, _amount), radius)
	var tint := Color("#bac8ca").lerp(Color("#ffdf9c"), _amount)
	draw_circle(center + Vector2.DOWN, 8, Color("#07101699"), true, -1, true)
	draw_circle(center, 7.5, tint, true, -1, true)
