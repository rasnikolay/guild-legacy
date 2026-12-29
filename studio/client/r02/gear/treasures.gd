extends RefCounted

# Первые две строки — по месту. За ними идут профили из снимка,
# затем варианты отделки. Уменьшенные маски теней занимают последнюю строку.
const ATLAS := preload("treasures.svg")
const Chasing := preload("chasing.gd")
const CELL := 160
const COLUMNS := 8
const SHAPES := [
	["a", "b", "c", "d", "e", "f", "g"],
	["h", "i"],
	["j", "k"],
	["l", "m"],
]
const PROFILES := "abcdefghijklm"
const BROAD := 29
const RUBY := 32
const SAPPHIRE := 48
const AMETHYST := 64
const FAMILY_OFFSET := {1:RUBY, 2:SAPPHIRE, 5:AMETHYST, 6:AMETHYST}
const BLADE_MASK := {RUBY:30, SAPPHIRE:BROAD, AMETHYST:31}
const EMPTY := Color(0.52, 0.69, 0.77, 0.6)
const SHADOW := Color(0.01, 0.02, 0.04, 0.52)

# Фильтр принадлежит только рисунку. Шрифт и соседние знаки на Control
# сохраняют фильтр экрана.
static var _texture := _filtered()


static func _filtered() -> CanvasTexture:
	var texture := CanvasTexture.new()
	texture.diffuse_texture = ATLAS
	texture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return texture


static func cell(slot: int, item: Dictionary) -> int:
	if slot < 0 or slot >= 16:
		return -1
	var shape: Variant = item.get("shape")
	if slot < SHAPES.size() and shape is String and shape in SHAPES[slot]:
		return 16 + PROFILES.find(shape)
	var part: Variant = item.get("part")
	if part is Dictionary and part.has("family") and FAMILY_OFFSET.has(int(part.family)):
		return slot + int(FAMILY_OFFSET[int(part.family)])
	if slot == 0 and item.get("wide", false):
		return BROAD
	return slot


static func region(index: int) -> Rect2:
	return Rect2(index % COLUMNS * CELL, index / COLUMNS * CELL, CELL, CELL)


static func mask_region(index: int) -> Rect2:
	var mask: int = BLADE_MASK.get(index, index % 16 if index >= RUBY else index)
	var side := CELL / 2
	return Rect2(mask % 16 * side, 10 * CELL + mask / 16 * side, side, side)


static func draw(canvas: Control, at: Vector2, slot: int, item: Dictionary,
		radius: float, marked_top: bool, marked_bottom: bool, trait_badge: bool, detail: Chasing = null) -> void:
	var index := cell(slot, item)
	if index < 0: return
	var vacant := item.is_empty()
	var scale := 0.78 if vacant else 1.0
	var angle := 0.0
	var center := at
	if item.has("part"):
		# Слева от вещи остаётся место под сектор комплекта.
		scale *= 0.9
		center.x += radius * 0.08
	if slot == 0:
		# Остриё выходит из-под булавки, гарда не задевает свойство.
		if trait_badge or item.get("pinned", false):
			angle = -0.58
			scale *= 0.87
			if trait_badge: center.x -= radius * 0.075
		elif marked_bottom:
			angle = -0.2
	elif marked_top or marked_bottom:
		scale *= 0.82 if radius < 26 else 0.9
		if marked_top != marked_bottom:
			center.y += radius * (0.08 if marked_top else -0.08)
	# Эскиз помещён в квадрат 76, остальное — прозрачные поля под фильтрацию.
	var half := radius * scale * 48.0 / 38.0
	if not vacant:
		if detail == null: detail = Chasing.new(canvas, radius, 0.0, false, item)
		if slot < 2:
			# Вместе с прежним силуэтом пропускаем и его маску тени.
			detail.atlas(center,angle,half/48.0,slot,index)
			canvas.draw_set_transform(Vector2.ZERO)
			return
	var area := Rect2(-Vector2.ONE * half, Vector2.ONE * 2.0 * half)
	canvas.draw_set_transform(center, angle)
	if not vacant:
		var shadow := Rect2(area.position + Vector2.DOWN.rotated(-angle) * minf(3.0, radius * 0.09), area.size)
		canvas.draw_texture_rect_region(_texture, shadow, mask_region(index), SHADOW)
		# Тёмная кромка отделяет профиль от подсветки ячейки даже при уменьшении.
		canvas.draw_texture_rect_region(_texture, area.grow(minf(1.7,radius*0.06)), mask_region(index), Color("040b17c9"))
	canvas.draw_texture_rect_region(_texture, area, region(index), EMPTY if vacant else Color.WHITE)
	if not vacant:
		detail.atlas(center,angle,half/48.0,slot,index)
	canvas.draw_set_transform(Vector2.ZERO)
