extends "res://actors/b/actor.gd"

# Точки последнего видимого клинка для отражения в мостовой.
var handle := Vector2.ZERO
var tip := Vector2.ZERO


# На пути передан только состав. Без данных об оружии оставляем кисть
# свободной, не подставляя демонстрационный посох из студии.
func _weapon(hand: Vector2, angle: float, m: Motion) -> void:
	handle = hand
	tip = hand
	if _blade == Vector2.ZERO:
		_palm(hand, angle, false)
	else:
		tip += Vector2.from_angle(angle)*_reach(m)
		super._weapon(hand, angle, m)
