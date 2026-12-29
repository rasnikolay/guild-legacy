extends Control

# Координаты в исходной иллюстрации. В общий вид входит участок под шапкой.
const UI := preload("res://studio/design/ui.gd")
const SCENE := preload("res://r02/forge/forge.png")
const SMITH := Vector2(0.528, 0.713)
const BENCH := Vector2(0.332, 0.655)

class Spot extends Button:
	var object: Rect2

	func _has_point(point: Vector2) -> bool:
		return Rect2(Vector2.ZERO, size).has_point(point) or object.has_point(point)

	func _draw() -> void:
		var x := size.x * 0.5
		for i in range(13, 5, -1):
			draw_circle(Vector2(x, 0), i, Color("ffce8113"))
		for i in [8, 6]:
			draw_colored_polygon(PackedVector2Array([Vector2(x,-i), Vector2(x+i,0),
					Vector2(x,i), Vector2(x-i,0)]), Color("ffdf92") if i == 6 else Color("4d341e"))

var smith := Spot.new()
var bench := Spot.new()
var inspect := Button.new()
var closer := Button.new()
var farther := Button.new()
var center := Button.new()
var looking := false
var header := 72.0
var margin := 26.0
var _step := 0
var _aim := Vector2(0.445, 0.5)
var _picture := Rect2()
var _dragging := false
var _lens := Rect2()
var _browsing := false
var _restricted := false
signal frame_changed


func _ready() -> void:
	clip_contents = true
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_add(smith, "Кузнец", "Кузнец · Заточка")
	_add(bench, "Верстак", "Верстак · Разбор")
	for spot: Spot in [smith, bench]:
		spot.toggle_mode = true
		spot.add_theme_font_override("font", UI.face("item"))
		for state in UI.STATES:
			var selected: bool = state in ["pressed", "hover_pressed"]
			var plate := UI.box(Color("50361f") if selected else Color("0a141bf5"),
					Color("ffda8b") if selected else Color("c49b62"))
			spot.add_theme_color_override("font_color" if state == "normal" else "font_" + state + "_color", UI.TITLE)
			if state in ["hover", "hover_pressed"]:
				plate.bg_color = plate.bg_color.lightened(0.13)
				plate.shadow_color = Color("ffc77270")
				plate.shadow_size = 12
			elif selected:
				plate.shadow_color = Color("ffc77246")
				plate.shadow_size = 8
				plate.set_border_width_all(2)
			else:
				plate.shadow_color = Color("140b06bd")
				plate.shadow_size = 4
			spot.add_theme_stylebox_override(state, plate)
	_add(inspect, "Осмотреть", "Осмотреть кузницу без панели")
	_add(farther, "−", "Отдалить")
	_add(center, "", "Вернуть общий вид · Home")
	_add(closer, "+", "Приблизить")
	for b: Button in [farther, center, closer]:
		b.add_theme_font_override("font", UI.face("item"))
		b.add_theme_font_size_override("font_size", 23)
		b.add_theme_stylebox_override("disabled", StyleBoxEmpty.new())
	center.draw.connect(_reticle)
	farther.pressed.connect(zoom.bind(-1))
	closer.pressed.connect(zoom.bind(1))
	center.pressed.connect(zoom.bind(0))
	resized.connect(arrange)


func _reticle() -> void:
	var c := center.size / 2
	center.draw_circle(c, 3.5, UI.TITLE, false, 1.6, true)
	for x in [-1,1]:
		for y in [-1,1]:
			var corner := c + Vector2(x,y) * 8
			center.draw_line(corner, corner - Vector2(x,0) * 5, UI.TITLE, 1.5)
			center.draw_line(corner, corner - Vector2(0,y) * 5, UI.TITLE, 1.5)


func _add(button: Button, caption: String, hint: String) -> void:
	add_child(button)
	button.text = caption
	button.tooltip_text = hint
	button.accessibility_name = hint
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	UI.apply_button(button, "plain")
	button.focus_mode = FOCUS_ALL


func update(sharpen: bool, browse: bool, restricted: bool, preview: bool) -> void:
	_browsing = browse
	_restricted = restricted
	_dragging = false
	if looking and not preview:
		_step = 0
		_aim = Vector2(0.445, 0.5)
	looking = preview
	smith.set_pressed_no_signal(sharpen)
	bench.set_pressed_no_signal(not sharpen)
	inspect.text = "Показать панель" if looking else "Осмотреть"
	inspect.tooltip_text = "Показать панель · Esc" if looking else "Осмотреть кузницу без панели"
	inspect.accessibility_name = inspect.tooltip_text
	for button: Button in [farther, center, closer, inspect]:
		button.visible = browse
	arrange()


