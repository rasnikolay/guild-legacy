extends Control

const GOLD := Color("f5cb83")
const STEEL := Color("9baeb3")

@export var hero := false

var _ratio := 0.0
var _marked := false


func present(title: String, hp: int, max_hp: int, marked: bool = false) -> void:
	$Line/Name.text = title
	$Line/Health.text = "%d / %d" % [hp, max_hp]
	var ratio := clampf(float(hp) / maxi(1, max_hp), 0.0, 1.0)
	if _ratio != ratio or _marked != marked:
		_ratio = ratio
		_marked = marked
		queue_redraw()


func _draw() -> void:
	var track := Rect2($Line.position.x, 44, $Line.size.x, 9)
	draw_rect(track.grow(1), Color("586166"))
	draw_rect(track, Color("0b1218"))
	var fill := track.grow(-1)
	fill.size.x *= _ratio
	draw_rect(fill, Color("58bba4") if hero else Color("da7258"))
	fill.size.y = 2
	draw_rect(fill, Color("fff3c862"))

	draw_set_transform(Vector2(24, 32))
	if hero:
		_draw_shield()
	else:
		_draw_sight()


func _draw_shield() -> void:
	var rim := PackedVector2Array([
		Vector2(0, -20), Vector2(16, -14), Vector2(13, 6), Vector2(0, 19),
		Vector2(-13, 6), Vector2(-16, -14),
	])
	draw_colored_polygon(rim, Color("28484b"))
	draw_colored_polygon(PackedVector2Array([
		Vector2(0, -18), Vector2(14, -13), Vector2(11, 5), Vector2(0, 16),
	]), Color("182f35"))
	rim.append(rim[0])
	draw_polyline(rim, GOLD, 2, true)
	draw_colored_polygon(PackedVector2Array([
		Vector2(0, -13), Vector2(3, -4), Vector2(10, -2), Vector2(3, 0),
		Vector2(0, 11), Vector2(-3, 0), Vector2(-10, -2), Vector2(-3, -4),
	]), GOLD)


func _draw_sight() -> void:
	var ink := GOLD if _marked else STEEL
	for i in 4:
		var angle := i * TAU / 4
		draw_arc(Vector2.ZERO, 11, angle + 0.25, angle + PI / 2 - 0.25, 12, ink, 2, true)
		var axis := Vector2.from_angle(angle)
		draw_line(axis * 9, axis * 15, ink, 2)
	if _marked:
		draw_colored_polygon(PackedVector2Array([
			Vector2(0, -6), Vector2(5, 0), Vector2(0, 6), Vector2(-5, 0),
		]), ink)
