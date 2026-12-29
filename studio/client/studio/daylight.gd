extends RefCounted

## Одна фаза неба на все открытые виды. Время в секундах показа,
## без связи со временем кампании, скоростью боя и системными часами.
enum Weather { AUTO, FAIR, OVERCAST, SHOWER, NIGHT }

const DAY := 20.0 * 60.0
const FRONT := 53.0 * 60.0
const PRESETS := [
	Vector3(0.94, 0.0, 0.24), Vector3(0.49, 0.18, 0.61),
	Vector3(0.31, 0.94, 0.9), Vector3(0.035, 0.0, 0.2),
]

signal changed
var seconds := 0.0
var motion := 0.0
var reduced := false:
	set(value):
		if reduced == value: return
		reduced = value
		changed.emit()
var weather := Weather.AUTO
var conditions := Vector3.ZERO # дневной свет, осадки, ветер
var temperature := Color.WHITE
var tint := Color.WHITE
var sun := 0.0
var wetness := 0.0
var _wet_at_switch := 0.0
var _switch_time := 0.0
var _from: Vector3
var _from_color: Color
var _transition := 1.0


func _init() -> void:
	_sample()


func set_weather(mode: int) -> void:
	if mode == weather or mode < Weather.AUTO or mode > Weather.NIGHT:
		return
	_from = conditions
	_from_color = temperature
	_wet_at_switch = wetness
	_switch_time = seconds
	_transition = 0.0
	weather = mode


func advance(delta: float) -> void:
	seconds += delta
	if not reduced:
		motion += delta
	_transition = minf(1.0, _transition + delta / 2.6)
	_sample()


func seek(time: float) -> void:
	seconds = maxf(time, 0.0)
	motion = seconds
	_wet_at_switch = 0.0
	_switch_time = seconds
	_transition = 1.0
	_sample()


static func _band(t: float, start: float, rise: float, fall: float, end: float) -> float:
	return smoothstep(start, rise, t) * (1.0 - smoothstep(fall, end, t))


# Порыв проходит над двором слева направо. Для неподвижного вида
# оставляем один ветер без локальной пульсации.
static func gust(time: float, x: float) -> float:
	var phase := fposmod(time - x / 340.0, 23.0)
	return _band(phase, 1.0, 3.1, 3.6, 6.8) + 0.45 * _band(phase, 11.0, 12.6, 12.8, 15.6)


func wind_at(x: float) -> float:
	if reduced: return 0.0
	var pulse := gust(motion, x)
	return minf(1.0, conditions.z * (0.82 + pulse * 0.52) + pulse * 0.21)


func at(x: float) -> Vector3:
	return Vector3(conditions.x, conditions.y, wind_at(x))


func _sample() -> void:
	var light: Vector3
	var ground: float
	var color := Color.WHITE
	if weather == Weather.AUTO:
		# Солнце в зените на четвёртой минуте. Высоту и температуру
		# света вычисляем раздельно, чтобы различать утро и вечер.
		var phase := TAU * fposmod(seconds - 240.0, DAY) / DAY
		var height := cos(phase)
		var day := lerpf(0.045, 0.99, smoothstep(-0.33, 0.55, height))
		# Один пасмурный период и один дождевой фронт. Перед дождём
		# небо затягивает, после него облака расходятся ещё две минуты.
		var t := fposmod(seconds, FRONT)
		var cloud := 0.68 * _band(t, 840, 990, 1170, 1350) + _band(t, 2440, 2620, 2880, 3000)
		var rain := 0.72 * _band(t, 2630, 2710, 2750, 2870)
		# Камень пропитывается после первых капель и остаётся тёмным,
		# когда дождь уже закончился. Фаза сохраняется и при перемотке.
		ground = 0.96 * _band(t, 2634.0, 2718.0, 2810.0, 2990.0)
		var wind := 0.23 + 0.56 * cloud + 0.07 * sin(motion * TAU / 67.0)
		light = Vector3(day * (1.0 - 0.34 * cloud), rain, wind)
		var low := _band(height, -0.36, 0.02, 0.2, 0.73) * (1.0 - cloud)
		var horizon := Color(1.09, 0.98, 0.86) if sin(phase) < 0 else Color(1.24, 0.87, 0.66)
		color = color.lerp(horizon, low)
	else:
		light = PRESETS[weather - 1]
		ground = minf(1.0, light.y * 1.15)
	var weight := smoothstep(0.0, 1.0, _transition)
	conditions = _from.lerp(light, weight)
	var left := _wet_at_switch * (1.0 - smoothstep(0.0, 120.0, seconds - _switch_time))
	wetness = lerpf(_wet_at_switch, maxf(left, ground), weight)
	temperature = _from_color.lerp(color, weight)
	# Облака дают мягкую полутень между переменами погоды. В ночной
	# палитре остаются различимы камни, крыши и контуры деревьев.
	sun = smoothstep(0.12, 0.96, conditions.x) * (1.0 - smoothstep(0.0, 0.6, conditions.y))
	var shade := 0.5 + 0.31 * sin(motion * 0.086) + 0.19 * cos(motion * 0.17)
	tint = Color("8494b0").lerp(Color.WHITE, conditions.x * (1.0 - 0.42 * conditions.y))
	tint *= temperature * Color(1.0 - 0.065 * shade * sun, 1.0 - 0.055 * shade * sun, 1.0)
	changed.emit()
