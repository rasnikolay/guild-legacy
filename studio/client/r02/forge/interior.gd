extends Control

# Панорама и две точки обслуживания. Здесь нет ключей заказа или команд оплаты.
const GuildUI := preload("res://r02/insignia/interface.gd")
const SCENE := preload("res://r02/forge/forge.png")
const SMITH := Vector2(0.528, 0.713)
const BENCH := Vector2(0.332, 0.655)

class Spot extends Button:
	var object: Rect2

	func _has_point(point: Vector2) -> bool:
		return Rect2(Vector2.ZERO, size).has_point(point) or object.has_point(point)

	func _draw() -> void:
		var x := size.x * 0.5
		draw_colored_polygon(PackedVector2Array([Vector2(x,-7), Vector2(x+6,0),
				Vector2(x,7), Vector2(x-6,0)]), Color("ffce81") if button_pressed else Color("dbc49e"))

var smith := Spot.new()
var bench := Spot.new()
var inspect := Button.new()
var closer := Button.new()
var farther := Button.new()
var center := Button.new()
var looking := false
var _step := 0
var _picture := Rect2()


func _ready() -> void:
	clip_contents = true
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_add(smith, "Кузнец", "Кузнец · Заточка")
	_add(bench, "Верстак", "Верстак · Разбор")
	for spot: Spot in [smith, bench]:
		spot.toggle_mode = true
		for state in ["pressed", "hover_pressed"]:
			var skin := spot.get_theme_stylebox(state).duplicate() as StyleBoxFlat
			skin.bg_color = Color("583a20")
			skin.border_color = Color("ecbe78")
			spot.add_theme_stylebox_override(state, skin)
	_add(inspect, "Осмотреть", "Осмотреть кузницу без панели")
	_add(farther, "−", "Отдалить")
	_add(center, "1×", "Исходный вид")
	_add(closer, "+", "Приблизить")
	farther.pressed.connect(_zoom.bind(-1))
	closer.pressed.connect(_zoom.bind(1))
	center.pressed.connect(_zoom.bind(0))
	resized.connect(arrange)


func _add(button: Button, caption: String, hint: String) -> void:
	add_child(button)
	button.text = caption
	button.tooltip_text = hint
	button.accessibility_name = hint
	GuildUI.button(button, "secondary")


func update(sharpen: bool, browse: bool, restricted: bool, preview: bool) -> void:
	looking = preview
	if not looking: _step = 0
	smith.visible = browse
	bench.visible = browse and not restricted
	smith.set_pressed_no_signal(sharpen)
	bench.set_pressed_no_signal(not sharpen)
	inspect.visible = browse
	inspect.text = "Показать панель" if looking else "Осмотреть"
	inspect.tooltip_text = "Показать панель · Esc" if looking else "Осмотреть кузницу без панели"
	inspect.accessibility_name = inspect.tooltip_text
	for button: Button in [farther, center, closer]:
		button.visible = looking
	arrange()


func _zoom(by: int) -> void:
	var focus := get_viewport().gui_get_focus_owner()
	_step = clampi(_step + by, 0, 3) if by != 0 else 0
	arrange()
	if (focus == farther and farther.disabled) or (focus == closer and closer.disabled):
		center.grab_focus()


func _gui_input(event: InputEvent) -> void:
	if looking and event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_zoom(1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
			accept_event()


func arrange() -> void:
	if size.x <= 0 or size.y <= 0: return
	var image_size := SCENE.get_size()
	var extent := image_size * maxf(size.x / image_size.x, size.y / image_size.y) * (1.0 + 0.2 * _step)
	# В узком окне оставляем в кадре рабочую зону и руки кузнеца.
	var aim := Vector2(0.445, 0.57 if size.y < 300 else 0.54)
	_picture = Rect2((size * 0.5 - extent * aim).clamp(size - extent, Vector2.ZERO), extent)
	var compact := size.y < 300 or size.x < 635
	var margin := 32 if size.x >= 760 else 12
	var bottom := 32 if looking and size.x >= 1200 else 12
	var height := 35 if compact else 40
	inspect.add_theme_font_size_override("font_size", 15 if compact else 17)
	inspect.size = Vector2(174 if looking else (108 if compact else 128), height)
	inspect.position = Vector2(size.x - margin, size.y - bottom) - inspect.size
	var x := margin
	for button: Button in [farther, center, closer]:
		button.size = Vector2(48, 40)
		button.position = Vector2(x, size.y - bottom - 40)
		x += 58
	closer.disabled = _step == 3
	farther.disabled = _step == 0
	_place(smith, SMITH, 0.235, compact)
	_place(bench, BENCH, 0.16, compact)
	queue_redraw()


func _place(spot: Spot, point: Vector2, height: float, compact: bool) -> void:
	spot.add_theme_font_size_override("font_size", 15 if compact else 17)
	spot.size = Vector2(94, 34) if compact else Vector2(110, 40)
	var tip := _picture.position + _picture.size * point
	var bottom := size.y - spot.size.y - 12
	if looking: bottom = inspect.position.y - spot.size.y - 12
	spot.position = Vector2(tip.x - spot.size.x * 0.5, minf(tip.y, bottom)).round()
	var top := maxf(0, tip.y - _picture.size.y * height)
	spot.object = Rect2(0, top - spot.position.y, spot.size.x, spot.position.y - top)


func _draw() -> void:
	draw_texture_rect(SCENE, _picture, false)
	draw_rect(Rect2(Vector2.ZERO, size), Color("a18150"), false, 2)
