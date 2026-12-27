extends Node2D

const ROOMS := [
	preload("res://features/room_details/room_01.svg"),
	preload("res://features/room_details/room_02.svg"),
	preload("res://features/room_details/room_03.svg"),
]
const LIGHT := preload("res://features/room_details/light.svg")
const WALL := Rect2(0, 0, 1280, 330)
const BANK := Rect2(0, 480, 1280, 160)

var _room := 1
var _seconds := 0.0


func set_room(number: int) -> void:
	if _room == number:
		return
	_room = clampi(number, 1, ROOMS.size())
	queue_redraw()


func set_time(seconds: float) -> void:
	if _seconds == seconds:
		return
	_seconds = seconds
	queue_redraw()


func _draw() -> void:
	# Между полосами остаётся сквозной проход, включая стык двух залов.
	var art: Texture2D = ROOMS[_room - 1]
	draw_texture_rect_region(art, WALL, WALL)
	draw_texture_rect_region(art, BANK, BANK)
	match _room:
		1:
			_water()
		2:
			_bronze(Vector2(450, 120), 0.0)
			_bronze(Vector2(858, 114), 2.4)
		3:
			_relief()


func _water() -> void:
	for i in 6:
		var age := fposmod(_seconds * (0.65 + 0.05 * i) + 0.38 * i, 1.0)
		var start := Vector2(704 + 8 * i, 92)
		var offset := Vector2(-4, 51) * age * age
		var tint := Color(0.75, 0.98, 0.92, 0.55 * sin(PI * age))
		draw_line(start + offset, start + offset + Vector2(-1, 8), tint, 1.2, true)
	var wave := sin(_seconds * 3.2)
	draw_texture_rect(LIGHT, Rect2(652, 193, 91, 21), false, Color(0.77, 1, 0.91, 0.37 + 0.18 * wave))


func _bronze(center: Vector2, phase: float) -> void:
	var t := _seconds * 1.3 + phase
	var at := center + Vector2(3.0 * sin(t), 13.0 * cos(t))
	var tint := Color(1, 0.74, 0.35, 0.34 * maxf(0.0, sin(t)))
	draw_texture_rect(LIGHT, Rect2(at - Vector2(16, 9), Vector2(32, 18)), false, tint)


func _relief() -> void:
	var glow := 0.33 + 0.12 * sin(_seconds * 1.7) + 0.04 * sin(_seconds * 4.1)
	draw_texture_rect(LIGHT, Rect2(651, 35, 162, 134), false, Color(1, 0.63, 0.2, glow))
	draw_texture_rect(LIGHT, Rect2(623, 178, 218, 66), false, Color(1, 0.61, 0.2, glow * 0.7))
