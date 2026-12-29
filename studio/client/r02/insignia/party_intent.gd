extends Control

const Intent := preload("res://r02/field/intent.gd")
const CENTER := Vector2(24, 24)
# One broad, forked pressure head per lane. Keep both tips off the midline.
const HEAD := [Vector2(-6, 2), Vector2(1, 2), Vector2(6, 6),
		Vector2(2, 6), Vector2(3, 9), Vector2(-1, 9)]
const HOLLOW := [Vector2(-3.5, 3.25), Vector2(0.5, 3.25), Vector2(2.4, 4.75),
		Vector2(0.25, 4.75), Vector2(1.25, 7.75), Vector2(-0.4, 7.75)]


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	focus_mode = FOCUS_NONE
	position = Vector2(8, 10)
	size = Vector2(48, 48)
	hide()


func present(raw_damage: int) -> void:
	# The host confirms the pair and names its target. Damage is not a count.
	visible = raw_damage > 0


static func draw_mark(canvas: CanvasItem, center: Vector2, kind: String, response: float) -> void:
	if kind != "pair":
		return
	canvas.draw_rect(Rect2(center - Vector2(8, 10), Vector2(16, 20)), Intent.INK)
	# The HUD owns event matching, pause and lifetime. Keep the same silhouette
	# at every positive sample, even on the last frame of the response.
	_pair(canvas, center, 1.0, response > 0.0)


static func _pair(canvas: CanvasItem, center: Vector2, scale_factor: float, landed: bool) -> void:
	var tone: Color = Intent.COLORS["pressure"]
	for side: float in [-1.0, 1.0]:
		var axes := Transform2D(Vector2.RIGHT * scale_factor, Vector2.DOWN * side * scale_factor, center)
		canvas.draw_colored_polygon(axes * PackedVector2Array(HEAD), tone)
		if not landed:
			canvas.draw_colored_polygon(axes * PackedVector2Array(HOLLOW), Intent.INK)


func _draw() -> void:
	var tone: Color = Intent.COLORS["pressure"]
	draw_circle(CENTER, 22.5, Intent.INK, true, -1.0, true)
	draw_arc(CENTER, 21, 0, TAU, 48, Color(tone, 0.58), 1.5, true)
	_pair(self, CENTER, 2.0, false)
