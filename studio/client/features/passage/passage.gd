extends Node2D

const BRIDGE := preload("res://features/passage/bridge.png")
const GLOW := preload("res://features/passage/glow.png")

var _seconds := 0.0


func set_time(seconds: float) -> void:
	if seconds == _seconds:
		return
	_seconds = seconds
	queue_redraw()


func _draw() -> void:
	draw_texture(BRIDGE, Vector2(-245, 0))
	var pulse := 0.42 + 0.12 * sin(_seconds * 5.3) + 0.06 * sin(_seconds * 11.7)
	draw_texture(GLOW, Vector2(-55, 185), Color(1.0, 1.0, 1.0, pulse))
