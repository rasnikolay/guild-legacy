extends Node2D

const Flash := preload("res://r02/field/guard_flash.gd")

var _value := 0
var _capacity := 0


func present(target: Dictionary, solo: bool) -> void:
	_capacity = int(target.get("max_shield", 0))
	visible = _capacity > 0
	if not visible:
		return
	_value = int(target.shield)
	# Второе место внизу свободно только в одиночном бою.
	position = Vector2(312, 639) if solo else Vector2(984, 156)
	queue_redraw()


func _draw() -> void:
	if _capacity <= 0:
		return
	var tint := Flash.ICE if _value > 0 else Color("94a8b1")
	var font := ThemeDB.fallback_font
	var frame := Rect2(0, 0, 272, 64)
	draw_rect(frame, Color("12232def"))
	draw_rect(frame, Color("496571"), false)
	Flash.draw_badge(self, Vector2(24, 32), 1.16, 1.0 if _value > 0 else 0.45)
	var title := "Щит цели" if _value > 0 else "Щит разбит"
	draw_string(font, Vector2(48, 30), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, tint)
	draw_string(font, Vector2(176, 30), "%d / %d" % [_value, _capacity],
			HORIZONTAL_ALIGNMENT_RIGHT, 80, 17, tint)
	draw_rect(Rect2(47, 43, 210, 11), Color("496571"))
	draw_rect(Rect2(48, 44, 208, 9), Color("0b1218"))
	var width := 206.0 * clampf(float(_value) / _capacity, 0.0, 1.0)
	draw_rect(Rect2(49, 45, width, 7), tint)
	draw_rect(Rect2(49, 45, width, 2), Flash.WHITE)
