extends SceneTree

const Outdoors := preload("res://studio/outdoors.gd")
const Courtyard := preload("res://studio/desktop/yard/courtyard.gd")
const Daylight := preload("res://studio/daylight.gd")

var errors := preload("res://verification/desktop_entry.gd").Errors.new()
var scene: Outdoors = preload("res://studio/outdoors.tscn").instantiate()
var yard: Courtyard = scene.get_node("Yard")
var sky := scene.sky
var wet: Sprite2D = scene.get_node("A/Wet")


func _initialize() -> void:
	OS.add_logger(errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(errors)


func _expect(condition: bool, clue: String) -> void:
	if not condition and not errors.failed: push_error(clue)


func _run() -> void:
	root.add_child(scene)
	scene.present_home({"yard": {"infirmary": true}}, true)
	scene.set_parallax(true)
	for height in [1040, 1107]:
		root.size = Vector2i(1710, height)
		for scale_factor in [1.0, 1.25]:
			root.content_scale_factor = scale_factor
			await process_frame
			scene.set_weather(Daylight.Weather.AUTO)
			_front()
			_splash_zone()
			_gust()
			_still()
			_return()
			_manual()
	scene.free()
	if not errors.failed: print("GL_YARD_WEATHER_OK")
	quit(1 if errors.failed else 0)


func _front() -> void:
	scene.set_time(240.0)
	_expect(yard._wetness == 0.0 and wet.modulate.a == 0.0, "В полдень камень должен быть сухим")
	scene.set_time(2633.0)
	_expect(scene.rainfall() > 0.0 and yard._wetness == 0.0, "Сначала должны появиться капли")
	scene.set_time(2730.0)
	_expect(scene.rainfall() > 0.7 and yard._wetness > 0.95 and wet.modulate.a > 0.38,
			"Под дождём на камнях должны появиться отражения")
	scene.set_time(2871.0)
	_expect(scene.rainfall() == 0.0 and yard._wetness > 0.6 and wet.modulate.a > 0.23,
			"Камни должны оставаться влажными после дождя")
	scene.advance(120.0)
	_expect(yard._wetness == 0.0 and wet.modulate.a == 0.0, "Мостовая должна просохнуть")


func _splash_zone() -> void:
	var rain = scene.get_node("Rain")
	var bank := Vector2(550, 574)
	var stone := Vector2(611, 462)
	_expect(rain._splash_coverage(bank) == 0.0 and rain._splash_coverage(stone) == 0.0,
			"Панорама должна оставлять рябь только на размеченных камнях")
	scene.set_place(1, true)
	_expect(rain._splash_coverage(stone) == 1.0, "На террасе должны сохраниться круги от капель")
	scene.set_place(0, true)
	_expect(rain._splash_coverage(stone) == 0.0, "Возврат не должен оставлять второй слой ряби")


func _gust() -> void:
	var left := Courtyard.BY_TARGET.x
	var right := Courtyard.BY_WALL.x
	scene.set_time(230.0 + 3.2 + left / 340.0)
	_expect(is_equal_approx(Daylight.gust(sky.motion, left), 1.0)
			and is_equal_approx(yard._ranger._wind, sky.wind_at(left))
			and yard._ranger._wind > yard._chime_wind + 0.1,
			"Порыв должен дойти до мишени раньше, чем до подвесок")
	scene.advance((right - left) / 340.0)
	_expect(is_equal_approx(Daylight.gust(sky.motion, right), 1.0)
			and is_equal_approx(yard._chime_wind, sky.wind_at(right))
			and yard._ranger._wind < yard._chime_wind,
			"Когда порыв доходит до стены, у мишени ветер должен стихать")


func _still() -> void:
	scene.set_time(2726.75)
	scene.set_reduced_motion(true)
	var phase := sky.motion
	scene.advance(2.0)
	_expect(sky.motion == phase and yard._still and yard._ranger._wind == 0.0
			and yard._chime_wind == 0.0 and not scene.is_processing_input()
			and scene.rainfall() > 0.7 and wet.modulate.a > 0.38,
			"Снижение движения должно оставить влажное освещение без порывов и параллакса")
	scene.set_reduced_motion(false)
	scene.advance(0.1)
	_expect(is_equal_approx(sky.motion, phase + 0.1) and not yard._still
			and yard._chime_wind > 0.0 and scene.is_processing_input(),
			"Движение должно возобновиться с прежней фазы")


func _return() -> void:
	scene.set_time(2869.0)
	scene.hide()
	scene.advance(21.0)
	scene.show()
	scene.advance(0.0)
	var moisture := sky.wetness
	_expect(scene.rainfall() == 0.0 and moisture > 0.4 and absf(yard._wetness - moisture) < 0.004,
			"При возврате двор должен показать текущее состояние погоды")
	scene.set_time(2890.0)
	_expect(is_equal_approx(moisture, sky.wetness), "Перемотка должна воспроизвести влажность")


func _manual() -> void:
	scene.set_weather(Daylight.Weather.SHOWER)
	scene.set_time(240.0)
	scene.set_weather(Daylight.Weather.NIGHT)
	scene.advance(1.0)
	var rain := scene.rainfall()
	var moisture := sky.wetness
	scene.set_weather(Daylight.Weather.FAIR)
	scene.advance(0.0)
	_expect(is_equal_approx(scene.rainfall(), rain) and is_equal_approx(sky.wetness, moisture),
			"Повторный выбор погоды не должен сбрасывать переход")
	scene.advance(3.0)
	_expect(scene.rainfall() == 0.0 and yard._wetness > 0.9 and wet.modulate.a > 0.35,
			"После ручной смены погоды должен остаться влажный двор")
	scene.advance(118.0)
	_expect(yard._wetness == 0.0 and wet.modulate.a == 0.0, "При ясном небе камень должен высохнуть")
