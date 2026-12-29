extends SceneTree

const Outdoors := preload("res://studio/outdoors.gd")
const Panorama := preload("res://studio/desktop/panorama.gd")
const Geometry := preload("res://studio/desktop/yard/geometry.gd")
const Warehouse := preload("res://studio/desktop/warehouse.gd")
const Residents := preload("res://places/a/residents.gd")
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
	var party := {"yard":{"heroes":[{"hero_id":"1", "free":true}, {"hero_id":"2", "free":true},
			{"hero_id":"3", "free":true}]}}
	scene.present_home(party, true)
	await process_frame
	var depth: Sprite2D = scene.get_node("A/Depth")
	_check(depth.texture.resource_path == "res://studio/desktop/yard/yard.png"
			and depth.texture.get_size() == Vector2(1672, 940), "Должна загрузиться полная панорама")
	var layer := scene.get_node("Yard/Practice")
	var post := layer.get_node("PracticePost")
	var yard := scene.get_node("Yard")
	var mill := yard.get_node("Mill")
	var medic := yard.get_node("Medic")
	var ranger := yard.get_node("Ranger")
	var warden := yard.get_node("Warden")
	_check(yard.get_children() == [mill, layer, medic, ranger, warden] and layer.get_children() == [post],
			"На переднем плане должна остаться одна мишень без дубликата склада")
	for zoom in [0.8, 1.0, 1.25, 2.0]:
		camera.zoom(zoom, true)
		_check_geometry(depth)
		party.focus = {"distribution":{"groups":[{}, {}]}}
		scene.present_home(party)
		camera.pan(Vector2(-1, -1))
		_check_geometry(depth)
		party.erase("focus")
		scene.present_home(party)
	_check_travel(depth)
	_check_resize(depth)
	scene.present_home({"forge":true, "yard":{"workshop":true, "infirmary":true,
			"training":true, "guild_drill":true}})
	await process_frame
	_check(layer.get_children() == [post] and post._drill,
			"Дополнения должны появиться на той же стойке")
	_check_target(ranger, post)
	_check_weather(depth)
	_check_terrace()
	scene.free()
	if not failed:
		print("GL_YARD_GEOMETRY_OK")
	quit(1 if failed else 0)


# Центр колец post.svg с учётом сдвига группы по Y на −3.
func _check_target(ranger: Node2D, post: Node2D) -> void:
	for zoom in [0.8, 1.0, 2.0]:
		camera.zoom(zoom, true)
		camera.pan(Vector2(-1, -1))
		scene.set_time(9.22)
		var center := post.to_global(Vector2(620 + 45, 351 + 40))
		var tip := ranger.to_global(ranger.arrow.origin)
		_check(ranger.arrow_alpha > 0.99 and tip.distance_to(center) < 0.01,
				"При изменении камеры наконечник должен оставаться в центре мишени")
	scene.set_reduced_motion(true)
	_check(is_zero_approx(ranger.arrow_alpha), "При снижении движения стрела должна исчезнуть")
	scene.set_reduced_motion(false)
	scene.present_home({"yard":{"training":false}})
	_check(is_zero_approx(ranger.arrow_alpha), "До постройки площадки Ивар только проверяет лук")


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
	for i in Residents.PLACES.size():
		var figure = scene.get_node("Residents")._figures[i]
		_check(figure.is_visible_in_tree()
				and figure.global_position.is_equal_approx(camera.view * Residents.PLACES[i]),
				"При смене масштаба и состава групп опора должна оставаться на том же камне")
		# От подошвы до верха шлема. У кузнеца от головы до ног примерно 40 единиц.
		var height: float = (11.5 - figure._head.y) * figure.global_scale.y / camera.view.x.x
		_check(height > 26 and height < 44, "Рост должен соответствовать людям рядом с горном")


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


func _check_resize(depth: Sprite2D) -> void:
	for frame: Vector2 in [Vector2(1280, 1245), Vector2(1584, 720), Panorama.FRAME]:
		camera.set_frame(frame)
		for zoom in [0.8, 1.0, 2.0]:
			camera.zoom(zoom, true)
			var start := camera.view
			var edge := frame - Panorama.FRAME * start.x.x
			_check(start.origin.x < 0 and start.origin.y < 0 and start.origin.x > edge.x
					and start.origin.y > edge.y, "При открытии нужен запас хода со всех сторон")
			camera.pan(Vector2(0.4, -0.5))
			var before := camera.view
			camera.approach()
			camera.advance(Panorama.DURATION)
			camera.set_frame(frame * 1.25)
			_check_geometry(depth)
			camera.back()
			camera.advance(Panorama.DURATION)
			_check(camera.view.origin.is_equal_approx(before.origin * 1.25),
					"После смены размера в помещении должен сохраниться сдвиг по мостовой")
			camera.set_frame(frame)
			_check(camera.view.is_equal_approx(before), "Смена размера не должна сбрасывать осмотр")
			camera.pan(Vector2(1000, -1000))
			var corner := camera.view
			camera.set_frame(Panorama.FRAME)
			camera.set_frame(frame)
			_check(camera.view.is_equal_approx(corner),
					"После временной смены пропорций должен сохраниться крайний ракурс")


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
	_check(depth.modulate.get_luminance() < sunny.get_luminance()
			and depth.modulate.get_luminance() > 0.5,
			"Ночью освещение должно ослабнуть, сохранив свет в тенях")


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
