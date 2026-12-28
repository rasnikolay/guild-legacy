extends SceneTree

const Sweep := preload("res://r02/insignia/sweep_preview.gd")


func _initialize() -> void:
	var member := {"hero_id":"4", "actor_id":0, "name":"А"}
	var pair := {"hero_id":"4", "room":1, "hits":[
		{"tick":76, "actor_id":0, "action_id":5, "victim_id":2, "damage":6, "hp":0, "shield_loss":0, "shield":0},
		{"tick":76, "actor_id":0, "action_id":5, "victim_id":1, "damage":0, "hp":9, "shield_loss":3, "shield":2}]}
	if not Sweep.recorded(pair, member, 1, 77):
		_fail("Потеря одного щита должна сохранять второе попадание")
		return
	for field in ["actor_id", "action_id", "tick", "victim_id"]:
		var changed := pair.duplicate(true)
		changed.hits[1][field] += 1
		if Sweep.recorded(changed, member, 1, 100):
			_fail("Разные действия или одна цель не должны составлять пару · " + field)
			return
	if (Sweep.recorded(pair, member, 2, 77) or Sweep.recorded(pair, member, 1, 76)
			or Sweep.recorded(pair, {"hero_id":"5", "actor_id":0}, 1, 77)):
		_fail("Пара должна принадлежать выбранному герою и завершённому шагу этого зала")
		return
	print("sweep_report OK")
	quit(0)


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
