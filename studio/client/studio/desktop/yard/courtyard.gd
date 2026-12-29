extends "res://places/a/yard.gd"

const Geometry := preload("geometry.gd")
const PANORAMA := preload("yard.png")
const COALS := Vector2(1115, 322)
const HAMMER := Vector2(1085, 340)
const UNIT := Vector2(0.72, 0.72)

var _painted := false
var _post: PracticePost


class SoftLayer extends CanvasGroup:
	func _init() -> void:
		var surface := ShaderMaterial.new()
		surface.shader = preload("figures.gdshader")
		material = surface
		texture_filter = TEXTURE_FILTER_LINEAR


# У пробного боя одна стойка. Табличка и мешок используют те же
# локальные координаты и меняются вместе с ней по снимку двора.
class PracticePost extends "res://places/a/yard.gd":
	const BASE := TRAINING + Vector2(45, 99)

	func _init() -> void:
		name = "PracticePost"
		scale = Vector2.ONE * 0.5
		position = BASE - BASE * scale

	func _draw() -> void:
		var day := _sun * (1.0 - 0.54 * _rain)
		var shade := Color("6582a6").lerp(Color.WHITE, day)
		_footing(BASE, 35, day)
		draw_texture_rect(POST, Rect2(TRAINING, Vector2(90, 110)), false, shade)
		if _training and _drill:
			_training_bag(shade)
		if not _chalk.is_empty():
			_founder_board(shade)


func install(location: Node2D) -> void:
	# У прежней террасы верхние 100 пикселей были за кадром. У новой
	# панорамы весь рисунок соответствует одному прямоугольнику мира.
	var depth: Sprite2D = location.get_node("Depth")
	depth.texture = PANORAMA
	depth.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	depth.position = Vector2.ZERO
	depth.scale = Geometry.FRAME / PANORAMA.get_size()
	# Оставить отражения на мостовой между ступенями и ближней стеной.
	var wet: Sprite2D = location.get_node("Wet")
	wet.position = Vector2(516, 330)
	wet.scale = Vector2(620, 148) / wet.texture.get_size()
	_post = PracticePost.new()
	var layer := SoftLayer.new()
	layer.name = "Practice"
	add_child(layer)
	layer.add_child(_post)
	_painted = true
	queue_redraw()


func configure(forge: bool, training: bool, drill: bool, founder_role := "") -> void:
	super(forge, training, drill, founder_role)
	if _post:
		_post.configure(false, training, drill, founder_role)


func set_environment(seconds: float, sky: Vector3) -> void:
	super(seconds, sky)
	if _post:
		_post.set_environment(seconds, sky)


func _draw() -> void:
	if not _painted:
		super()
		return
	# Здания, роза ветров и вода уже на панораме. Оставляем на ней
	# подвижные детали и изменения, которые приходят со снимком двора.
	var day := _sun * (1.0 - 0.54 * _rain)
	var shade := Color("6582a6").lerp(Color.WHITE, day)
	draw_set_transform(Vector2(-310, -10))
	_flock(day)
	draw_set_transform(Vector2.ZERO)
	_workshop(shade, day)
	if infirmary:
		_footing(Vector2(569, 387), 43, day)
		draw_set_transform(Vector2(-82, 121))
		draw_texture_rect(AID, Rect2(603, 180, 98, 98), false, shade)
		_aid_pennant(shade)
		draw_set_transform(Vector2.ZERO)
	if _drill:
		draw_set_transform(Vector2(-62, 112))
		_standards(shade)
		draw_set_transform(Vector2.ZERO)
	if _mark != Mark.NONE:
		_threshold(shade, day)
	if _chimes:
		_gate_chimes(shade)
	if _paired:
		_practice_rack(shade)
	if _bench:
		_bandages(shade)


func _workshop(shade: Color, day: float) -> void:
	if _forge:
		# В рисунке горн и наковальня ближе друг к другу, чем в мастерской
		# из отдельных деталей. У каждого эффекта своя точка на фасаде.
		draw_set_transform(Vector2(1141, 214) - (ORIGIN + Vector2(166, 6)))
		_smoke(day)
		draw_set_transform(COALS - (HEARTH - ORIGIN) * UNIT, 0, UNIT)
		_fire()
		_bellows(shade)
		draw_set_transform(HAMMER - ANVIL * UNIT, 0, UNIT)
		_smith(shade)
		draw_set_transform(COALS - HEARTH)
		_wet_stone(day)
	if workshop:
		draw_set_transform(Vector2(1140, 332) - Vector2(212, 125) * UNIT, 0, UNIT)
		_finishing_bench(shade, day)
	draw_set_transform(Vector2.ZERO)
