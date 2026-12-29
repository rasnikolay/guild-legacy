extends SceneTree

const Outdoors := preload("res://studio/outdoors.gd")
const Yard := preload("res://places/a/yard.gd")
const Sill := preload("res://studio/desktop/yard/sill.gd")
const Mark := Yard.Mark
const STATES := {
	Mark.NONE: {},
	Mark.PASSAGE: {"stage":"pass"},
	Mark.PAIR: {"stage":"promises", "left_done":false, "right_done":false},
	Mark.LEFT: {"stage":"eyes", "left_done":true, "right_done":false},
	Mark.RIGHT: {"stage":"eyes", "left_done":false, "right_done":true},
	Mark.ROOF: {"stage":"complete", "left_done":true, "right_done":true},
}

var errors := preload("res://verification/desktop_entry.gd").Errors.new()
var draws := 0


func _initialize() -> void:
	OS.add_logger(errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(errors)


func _check(condition: bool, clue: String) -> void:
	if not condition and not errors.failed:
		push_error(clue)


# Для съёмки в открытом дворе. Время дано в секундах общих часов неба.
static func pose(scene: Outdoors, mark: int, time := 240.0, arriving := false) -> void:
	var hero := {"hero_id":"1", "free":not arriving}
	var home := {"yard":{"heroes":[hero]}, "forge":true, "briefing":STATES[mark]}
	scene.present_home(home, true)
	if arriving:
		scene.set_time(time - 1.2)
		hero.free = true
		scene.present_home(home)
	scene.set_time(time)


func _atlas() -> void:
	var image := Sill.ATLAS.get_image()
	_check(image != null and image.has_mipmaps(), "При отдалении нужны уменьшенные копии рисунка")
	if image == null: return
	_check(image.get_size() == Vector2i(576, 528), "Размер рисунка должен соответствовать областям знаков")
	for source: Vector2 in [Vector2.ZERO, Sill.LEAVES, Sill.PASSAGE, Sill.LEFT, Sill.RIGHT]:
		var target := Sill.BOARD if source == Vector2.ZERO else Sill.SIGN
		var tile := image.get_region(Rect2i(source * 4, target.size * 4))
		var used := tile.get_used_rect()
		_check(used.has_area() and Rect2i(Vector2i.ZERO, tile.get_size()).grow(-4).encloses(used),
				"У каждого слоя нужен прозрачный отступ до соседнего рисунка")
		if source == Vector2.ZERO:
			_check(used.size.x >= 120 * 4 and used.size.y <= 44 * 4,
					"Опора должна сохранять длину и низкий профиль")
		elif source == Sill.LEFT or source == Sill.RIGHT:
			var center := Rect2(used).get_center() / 4.0 + target.position
			_check((center.x < 0) == (source == Sill.LEFT), "Меловая метка должна лежать на своей стороне")


func _signs() -> void:
	_check(not Sill.SIGNS.has(Mark.NONE), "Без отметки доска не должна появляться")
	_check(Sill.SIGNS[Mark.PASSAGE] == [Sill.PASSAGE], "У одиночной стрелки не должно быть листов")
	for mark in [Mark.PAIR, Mark.LEFT, Mark.RIGHT, Mark.ROOF]:
		var layers: Array = Sill.SIGNS[mark]
		_check(layers.front() == Sill.LEAVES and not layers.has(Sill.PASSAGE),
				"На обеих сторонах должны оставаться листы")
		_check(layers.has(Sill.LEFT) == STATES[mark].left_done and layers.has(Sill.RIGHT) == STATES[mark].right_done,
				"Белила должны появляться только на пройденных сторонах")


func _run() -> void:
	_atlas()
	_signs()
	var scene: Outdoors = preload("res://studio/outdoors.tscn").instantiate()
	scene.painted_yard = true
	root.add_child(scene)
	var yard: Yard = scene.get_node("Yard")
	yard.draw.connect(func(): draws += 1)
	pose(scene, Mark.NONE)
	var before := yard.get_children()
	for mark: int in STATES:
		for time in [240.0, 800.0, 2730.0]:
			var previous := draws
			pose(scene, mark, time)
			await process_frame
			_check(yard._mark == mark and draws > previous, "При смене освещения нужно перерисовать ту же отметку")
			_check(yard.threshold_weight == 0.0, "При первом показе не должно быть тени от шага")
	pose(scene, Mark.LEFT, 240.0, true)
	await process_frame
	_check(yard.threshold_weight > 0.9 and yard._mark == Mark.LEFT, "Шаг должен менять тень, сохраняя знак")
	var actor: Node2D = scene.get_node("Residents")._figures[0]
	_check(actor.is_visible_in_tree() and actor.global_position.distance_to(Sill.ANCHOR) < 32,
			"При входе герой должен оставаться рядом с доской")
	for zoom in [0.8, 1.0, 2.0]:
		scene.set_zoom(zoom)
		var plane := Transform2D(Sill.TURN, Sill.SCALE, 0, Sill.ANCHOR)
		var board := scene.transform * plane * Sill.BOARD
		_check(board.end.y < 650, "Нижняя кромка должна оставаться выше управления камерой")
	pose(scene, Mark.NONE)
	await process_frame
	_check(yard._mark == Mark.NONE and yard.threshold_weight == 0.0, "Без знаков прежняя тень должна исчезнуть")
	_check(yard.get_children() == before, "Рисунок не должен добавлять узлы на площадку")
	scene.free()
	if not errors.failed:
		print("GL_YARD_SILL_OK")
	quit(1 if errors.failed else 0)