func zoom(by: int) -> void:
	if not _browsing: return
	var focus := get_viewport().gui_get_focus_owner()
	_step = clampi(_step + by, 0, 3) if by != 0 else 0
	if _step == 0: _aim = Vector2(0.445, 0.5)
	arrange()
	if (focus == farther and farther.disabled) or (focus == closer and closer.disabled):
		center.grab_focus()


func _gui_input(event: InputEvent) -> void:
	if not _browsing: return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_dragging = event.pressed and not event.canceled
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			zoom(1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
			accept_event()
	elif _dragging and event is InputEventMouseMotion:
		if not event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_dragging = false
			return
		_aim -= event.relative / _picture.size
		arrange()


func arrange() -> void:
	if size.x <= 0 or size.y <= 0: return
	var frame := size + Vector2(0, header)
	var extent := SCENE.get_size() * maxf(frame.x / SCENE.get_width(), frame.y / SCENE.get_height()) * (1.0 + 0.25 * _step)
	var bound := frame / (2 * extent)
	var aim := _aim.clamp(bound, Vector2.ONE - bound)
	if _dragging: _aim = aim
	_picture = Rect2(frame * 0.5 - extent * aim - Vector2(0, header), extent)
	var compact := size.y < 360
	var left := 14 if compact else int(margin)
	var y: float = size.y - (50 if compact else margin + 40)
	_lens = Rect2(left, y, 0, 40)
	for button: Button in [farther, center, closer, inspect]:
		if button != farther and not compact: _lens.size.x += 8
		button.add_theme_font_size_override("font_size", 15 if button == inspect else 22)
		button.size = Vector2((166 if looking else 116) if button == inspect else 42, 40)
		button.position = _lens.position + Vector2(_lens.size.x, 0)
		_lens.size.x += button.size.x
	closer.disabled = _step == 3
	farther.disabled = _step == 0
	_place(smith, SMITH, 0.235, compact)
	_place(bench, BENCH, 0.16, compact)
	queue_redraw()
	frame_changed.emit()


func _place(spot: Spot, point: Vector2, height: float, compact: bool) -> void:
	spot.add_theme_font_size_override("font_size", 16 if compact else 17)
	spot.size = Vector2(94 if spot == bench else 88, 40)
	var tip := _picture.position + _picture.size * point
	var x := tip.x - spot.size.x * 0.5
	var bottom := size.y - spot.size.y - 6
	if x < _lens.end.x + 5: bottom = _lens.position.y - spot.size.y - 8
	var y := minf(tip.y, bottom)
	spot.position = Vector2(x, y).round()
	var top := maxf(0, tip.y - _picture.size.y * height)
	var focused := spot.has_focus()
	spot.visible = _browsing and (spot != bench or not _restricted) and x >= 5 and x + spot.size.x <= size.x - 5 and y >= 9 and y >= top
	spot.object = Rect2(0, top - spot.position.y, spot.size.x, spot.position.y - top)
	if focused and not spot.visible and _browsing: center.grab_focus()


func _draw() -> void:
	draw_texture_rect(SCENE, _picture, false)
	# Постепенно приглушаем только край пола, оставляя свет горна и фигуру.
	for i in 48:
		var dy := size.y * 0.17 / 48
		draw_rect(Rect2(0, size.y - (i+1)*dy, size.x, dy + 0.2), Color(0.025,0.055,0.09,0.52*(1.0-i/48.0)))
	if _browsing:
		draw_style_box(UI.box(Color("071119eb"), UI.BRONZE), _lens.grow(1))
		for button in [center, closer, inspect]:
			var start: Vector2 = button.position - Vector2(4 if size.y >= 360 else 0, 0)
			draw_line(start, start + Vector2(0, 40), Color("d6ba8650"), 1)


func shade_header(bar: Control) -> void:
	# Продолжение того же среза панорамы под полупрозрачной шапкой.
	if not _picture.has_area(): return
	var source := Rect2(-_picture.position - Vector2(0,header), Vector2(size.x,header))
	var ratio := SCENE.get_size() / _picture.size
	bar.draw_texture_rect_region(SCENE, Rect2(Vector2.ZERO, source.size),
			Rect2(source.position * ratio, source.size * ratio), Color(1,1,1,0.07))
