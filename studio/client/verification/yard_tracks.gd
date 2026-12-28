extends SceneTree

const Residents := preload("res://places/a/residents.gd")


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var yard := Residents.new()
	root.add_child(yard)
	var error := _transition(yard)
	yard.free()
	if not error.is_empty():
		push_error(error)
		quit(1)
		return
	print("GL_YARD_TRACKS_OK")
	quit(0)


func _transition(yard: Residents) -> String:
	var hero := {"hero_id":"1", "free":true, "equipment":{}}
	yard.present([hero], true, 0.0, "1")
	if not yard._arrivals.is_empty() or not yard._departures.is_empty():
		return "Начальный снимок не должен создавать движение."
	hero.free = false
	yard.present([hero], false, 1.0)
	for n in 4:
		var now := 1.1 + n * Residents.WALK * 0.25
		yard.seek(now, Vector3.ONE, 0.0)
		yard.present([hero], false, now)
		yard.seek(now, Vector3.ONE, 0.0)
		if yard._departures.get(0) != 1.0 or yard._figures[0].visible:
			return "Повтор снимка не должен начинать уход заново."
		for j in 4:
			var age := Residents._print_age(yard._time - 1.0, j)
			if (age >= 0.0 and age < 1.0) != (j <= n):
				return "Отпечатки должны проявляться в порядке шагов."
	hero.free = true
	yard.present([hero], false, 2.5, "1")
	yard.seek(2.5, Vector3.ZERO, 0.0)
	if not yard._departures.is_empty() or yard._figures[0]._action != "walk":
		return "Возврат должен сразу заменить следы ухода."
	yard.seek(4.0, Vector3.ZERO, 0.0)
	if yard._figures[0].position != Residents.PLACES[0]:
		return "После шага герой должен стоять на своём месте."
	hero.hero_id = "4"
	hero.free = false
	yard.present([hero], false, 4.1)
	if not yard._departures.is_empty() or not yard._arrivals.is_empty():
		return "Новый герой на том же месте не должен наследовать движение."
	hero.free = true
	yard.present([hero], true, 0.0)
	if not yard._arrivals.is_empty():
		return "Смена кампании не должна создавать возвращение."
	return ""
