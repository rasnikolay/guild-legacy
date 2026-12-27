extends "res://actors/c/actor.gd"

const Mantle := preload("res://r02/field/mantle.gd")
var habitat := 0


# The base layer already has the chest's exact projected position and roll.
func _detail(texture: Texture2D, at: Vector2, size: Vector2, angle: float = 0.0) -> void:
	if texture == BASE and habitat >= 3:
		var m := _motion()
		Mantle.paint(self, habitat, at, (_forward * PLANE).rotated(angle),
				m.gather - 0.5 * m.drive, m.drop, true)
	super._detail(texture, at, size, angle)
