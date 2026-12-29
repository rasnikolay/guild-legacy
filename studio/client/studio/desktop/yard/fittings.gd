extends RefCounted

## Центр опоры на мостовой задаёт двор. В атласе 10 единиц рисунка
## на единицу двора, при импорте рисунок занимает 1000 × 560 пикселей.
const ART := preload("fittings.svg")
const MODEL := 0.1
const PIXELS := 0.8
const STAND := Rect2(0, 0, 420, 400)
const SWORD := Rect2(430, 0, 150, 390)
const LEDGE := Rect2(470, 485, 380, 100)
const BENCH := Rect2(0, 400, 460, 280)
const FRAME := Rect2(590, 0, 390, 470)
const LONG_TUBE := Rect2(990, 0, 110, 320)
const SHORT_TUBE := Rect2(1110, 0, 110, 255)
const GLINT := Rect2(990, 350, 100, 100)
const GUARD := Vector2(8.35, -24.4)
const CROSSING := 0.63
const HINGES: Array[Vector2] = [Vector2(-5.4, -32.8), Vector2(5.4, -32.8)]
const SWING := 0.045


static func _part(canvas: Node2D, cell: Rect2, pivot: Vector2, tint: Color) -> void:
	var source := Rect2(cell.position * PIXELS, cell.size * PIXELS)
	var target := Rect2((cell.position - pivot) * MODEL, cell.size * MODEL)
	canvas.draw_texture_rect_region(ART, target, source, tint)


static func rack(canvas: Node2D, at: Vector2, shade: Color) -> void:
	canvas.draw_set_transform(at)
	_part(canvas, STAND, Vector2(210, 350), shade)
	for side: int in [-1, 1]:
		canvas.draw_set_transform(at + Vector2(GUARD.x * side, GUARD.y), CROSSING * side)
		_part(canvas, SWORD, Vector2(505, 100), shade)
	# Клинки стоят за бортиком, рукояти выступают над перекладиной.
	canvas.draw_set_transform(at)
	_part(canvas, LEDGE, Vector2(661, 555), shade)
	canvas.draw_set_transform(Vector2.ZERO)


static func bandages(canvas: Node2D, at: Vector2, shade: Color) -> void:
	canvas.draw_set_transform(at)
	_part(canvas, BENCH, Vector2(230, 642), shade)
	canvas.draw_set_transform(Vector2.ZERO)


static func _sway(index: int, seconds: float, wind: float) -> float:
	return wind * SWING * sin(seconds * (2.1 + 0.4 * index))


static func chimes(canvas: Node2D, at: Vector2, shade: Color, seconds: float, wind: float) -> void:
	canvas.draw_set_transform(at)
	_part(canvas, FRAME, Vector2(785, 420), shade)
	var brass := shade.lerp(Color.WHITE, 0.25)
	for i in HINGES.size():
		var angle := _sway(i, seconds, wind)
		canvas.draw_set_transform(at + HINGES[i], angle)
		if i == 0:
			_part(canvas, LONG_TUBE, Vector2(1045, 24), brass)
		else:
			_part(canvas, SHORT_TUBE, Vector2(1165, 24), brass)
		# Блик скользит вдоль выпуклой кромки, оставаясь в системе подвески.
		var edge := Vector2(-16 + 7 * angle / SWING, 233 if i == 0 else 168)
		_part(canvas, GLINT, Vector2(1040, 400) - edge, shade)
	canvas.draw_set_transform(Vector2.ZERO)
