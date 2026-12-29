extends "res://actors/b/actor.gd"

# На пути передан только состав. Без данных об оружии оставляем кисть
# свободной, не подставляя демонстрационный посох из студии.
func _weapon(hand: Vector2, angle: float, m: Motion) -> void:
	if _blade == Vector2.ZERO:
		_palm(hand, angle, false)
	else:
		super._weapon(hand, angle, m)
