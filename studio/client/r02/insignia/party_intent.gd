extends Control

const Intent := preload("res://r02/field/intent.gd")
const CENTER := Vector2(24, 24)


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	focus_mode = FOCUS_NONE
	position = Vector2(8, 10)
	size = Vector2(48, 48)
	hide()


func present(raw_damage: int) -> void:
	# The host confirms the pair and names its target. Damage is not a count.
	visible = raw_damage > 0


func _draw() -> void:
	var tone: Color = Intent.COLORS["pressure"]
	draw_circle(CENTER, 22.5, Intent.INK, true, -1.0, true)
	draw_arc(CENTER, 21, 0, TAU, 48, Color(tone, 0.58), 1.5, true)
	# Two open paths converge without touching. No countdown or impact.
	for side: float in [-1.0, 1.0]:
		draw_set_transform(CENTER + Vector2(2, 10 * side), side * PI / 6.0)
		Intent.draw_threat(self, "pressure", tone)
	draw_set_transform(Vector2.ZERO)
