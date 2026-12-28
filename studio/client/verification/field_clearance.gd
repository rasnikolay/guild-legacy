extends SceneTree

const Field := preload("res://r02/field/field.gd")
const Fighter := preload("res://r02/field/fighter.gd")


# Локальные координаты. Включаем прозрачные углы текстур и половину
# золотой обводки поверх рамки. Это нижняя граница зазора, без рендера.
func _pose(at: Vector2, rear: bool) -> Fighter:
	var actor := Fighter.new()
	actor.opponent(at, Field.HERO_MARK, false, false, rear, rear)
	var region := 2 if rear else 9
	actor.set_region(region, false)
	actor.illuminate(1.0, region)
	actor.status(18, 18, 0, 0, true, 0)
	return actor


func _rear(index: int, threat: String) -> float:
	var actor := _pose(Field.FORMATIONS[5][index], true)
	var phase := 0.5 if threat == "pressure" else 0.625
	actor.signal_intent(threat, phase, 0, false, true, 0, false, 0.0, true)
	actor.advance(actor.home + Vector2.LEFT * 36, phase, true, "counter")
	var model = actor._model
	var m = model._motion()
	var bottom := -INF
	if model.rank_lift == 1.0 and m.gather == 1.0 and m.reach == 0.0:
		# beast/actor.gd::_wings и mantle.gd::paint при полном подъёме.
		var tail: Vector2 = -model._forward.rotated(m.turn)
		for side: float in [-1, 1]:
			var hinge: Vector2 = m.back + model._across * side * 9.0
			for x: float in [-1.95, 37.05]:
				for y: float in [-11, 11]:
					var corner := hinge + Vector2(x, y).rotated(tail.angle() + side * 0.91)
					bottom = maxf(bottom, corner.y)
			for x: float in [0, 45]:
				var edge: Vector2 = m.back + Vector2(x, side * 24).rotated(tail.angle())
				bottom = maxf(bottom, edge.y)
	var gap: float = actor._bar_rect().grow(3.5).position.y - bottom * model.scale.y
	actor.free()
	return gap if is_finite(gap) else -INF


func _upper() -> float:
	var actor := _pose(Field.PAIR[0], false)
	var gap := INF
	for tick in range(24, 41):
		var phase := (tick - 24) / 16.0
		actor.signal_intent("pressure", phase, 0, false, true, 0, false, -1.0)
		actor.advance(actor.home + Vector2.LEFT * 36, phase, true, "counter")
		var model = actor._model
		var m = model._motion()
		var angle: float = (-model._forward).angle() + m.turn + m.vane_angle
		var opening: float = m.gather - 0.5 * m.reach
		# Увод шарнира в mantle.gd меняет только X.
		for x: float in [0, 41 + 4 * opening]:
			for side: float in [-1, 1]:
				var corner := Vector2(x, side * (19 + 4 * opening)).rotated(angle)
				var top: float = (m.back.y + 0.83 * corner.y) * model.scale.y
				gap = minf(gap, top - actor._bar_rect().grow(3.5).end.y)
	actor.free()
	return gap


func _initialize() -> void:
	if DisplayServer.get_name() != "headless":
		quit(1)
		return
	var upper := _upper()
	var rear := minf(_rear(3, "pressure"), minf(_rear(4, "pressure"), _rear(4, "flank")))
	if upper < 36.6 or rear < 3.2:
		push_error("Край замаха должен оставаться за рамкой здоровья")
		quit(1)
		return
	print("GL_FIELD_CLEARANCE_OK rear=%.3f upper=%.3f" % [rear, upper])
	quit(0)
