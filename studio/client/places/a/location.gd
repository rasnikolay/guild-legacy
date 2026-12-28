extends Node2D

const HAZE_RESPONSE := 0.96

@export var terrace: Texture2D
var _configured := false


func _ready() -> void:
	if terrace != null:
		# Основание стены на y≈250, за дальним рядом построек. Исходная
		# сцена без подмены сохраняет свои камни, фонари и передний план.
		$Depth.texture = terrace
		$Depth.scale = Vector2(1280,820) / terrace.get_size()
		$Depth.position = Vector2(0,-100)
		for layer in [$Middle,$Ground,$Rear,$Frame,$Left,$Right,$West,$East,$Reflection,$ReflectionB]:
			layer.hide()
		set_notify_transform(true)
		_frame_haze()
	if not _configured:
		set_environment(0.0, 1.0, 0.0, 0.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and terrace != null and is_node_ready():
		_frame_haze()


func _frame_haze() -> void:
	# Outdoors already eases zoom about its pivot. Use its local translation
	# to keep that pivot exact, independent of window stretch or weather.
	var yard := get_parent() as Node2D
	if yard == null:
		return
	var zoom := yard.scale.x
	var far := 1.0 + HAZE_RESPONSE * (zoom - 1.0)
	$Haze.scale = Vector2.ONE * (far / zoom)
	$Haze.position = yard.position * ((HAZE_RESPONSE - 1.0) / zoom)


func set_environment(seconds: float, daylight: float, rain: float, wind: float) -> void:
	_configured = true
	# Все частоты кратны 0.01 рад/с. Общий период сохраняет фазу при перемотке.
	var t := fmod(seconds, TAU * 100.0) if is_finite(seconds) else 0.0
	var day := _unit(daylight)
	var wet := _unit(rain)
	var breeze := _unit(wind)
	var sun := day * (1.0 - 0.8 * wet)
	var cloud := Color.WHITE.lerp(Color("aec4d2"), wet)
	var far := Color("587ca8").lerp(Color.WHITE, day) * cloud
	var mid := Color("5477a2").lerp(Color.WHITE, day) * cloud
	var near := Color("526990").lerp(Color.WHITE, day) * cloud
	var gust := sin(t * 1.48) + 0.34 * sin(t * 3.09 + 1.2)
	var sway := 0.012 + 0.073 * breeze
	var drift := sin(t * 0.18) * (26.0 + 17.0 * breeze)

	$Wet.modulate = Color(far, wet * (0.54 + 0.035 * sin(t * 2.71)))
	$Sun.position = Vector2(25.0 + 95.0 * sway * gust, 207.0 + 3.0 * sin(t * 0.78))
	if terrace != null:
		$Depth.modulate = Color("394e79").lerp(Color.WHITE,day) * cloud
		$Haze/Air.modulate = Color(far,0.12 + 0.39 * wet)
		$Haze/Air.position = Vector2(300 + drift, 18 + 4 * sin(t * 0.23))
		$Sun.modulate = Color(Color.WHITE, sun * (0.24 + 0.025 * gust))
		return

	$Depth.modulate = far
	$Haze/Air.modulate = Color(far, 0.45 + 0.36 * wet + 0.08 * sin(t * 0.31))
	$Haze/Air.position = Vector2(46.0 + drift, 118.0 + 5.0 * sin(t * 0.23))
	$Middle.modulate = mid
	$Ground.modulate = Color("647fa4").lerp(Color.WHITE, day) * cloud
	$Sun.modulate = Color(Color.WHITE, sun * (0.6 + 0.05 * gust))

	$Rear.modulate = mid
	$Rear.rotation = sway * (0.87 * sin(t * 1.48 - 0.7) + 0.35 * gust)
	$Frame.modulate = near
	$Left.modulate = near
	$Left.rotation = sway * gust
	$Right.modulate = near
	$Right.rotation = sway * (sin(t * 1.48 - 1.4) + 0.25 * sin(t * 3.12))

	var strength := 0.96 - 0.83 * sun
	var west := strength * (0.91 + 0.055 * sin(t * 5.4) + 0.03 * sin(t * 8.6))
	var east := strength * (0.93 + 0.047 * sin(t * 4.7 + 1.2) + 0.02 * sin(t * 7.6))
	var bounce := 0.18 + 0.27 * wet
	$West.modulate = Color(Color.WHITE, west)
	$East.modulate = Color(Color.WHITE, east)
	$Reflection.modulate = Color(Color.WHITE, west * bounce)
	$ReflectionB.modulate = Color(Color.WHITE, east * bounce)


func _unit(value: float) -> float:
	return clampf(value, 0.0, 1.0) if is_finite(value) else 0.0
