extends SceneTree

const Outdoors := preload("res://studio/outdoors.gd")
const Courtyard := preload("res://studio/desktop/yard/courtyard.gd")
const Panorama := preload("res://studio/desktop/panorama.gd")
const INFIRMARY := {"yard": {"infirmary": true}}

var scene: Outdoors = preload("res://studio/outdoors.tscn").instantiate()
var yard: Courtyard = scene.get_node("Yard")
var trace := preload("res://verification/yard_mill.gd").Trace.new()
var errors := preload("res://verification/desktop_entry.gd").Errors.new()


func _initialize() -> void:
	OS.add_logger(errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(errors)


func _expect(condition: bool, clue: String) -> void:
	if not condition and not errors.failed: push_error(clue)


func _run() -> void:
	root.add_child(scene)
	scene.present_home(INFIRMARY, true)
	await process_frame
	await _return_to_yard()
	if not errors.failed:
		_infirmary()
		_motion()
	trace.free()
	scene.free()
	if not errors.failed: print("GL_YARD_PEOPLE_OK")
	quit(1 if errors.failed else 0)


func _return_to_yard() -> void:
	var layers := {Courtyard.Ranger: yard._ranger, Courtyard.Warden: yard._warden,
			Courtyard.Medic: yard._medic, Courtyard.Mill: yard._mill}
	var camera := Panorama.new()
	camera.changed.connect(scene.frame_yard)
	camera.zoom(1.0, true)
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	_check_layers(layers)
	for width in [1280, 740, 1280]:
		scene.set_place(1, true)
		scene.hide()
		root.size = Vector2i(width, 720)
		await process_frame
		camera.set_frame(root.get_visible_rect().size)
		scene.present_home(INFIRMARY)
		scene.set_place(0, true)
		scene.show()
		await process_frame
		_expect(root.size.x == width and scene.transform.is_equal_approx(camera.view),
				"Двор должен принять кадр панорамы для ширины %d" % width)
		_check_layers(layers)


func _check_layers(layers: Dictionary) -> void:
	var depth: Sprite2D = scene.get_node("A/Depth")
	_expect(depth.is_visible_in_tree() and depth.texture == Courtyard.PANORAMA,
			"При входе должна открыться рисованная панорама")
	# Godot переименует второй узел, поэтому считаем по скрипту, включая скрытые слои.
	var nodes := scene.find_children("*", "Node2D", true, false)
	for script: Script in layers:
		var layer: Node2D = layers[script]
		var matches := nodes.filter(func(node): return node.get_script() == script)
		_expect(matches == [layer] and yard.is_ancestor_of(layer) and layer.is_visible_in_tree(),
				"При ширине %d нужен один прежний слой %s" % [root.size.x, script.resource_path])


func _infirmary() -> void:
	scene.present_home({"yard": {"infirmary": false}})
	_expect(not yard._medic.is_visible_in_tree(), "При закрытом лазарете Марта должна исчезнуть")
	_expect(yard._ranger.is_visible_in_tree() and yard._warden.is_visible_in_tree()
			and yard._mill.is_visible_in_tree(), "Закрытие лазарета не должно скрывать остальные слои")
	scene.present_home(INFIRMARY)
	_expect(yard._medic.is_visible_in_tree(), "При открытии лазарета Марта должна появиться")
	scene.present_home({})
	_expect(not yard._medic.is_visible_in_tree(), "Без лазарета в новом снимке Марта не должна остаться")


func _poses() -> Dictionary:
	return {"Ивар": yard._ranger.bow, "Веста": yard._warden._body, "Марта": yard._medic._hand}


func _drops() -> PackedVector2Array:
	# Обмеряем именно ту фазу, которую получил слой воды от двора.
	trace.pose(yard._mill._seconds, yard._mill._still)
	return trace.drops


func _moving() -> void:
	_expect(yard._ranger.is_visible_in_tree() and yard._warden.is_visible_in_tree()
			and yard._medic.is_visible_in_tree() and yard._mill.is_visible_in_tree(),
			"При включённом движении должны быть видны все четыре слоя")
	var poses := _poses()
	var drops := _drops()
	scene.advance(0.08)
	var next := _poses()
	for actor in poses:
		_expect(poses[actor] != next[actor], "Должна меняться поза · " + actor)
	var splash := _drops()
	_expect(not drops.is_empty() and not splash.is_empty() and drops != splash,
			"Капли должны двигаться вместе с жителями")


func _motion() -> void:
	scene.present_home(INFIRMARY)
	# Два соседних кадра одного всплеска из yard_mill.
	scene.set_time(240.38)
	_moving()
	scene.set_reduced_motion(true)
	var rest := _poses()
	_expect(yard._ranger.is_visible_in_tree() and yard._warden.is_visible_in_tree()
			and yard._medic.is_visible_in_tree(), "В покое жители должны остаться на панораме")
	_expect(_drops().is_empty(), "При включении «Меньше движения» капли должны исчезнуть сразу")
	scene.advance(1.0)
	_expect(_poses() == rest and _drops().is_empty(), "В покое позы и вода не должны двигаться")
	# Перевод часов отличает остановку самих слоёв от паузы общего времени.
	scene.set_time(240.38)
	_expect(_poses() == rest and _drops().is_empty(), "Даже при смене фазы двор должен оставаться в покое")
	scene.set_reduced_motion(false)
	_moving()
