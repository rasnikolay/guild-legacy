extends Node2D

const Company := preload("res://r02/insignia/company.gd")
const INK := Color("#121625")
const COLORS := {
	"pressure": Color("#ffd589"),
	"flank": Color("#c1a4ff"),
	"heavy": Color("#ff785a"),
}
var threat := ""
var progress := 0.0
var emblem := -1
var late := false


func display(kind: String, phase: float, victim: int, last_stand: bool) -> void:
	threat = kind
	progress = clampf(phase, 0.0, 1.0)
	emblem = victim
	late = last_stand
	visible = COLORS.has(kind)
	if visible:
		queue_redraw()


func _draw() -> void:
	var color: Color = COLORS[threat]
	draw_circle(Vector2.ZERO, 16, INK, true, -1, true)
	draw_arc(Vector2.ZERO, 14, 0, TAU, 30, Color(color, 0.32), 2, true)
	if progress > 0.0:
		draw_arc(Vector2.ZERO, 14, -PI / 2, TAU * progress - PI / 2, 30, color, 3, true)
	match threat:
		"pressure":
			for x in [-2, 5]:
				draw_polyline(PackedVector2Array([Vector2(x, -6), Vector2(x - 6, 0),
						Vector2(x, 6)]), color, 2.8, true)
		"flank":
			draw_arc(Vector2(-1, 0), 7, -PI, 0.6, 16, color, 2.8, true)
			draw_polyline(PackedVector2Array([Vector2(-9, -4), Vector2(-8, 3),
					Vector2(-2, -1)]), color, 2.5, true)
		"heavy":
			draw_line(Vector2(0, -6), Vector2(0, 7), color, 3.5, true)
			draw_rect(Rect2(-8, -7, 16, 8), color)
	if late:
		draw_arc(Vector2.ZERO, 18, -2.35, -0.79, 10, INK, 5, true)
		draw_arc(Vector2.ZERO, 18, -2.35, -0.79, 10, Color("#ffdf86"), 2, true)
	if emblem >= 0:
		Company.stamp(self, Vector2(0, 24), emblem, 9.0)
