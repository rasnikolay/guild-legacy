extends RefCounted

## Ближний план двора. Текст, фокус и вся обработка ввода принадлежат вывеске.
const POST := preload("res://places/a/post.svg")
const INK := Color("091722")
const STONE := Color("465665")
const EDGE := Color("8c9591")
const GOLD := Color("efc987")
const TILE := Color("264456")


static func paint(b: Button, op: String) -> void:
	if not b.direction.is_zero_approx():
		# У края кадра направление к двери остаётся частью той же вывески.
		var radius := b.size.y * 0.11
		var middle := Vector2(b.size.x - radius * 2.8, b.size.y / 2)
		var tip: Vector2 = b.direction * radius
		b.draw_polyline(PackedVector2Array([middle - tip + tip.orthogonal(), middle + tip,
				middle - tip - tip.orthogonal()]), EDGE if b.disabled else GOLD, 2, true)
	var area: Rect2 = b.facade
	if not area.has_area():
		return
	var lit := not b.disabled and (b.has_focus() or b.is_hovered())
	if op in ["gear", "bag"]:
		if lit:
			b.draw_rect(area, GOLD, false, 2, true)
		return
	var width := 156 if op == "begin" else 132
	var scale := minf(area.size.x / width, minf(1, area.size.y / 108))
	if op == "chapters": scale = minf(1, area.size.y / 40)
	b.draw_set_transform(Vector2(b.size.x * 0.5, 0), 0, Vector2.ONE * scale)
	var trim := GOLD if lit else EDGE
	match op:
		"begin":
			_gate(b, trim)
		"progress":
			_school(b, trim)
		"tavern":
			_tavern(b, trim)
		"trial":
			b.draw_rect(Rect2(-60, -8, 120, 8), STONE)
			b.draw_texture_rect(POST, Rect2(-43, -106, 86, 106), false)
			b.draw_line(Vector2(-60, -8), Vector2(60, -8), trim, 2)
		"chapters":
			_arch(b, 23, 16, trim)
	b.draw_set_transform(Vector2.ZERO)


static func _arch(b: Button, r: float, h: float, trim: Color) -> void:
	var center := Vector2(0, -h)
	b.draw_circle(center, r, STONE, true, -1, true)
	b.draw_rect(Rect2(-r, -h, r * 2, h), STONE)
	b.draw_arc(center, r, PI, TAU, 30, trim, 2, true)
	b.draw_circle(center, r * 0.68, INK, true, -1, true)
	b.draw_rect(Rect2(-r * 0.68, -h, r * 1.36, h), INK)
	for i in range(1, 8):
		var dir := Vector2.LEFT.rotated(i * PI / 8)
		b.draw_line(center + dir * r * 0.69, center + dir * r, INK, 1, true)
	b.draw_colored_polygon(PackedVector2Array([Vector2(-r * 0.55, 0), Vector2(0, -h * 0.65),
			Vector2(r * 0.55, 0)]), Color("937d61"))


static func _gate(b: Button, trim: Color) -> void:
	_arch(b, 40, 42, trim)
	for x in [-75, 39]:
		b.draw_rect(Rect2(x, -86, 36, 86), STONE)
		b.draw_rect(Rect2(x + 24, -86, 12, 86), TILE)
		for y in range(-78, 0, 14):
			b.draw_rect(Rect2(x, y, 36, 2), Color("26313c"))
		for j in 3:
			b.draw_rect(Rect2(x + j * 14, -96, 8, 12), STONE)
		b.draw_rect(Rect2(x - 2, -86, 40, 4), trim)
		b.draw_rect(Rect2(x + 11, -66, 12, 27), INK)
		b.draw_rect(Rect2(x + 14, -61, 6, 20), GOLD)


static func _school(b: Button, trim: Color) -> void:
	b.draw_rect(Rect2(-48, -60, 96, 60), STONE)
	b.draw_colored_polygon(PackedVector2Array([Vector2(-64, -56), Vector2(0, -104),
			Vector2(64, -56)]), TILE)
	b.draw_polyline(PackedVector2Array([Vector2(-64, -56), Vector2(0, -104),
			Vector2(64, -56)]), trim, 3, true)
	b.draw_circle(Vector2(0, -74), 10, INK)
	b.draw_circle(Vector2(0, -74), 6, GOLD)
	b.draw_rect(Rect2(-58, -58, 116, 5), trim)
	for x in [-43, -19, 9, 33]:
		b.draw_rect(Rect2(x, -53, 10, 48), EDGE)
	b.draw_rect(Rect2(-54, -6, 108, 6), trim)


static func _tavern(b: Button, trim: Color) -> void:
	var beam := Color("754932")
	b.draw_rect(Rect2(-52, -64, 104, 64), beam)
	b.draw_rect(Rect2(24, -98, 15, 44), STONE)
	var roof := PackedVector2Array([Vector2(-63, -57), Vector2(0, -104), Vector2(63, -57)])
	b.draw_colored_polygon(roof, Color("9a4c30"))
	b.draw_polyline(roof, trim, 4, true)
	b.draw_line(Vector2(-58, -56), Vector2(58, -56), INK, 5)
	for x in [-35, 35]:
		b.draw_rect(Rect2(x - 11, -41, 22, 27), INK)
		b.draw_rect(Rect2(x - 8, -38, 16, 21), GOLD)
		b.draw_line(Vector2(x, -38), Vector2(x, -17), beam, 3)
		b.draw_line(Vector2(x - 8, -29), Vector2(x + 8, -29), beam, 3)
	_arch(b, 18, 26, trim)
	b.draw_circle(Vector2(0, -76), 8, GOLD)
