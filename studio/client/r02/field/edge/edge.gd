extends Node2D

const RILL := preload("res://r02/field/edge/rill.svg")
const WEST := preload("res://r02/field/edge/west.svg")
const EAST := preload("res://r02/field/edge/east.svg")
const LEDGE := preload("res://r02/field/edge/ledge.svg")
const OUTCROP := preload("res://r02/field/edge/outcrop.svg")
const CLOTH := preload("res://r02/field/edge/cloth.svg")
const TANGLE := preload("res://r02/field/edge/tangle.svg")
const TANGLE_RIM := preload("res://r02/field/edge/tangle_rim.svg")
const RUNNER := preload("res://r02/field/edge/runner.svg")
const RUNNER_RIM := preload("res://r02/field/edge/runner_rim.svg")
const SPRIG := preload("res://r02/field/edge/sprig.svg")
const SPRIG_RIM := preload("res://r02/field/edge/sprig_rim.svg")
const TRAIL := preload("res://r02/field/edge/trail.svg")
const TRAIL_RIM := preload("res://r02/field/edge/trail_rim.svg")
const BRAZIER := preload("res://r02/field/edge/brazier.svg")
const FLAME := preload("res://r02/field/edge/flame.svg")
const GLOW := preload("res://r02/field/edge/glow.svg")
const COALS := Vector2(1150, 264)

# День, вечер, ночь. Раскалённый уголь сохраняет собственный цвет.
const STONE: Array[Color] = [Color("eef7ff"), Color("ffd8b1"), Color("7896c6")]
const LEAF: Array[Color] = [Color("fffbe5"), Color("ffcb98"), Color("8696bb")]
const RIM: Array[Color] = [Color("fffbdf"), Color("ffbe70"), Color("81c1ff")]
const HALO: Array[float] = [0.27, 0.53, 0.79]

var _seconds := -1.0
var _light := 0.0
var _breeze := 0.0


func set_time(seconds: float, light: float, breeze: float) -> void:
	var sample_time := floorf(seconds * 30.0) / 30.0
	if _seconds == sample_time and _light == light:
		return
	_seconds = sample_time
	_light = clampf(light, 0.0, 2.0)
	_breeze = clampf(breeze, 0.0, 1.0)
	queue_redraw()


func _shade(palette: Array[Color]) -> Color:
	var i := mini(1, floori(_light))
	return palette[i].lerp(palette[i + 1], _light - i)


func _draw() -> void:
	var stone := _shade(STONE)
	_layer(WEST, Vector2.ZERO, stone)
	_layer(EAST, Vector2(935, 0), stone)
	_rill(stone)
	_layer(LEDGE, Vector2(0, 562), stone)
	_layer(OUTCROP, Vector2(1056, 565), stone)
	_layer(CLOTH, Vector2(0, 563), _shade(LEAF))

	_branch(TANGLE, TANGLE_RIM, Vector2(70, 30), Vector2(-62, -40), 0.0)
	_branch(RUNNER, RUNNER_RIM, Vector2(105, 8), Vector2(-30, -40), 1.1)
	_branch(TRAIL, TRAIL_RIM, Vector2(1239, 31), Vector2(-79, -40), 2.3)
	_branch(SPRIG, SPRIG_RIM, Vector2(1109, 12), Vector2(-56, -40), 3.8, 0.9)
	_fire()


# SVG имеют двойное разрешение. Смещение совпадает с началом viewBox.
func _layer(texture: Texture2D, corner: Vector2, tint: Color) -> void:
	draw_texture_rect(texture, Rect2(corner, texture.get_size() * 0.5), false, tint)


func _branch(
	foliage: Texture2D, rim: Texture2D, root: Vector2, corner: Vector2,
	phase: float, size: float = 1.0
) -> void:
	var wave := sin(_seconds * 1.43 + phase) + 0.36 * sin(_seconds * 3.1 + 1.6 * phase)
	var angle := 0.019 * _breeze * wave
	draw_set_transform(root, angle, Vector2.ONE * size)
	_layer(foliage, corner, _shade(LEAF))
	var glint := 0.24 + 0.19 * _breeze * sin(2.17 * _seconds + phase + wave)
	_layer(rim, corner, Color(_shade(RIM), glint))


func _fire() -> void:
	var pulse := 0.5 + 0.31 * sin(7.7 * _seconds) + 0.19 * sin(13.71 * _seconds + 1.7)
	var i := mini(1, floori(_light))
	var intensity := lerpf(HALO[i], HALO[i + 1], _light - i) * (0.8 + 0.2 * pulse)
	var lean := _breeze * (0.13 + 0.08 * sin(2.6 * _seconds))
	draw_set_transform(Vector2.ZERO)
	for j in 8:
		var age := fposmod(_seconds * (0.34 + 0.031 * j) + j * 0.37, 1.0)
		var drift := 3.0 * sin(_seconds * 4.0 + j) - age * 29.0 * _breeze
		var point := COALS + Vector2(drift, -12.0 - 57.0 * age)
		draw_line(point, point + Vector2(1, 3), Color(Color("#ffd991"), sin(PI * age) * 0.8), 1.4, true)
	draw_set_transform(COALS)
	_layer(GLOW, Vector2(-90, -90), Color(1, 1, 1, intensity))
	_layer(BRAZIER, Vector2(-34, -132), Color.WHITE)
	draw_set_transform(COALS, lean, Vector2(0.82 + 0.12 * pulse, 0.53 + 0.39 * pulse))
	_layer(FLAME, Vector2(-15, -29), Color(1, 1, 1, 0.74 + 0.23 * pulse))
	draw_set_transform(COALS, 0.0, Vector2(0.72, 0.47))
	_layer(GLOW, Vector2(-90, -90), Color(1, 1, 1, 0.56 * intensity))
	draw_set_transform(Vector2.ZERO)


func _rill(stone: Color) -> void:
	# The spill starts where the bronze lip ends. Beneath the ledge the
	# far wall of the basin disappears first, leaving the foreground cloth.
	draw_set_transform(Vector2(0, 291))
	_layer(RILL, Vector2.ZERO, stone)
	var edge := Color("#d5fff2").lerp(Color("#88bfe9"), _light * 0.38)
	var landing := Vector2(130, 210)
	for i in 3:
		var stream := PackedVector2Array()
		for j in 9:
			var t := j / 8.0
			var x := 113.0 + 5.0 * i + (17.0 - 4.0 * i) * t
			x += sin(3.0 * _seconds + 4.0 * t + i) * _breeze * t
			stream.append(Vector2(x, 134 + 76 * t * t))
		draw_polyline(stream, Color("#214450"), 5.3, true)
		draw_polyline(stream, Color(edge, 0.65 - 0.1 * i), 3.4, true)
		var step := int(_seconds * 23 + i * 3) % 8
		draw_line(stream[step], stream[step + 1], edge, 1.8, true)
	draw_set_transform(Vector2(0, 291) + landing, 0, Vector2(1, 0.32))
	for i in 2:
		var age := fposmod(_seconds * 1.4 + i * 0.5, 1.0)
		draw_arc(Vector2.ZERO, 4 + 24 * age, -0.5, 3.8, 18, Color(edge, 0.84 * (1.0 - age)), 3, true)
	draw_set_transform(Vector2.ZERO)
