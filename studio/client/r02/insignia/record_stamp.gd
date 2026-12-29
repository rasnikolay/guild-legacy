extends Control

# A receipt seal, not a prediction of the finish of a particular instance.
const Art := preload("res://r02/gear/art.gd")
const Landmark := preload("res://r02/landscapes/landmark.gd")
var _swatches: Array[String] = []


func _init() -> void:
	size = Vector2(56, 56)
	mouse_filter = MOUSE_FILTER_IGNORE
	focus_mode = FOCUS_NONE
	clip_contents = true
	hide()


func present(entry: Dictionary) -> void:
	hide()
	_swatches.clear()
	accessibility_name = ""
	var links: Variant = entry.get("compare")
	var facts: Variant = entry.get("observations")
	if entry.get("id") != "supply" or not links is Array or not facts is Array:
		return
	if links.is_empty() or links.size() > 2 or links.size() > facts.size():
		return
	for fact in facts:
		if not fact is String or fact.strip_edges().is_empty():
			return
	var colors: Array[String] = []
	var indices := []
	var labels := PackedStringArray()
	for link in links:
		if not link is Dictionary or link.get("route_id") != Landmark.BUNDLE_ROUTE:
			return
		if (link.get("difficulty") != Landmark.BUNDLE_FIELDS.difficulty
				or link.get("grant_version") != Landmark.BUNDLE_FIELDS.grant_version):
			return
		var index: Variant = link.get("index")
		var color: Variant = link.get("color")
		var label: Variant = link.get("label")
		if not (index is int or index is float) or index < 0 or index != int(index) or int(index) in indices:
			return
		if not color is String or Art.TIERS.get(color, 0) < 2 or color in colors:
			return
		if not label is String or label.strip_edges().is_empty():
			return
		indices.append(int(index))
		colors.append(color)
		labels.append(label.strip_edges())
	_swatches = colors
	accessibility_name = "Подтверждено · " + " · ".join(labels)
	show()
	queue_redraw()


func _draw() -> void:
	if _swatches.is_empty():
		return
	var hub := Vector2(28, 24)
	draw_circle(hub + Vector2.DOWN * 2, 22, Color("432b2570"), true, -1, true)
	draw_circle(hub, 22, Art.INK, true, -1, true)
	draw_circle(hub, 20, Art.RUST, true, -1, true)
	draw_arc(hub, 17, 0, TAU, 40, Art.GOLD, 1.6, true)
	var check := PackedVector2Array([Vector2(18, 21), Vector2(25, 28), Vector2(38, 14)])
	draw_polyline(check, Art.INK, 7, true)
	draw_polyline(check, Art.PALE, 3.5, true)
	for i in _swatches.size():
		var x := 28 if _swatches.size() == 1 else 17 + 22 * i
		var color := _swatches[i]
		var tab := PackedVector2Array([Vector2(x-10,34), Vector2(x+10,34),
				Vector2(x+10,48), Vector2(x,54), Vector2(x-10,48)])
		draw_colored_polygon(tab, Art.INK)
		draw_line(Vector2(x-8,36), Vector2(x+8,36), Art.BRASS, 2)
		var tier: int = Art.TIERS[color]
		for cut in tier:
			var at := Vector2(x + (cut - (tier - 1) * 0.5) * 5, 43)
			draw_line(at + Vector2(-1,4), at + Vector2(1,-4), Color(color), 3, true)
