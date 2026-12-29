extends SceneTree

const Outdoors := preload("res://studio/outdoors.gd")
const Panorama := preload("res://studio/desktop/panorama.gd")
const Geometry := preload("res://studio/desktop/yard/geometry.gd")
const Warehouse := preload("res://studio/desktop/warehouse.gd")
# Обмеры проёмов в пикселях исходного PNG, до преобразования камеры.
const ENTRIES := [
	[Geometry.TAVERN_DOOR, Geometry.TAVERN_FRONT, Rect2(1124, 263, 49, 62)],
	[Warehouse.DOOR, Warehouse.FRONT, Rect2(911, 391, 49, 58)],
	[Geometry.SMITH_DOOR, Geometry.SMITH_FRONT, Rect2(1363, 384, 119, 62)],
	[Geometry.GATE_DOOR, Geometry.GATE_FRONT, Rect2(1111, 773, 88, 59)],
]

var scene: Outdoors = preload("res://studio/outdoors.tscn").instantiate()
var camera := Panorama.new()
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		push_error(message)


func _run() -> void:
	scene.painted_yard = true
	root.add_child(scene)
	camera.changed.connect(scene.frame_yard)
	scene.present_home({"yard":{"heroes":[{"hero_id":"1", "free":true}]}}, true)
	await process_frame
	var depth: Sprite2D = scene.get_node("A/Depth")
	_check(depth.texture.resource_path == "res://studio/desktop/yard/yard.png"
			and depth.texture.get_size() == Vector2(1672, 940), "Должна загрузиться полная панорама")
	_check(scene.get_node("Yard").get_child_count() == 0, "Склад не должен дублироваться")
	for zoom in [0.8, 1.0, 1.25, 2.0]:
		camera.zoom(zoom, true)
		_check_geometry(depth)
		camera.step(KEY_A)
		camera.step(KEY_W)
		_check_geometry(depth)
	_check_travel(depth)
	scene.present_home({"forge":true, "yard":{"workshop":true, "infirmary":true,
			"training":true, "guild_drill":true}})
	await process_frame
	_check_weather(depth)
	_check_terrace()
	scene.free()
	if not failed:
		print("GL_YARD_GEOMETRY_OK")
	quit(1 if failed else 0)


func _check_geometry(depth: Sprite2D) -> void:
	var world := depth.global_transform * depth.get_rect()
	_check(world.is_equal_approx(camera.view * Rect2(Vector2.ZERO, Panorama.FRAME)),
			"Границы рисунка должны совпадать с границами панорамы")
	for entry in ENTRIES:
		var door: Vector2 = camera.view * entry[0]
		var facade: Rect2 = camera.view * entry[1]
		var opening: Rect2 = depth.global_transform * entry[2]
		_check(opening.has_point(door) and facade.encloses(opening),
				"Якорь и фасад должны соответствовать проёму %s" % entry[0])
	var hero: Node2D = scene.get_node("Residents")._figures[0]
	var paving := depth.global_transform * Rect2(1096, 574, 112, 95)
	_check(hero.is_visible_in_tree() and paving.has_point(hero.global_position),
			"Выбранный герой должен стоять на мостовой")


func _check_travel(depth: Sprite2D) -> void:
	var start := camera.view
	camera.approach()
	camera.advance(Panorama.DURATION * 0.5)
	_check_geometry(depth)
	_check(camera.advance(Panorama.DURATION), "Камера должна завершить приближение")
	_check_geometry(depth)
	camera.back()
	camera.advance(Panorama.DURATION)
	_check(scene.transform.is_equal_approx(start), "Камера должна вернуться к прежнему виду")


func _check_weather(depth: Sprite2D) -> void:
	scene.set_weather(Outdoors.Weather.FAIR)
	scene.advance(3.0)
	var sunny := depth.modulate
	_check(scene.rainfall() == 0, "В ясную погоду не должно быть осадков")
	scene.set_weather(Outdoors.Weather.SHOWER)
	scene.advance(3.0)
	_check(scene.rainfall() > 0 and scene.get_node("A/Wet").modulate.a > 0,
			"В дождь на мостовой должны появиться отражения")
	scene.set_weather(Outdoors.Weather.NIGHT)
	scene.advance(3.0)
	_check(depth.modulate.get_luminance() < sunny.get_luminance(),
			"Ночью панорама должна быть темнее")


func _check_terrace() -> void:
	var start := scene.transform
	scene.set_place(1)
	scene.advance(1.0)
	_check(not scene.get_node("A").visible and not scene.get_node("Yard").visible
			and scene.get_node("B").visible, "На террасе двор должен быть скрыт")
	scene.set_place(0)
	scene.advance(1.0)
	_check(scene.get_node("A").visible and scene.get_node("Yard").visible
			and not scene.get_node("B").visible and scene.transform == start,
			"Двор должен вернуться в прежнем ракурсе")
