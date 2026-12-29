extends SceneTree

const Residents := preload("res://places/a/residents.gd")
const Outdoors := preload("res://studio/outdoors.gd")
const Yard := preload("res://places/a/yard.gd")


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var scene: Outdoors = preload("res://studio/outdoors.tscn").instantiate()
	root.add_child(scene)
	var error := _transition(scene.get_node("Residents"))
	if error.is_empty():
		error = _crossing(scene)
	scene.free()
	if not error.is_empty():
		push_error(error)
		quit(1)
		return
	print("GL_YARD_TRACKS_OK")
	quit(0)


func _crossing(scene: Outdoors) -> String:
	var yard: Yard = scene.get_node("Yard")
	var lane := {"hero_id":"1", "free":true}
	var other := {"hero_id":"2", "free":false}
	var home := {"yard":{"heroes":[lane, other]}, "briefing":{"stage":"pass"}}
	scene.present_home(home, true)
	scene.set_zoom(0.8)
	if yard.threshold_weight != 0.0:
		return "Первое открытие не должно двигать тень."
	lane.free = false
	other.free = true
	scene.present_home(home)
	scene.set_time(0.4)
	var weight := yard.threshold_weight
	scene.set_zoom(2.0)
	scene.present_home(home)
	if weight <= 0.0 or yard.threshold_weight != weight:
		return "Зум и повтор снимка на паузе не должны менять фазу."
	scene.set_place(1, true)
	if yard.threshold_weight != 0.0:
		return "В другом виде нет створки."
	scene.set_time(2.0)
	scene.set_place(0, true)
	if yard.threshold_weight != 0.0:
		return "Старый уход не должен повторяться."
	lane.free = true
	other.free = false
	scene.present_home(home)
	scene.set_time(2.4)
	var approach := yard.threshold_weight
	scene.set_time(3.3)
	if approach <= 0.0 or approach >= weight or yard.threshold_weight <= approach:
		return "При возвращении кромка должна темнеть к концу шага."
	home.erase("briefing")
	scene.present_home(home)
	if yard.threshold_weight != 0.0:
		return "Без рисунка створки тень должна исчезнуть."
	return ""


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
	if not (yard.transform * yard._figures[0].position).is_equal_approx(Residents.PLACES[0]):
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
