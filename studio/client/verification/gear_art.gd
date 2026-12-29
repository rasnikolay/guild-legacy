extends SceneTree

# godot --headless --audio-driver Dummy --path studio/client --script res://verification/gear_art.gd
const Art := preload("res://r02/gear/art.gd")
const Atlas := preload("res://r02/gear/treasures.gd")
const GROUPS := ["abcdefg", "hi", "jk", "lm"]
var errors := preload("res://verification/desktop_entry.gd").Errors.new()
var drawn := false
var marks_drawn := false


# В headless сверяем границы фактически переданных на отрисовку меток.
class MarkTrace extends Art:
	var badges := {}
	var labels := {}
	var diamonds: Array[Rect2] = []

	func _init(canvas: Control) -> void:
		super(canvas)

	func _tile_badge(key: String, box: Rect2, count := 0) -> void:
		badges[key] = box
		super._tile_badge(key, box, count)

	func _tile_diamond(point: Vector2, color: Color) -> void:
		diamonds.append(Rect2(point - Vector2(2, 3), Vector2(4, 6)))
		super._tile_diamond(point, color)

	func caption(x: float, y: float, text: String, px: int = 18, tint: Color = PAPER,
			align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
		var ascent := _face.get_ascent(px)
		labels[text] = Rect2(x, y - ascent, width(text, px), ascent)
		super.caption(x, y, text, px, tint, align)


func _initialize() -> void:
	OS.add_logger(errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(errors)


func _check(condition: bool, clue: String) -> void:
	if not condition and not errors.failed:
		push_error(clue)


func _margins(image: Image) -> void:
	for slot in 16:
		_check(Atlas.cell(slot, {}) == slot, "Пустая ячейка должна сохранять знак места")
	for index in 80:
		if index == 30 or index == 31: continue
		var icon := image.get_region(Rect2i(Atlas.region(index)))
		var shadow := image.get_region(Rect2i(Atlas.mask_region(index)))
		for tile: Image in [icon, shadow]:
			var bounds := tile.get_used_rect()
			_check(bounds.has_area() and Rect2i(Vector2i.ZERO, tile.get_size()).grow(-4).encloses(bounds),
					"У картинки и тени должно оставаться прозрачное поле · %d" % index)
		var center := Vector2(icon.get_used_rect().get_center()) * 0.5
		_check(center.distance_to(shadow.get_used_rect().get_center()) < 2,
				"Тень должна совпадать с профилем · %d" % index)


# Сравниваем только силуэты после уменьшения. Варианты одной краски
# и разные номера не должны замаскировать повторение рисунка.
func _profiles(small: Image) -> void:
	var seen := []
	var area := {}
	for slot in GROUPS.size():
		for shape in GROUPS[slot]:
			var item := {"name":"Образец", "id":"1", "shape":shape, "wide":true}
			var index := Atlas.cell(slot, item)
			item.id = "2"
			item.wide = false
			_check(index >= 16 and Atlas.cell(slot, item) == index,
					"Профиль должен определяться формой, независимо от номера и ширины")
			var region := Atlas.region(index)
			var tile := small.get_region(Rect2i(region.position / 8, region.size / 8))
			var silhouette := PackedByteArray()
			for y in tile.get_height():
				for x in tile.get_width():
					silhouette.append(int(tile.get_pixel(x, y).a >= 0.5))
			_check(silhouette.has(1) and silhouette not in seen,
					"Даже на малой плитке должна быть видна своя форма · " + shape)
			seen.append(silhouette)
			area[shape] = silhouette.count(1)
	_check(area.c > area.b * 1.2, "При одинаковой гарде палаш должен быть заметно шире узкого меча")
	_check(Atlas.cell(0, {"shape":"h"}) == 0 and Atlas.cell(0, {"wide":true}) != 0,
			"Чужая форма должна уступать место обычному профилю, в том числе широкому")


func _finishes(image: Image) -> void:
	var ring := {"part":{"family":1}}
	# Сравниваем освещённую грань камня, исключая погрешность на сглаженных краях.
	var facet := Vector2i(63, 58)
	var left := image.get_pixelv(Rect2i(Atlas.region(Atlas.cell(12, ring))).position + facet)
	var right := image.get_pixelv(Rect2i(Atlas.region(Atlas.cell(13, ring))).position + facet)
	_check(left.is_equal_approx(right), "Перенос кольца на другую руку не должен менять отделку")
	ring.part.family = 2
	var other := image.get_pixelv(Rect2i(Atlas.region(Atlas.cell(12, ring))).position + facet)
	_check(left.r > left.b and other.b > other.r, "У колец двух семейств должна различаться отделка")


func _draw_examples(canvas: Control) -> void:
	var art := Art.new(canvas)
	for slot in 16:
		var at := Vector2(70 + 128 * (slot % 8), 60 + 300 * (slot / 8))
		var sample := {"slot":slot, "color":"#96caff", "rank":"+2", "pinned":true,
				"protected_by":["Сбор"], "owner_id":"1", "effective_trait":"group"}
		if slot < 4: sample.shape = GROUPS[slot][0]
		else: sample.part = {"family":1, "index":1}
		var before := sample.duplicate(true)
		art.showpiece(at, slot, sample, 48)
		art.showpiece(at + Vector2(-40, 82), slot, {"slot":slot}, 12)
		art.tile(at + Vector2(12, 82), slot, sample, 26)
		art.tile(at + Vector2(-31, 151), slot, {}, 18)
		art.tile(at + Vector2(28, 151), slot, sample, 22)
		art.icon(at + Vector2(0, 213), slot, sample, 21)
		_check(sample == before and canvas.texture_filter == CanvasItem.TEXTURE_FILTER_PARENT_NODE,
				"Отрисовка не должна менять данные или фильтр соседних знаков")
	drawn = true


func _corners(canvas: Control, radius: float, item: Dictionary) -> void:
	var art := MarkTrace.new(canvas)
	var center := Vector2.ONE * (radius + 2)
	var area := Rect2(Vector2(2, 2), Vector2.ONE * radius * 2)
	art.tile(center, 0, item, radius)
	_check(art.badges.has("guard") and art.badges.has("pin") and art.labels.has("6")
			and art.labels.has("+3") and art.diamonds.size() == 3,
			"Защита шести наборов, закрепление, ранг и редкость должны быть видны вместе")
	if errors.failed: return
	var lock: Rect2 = art.badges.guard
	var digit: Rect2 = art.labels["6"]
	_check(digit.position.x >= lock.position.x + lock.size.y and digit.end.x <= lock.end.x
			and lock.has_point(digit.get_center()), "У числа наборов должно быть своё место за замком")
	var occupied := [lock, art.badges.pin, art.labels["+3"].grow_side(SIDE_LEFT, 3)]
	occupied.append_array(art.diamonds)
	for i in occupied.size():
		_check(area.encloses(occupied[i]), "Метка должна оставаться внутри плитки · %s" % radius)
		for j in i:
			_check(not occupied[i].intersects(occupied[j]),
					"Метки не должны перекрывать друг друга · %s · %s" % [radius, occupied])
	if item.has("part"):
		_check(lock.end.y <= center.y - clampf(radius * 0.3, 5, 10) - 1,
				"Защита не должна закрывать сектор комплекта")
	if radius >= 26:
		_check(art.badges.pin.end.y <= center.y - minf(10, radius * 0.31),
				"Булавка не должна закрывать особенность")


func _draw_marks(canvas: Control) -> void:
	var item := {"id":"1", "rank":"+3", "color":"#96caff", "pinned":true,
			"protected_by":["А","Б","В","Г","Д","Е"], "effective_trait":"group"}
	for radius in [20, 23, 26, 29, 34, 40]:
		_corners(canvas, radius, item)
		_corners(canvas, radius, item.merged({"part":{"family":1,"index":1}}))
	var plain := MarkTrace.new(canvas)
	plain.tile(Vector2(22, 22), 0, item, 20, false)
	plain.tile(Vector2(22, 22), 0, {}, 20)
	_check(plain.badges.is_empty() and plain.labels.is_empty() and plain.diamonds.is_empty(),
			"Пустое место и крупный рисунок без меток должны оставаться чистыми")
	var guarded := MarkTrace.new(canvas)
	guarded.tile(Vector2(22, 22), 0, {"can_salvage":false, "rank":"+0"}, 20)
	_check(guarded.badges.keys() == ["guard"] and guarded.labels.is_empty(),
			"Запрет разбора без наборов должен показывать только замок")
	for id in ["1", "12"]:
		var art := MarkTrace.new(canvas)
		art.tile(Vector2(22, 22), 0, {"id":id, "rank":"+3", "color":"#96caff", "pinned":true}, 20)
		var pin: Rect2 = art.badges.pin
		var span := art.width("№" + id, 12)
		var number := Rect2(5, 0, span, 16 + art._face.get_descent(12)).grow(3)
		_check(span > 27 or not number.intersects(pin), "Короткий номер должен помещаться рядом с булавкой")
		_check(not pin.intersects(art.labels["+3"].grow_side(SIDE_LEFT, 3)),
				"Булавка не должна закрывать ранг")
		for diamond in art.diamonds:
			_check(not pin.intersects(diamond), "Булавка не должна закрывать редкость")
	var back := Art._badge_back.bg_color
	for base: Color in [Color.WHITE, Color.BLACK]:
		var contrast := (Art.PALE.srgb_to_linear().get_luminance() + 0.05) / (
				base.blend(back).srgb_to_linear().get_luminance() + 0.05)
		_check(back.a < 1 and contrast >= 4.5, "Число должно читаться на светлой и тёмной грани")
	marks_drawn = true


func _run() -> void:
	var image := Atlas.ATLAS.get_image()
	_check(image != null and image.get_mipmap_count() >= 4, "Атлас должен содержать уменьшенные копии")
	if not errors.failed:
		_margins(image)
		_finishes(image)
		var level := image.get_data().slice(image.get_mipmap_offset(3), image.get_mipmap_offset(4))
		_profiles(Image.create_from_data(image.get_width() / 8, image.get_height() / 8,
				false, image.get_format(), level))
	var canvas := Control.new()
	canvas.size = Vector2(1080, 550)
	canvas.draw.connect(_draw_examples.bind(canvas))
	root.add_child(canvas)
	var compact := Control.new()
	compact.size = Vector2(44, 44)
	compact.theme = preload("res://studio/design/ui.gd").theme_for()
	compact.draw.connect(_draw_marks.bind(compact))
	root.add_child(compact)
	await process_frame
	await process_frame
	_check(drawn, "Должна пройти отрисовка ячеек и сравнения")
	_check(marks_drawn, "Должна пройти отрисовка угловых меток")
	if errors.failed:
		printerr("GL_GEAR_ART_FAILED")
		quit(1)
		return
	print("GL_GEAR_ART_OK")
	quit()
