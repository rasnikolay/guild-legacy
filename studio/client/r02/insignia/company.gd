extends Control

# Shared heraldry. Identity follows hero_id in a party; formation slot
# controls stance, never the owner's colours.
const TONES: Array[Color] = [Color("#ffc276"), Color("#70e0cd"), Color("#bec3ff")]
const INK := Color("#121625")
var _members: Array[int] = []


static func crest(hero_id: String) -> int:
	# The wire carries u64 as text. Avoid float conversion and overflow.
	var value := 0
	for i in hero_id.length():
		value = (value * 10 + hero_id.unicode_at(i) - 48) % 3
	return posmod(value - 1, 3)


static func palette(hero_ids: Array) -> Dictionary[String, int]:
	# Resolve collisions in stable order, independent of formation and deaths.
	var ids: Array[String] = []
	for id in hero_ids:
		ids.append(str(id))
	ids.sort()
	var result: Dictionary[String, int] = {}
	for id in ids:
		var style := crest(id)
		for _attempt in 3:
			if not result.values().has(style):
				break
			style = (style + 1) % 3
		result[id] = style
	return result


static func stamp(canvas: CanvasItem, at: Vector2, style: int, radius: float) -> void:
	var tone := TONES[style]
	canvas.draw_circle(at, radius, INK)
	canvas.draw_arc(at, radius - 1.0, 0.0, TAU, 24, tone, 1.5, true)
	var pen := maxf(1.7, radius * 0.18)
	match style:
		0:
			canvas.draw_colored_polygon(PackedVector2Array([at + Vector2.UP * radius * 0.68,
					at + Vector2.RIGHT * radius * 0.41, at + Vector2.DOWN * radius * 0.68,
					at + Vector2.LEFT * radius * 0.41]), tone)
		1:
			for side: float in [-1.0, 1.0]:
				var pin := at + Vector2.RIGHT * side * radius * 0.23
				canvas.draw_line(pin - Vector2.DOWN * radius * 0.44,
						pin + Vector2.DOWN * radius * 0.44, tone, pen, true)
		2:
			canvas.draw_polyline(PackedVector2Array([at + Vector2(-0.49, 0.35) * radius,
					at + Vector2(0, -0.43) * radius, at + Vector2(0.49, 0.35) * radius]),
					tone, pen, true)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func present(hero_ids: Array, roster: Array = []) -> void:
	_members.clear()
	var colors := palette(hero_ids if roster.is_empty() else roster)
	for id in hero_ids:
		if _members.size() == 3:
			break
		_members.append(colors.get(str(id), crest(str(id))))
	custom_minimum_size = Vector2(32 * _members.size(), 32)
	queue_redraw()


func _draw() -> void:
	if _members.size() > 1:
		draw_line(Vector2(16, 16), Vector2(32 * _members.size() - 16, 16), INK, 6.0)
		draw_line(Vector2(16, 16), Vector2(32 * _members.size() - 16, 16), Color("#e5c692"), 2.0)
	for i in _members.size():
		stamp(self, Vector2(16 + 32 * i, 16), _members[i], 13.0)
