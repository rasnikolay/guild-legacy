extends RefCounted

# Stage coordinates, below the existing intent and fighter layers. The field
# owns contact history, focus, cancellation and time, including paused frames.
const INK := Color("171728")
const FOAM := Color("b5f6e5")
const BRASS := Color("ffcb83")


static func paint(layer: Node2D, route: int, rows: Array[Dictionary]) -> void:
	if route not in [8, 9]:
		return
	for row in rows:
		if (not row.has_all(["actor_id", "action_id", "victim_id", "radius", "light", "phase", "strength"])
				or not row.get("origin") is Vector2 or not row.get("target") is Vector2
				or not row.get("landed") is bool or row.get("threat") not in ["pressure", "flank"]):
			continue
		var flank: bool = row.threat == "flank"
		if flank and route != 8:
			continue
		var origin: Vector2 = row.origin
		var target: Vector2 = row.target
		if not origin.is_finite() or not target.is_finite() or origin.x - target.x < 94.0:
			continue
		var strength: float = row.strength
		var phase: float = row.phase
		if not (strength > 0.0 and strength <= 1.0 and phase >= 0.0 and phase <= 1.0):
			continue
		var path := _path(origin, target, flank, row.radius)
		var light := clampf(row.light, 0.0, 2.0)
		var tint := FOAM if route == 8 else BRASS
		tint = tint.lerp(Color("ffdfa3"), 0.28 * (1.0 - absf(light - 1.0)))
		tint = tint.lerp(Color("c8dfff"), 0.42 * maxf(0.0, light - 1.0))
		if row.landed and phase == 1.0:
			_settled(layer, path, tint, strength, route == 8)
		elif not row.landed:
			_hint(layer, path, tint, phase)


static func _path(origin: Vector2, target: Vector2, flank: bool, radius: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	var axis := origin.direction_to(target)
	var start := origin + axis * (radius + 4.0) + Vector2.DOWN * 8.0
	# Separate the ends by the incoming side even when one stroke is
	# filtered out. Both continue to point to the same foot position.
	var side := -1.0 if origin.y < 390.0 else 1.0
	var end := target + Vector2(34.0, side * 11.0)
	if not flank:
		return PackedVector2Array([start, end])

	# Pass outside the forward files, or between them for the middle seat.
	# The final tangent comes back toward the actual target's feet.
	var lane := 388.0
	if target.y < 360.0:
		lane = maxf(154.0, target.y - 86.0)
	elif target.y > 440.0:
		lane = minf(596.0, target.y + 86.0)
	var span := origin.x - target.x
	var near := Vector2(origin.x - span * 0.19, lane)
	var far := Vector2(target.x + maxf(64.0, span * 0.27), lane)
	start = origin.move_toward(near, minf(radius, origin.distance_to(near) * 0.7))
	# Land outside the straight notch even when the rear seat is the
	# only occupied one. Keep the lower splash above the health strip.
	end = target + Vector2(54.0, clampf((lane - target.y) * 0.3, -23.0, 15.0))
	for i in 17:
		points.append(start.bezier_interpolate(near, far, end, i / 16.0))
	return points


# No impact or second arrowhead during preparation. Leave the last stretch
# empty even on the last paused tick before contact.
static func _hint(layer: Node2D, path: PackedVector2Array, tint: Color, phase: float) -> void:
	var remaining := (0.25 + phase * 0.53) * _length(path)
	for i in range(1, path.size()):
		var a := path[i - 1]
		var b := path[i]
		var span := minf(remaining, a.distance_to(b))
		var direction := a.direction_to(b)
		var offset := 0.0
		while offset < span:
			var start := a + direction * offset
			var end := a + direction * minf(offset + 7.0, span)
			layer.draw_line(start, end, Color(INK, 0.64), 4.0, true)
			layer.draw_line(start, end, Color(tint, 0.78), 1.8, true)
			offset += 14.0
		remaining -= span
		if remaining <= 0.0:
			break


static func _length(path: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(1, path.size()):
		total += path[i - 1].distance_to(path[i])
	return total


static func _settled(layer: Node2D, path: PackedVector2Array, tint: Color, strength: float, water: bool) -> void:
	var shade := Color(INK, 0.75 * strength)
	var edge := Color(tint, 0.86 * strength)
	layer.draw_polyline(path, shade, 6.0, true)
	layer.draw_polyline(path, Color(tint, 0.64 * strength), 2.4, true)
	var tip := path[-1]
	var axis := path[-2].direction_to(tip)
	var across := axis.orthogonal()
	# A lip of displaced grit or foam stays on the floor, including on a block.
	var rim := PackedVector2Array([tip - axis * 3 - across * 7, tip - across * 5,
			tip + across * 5, tip - axis * 3 + across * 7])
	layer.draw_polyline(rim, shade, 5.0, true)
	layer.draw_polyline(rim, edge, 2.4, true)
	if water:
		for i in range(1, path.size(), 2):
			var along := path[i - 1].direction_to(path[i])
			var drop := path[i] + along.orthogonal() * (6 if i % 4 == 1 else -6)
			layer.draw_circle(drop, 2.0, edge, true, -1, true)
			layer.draw_circle(drop - along * 5, 1.2, edge, true, -1, true)
	else:
		for i in 3:
			var chip := tip.lerp(path[0], 0.2 + i * 0.27) + across * (6 if i != 1 else -6)
			layer.draw_line(chip, chip - axis * 5 + across * 2, edge, 2.0, true)
