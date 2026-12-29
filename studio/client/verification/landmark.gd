extends SceneTree

const Landmark := preload("res://r02/landscapes/landmark.gd")
const Near := preload("res://r02/landscapes/near.gd")
const Terrain := preload("res://r02/insignia/terrain.gd")
var _failed := false


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var map := Terrain.new()
	var field := Near.new()
	root.add_child(map)
	root.add_child(field)
	# JSON numbers, the same representative place and the same arena.
	var base := {"id":4.0, "location_id":10.0, "scene_id":4.0, "battle_id":4.0,
			"difficulty":0.0, "condition":"normal", "grant_version":2.0, "unlocked":true}
	var other := base.duplicate()
	other.id = 10.0
	other.grant_version = 7.0
	for row: Dictionary in [base, other, base]:
		map.present([base], 0, [], row)
		field.place(4, false, _frame(row))
		_expect(Landmark.harbor_task(map._departure) == row.id
				and field._sign.visible and field._task == row.id and field._scene == 4,
				"При смене выхода карта и поле должны менять только оттиск в общей сцене")
	_reject_missing(map, field, other)
	map.free()
	field.free()
	quit(1 if _failed else 0)


func _frame(row: Dictionary) -> Dictionary:
	return {"route_id":row.id, "room":1.0, "location_id":row.location_id,
			"scene_id":row.scene_id, "battle_id":row.battle_id, "difficulty":row.difficulty,
			"condition":row.condition, "grant_version":row.grant_version,
			"run":{"id":str(int(row.id) + 100), "cycle":1.0, "room":1.0, "route_id":row.id,
					"scene_id":row.scene_id, "difficulty":row.difficulty, "condition":row.condition,
					"goal_selected":true}}


func _reject_missing(map: Terrain, field: Near, row: Dictionary) -> void:
	map.present([row], 0, [], row)
	var locked := row.duplicate()
	locked.unlocked = false
	map.present([row], 0, [], locked)
	_expect(Landmark.harbor_task(map._departure) < 0, "Закрытый выбор должен убрать оттиск")
	for key in ["route_id", "location_id", "scene_id", "battle_id", "difficulty", "condition", "grant_version"]:
		var frame := _frame(row)
		frame.erase(key)
		field.place(4, false, frame)
		_expect(not field._sign.visible, "Без поля %s сцена не должна подменять ключ" % key)
	for key in ["route_id", "difficulty", "scene_id", "condition"]:
		var frame := _frame(row)
		field.place(4, false, frame)
		frame.run.erase(key)
		field.place(4, false, frame)
		_expect(not field._sign.visible and field._task == -1 and not field._assigned,
				"Смена группы без поля %s должна убрать оттиск и цель" % key)
	var conflict := _frame(row)
	conflict.run.route_id = 4.0
	field.place(4, false, conflict)
	_expect(not field._sign.visible, "Чужая группа в том же зале не должна получать оттиск")
	var stale := row.duplicate()
	stale.grant_version = 2.0
	field.place(4, false, _frame(stale))
	_expect(not field._sign.visible and Landmark.harbor_task(stale) < 0,
			"Подмена версии не должна сохранять оттиск на карте и в бою")


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)
