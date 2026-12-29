extends Control

signal selected(id: int)
signal zoom_changed(factor: float)
signal panel_requested()

const Art := preload("res://r02/progress/guild_orbit_art.gd")
const Chart := preload("res://r02/progress/guild_orbit_chart.gd")
const Painter := preload("res://r02/progress/guild_orbit_painter.gd")
const FIELD := Vector2(1230, 840)
const SECTORS := [Vector2(-1,-1), Vector2(-1,1), Vector2(1,-1), Vector2(1,1)]
const MAX_ZOOM := 5.0
const DRAG_DISTANCE := 5.0

var factor: float = 1.0
var text_scale := 1.0
var _chart := Chart.new()
var _painter := Painter.new(self, _chart)
var _camera := Vector2.ZERO
var _glide: Tween
var _destination := 1.0
var _pressed := -1
var _hovered := -1
var _button := MOUSE_BUTTON_NONE
var _down := Vector2.ZERO
var _anchor := Vector2.ZERO
var _dragging := false
var _motion := Control.new()
var _phase := 1.0
var _duration := 0.0
var _trail: Array[int] = []
var _distance := PackedFloat32Array()
var _gained := -1
var _gold := false
var _reduced := false


func _init() -> void:
	size = Vector2(898, 590)
	focus_mode = FOCUS_ALL
	clip_contents = true
	mouse_filter = MOUSE_FILTER_STOP
	mouse_force_pass_scroll_events = false
	mouse_default_cursor_shape = CURSOR_DRAG
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_motion.name = "PathLight"
	_motion.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_motion)
	_motion.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_motion.draw.connect(_draw_motion)
	mouse_exited.connect(_clear_hover)
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	focus_exited.connect(_release)
	visibility_changed.connect(_motion_state)
	set_process(false)


func setup(data: Dictionary) -> void:
	_chart.mark(0, [])
	_chart.sector = -1
	_camera = Vector2.ZERO
	factor = 1.0
	_phase = 1.0
	_trail.clear()
	refresh(data)
	zoom_changed.emit(factor)


func refresh(data: Dictionary) -> void:
	_stop_glide()
	_release()
	var id := _chart.chosen
	var before := _chart.nodes[id].rank if _chart.valid(id) else 0
	_chart.read(data)
	_gained = id if id > 0 and _chart.valid(id) and _chart.nodes[id].rank > before else -1
	_phase = 1.0
	_reduced = data.get("reduced_motion", false) == true
	var ratio := float(data.get("text_scale", 1.0))
	text_scale = clampf(ratio / 100.0 if ratio >= 100 else ratio, 1.0, 1.25)
	_accessibility()
	_motion_state()
	_redraw()


func highlight(id: int, path: Array) -> void:
	var previous := _chart.route
	var selected_before := _chart.chosen
	_chart.mark(id, path)
	if _gained == id or id != selected_before or previous != _chart.route:
		_start_light(id, _gained == id)
	_gained = -1
	_accessibility()
	_motion_state()
	_redraw()


func overview(smooth := false) -> void:
	_chart.sector = -1
	_view(Vector2.ZERO, 1.0, smooth)


func focus_node(id: int, smooth := false) -> void:
	if _chart.valid(id):
		_chart.sector = -1
		_view(_chart.nodes[id].at, maxf(2.65, factor), smooth)


func direction(group: int, smooth := false) -> void:
	if group >= 0 and group < SECTORS.size():
		_chart.sector = group
		var axis: Vector2 = SECTORS[group]
		_view(axis.normalized() * 230, 1.79, smooth)


func zoom_by(multiplier: float, smooth := false) -> void:
	if not smooth:
		_zoom(size * 0.5, multiplier)
		return
	zoom_to((_destination if in_motion() else factor) * multiplier)


func zoom_to(value: float) -> void:
	if value <= 1.0:
		overview(true)
	else:
		_view(_camera, value, true)


func _detail() -> int:
	if factor >= 2.16:
		return Chart.RANKS
	return Chart.TALENTS if factor >= 1.38 else Chart.OVERVIEW


func _unit() -> float:
	var fit := size / FIELD
	return maxf(0.001, minf(fit.x, fit.y)) * factor


func _project(at: Vector2) -> Vector2:
	return size * 0.5 + (at - _camera) * _unit()


func in_motion() -> bool:
	return _glide != null and _glide.is_running()


func _stop_glide() -> void:
	if _glide: _glide.kill()
	_glide = null


func _view(center: Vector2, value: float, smooth := false) -> void:
	_stop_glide()
	_release()
	var to := center.clamp(Vector2(-385,-385), Vector2(385,385))
	_destination = clampf(value, 1.0, MAX_ZOOM)
	if not smooth or _reduced or not is_visible_in_tree() or (to == _camera and _destination == factor):
		_pose(to, _destination)
		return
	# Во время приближения расчёт попадания и рисунок берут одну и ту же
	# камеру. Перетаскивание и жесты продолжают с её текущего положения.
	var start := _camera
	var zoom := factor
	var target := _destination
	var duration := 0.14 if absf(zoom - target) < 0.75 else 0.22
	_glide = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_glide.tween_method(func(t: float):
		_pose(start.lerp(to, t), lerpf(zoom, target, t)), 0.0, 1.0, duration)


