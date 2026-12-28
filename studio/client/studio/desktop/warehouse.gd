extends Node2D

## Мировые координаты фасада и входа общие для рисунка, камеры и мыши.
const ORIGIN := Vector2(718, 352)
const UNIT := 0.84
const DOOR := ORIGIN + Vector2(0, -21) * UNIT
const FRONT := Rect2(ORIGIN + Vector2(-60, -84) * UNIT, Vector2(120, 84) * UNIT)
const INK := Color("201f28")
const BEAM := Color("644534")
const EDGE := Color("ca9255")
const ROOF := Color("354955")
const GOLD := Color("fad68a")


func _ready() -> void:
	position = ORIGIN
	scale = Vector2.ONE * UNIT


func _draw() -> void:
	# Фундамент, доски и каменная кладка на переднем плане двора.
	draw_set_transform(Vector2(0, -1), 0, Vector2(1, 0.18))
	draw_circle(Vector2.ZERO, 76, Color("10182587"), true, -1, true)
	draw_set_transform(Vector2.ZERO)
	draw_rect(Rect2(-57, -52, 114, 51), INK)
	for i in 12:
		var x := -54 + i * 9
		draw_rect(Rect2(x, -49, 8, 41), Color("92603c") if i % 3 else Color("754932"))
		draw_line(Vector2(x, -42), Vector2(x, -12), EDGE, 0.8)
	for i in 8:
		draw_rect(Rect2(-56 + 14 * i, -8, 13, 7), Color("67696a") if i % 2 else Color("827969"))
	for x in [-56, -23, 16, 49]:
		draw_rect(Rect2(x, -47, 7, 40), BEAM)
		draw_line(Vector2(x, -45), Vector2(x, -8), EDGE, 1)
	draw_rect(Rect2(-16, -39, 32, 38), INK)
	for x in [-13, 1]:
		draw_rect(Rect2(x, -37, 12, 35), Color("4a3830"))
		draw_line(Vector2(x, -6), Vector2(x + 12, -32), Color("98704d"), 2, true)
		draw_circle(Vector2(-4 if x < 0 else 4, -18), 1.8, GOLD)
	for x in [-38, 35]:
		draw_rect(Rect2(x - 9, -35, 18, 19), INK)
		for j in 2:
			draw_rect(Rect2(x - 6 + j * 7, -32, 5, 12), GOLD)
	draw_colored_polygon(PackedVector2Array([Vector2(-67,-44), Vector2(-46,-75),
			Vector2(41,-75), Vector2(67,-44), Vector2(64,-40), Vector2(-64,-40)]), INK)
	for i in 4:
		var x := 44 + i * 5
		var y := -74 + i * 7
		draw_colored_polygon(PackedVector2Array([Vector2(-x,y), Vector2(x,y),
				Vector2(x+5,y+6), Vector2(-x-5,y+6)]), ROOF.lightened(0.13 - 0.04 * i))
		for j in range(-x + 7, x, 12):
			draw_line(Vector2(j, y), Vector2(j + 1, y + 6), INK)
	draw_line(Vector2(-46,-75), Vector2(44,-75), EDGE, 2, true)
	draw_colored_polygon(PackedVector2Array([Vector2(-31,-42), Vector2(0,-83), Vector2(31,-42)]), BEAM)
	draw_polyline(PackedVector2Array([Vector2(-32,-42), Vector2(0,-84), Vector2(32,-42)]), EDGE, 3, true)
	# Та же застёжка на сундуке фронтона и на ящике у двери.
	for at in [Vector2(0, -55), Vector2(39, -7)]:
		draw_rect(Rect2(at - Vector2(12, 9), Vector2(24, 16)), INK)
		draw_rect(Rect2(at - Vector2(10, 7), Vector2(20, 12)), Color("ac7343"))
		draw_line(at + Vector2(-10, -2), at + Vector2(10, -2), INK, 2)
		draw_rect(Rect2(at - Vector2(2, 4), Vector2(4, 6)), GOLD)
