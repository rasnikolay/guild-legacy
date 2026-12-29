extends SceneTree

const Line := preload("res://r02/insignia/escort_result.gd")
const Art := preload("res://r02/gear/art.gd")


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var line := Line.new()
	root.add_child(line)
	var view := {"assignment_id":"7", "run_id":"7", "attempt_id":"12",
		"receipt_home":{"campaign_id":"demo", "revision":"42"},
		"route_id":7.0, "difficulty":0.0, "grant_version":4.0, "find_id":"91",
		"order":"escort", "won":true, "secured":true, "bonus_pending":false,
		"protected_hero_id":"2", "escort_failed":true, "alloy":"0", "has_find":false,
		"slots":["1", "", "2", "", ""], "members":[
			{"hero_id":"1", "name":"Ада"}, {"hero_id":"2", "name":"Ада"}]}
	if not line.present(view) or line._icon.texture != Art.material("escort_failed") or not line._who.text.contains("№2"):
		push_error("При победе с невыполненным условием должен остаться знак у точного участника.")
		quit(1)
		return
	view["find_id"] = ""
	if line.present(view) or line.visible or not line.accessibility_description.is_empty():
		push_error("Без номера выдачи одной победы недостаточно.")
		quit(1)
		return
	view.merge({"assignment_id":"9", "run_id":"9", "attempt_id":"15", "find_id":"92",
		"protected_hero_id":"1", "escort_failed":false, "alloy":"1"}, true)
	if not line.present(view) or line._icon.texture != Art.material("escort") or not line._who.text.contains("№1") or line.accessibility_description.contains("№2"):
		push_error("Новая попытка должна заменить участника и исход условия.")
		quit(1)
		return
	# All outcome fields remain valid, but the row belongs to another group.
	var stale := view.duplicate()
	stale["id"] = "7"
	if line.present(stale) or line.visible or not line.accessibility_description.is_empty():
		push_error("При несовпадении номера группы прежняя строка должна очиститься.")
		quit(1)
		return
	view.erase("escort_failed")
	if line.present(view) or line.visible or line._icon.texture != null or not line._who.text.is_empty() or not line._outcome.text.is_empty() or not line.accessibility_description.is_empty():
		push_error("Без факта об условии прежняя строка должна полностью очиститься.")
		quit(1)
		return
	print("GL_ESCORT_RESULT_OK")
	quit(0)
