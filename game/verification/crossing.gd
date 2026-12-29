extends SceneTree

const Battle := preload("res://features/battle/battle.tscn")
const DELTA := 1.0 / 60.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for speed in [1, 2, 4]:
		var scene = Battle.instantiate()
		root.add_child(scene)
		scene.get_node("Interface/Mute").button_pressed = true
		var issue := _cross(scene, speed)
		scene.free()
		if not issue.is_empty():
			push_error("Переход ×%d — %s" % [speed, issue])
			quit(1)
			return
	print("GL_CROSSING_OK 1 2 4")
	quit(0)


func _start(scene, number: int) -> bool:
	var encounter = ClassDB.instantiate(&"GuildBattle")
	var targets := [{"id": 1, "hp": 1, "damage": 1}]
	if not encounter.configure(10, 3, targets):
		return false
	scene.start({"encounter": number, "hero_hp": 10, "targets": targets,
			"equipped": {"wide": false}, "battle": encounter})
	# Двигаем физику по кадрам без привязки к часам машины.
	scene.set_physics_process(false)
	return true


func _cross(scene, speed: int) -> String:
	if not _start(scene, 1):
		return "не удалось начать бой"
	scene._hud.speed_requested.emit(speed)
	for i in 300:
		scene._physics_process(DELTA)
		if scene._state.finished and not scene.settling:
			break
	var hero := scene.get_node("Stage/Actors/Hero") as Node2D
	var floor_node := scene.get_node("Dungeon") as Node2D
	var old_floor := scene.get_node("PreviousDungeon") as Node2D
	var start := hero.global_position
	if not scene._state.finished or scene.settling or not _start(scene, 2):
		return "первая встреча не завершилась"
	if scene._hud._status.text != "В ПУТИ":
		return "интерфейс объявил бой до перехода"
	if not old_floor.visible or not hero.global_position.is_equal_approx(start):
		return "герой или предыдущий зал исчез при смене встречи"

	var paused := false
	for i in 600:
		if scene._tick >= 0:
			break
		var before := floor_node.position.x
		var point := hero.global_position
		if not paused and before < 640.0:
			scene._hud.speed_requested.emit(0)
			var tick: int = scene._tick
			for frame in 5:
				scene._physics_process(DELTA)
			if (tick != scene._tick or hero.global_position != point or floor_node.position.x != before
					or scene._hud._status.text != "АКТИВНАЯ ПАУЗА"):
				return "пауза не остановила переход"
			scene._hud.speed_requested.emit(speed)
			paused = true
		scene._physics_process(DELTA)
		if hero.global_position.distance_to(point) > 12.0 * speed or floor_node.position.x > before:
			return "скачок героя или обратный ход камеры"
		if old_floor.visible and not is_equal_approx(floor_node.position.x - old_floor.position.x, 1280.0):
			return "стык залов сместился"
		if scene._stage._start >= 0 or scene._state.finished:
			return "атака началась в проходе"
	if not paused or scene._tick != 0 or old_floor.visible or floor_node.position != Vector2.ZERO:
		return "камера не вернулась к бою"
	scene._physics_process(DELTA)
	if scene._stage._start != 0 or scene._hud._status.text != "БОЙ ИДЁТ":
		return "пропущен первый шаг следующего боя"
	return ""
