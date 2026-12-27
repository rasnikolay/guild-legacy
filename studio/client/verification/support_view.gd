extends SceneTree

const Fight := preload("res://r02/fight/fight.gd")

func _initialize() -> void:
	var fight := Fight.new()
	var heroes := []
	for actor in [0, 101, 102]:
		heroes.append({"hero_id":str(actor + 1), "actor_id":actor, "slot":heroes.size(), "build":{},
			"hp":12, "max_hp":30, "selected":1, "cooldown_ticks":8, "secondary_ticks":14, "brace_remaining":0})
	var event := {"kind":"started", "attack":"mend", "action_id":5, "actor_id":101, "target_id":0,
		"victim_id":0, "victim_ids":[0], "tick":60, "contact_tick":76}
	var view := {"tick":72,"hero_hp":12,"hero_max":30,"selected":1,"finished":false,"heroes":heroes,
		"targets":[{"id":1,"hp":28,"max_hp":50,"shield":0,"max_shield":0}],"windups":[event],"events":[event]}
	if not fight._valid_view(view, []):
		push_error("При входе в замах должен приниматься союзник с номером 0")
		quit(1)
		return
	view.windups = []
	event.kind = "interrupted"
	if not fight._valid_view(view, []):
		push_error("Отмена лечения не должна завершать наблюдение")
		quit(1)
		return
	view.tick = 76
	event.merge({"kind":"heal", "restored":3, "hp":15, "tick":76}, true)
	var other := event.duplicate()
	other.merge({"target_id":102, "victim_id":102, "restored":2}, true)
	view.events = [event, other]
	if not fight._valid_view(view, []):
		push_error("Два адресата одного лечения должны приниматься вместе")
		quit(1)
		return
	event.restored = 0
	event.reason = "full_hp"
	view.events = [event]
	if not fight._valid_view(view, []):
		push_error("Нулевое восстановление должно завершать действие без ошибки")
		quit(1)
		return
	event.target_id = 1
	event.victim_id = 1
	if fight._valid_view(view, []):
		push_error("Лечение не должно принимать номер противника")
		quit(1)
		return
	fight.free()
	quit(0)
