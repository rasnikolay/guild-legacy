extends SceneTree

const Daylight := preload("res://studio/daylight.gd")
const SkyLayer := preload("res://studio/sky_layer.gd")
const Outdoors := preload("res://studio/outdoors.gd")
const Site := preload("res://studio/construction/worksite.gd")
const Landscape := preload("res://studio/lands/map.gd")

var errors := preload("res://verification/desktop_entry.gd").Errors.new()
var yard: Outdoors = preload("res://studio/outdoors.tscn").instantiate()
var sky := yard.sky


func _initialize() -> void:
	OS.add_logger(errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(errors)


func _expect(condition: bool, clue: String) -> void:
	if not condition and not errors.failed:
		push_error(clue)


func _run() -> void:
	create_timer(12).timeout.connect(quit.bind(1))
	_colors()
	_weather()
	_flight()
	_manual()
	root.add_child(yard)
	yard.present_home({}, true)
	_terrace()
	await _views()
	_reduced()
	yard.free()
	if errors.failed:
		quit(1)
	else:
		print("GL_DAYLIGHT_OK")
		quit(0)


func _colors() -> void:
	sky.seek(15)
	var morning := sky.tint
	sky.seek(240)
	var noon := sky.tint
	sky.seek(540)
	var evening := sky.tint
	sky.seek(800)
	var night := sky.tint
	_expect(morning.r > morning.b and morning.get_luminance() < noon.get_luminance()
			and evening.r - evening.b > morning.r - morning.b,
			"Утренний и вечерний свет должны отличаться от полуденного и друг от друга")
	_expect(night.b > night.r and night.get_luminance() > 0.5
			and night.get_luminance() < evening.get_luminance(),
			"Ночью должна оставаться видна синяя полутень")


func _weather() -> void:
	sky.seek(0)
	var fronts := 0
	var wet := 0
	var nights := 0
	for second in int(Daylight.FRONT * 2):
		var before := sky.conditions
		var paint := sky.tint
		sky.advance(1.0)
		if sky.conditions.y > 0:
			wet += 1
			if before.y == 0:
				fronts += 1
		if before.x >= 0.1 and sky.conditions.x < 0.1:
			nights += 1
		_expect(before.distance_to(sky.conditions) < 0.03
				and absf(paint.get_luminance() - sky.tint.get_luminance()) < 0.02,
				"Даже на стыках суток и фронтов свет и погода должны меняться плавно")
	_expect(nights == 5 and fronts == 2 and wet < Daylight.FRONT * 0.2,
			"За 106 минут должно быть пять ночей и два коротких дождя")
	sky.seek(2730)
	var rain := sky.conditions.y
	sky.seek(2730 - Daylight.DAY)
	_expect(rain > 0.6 and sky.conditions.y == 0, "Дождь не должен повторяться каждые сутки")


func _flight() -> void:
	var passes := 0
	var duration := 0
	for t in 360:
		if SkyLayer.flight(t) >= 0:
			duration += 1
			if SkyLayer.flight(t - 1) < 0:
				passes += 1
	_expect(passes == 2 and duration < 36, "За шесть минут стая должна появиться дважды ненадолго")


func _manual() -> void:
	sky.seek(2720)
	sky.set_weather(Daylight.Weather.FAIR)
	sky.advance(1.3)
	var midway := sky.conditions
	sky.set_weather(Daylight.Weather.NIGHT)
	sky.advance(0.0)
	_expect(sky.conditions == midway, "Переключение посреди перехода не должно прыгать к старой цели")
	sky.advance(3.0)
	_expect(sky.conditions.y == 0 and sky.conditions.x < 0.1, "Ручной режим должен перекрыть дождь")
	sky.set_weather(Daylight.Weather.AUTO)
	sky.advance(3.0)
	_expect(sky.conditions.y > 0.6, "Возврат в авто должен продолжить текущий фронт")


func _terrace() -> void:
	yard.set_time(540)
	var sunset := sky.tint
	yard.set_place(1, true)
	var color: Vector3 = yard.get_node("B/Distance").material.get_shader_parameter("temperature")
	_expect(color.x > color.z and color.x == sky.temperature.r, "Терраса должна получить тот же закат")
	yard.set_place(0, true)
	_expect(yard.get_node("A/Depth").modulate.is_equal_approx(sunset),
			"Возврат с террасы не должен сбрасывать цвет неба")


func _views() -> void:
	var site := Site.new()
	var land := Landscape.new()
	root.add_child(site)
	root.add_child(land)
	site.set_sky(sky)
	land.set_sky(sky)
	land.size = Vector2(740, 410)
	land.detail = 0
	land.present(preload("res://verification/lands.gd").fixture().plots, 0)
	site.present([{"name":"А", "built":false, "remaining_secs":1, "can_assist":true}], 0, false)
	var camera := yard.transform
	var mark := land.marks[0].get_rect()
	var clock := site.seconds.get_rect()
	yard.hide()
	var previous := yard.seconds
	for time in [800, 1215, 2730]:
		yard.advance(time - sky.seconds)
		await process_frame
		_expect(site.self_modulate == sky.tint and land.self_modulate == sky.tint
				and yard.seconds == previous, "При скрытом дворе открытые места должны следовать общему небу")
		_expect(site.seconds.get_rect() == clock and land.marks[0].get_rect() == mark
				and site.modulate == Color.WHITE and land.modulate == Color.WHITE,
				"Освещение не должно менять панели и цели нажатия")
	land.detail = -1
	_expect(land.self_modulate == Color.WHITE and not land._air.visible,
			"Общий обзор земель должен оставаться без слоя осадков")
	yard.present_home({}, true)
	yard.show()
	_expect(yard.transform == camera and yard.rainfall() > 0.6 and sky.seconds == 2730,
			"Повторный показ двора должен сохранить камеру и момент дождя")
	site.free()
	land.free()


func _reduced() -> void:
	yard.present_home({"reduced_motion":true})
	var now := sky.motion
	yard.advance(4.0)
	_expect(sky.motion == now and sky.seconds == 2734 and yard.rainfall() > 0.6
			and yard.get_node("Rain")._rain == 0 and yard.get_node("A/Wet").modulate.a > 0,
			"При снижении движения должны остаться время и мокрая мостовая без летящих капель")