func _pose(center: Vector2, value: float) -> void:
	var previous := factor
	factor = value
	_camera = center
	_redraw()
	if not is_equal_approx(factor, previous):
		zoom_changed.emit(factor)


func _zoom(anchor: Vector2, multiplier: float) -> void:
	_stop_glide()
	var next := clampf(factor * multiplier, 1.0, MAX_ZOOM)
	if next == 1.0:
		overview()
		return
	if is_equal_approx(next, factor):
		return
	# Удерживаем точку древа под курсором в тех же координатах Control.
	var offset := (anchor - size * 0.5) / _unit()
	_view(_camera + offset * (1.0 - factor / next), next)


func _hit(local: Vector2) -> int:
	if not Rect2(Vector2.ZERO, size).has_point(local):
		return -1
	var best := INF
	var id := -1
	var detail := _detail()
	var unit := _unit()
	var at := (local - size * 0.5) / unit + _camera
	for point in _chart.nodes:
		if not point.visible_at(detail, _chart.chosen):
			continue
		var radius := maxf(point.radius(detail) * unit + 2.0, 10.0)
		var d := at.distance_to(point.at) * unit
		if d <= radius and d / radius < best:
			id = point.id
			best = d / radius
	return id


func _hover(id: int) -> void:
	mouse_default_cursor_shape = CURSOR_POINTING_HAND if id >= 0 else CURSOR_DRAG
	if id != _hovered:
		_hovered = id
		_redraw()


func _clear_hover() -> void:
	_hover(-1)


func _release() -> void:
	_pressed = -1
	_button = MOUSE_BUTTON_NONE
	_dragging = false
	_clear_hover()


func _mouse(event: InputEventMouseButton) -> void:
	if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		if event.pressed:
			var exponent := event.factor if event.factor > 0 else 1.0
			if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				exponent *= -1.0
			_zoom(event.position, pow(1.23, exponent))
		accept_event()
		return
	if event.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE]:
		return
	accept_event()
	if event.canceled:
		_release()
	elif event.pressed:
		_stop_glide()
		grab_focus()
		_down = event.position
		_anchor = _camera
		_button = event.button_index
		_pressed = _hit(_down)
		_dragging = false
		_clear_hover()
	elif event.button_index == _button:
		var id := _pressed
		var click := _button == MOUSE_BUTTON_LEFT and not _dragging and _down.distance_to(event.position) < DRAG_DISTANCE
		_release()
		if click and id >= 0 and _hit(event.position) == id:
			selected.emit(id)


func _move_pointer(event: InputEventMouseMotion) -> void:
	if _button == MOUSE_BUTTON_NONE:
		if not in_motion(): _hover(_hit(event.position))
		return
	if not (event.button_mask & (MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_MIDDLE)):
		_release()
		return
	var delta := event.position - _down
	if not _dragging and delta.length() < DRAG_DISTANCE:
		return
	_dragging = true
	_camera = (_anchor - delta / _unit()).clamp(Vector2(-385,-385), Vector2(385,385))
	_redraw()
	accept_event()


func _arrow(axis: Vector2) -> void:
	_stop_glide()
	var id := _chart.nearest(axis, _detail())
	if not _chart.valid(id):
		return
	var point := _chart.nodes[id]
	var safe := Rect2(Vector2.ZERO,size).grow(-maxf(28.0,point.radius(_detail()) * _unit() + 8.0))
	if not safe.has_point(_project(point.at)):
		_view(point.at,factor)
	selected.emit(id)


func _key(event: InputEventKey) -> void:
	if not event.pressed or event.alt_pressed or event.ctrl_pressed or event.meta_pressed:
		return
	match event.keycode:
		KEY_ENTER, KEY_KP_ENTER:
			if not event.echo:
				panel_requested.emit()
		KEY_LEFT, KEY_UP, KEY_RIGHT, KEY_DOWN:
			var axis := Vector2.LEFT
			if event.keycode == KEY_RIGHT:
				axis = Vector2.RIGHT
			elif event.keycode == KEY_DOWN:
				axis = Vector2.DOWN
			elif event.keycode == KEY_UP:
				axis = Vector2.UP
			_clear_hover()
			if event.shift_pressed:
				_view(_camera + axis * 72 / _unit(),factor)
			else:
				_arrow(axis)
		KEY_HOME, KEY_0: overview()
		KEY_SPACE: focus_node(_chart.chosen)
		KEY_PLUS, KEY_KP_ADD, KEY_EQUAL: zoom_by(1.3)
		KEY_MINUS, KEY_KP_SUBTRACT: zoom_by(1.0 / 1.3)
		_: return
	accept_event()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		_mouse(event)
	elif event is InputEventMouseMotion:
		_move_pointer(event)
	elif event is InputEventMagnifyGesture:
		_zoom(event.position, event.factor)
		accept_event()
	elif event is InputEventPanGesture:
		_view(_camera + event.delta * 18.0 / _unit(),factor)
		accept_event()
	elif event is InputEventKey:
		_key(event)


