extends Node2D

const Atlas := preload("res://r02/landscapes/atlas.gd")
const Details := preload("res://r02/landscapes/details.gd")
const LIGHT := preload("res://features/room_details/light.svg")
const WIDTH := 1280.0
const LEAVES := [Color("ffbf55"), Color("ef914b"), Color("a3c6e8")]
const SPORES := [Color("f9eda7"), Color("a8efe7"), Color("f6ff87")]

var _detail := Details.new()
var _paint := Sprite2D.new()
var _surface := ShaderMaterial.new()
var _route := -1
var _grove := false
var _room := 1
var _seconds := 0.0
var _crossing := false


func _ready() -> void:
	# Один непрозрачный прямоугольник под обоими полями. Стык в x = 0.
	_surface.shader = preload("res://r02/landscapes/backdrop.gdshader")
	_paint.material = _surface
	_paint.centered = false
	_paint.position.x = -WIDTH
	_paint.show_behind_parent = true
	add_child(_paint)
	_detail.hide()
	add_child(_detail)


func release_painting() -> void:
	_route = -1
	_paint.texture = null


func set_room(route_id: int, room: int) -> void:
	_room = room
	_grove = route_id == 2
	if _route != route_id:
		_paint.texture = Atlas.painting(route_id)
		_route = route_id
	_detail.place(route_id, room)
	_surface.set_shader_parameter(&"scene_id", route_id)
	_paint.scale = Vector2(2.0 * WIDTH, 720.0) / _paint.texture.get_size()
	_surface.set_shader_parameter(&"grove", _grove)
	_surface.set_shader_parameter(&"room", float(room))
	queue_redraw()


func set_time(seconds: float, crossing: bool, passage_opacity: float) -> void:
	if _detail.visible:
		_detail.seek(seconds, crossing, passage_opacity)
	_surface.set_shader_parameter(&"seconds", seconds)
	_surface.set_shader_parameter(&"passage", passage_opacity)
	var sample_time := floorf(seconds * 30.0) / 30.0
	if _detail.visible or (_seconds == sample_time and crossing == _crossing):
		return
	_seconds = sample_time
	_crossing = crossing
	queue_redraw()


func _draw() -> void:
	if _detail.visible:
		return
	if _crossing:
		_particles(_room - 1, -WIDTH)
	_particles(_room, 0.0)


func _particles(number: int, offset: float) -> void:
	# Начальная фаза зависит только от номера встречи и частицы.
	var count := 20 + 4 * number if _grove else 8 + 4 * number
	for i in count:
		var seed := 2.4 * i + 1.7 * number
		var age := fposmod(_seconds * (0.09 + 0.013 * (i % 6)) + 0.414 * i + 0.17 * number, 1.0)
		var drift := _seconds * (0.84 + 0.07 * (i % 5)) + seed
		var glowing := _grove and i % 5 < number - 1
		var x := 78.0 + fposmod(89.0 * i + 51.0 * number, 232.0)
		x += 28.0 * sin(drift) + (16.0 * cos(drift * 1.6) if glowing else 35.0 * (age - 0.5))
		x = offset + (x if i % 2 == 0 else WIDTH - x)
		var fade := sin(PI * age)
		if _grove:
			var y := 565.0 - 370.0 * age
			if glowing:
				y = 412.0 + 100.0 * sin(seed) + 18.0 * cos(drift * 0.7)
				fade = 0.65 + 0.35 * sin(drift * 1.8)
			_spore(Vector2(x, y + 24.0 * cos(drift * 1.3)), number, drift, fade, glowing)
		else:
			var y := 92.0 + 500.0 * age + 11.0 * sin(drift * 2.0)
			var color: Color = LEAVES[number - 1]
			_leaf(Vector2(x, y), color.darkened(0.11 * (i % 3)), drift, fade)


func _leaf(at: Vector2, tint: Color, phase: float, fade: float) -> void:
	var turn := 0.53 + 0.42 * cos(phase * 2.6)
	draw_set_transform(at, 1.3 * sin(phase) + 0.42, Vector2(1.0, turn))
	draw_colored_polygon(PackedVector2Array([
		Vector2(-6, 0), Vector2(-1, -3), Vector2(3, -2), Vector2(7, 0),
		Vector2(0, 3), Vector2(-4, 2),
	]), Color(tint, 0.85 * fade))
	draw_line(Vector2(-8, 0), Vector2(4, 0), Color(tint.darkened(0.44), fade), 1.0, true)
	draw_set_transform(Vector2.ZERO)


func _spore(at: Vector2, number: int, phase: float, fade: float, glowing: bool) -> void:
	var tint: Color = SPORES[number - 1]
	var pulse := 0.5 + 0.5 * sin(phase * 2.3)
	if glowing:
		var extent := Vector2.ONE * (10.0 + 11.0 * pulse)
		draw_texture_rect(LIGHT, Rect2(at - extent, extent * 2.0), false,
				Color(tint, fade * (0.18 + 0.45 * pulse)))
	draw_circle(at, 1.0 + pulse, Color(tint, fade * (0.55 + 0.45 * pulse)), true, -1.0, true)
