extends "res://places/a/yard.gd"

const Daylight := preload("res://studio/daylight.gd")
const Mill := preload("mill.gd")
const Rainstones := preload("rainstones.gd")
const Ranger := preload("res://actors/courtyard/ranger.gd")
const Fittings := preload("fittings.gd")
const Sill := preload("sill.gd")
const Standards := preload("standards.gd")
const Medic := preload("res://actors/courtyard/medic.gd")
const Warden := preload("res://actors/courtyard/warden.gd")
# Все опоры заданы в координатах брусчатки. Лучник смотрит на мишень,
# стражница обращена к воротам.
const BY_TARGET := Vector2(557, 453)
const BY_GATE := Vector2(1032, 482)
const BY_TENT := Vector2(622, 390)
const BY_TRAINING := Vector2(735, 450)
const BY_HEALER := Vector2(650, 395)
const BY_WALL := Vector2(1094, 438)
const Geometry := preload("geometry.gd")
const PANORAMA := preload("yard.png")
const Parallax := preload("parallax.gd")
const COALS := Vector2(1459, 426) * Geometry.FRAME / Vector2(1672, 940)
# Горячая кромка на исходном холсте у (1417, 441). Ниже уже нарисовано
# основание наковальни, справа горн. Привязка общая для обеих фаз.
const HAMMER := Vector2(1417, 441) * Geometry.FRAME / Vector2(1672, 940)
const UNIT := Vector2(0.72, 0.72)

var _painted := false
var _post: PracticePost
var _mill: Mill
var _ranger: Ranger
var _warden: Warden
var _medic: Medic
var _still := false
var _wetness := 0.0
var _chime_wind := 0.0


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
	const CENTER := TRAINING + Vector2(45, 40)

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


func install(location: Node2D) -> Parallax:
	# У прежней террасы верхние 100 пикселей были за кадром. У новой
	# панорамы весь рисунок соответствует одному прямоугольнику мира.
	var depth: Sprite2D = location.get_node("Depth")
	depth.texture = PANORAMA
	depth.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	depth.position = Vector2.ZERO
	depth.scale = Geometry.FRAME / PANORAMA.get_size()
	var parallax := Parallax.new(depth)
	depth.add_child(parallax)
	# Оставить отражения на мостовой между ступенями и ближней стеной.
	var wet: Sprite2D = location.get_node("Wet")
	wet.position = Vector2(516, 330)
	wet.scale = Vector2(620, 148) / wet.texture.get_size()
	_mill = Mill.new()
	add_child(_mill)
	_post = PracticePost.new()
	var layer := SoftLayer.new()
	layer.name = "Practice"
	add_child(layer)
	layer.add_child(_post)
	_medic = Medic.new()
	_medic.name = "Medic"
	_medic.position = BY_TENT
	_medic.scale = Vector2.ONE * 0.56
	_medic.visible = infirmary
	add_child(_medic)
	_ranger = Ranger.new()
	_ranger.name = "Ranger"
	_ranger.position = BY_TARGET
	_ranger.scale = Vector2.ONE * 0.62
	add_child(_ranger)
	_warden = Warden.new()
	_warden.name = "Warden"
	_warden.position = BY_GATE
	_warden.scale = Vector2(-0.67, 0.67)
	add_child(_warden)
	_painted = true
	queue_redraw()
	return parallax


func configure(forge: bool, training: bool, drill: bool, founder_role := "") -> void:
	super(forge, training, drill, founder_role)
	if _post:
		_post.configure(false, training, drill, founder_role)


func set_daylight(sky: Daylight) -> void:
	if _still != sky.reduced or absf(_wetness - sky.wetness) > 0.003 or (_wetness != 0.0 and sky.wetness == 0.0):
		_wetness = sky.wetness
		queue_redraw()
	_still = sky.reduced
	_chime_wind = sky.wind_at(BY_WALL.x)
	set_environment(sky.motion, sky.at(757.0))
	if _painted:
		_mill.sample(sky.motion, sky.at(1230.0), sky.reduced)
		# Стрела привязана к центру самой стойки при любом положении камеры.
		var target := Vector2.ZERO
		if _training and not sky.reduced:
			target = _ranger.to_local(_post.to_global(PracticePost.CENTER))
		_ranger.sample(sky.motion, sky.at(BY_TARGET.x), sky.reduced, target)
		_warden.sample(sky.motion, sky.at(BY_GATE.x), sky.reduced)
		_medic.visible = infirmary
		if infirmary:
			_medic.sample(sky.motion, sky.at(BY_TENT.x), sky.reduced)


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
	Rainstones.paint(self, _time, _sun, _rain, _wind, _wetness, _still)
	_workshop(shade, day)
	if infirmary:
		_footing(Vector2(569, 387), 43, day)
		draw_set_transform(Vector2(-82, 121))
		draw_texture_rect(AID, Rect2(603, 180, 98, 98), false, shade)
		_aid_pennant(shade)
		draw_set_transform(Vector2.ZERO)
	if _drill:
		var scale_flag := Vector2.ONE * 0.56
		draw_set_transform(Vector2(757, 350) - Vector2(801, 251) * scale_flag, 0, scale_flag)
		Standards.paint(self, shade, _time, 0.0 if _still else _wind, _rain)
		draw_set_transform(Vector2.ZERO)
	if _mark != Mark.NONE:
		Sill.paint(self, shade, day, _mark, threshold_weight)
	if _chimes:
		Fittings.chimes(self, BY_WALL, shade, _time, _chime_wind)
	if _paired:
		Fittings.rack(self, BY_TRAINING, shade)
	if _bench:
		Fittings.bandages(self, BY_HEALER, shade)


func _place_smith() -> void:
	if not _painted:
		super()
		return
	_smith.position = HAMMER
	_smith.scale = UNIT
	_smith.hearth = (COALS - HAMMER) / UNIT


func _workshop(shade: Color, day: float) -> void:
	if _forge:
		# В рисунке горн и наковальня ближе друг к другу, чем в мастерской
		# из отдельных деталей. У каждого эффекта своя точка на фасаде.
		draw_set_transform(Vector2(1141, 214) - (ORIGIN + Vector2(166, 6)))
		_smoke(day)
		draw_set_transform(COALS - (HEARTH - ORIGIN) * UNIT, 0, UNIT)
		_fire()
		draw_set_transform(COALS - HEARTH)
		_wet_stone(day)
	draw_set_transform(HAMMER, 0, UNIT)
	Smith.station(self, shade, _forge)
	if workshop:
		var bench_scale := Vector2.ONE * 0.60
		draw_set_transform(Vector2(1118, 336) - Vector2(212, 125) * bench_scale, 0, bench_scale)
		_finishing_bench(shade, day)
	draw_set_transform(Vector2.ZERO)
