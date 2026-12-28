extends Control

# Заголовок слева уже содержит номер героя и его личный рубеж.
# Здесь цифры показывают только остаток целей после начального залпа.
const STEP := 78
const BRASS := Color("dcb36e")
const PAPER := Color("fff3d4")
const COLD := Color("b3c9ce")
const PAIR := Color("8af0dc")
const EMBER := Color("ffb365")
var _lamps: Array[Label] = []
var _counts: Array[int] = []


func _init() -> void:
	size = Vector2(232, 48)
	mouse_filter = MOUSE_FILTER_IGNORE
	clip_contents = true
	for i in 3:
		var number := Label.new()
		number.position = Vector2(i * STEP + 37, 0)
		number.size = Vector2(36, 48)
		number.clip_text = true
		number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		number.mouse_filter = MOUSE_FILTER_IGNORE
		number.add_theme_font_size_override("font_size", 22)
		add_child(number)
		_lamps.append(number)
	hide()


func present(hero_id: String, counts: Array) -> void:
	_counts.clear()
	visible = not hero_id.strip_edges().is_empty()
	if visible and counts.size() == 3:
		for n in counts:
			if not (n is int or n is float) or not is_finite(n) or n < 0 or n != int(n):
				_counts.clear()
				break
			_counts.append(int(n))
	accessibility_name = "Герой №%s · после залпа" % hero_id if visible else ""
	for i in 3:
		var number := _lamps[i]
		var count := _counts[i] if not _counts.is_empty() else -1
		number.text = str(count) if count >= 0 else ("?" if visible else "")
		number.add_theme_color_override("font_color", PAPER if count >= 0 else COLD)
		var description := "нет прогноза"
		if count >= 0:
			description = "целей %d · %s" % [count, "возможна пара" if count >= 2 else "нет пары"]
		number.accessibility_name = "Зал %d · %s" % [i + 1, description] if visible else ""
	queue_redraw()


func _draw() -> void:
	for i in 3:
		draw_set_transform(Vector2(i * STEP, 0))
		var count := _counts[i] if not _counts.is_empty() else -1
		var rim := BRASS if count >= 0 else COLD
		# Латунный свод и отдельная полка под каждой чашей.
		var arch := PackedVector2Array([Vector2(3,39), Vector2(3,17), Vector2(9,9),
				Vector2(21,3), Vector2(33,9), Vector2(39,17), Vector2(39,39)])
		draw_colored_polygon(arch, Color("091b25"))
		draw_polyline(arch, Color(rim, 0.8), 1.6, true)
		draw_line(Vector2(3,41), Vector2(71,41), Color(rim, 0.6), 1.5, true)
		draw_line(Vector2(12,36), Vector2(30,36), rim, 3.0, true)
		if count < 0:
			continue
		if count == 0:
			draw_line(Vector2(13,25), Vector2(29,25), COLD, 3.0, true)
		elif count == 1:
			_flame(Vector2(21,33), 1.0, EMBER)
		else:
			_flame(Vector2(14,33), 0.78, PAIR)
			_flame(Vector2(28,33), 0.78, PAIR)
	draw_set_transform(Vector2.ZERO)


func _flame(at: Vector2, scale_factor: float, tint: Color) -> void:
	draw_circle(at + Vector2.UP * 8, 12 * scale_factor, Color(tint, 0.14))
	var flame := PackedVector2Array()
	for point: Vector2 in [Vector2(-3,0), Vector2(-7,-6), Vector2(-5,-14),
			Vector2(-3,-10), Vector2(2,-22), Vector2(7,-8), Vector2(5,-2), Vector2(2,0)]:
		flame.append(at + point * scale_factor)
	draw_colored_polygon(flame, tint)
	draw_line(at + Vector2.UP * 2, at + Vector2(1,-10) * scale_factor, PAPER, 3.0, true)
