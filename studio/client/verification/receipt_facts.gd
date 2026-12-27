extends SceneTree

const Receipt := preload("res://r02/receipt/receipt.gd")


func _initialize() -> void:
	var facts := {"fatal":{"hero_id":"3", "actor_id":2, "tick":16, "threat":"flank", "phase":"opening"},
		"flank":{"contacts":1, "hp_loss":5, "blocked":2, "interrupted":0},
		"heavy":{"contacts":0, "hp_loss":0, "blocked":0, "interrupted":1}}
	var lines := Receipt._threats(facts)
	if lines.size() != 3 or not lines[0].contains("герой №3 · Обход · враг №2") or not lines[0].ends_with("шаг 16") or not lines[1].contains("потеря здоровья 5 · блок 2") or not lines[2].ends_with("сорвано атак врага 1"):
		push_error("Отчёт должен различать последний удар, потерю здоровья и сорванную атаку")
		quit(1)
		return
	if not Receipt._threats(null).is_empty():
		push_error("Старый итог не должен получать вымышленную причину")
		quit(1)
		return
	quit(0)
