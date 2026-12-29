extends SceneTree

const Episodes := preload("res://r02/receipt/episodes.gd")
const Volley := preload("res://r02/map/volley.gd")


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var hit := {"victim_id":1, "tick":20, "actor_id":0, "action_id":5, "damage":16,
		"hp":60, "shield_loss":0, "shield":0}
	var entry := {"run_id":"8", "attempt_id":"19", "cycle":2, "members":[{"hero_id":"2", "actor_id":0, "name":"А"}],
		"battle":{"room":1, "ticks":77, "volley_hits":[hit], "volley_remaining":[{"id":1, "hp":60, "shield":36}]}}
	var source := {"id":"8", "attempt_id":"19", "cycle":2, "room":2, "last_room":entry}
	var rooms := Episodes.rooms(source)
	if rooms.size() != 1:
		_fail("Зал без прогноза должен оставаться доступен в том же повторе")
		return
	var panel := Volley.new()
	root.add_child(panel)
	panel.report(rooms[0].battle, entry.members, "Отряд", entry.attempt_id)
	if not panel._columns[1].get_parsed_text().contains("щит 36"):
		_fail("Щит после шага не должен исчезать при отсутствии прогноза")
		return
	for field in ["id", "attempt_id", "cycle", "room"]:
		var changed := source.duplicate(true)
		changed[field] = 1 if field in ["cycle", "room"] else "7"
		if not Episodes.rooms(changed).is_empty():
			_fail("Чужая запись не должна открываться · " + field)
			return
	var reply := {"tick":84, "contact_tick":92, "actor_id":2, "action_id":10,
		"by_action_id":11, "damage":3, "hp":1, "rear_loss":3}
	var receipt := {"run_id":"8", "attempt_id":"19", "room":3, "slots":["1", "", "2", "", ""],
		"battle":{"room":3, "ticks":93}, "members":[{"hero_id":"2", "actor_id":101, "facts":{"rear_reply":reply}}],
		"rear_window":{"run_id":"8", "attempt_id":"19", "room":3, "hero_id":"2", "hero_actor_id":101,
			"reply":reply.duplicate(), "reply_in_window":false, "resolved_tick":92}}
	if Episodes.rear(receipt).is_empty() or not Episodes.caption(receipt.rear_window).contains("ранее"):
		_fail("Удар до ухода должен остаться контекстом")
		return
	reply.rear_loss = 1
	if not Episodes.rear(receipt).is_empty():
		_fail("Отличающийся личный итог должен закрыть переход")
		return
	print("room_memory OK")
	quit(0)


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
