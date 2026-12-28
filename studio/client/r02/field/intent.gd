extends Node2D

const Company := preload("res://r02/insignia/company.gd")
const INK := Color("#121625")
const COLORS := {
	"pressure": Color("#ffd589"),
	"flank": Color("#c1a4ff"),
	"heavy": Color("#ff785a"),
}
const FRONT := Color("#ffd485")
const BACK := Color("#75eed6")
const SEATS := [Vector2(39, -5), Vector2(39, 5), Vector2(28, -10),
		Vector2(28, 0), Vector2(28, 10)]
var stack := false
var seat := -1
var threat := ""
var progress := 0.0
var emblem := -1
var late := false
var answered := false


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
		var end_angle := TAU * progress - PI / 2
		draw_arc(Vector2.ZERO, 14, -PI / 2, end_angle, 30, color, 3, true)
		var edge := Vector2.from_angle(end_angle)
		draw_line(edge * 10.5, edge * 15.5, Color.WHITE, 2.2, true)
	draw_threat(self, threat, color)
	if answered and emblem >= 0:
		draw_line(Vector2(-4, 4), Vector2(4, -4), Company.TONES[emblem], 3, true)
	if late:
		draw_arc(Vector2.ZERO, 18, -2.35, -0.79, 10, INK, 5, true)
		draw_arc(Vector2.ZERO, 18, -2.35, -0.79, 10, Color("#ffdf86"), 2, true)
	if emblem >= 0:
		Company.stamp(self, Vector2(0, 24), emblem, 9.0)
		if seat >= 0 and seat < SEATS.size():
			# Stack below the seal in the narrow gap between two enemy columns.
			if stack:
				draw_set_transform(Vector2(-27, 49), 0.0, Vector2(0.8, 0.8))
			_formation()
			if stack:
				draw_set_transform(Vector2.ZERO)


static func draw_threat(canvas: CanvasItem, kind: String, color: Color) -> void:
	match kind:
		"pressure":
			for x in [-2, 5]:
				canvas.draw_polyline(PackedVector2Array([Vector2(x, -6), Vector2(x - 6, 0),
						Vector2(x, 6)]), color, 2.8, true)
		"flank":
			canvas.draw_arc(Vector2(-1, 0), 7, -PI, 0.6, 16, color, 2.8, true)
			canvas.draw_polyline(PackedVector2Array([Vector2(-9, -4), Vector2(-8, 3),
					Vector2(-2, -1)]), color, 2.5, true)
		"heavy":
			canvas.draw_line(Vector2(0, -6), Vector2(0, 7), color, 3.5, true)
			canvas.draw_rect(Rect2(-8, -7, 16, 8), color)


func _formation() -> void:
	# Two front / three rear reference positions, not an occupancy count.
	draw_rect(Rect2(21, -17, 26, 34), INK)
	for i in SEATS.size():
		var at: Vector2 = SEATS[i]
		if i == seat:
			draw_colored_polygon(PackedVector2Array([at + Vector2.UP * 5,
					at + Vector2.RIGHT * 4, at + Vector2.DOWN * 5, at + Vector2.LEFT * 4]),
					FRONT if i < 2 else BACK)
		else:
			draw_arc(at, 2.4, 0, TAU, 10, Color("#8796a2"), 1.4, true)


# Наконечник на полу виден между силуэтами. При сближении не разворачиваем
# его за спину адресата и не тянем линию через весь строй.
static func point_to(layer: Node2D, origin: Vector2, target: Vector2,
		radius: float, kind: String, phase: float) -> void:
	if not COLORS.has(kind):
		return
	var distance := origin.distance_to(target)
	var axis := origin.direction_to(target)
	var start := radius / Vector2(axis.x,axis.y / 0.58).length() if distance > 0 else radius
	var span := minf(54.0,distance - start - 34.0)
	if span < 12:
		return
	var tail := origin + axis * start
	var tip := tail + axis * lerpf(12.0,span,clampf(phase,0.0,1.0))
	var wedge := PackedVector2Array([tip-axis.rotated(0.61)*10,tip,tip-axis.rotated(-0.61)*10])
	var tint: Color = COLORS[kind]
	layer.draw_line(tail,tip,INK,6,true)
	layer.draw_polyline(wedge,INK,7,true)
	layer.draw_line(tail,tip,tint,2,true)
	layer.draw_polyline(wedge,tint,3,true)
