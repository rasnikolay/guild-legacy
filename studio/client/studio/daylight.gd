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
var reduced := false
var weather := Weather.AUTO
var conditions := Vector3.ZERO # дневной свет, осадки, ветер
var temperature := Color.WHITE
var tint := Color.WHITE
var sun := 0.0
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
	_transition = 1.0
	_sample()


static func _band(t: float, start: float, rise: float, fall: float, end: float) -> float:
	return smoothstep(start, rise, t) * (1.0 - smoothstep(fall, end, t))


func _sample() -> void:
	var light: Vector3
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
		var wind := 0.23 + 0.56 * cloud + 0.07 * sin(motion * TAU / 67.0)
		light = Vector3(day * (1.0 - 0.34 * cloud), rain, wind)
		var low := _band(height, -0.36, 0.02, 0.2, 0.73) * (1.0 - cloud)
		var horizon := Color(1.09, 0.98, 0.86) if sin(phase) < 0 else Color(1.24, 0.87, 0.66)
		color = color.lerp(horizon, low)
	else:
		light = PRESETS[weather - 1]
	var weight := smoothstep(0.0, 1.0, _transition)
	conditions = _from.lerp(light, weight)
	temperature = _from_color.lerp(color, weight)
	# Облака дают мягкую полутень между переменами погоды. В ночной
	# палитре остаются различимы камни, крыши и контуры деревьев.
	sun = smoothstep(0.12, 0.96, conditions.x) * (1.0 - smoothstep(0.0, 0.6, conditions.y))
	var shade := 0.5 + 0.31 * sin(motion * 0.086) + 0.19 * cos(motion * 0.17)
	tint = Color("8494b0").lerp(Color.WHITE, conditions.x * (1.0 - 0.42 * conditions.y))
	tint *= temperature * Color(1.0 - 0.065 * shade * sun, 1.0 - 0.055 * shade * sun, 1.0)
	changed.emit()
