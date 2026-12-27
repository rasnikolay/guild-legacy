extends Control

const Halls := preload("res://r11/estate/halls.gd")
const SPARK := Color("ffdc87")

var plots: Array = []
var _phase := 0.0


func _ready() -> void:
	animate(false)


func animate(active: bool) -> void:
	visible = active
	set_process(active)
	if active:
		queue_redraw()


func _process(delta: float) -> void:
	_phase = fmod(_phase + delta * 0.66, 1.0)
	queue_redraw()


func _draw() -> void:
	for i in plots.size():
		var plot: Dictionary = plots[i]
		if not plot.occupied:
			continue
		draw_set_transform(Halls.box(i).position)
		var pulse := sin(_phase * TAU * 3 + i)
		draw_circle(Vector2(122, 25), 16 + pulse * 2, Color("ffd78314"))
		if plot.art == "forge":
			_smith()
	draw_set_transform(Vector2.ZERO)


func _smith() -> void:
	# Рукоять и рука движутся вместе. Искры вылетают в момент удара.
	var lift := sin(_phase * PI)
	var shoulder := Vector2(136, 47 - 4 * lift)
	var hand := shoulder + Vector2(-14, -15 * lift)
	var head := hand + Vector2(-15, -3).rotated(lift * 1.4)
	var skin := Color("db9562")
	var coat := Color("305066")
	var boots := Color("1e2028")
	draw_line(Vector2(138, 60), Vector2(128, 79), boots, 7, true)
	draw_line(Vector2(139, 60), Vector2(149, 79), boots, 7, true)
	draw_line(Vector2(136, 78), Vector2(125, 78), boots, 5)
	draw_line(Vector2(150, 78), Vector2(142, 78), boots, 5)
	draw_line(shoulder, Vector2(139, 64), coat, 17, true)
	draw_line(shoulder + Vector2(-4, 1), Vector2(135, 66), Color("93472b"), 9, true)
	draw_line(Vector2(130, 59), Vector2(146, 59), boots, 3)
	var face := shoulder - Vector2(3, 10)
	draw_circle(face, 7, skin, true, -1, true)
	draw_circle(face + Vector2(2, -4), 6, Color("573229"), true, -1, true)
	draw_circle(face + Vector2(-4, 1), 1.2, boots)
	draw_line(face + Vector2(-7, 4), face + Vector2(-1, 8), Color("663429"), 5)
	var elbow := shoulder + Vector2(-6, 6 - 9 * lift)
	draw_line(shoulder, elbow, Color("58798b"), 7, true)
	draw_line(elbow, hand, skin, 5, true)
	draw_line(hand + Vector2(3, 0), head, Color("af6b38"), 3, true)
	draw_circle(hand, 3, skin)
	var end := Vector2(0, 5).rotated(lift * 1.4)
	draw_line(head - end, head + end, Color("b2c7ca"), 7, true)
	draw_line(Vector2(97, 48), Vector2(116, 48), Color("ff9443"), 3)
	if _phase < 0.22:
		var t := _phase / 0.22
		for i in 6:
			var drift := Vector2(-24 + 6 * i, -37 + 4 * i)
			var p := Vector2(106, 46) + drift * t + Vector2(0, 25 * t * t)
			draw_line(p, p + drift * 0.1, Color(SPARK, 1 - t), 1.2, true)
