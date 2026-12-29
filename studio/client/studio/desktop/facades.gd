extends RefCounted

## Ближний план двора. Текст, фокус и вся обработка ввода принадлежат вывеске.
const POST := preload("res://places/a/post.svg")
const UI := preload("res://studio/design/ui.gd")
const INK := Color("091722")
const STONE := Color("465665")
const EDGE := Color("8c9591")
const GOLD := UI.GOLD
const TILE := Color("264456")


static func paint(b: Button, op: String) -> void:
	var area: Rect2 = b.facade
	var lit := not b.disabled and (b.has_focus() or b.is_hovered())
	if b.board:
		if lit and area.has_area():
			b.draw_rect(area, Color(GOLD, 0.12))
		_pointer(b, area, lit)
		return
	if not area.has_area():
		return
	var width := 156 if op == "begin" else 132
	var scale := minf(area.size.x / width, minf(1, area.size.y / 108))
	b.draw_set_transform(Vector2(b.size.x * 0.5, 0), 0, Vector2.ONE * scale)
	var trim := GOLD if lit else EDGE
	match op:
		"begin":
			_gate(b, trim)
		"progress":
			_school(b, trim)
		"trial":
			b.draw_rect(Rect2(-60, -8, 120, 8), STONE)
			b.draw_texture_rect(POST, Rect2(-43, -106, 86, 106), false)
			b.draw_line(Vector2(-60, -8), Vector2(60, -8), trim, 2)
	b.draw_set_transform(Vector2.ZERO)


static func _pointer(b: Button, area: Rect2, lit: bool) -> void:
	# Видимая дверь может оказаться и над вывеской. У края панорамы
	# заменяем подвеску стрелкой на кромке, оставляя всю надпись открытой.
	var plate: Rect2 = b.board.plate
	var unit := b.size.y / UI.ACTION
	var tone := UI.MUTED if b.disabled else UI.FOCUS if lit else GOLD
	var direction: Vector2 = b.direction
	if not direction.is_zero_approx():
		var point := plate.get_center()
		if b.board.icon.end.y <= plate.get_center().y:
			# В двухстрочной версии верхняя кромка занята знаком.
			point = plate.position + Vector2(plate.size.x - 10 * unit, 9 * unit)
		else:
			point.x += direction.x * plate.size.x * 0.32
			point.y = plate.end.y - 3 * unit if direction.y > 0 else plate.position.y + 3 * unit
		var tip := direction * 3 * unit
		b.draw_circle(point, 5 * unit, UI.DARK, true, -1, true)
		b.draw_polyline(PackedVector2Array([point - tip + tip.orthogonal(), point + tip,
				point - tip - tip.orthogonal()]), tone, 2 * unit, true)
	elif area.has_area():
		var down := area.get_center().y > plate.get_center().y
		var start := Vector2(plate.get_center().x, plate.end.y if down else plate.position.y)
		var end := start + Vector2.DOWN * (13 if down else -13) * unit
		if not area.has_point(end):
			return
		b.draw_line(start, end, UI.DARK, 3 * unit, true)
		b.draw_line(start, end, tone, unit, true)
		b.draw_set_transform(end, PI / 4, Vector2.ONE * unit)
		b.draw_rect(Rect2(-4, -4, 8, 8), UI.ON_GOLD)
		b.draw_rect(Rect2(-3, -3, 6, 6), tone)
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
