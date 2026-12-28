extends SceneTree

const Goal := preload("res://r02/insignia/metal_goal.gd")
var _goal := Goal.new()


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	root.add_child(_goal)
	var item := {"id":"2","slot":0,"rank":"+0","shape":"d","owner_id":"1"}
	var home := {"hero_id":"1","heroes":[{"id":"1","name":"А"}],
		"yard":{"heroes":[{"hero_id":"1","equipment":{"shapes":{"blade":"d"}}}]}}
	item.slot = JSON.parse_string("0.0")
	_goal.present(item,home,0,2,2)
	await process_frame
	if not item.slot is float or not _goal.visible:
		push_error("Целый номер места из JSON должен открывать цель")
		quit(1)
		return
	if not _goal._wearer.visible or _goal._have != 0 or _goal._cost != 2 or not _goal._forecast.text.ends_with("+2"):
		push_error("Прогноз не должен заполнять гнёзда металла")
		quit(1)
		return
	if _goal.get_rect().size != Vector2(378,146) or _goal._wearer.get_rect().end.x >= _goal._stock.position.x:
		push_error("Портрет не должен перекрывать остаток")
		quit(1)
		return
	home.hero_id = "3"
	_goal.present(item,home,2,2)
	if _goal._wearer.visible or _goal._have != 2 or not _goal._forecast.text.is_empty():
		push_error("После смены героя прежний портрет и прогноз должны исчезнуть")
		quit(1)
		return
	item.owner_id = ""
	_goal.present(item,{},0,2)
	await process_frame
	if not _goal.visible or _goal._wearer.visible or _goal._owner.text != "На складе" or _goal._item.id != "2":
		push_error("Вещь без владельца должна сохранить номер цели")
		quit(1)
		return
	item.slot = 3
	_goal.present(item,{},0,2)
	if not _goal.visible:
		push_error("Последнее целое место должно быть доступно")
		quit(1)
		return
	for invalid in [null, false, "0", -1, 0.5, 3.1, 4, INF, NAN]:
		item.slot = invalid
		_goal.present(item,{},0,2)
		if _goal.visible or not _goal._item.is_empty():
			push_error("Некорректное место не должно показывать цель")
			quit(1)
			return
	item.slot = 0
	_goal.present(item,{},0,2)
	_goal.present({}, {}, 0, 0)
	if _goal.visible or not _goal.accessibility_name.is_empty() or not _goal._item.is_empty():
		push_error("Сброс должен убрать цель")
		quit(1)
		return
	print("STUDIO_METAL_GOAL_OK")
	quit()
