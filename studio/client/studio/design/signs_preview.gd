extends Control

# Входы и рисунок берём из двора. Команда остаётся в галерее.
const UI := preload("ui.gd")
const Outdoors := preload("res://studio/outdoors.gd")
const Entrances := preload("res://studio/desktop/entrances.gd")
const WEATHER := [Outdoors.Weather.FAIR, Outdoors.Weather.NIGHT, Outdoors.Weather.SHOWER]
const FRAME := Vector2(1280,720)
signal exited

class Preview extends Entrances:
	# Галерея масштабирует холст отдельно от окна.
	func interface_scale() -> float:
		var pixel: float = get_parent().scale.x
		if get_viewport() == get_window():
			pixel *= get_viewport().get_final_transform().get_scale().x / get_window().content_scale_factor
		return clampf(1.0 / pixel, 1.0, 1.75)

var panorama := preload("res://studio/outdoors.tscn").instantiate() as Outdoors
var doors := Preview.new()
var canvas := Control.new()
var weather := UI.button("")
var back := UI.button("В галерею")
var zoom := UI.button("")
var note := UI.label("Выберите вход", "control", UI.GOLD)
var _mode := 0
var _step := 10


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	canvas.size = FRAME
	canvas.clip_contents = true
	add_child(canvas)
	canvas.add_child(panorama)
	panorama.present_home({"forge":true}, true)
	canvas.add_child(doors)
	doors.size = FRAME
	for extra: Button in doors.front_row():
		extra.hide()
	doors.entered.connect(func(op): note.text = doors.actions[op].text)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UI.box(UI.DARK, UI.BRONZE))
	add_child(panel)
	panel.set_anchors_and_offsets_preset(PRESET_CENTER_LEFT)
	panel.position.x = UI.INSET
	var stack := UI.column(UI.GAP)
	panel.add_child(UI.inset(stack))
	stack.add_child(note)
	stack.add_child(weather)
	weather.pressed.connect(func(): _light((_mode + 1) % WEATHER.size()))
	var row := UI.row(UI.TIGHT)
	stack.add_child(row)
	var less := UI.button("−")
	var more := UI.button("+")
	less.accessibility_name = "Отдалить"
	more.accessibility_name = "Приблизить"
	less.pressed.connect(func(): _camera(_step - 1))
	more.pressed.connect(func(): _camera(_step + 1))
	zoom.custom_minimum_size.x = 68
	zoom.pressed.connect(_camera.bind(10))
	row.add_child(less)
	row.add_child(zoom)
	row.add_child(more)
	stack.add_child(back)
	back.pressed.connect(func(): exited.emit())
	panel.grow_vertical = GROW_DIRECTION_BOTH
	resized.connect(_fit)
	_light(0)
	_fit()
	doors.store.grab_focus()


func _fit() -> void:
	var pixel := minf(size.x / FRAME.x, size.y / FRAME.y)
	if pixel <= 0: return
	canvas.scale = Vector2.ONE * pixel
	canvas.position = ((size - FRAME * pixel) / 2).round()
	_camera(_step)


func _camera(step: int) -> void:
	_step = clampi(step, 8, 20)
	zoom.text = "%d%%" % (_step * 10)
	panorama.set_zoom(_step / 10.0)
	doors.present(true, panorama.transform, "Выбрать путь")


func _light(index: int) -> void:
	_mode = index
	weather.text = ["День", "Ночь", "Дождь"][index]
	panorama.set_weather(WEATHER[index])
	panorama.set_time(0.0)


func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		exited.emit()