func _accessibility() -> void:
	accessibility_name = "Круг гильдии"
	accessibility_description = ""
	if _chart.valid(_chart.chosen):
		var point := _chart.nodes[_chart.chosen]
		accessibility_name += " · " + point.title
		accessibility_description = "%s. %s. %s. Стрелки выбирают узел, пробел приближает, Enter открывает карточку." % [
			point.heading(), point.effect, _chart.state(point)]


func _redraw() -> void:
	queue_redraw()
	_motion.queue_redraw()


func _draw() -> void:
	var zoom := clampf(maxf(text_scale, get_window().content_scale_factor), 1.0, 1.25)
	_painter.paint(_project(Vector2.ZERO), _unit(), _detail(), zoom, _hovered)
	if has_focus():
		draw_rect(Rect2(Vector2.ZERO, size).grow(-1.0), Color("dfc382a0"), false, 1.0)


# По уже пройденному пути идёт золотой свет. Примерка продолжается мятным.
# Обновляем только этот слой и останавливаем его, когда свет дошёл до цели.
func _start_light(id: int, gained: bool) -> void:
	_phase = 1.0
	_distance.clear()
	_trail.clear()
	if _reduced or not is_visible_in_tree() or id <= 0 or not _chart.valid(id):
		return
	_gold = gained or _chart.nodes[id].owned()
	var route := _chart.route
	if _gold:
		_trail = _chart.from_heart(id)
	elif not route.is_empty():
		_trail = _chart.from_heart(route.front())
		if not _trail.is_empty(): _trail.pop_back()
		_trail.append_array(route)
	if _trail.size() < 2: return
	_distance.append(0.0)
	for i in range(1, _trail.size()):
		var a := _chart.nodes[_trail[i - 1]]
		var b := _chart.nodes[_trail[i]]
		if b.id not in a.neighbors: return
		_distance.append(_distance[i - 1] + a.at.distance_to(b.at))
	var length := _distance[_distance.size()-1]
	if length <= 0.0: return
	_duration = clampf(0.21 + 0.00072 * length, 0.27, 0.65)
	_phase = 0.0


func _motion_state() -> void:
	if _reduced or not is_visible_in_tree():
		_stop_glide()
		_phase = 1.0
	_motion.visible = _phase < 1.0
	set_process(_motion.visible)


func _process(delta: float) -> void:
	if _phase >= 1.0: return
	_phase = minf(1.0, _phase + delta / _duration)
	if _phase == 1.0:
		_motion_state()
	else:
		_motion.queue_redraw()


func _draw_motion() -> void:
	if _reduced or _phase >= 1.0 or _hovered >= 0:
		return
	var unit := _unit()
	var detail := _detail()
	var head := _phase / 0.78
	var length := _distance[_distance.size()-1]
	var reach := head * length
	var radius := clampf(7.5 * unit, 5.0, 13.0)
	var rect := Rect2(Vector2.ZERO, size).grow(radius)
	for i in range(1, _trail.size()):
		var start := _distance[i - 1]
		var finish := _distance[i]
		if start > reach: break
		var b := _chart.nodes[_trail[i]]
		var gold := _gold or b.owned()
		var tint := Color("ffce70") if gold else Color("69ffce")
		var at := _project(b.at)
		var pulse := (reach - finish) / (length * 0.28)
		if pulse >= 0.0 and pulse < 1.0 and b.visible_at(detail, _chart.chosen):
			var rim := b.radius(detail) * unit + radius * (0.28 + pulse * 1.12)
			_motion.draw_arc(at, rim, 0.0, TAU, 48, Color(tint, 0.78 * (1.0 - pulse)), 1.7, true)
		if finish < reach or finish <= start: continue
		var a := _chart.nodes[_trail[i - 1]]
		var origin := _project(a.at)
		var pos := origin.lerp(at, (reach - start) / (finish - start))
		if not rect.has_point(pos): continue
		var front := origin.distance_to(pos)
		if a.visible_at(detail, _chart.chosen): front -= a.radius(detail) * unit
		if front <= 0.0 or (b.visible_at(detail, _chart.chosen) and pos.distance_to(at) < b.radius(detail) * unit):
			continue
		var tail := pos + pos.direction_to(origin) * minf(front, 2.8 * radius)
		_motion.draw_line(tail, pos, Color(tint, 0.85), 2.6, true)
		_motion.draw_texture_rect(Art.light(), Rect2(pos - Vector2.ONE * radius, Vector2.ONE * 2 * radius), false, tint)
		_motion.draw_circle(pos, radius * 0.27, Color("fffce0") if gold else Color("e2fff4"), true, -1.0, true)
