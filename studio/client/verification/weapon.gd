extends SceneTree

const Portrait := preload("res://r02/progress/portrait.gd")
const Residents := preload("res://places/a/residents.gd")
const Fighter := preload("res://r02/field/fighter.gd")
const Knight := preload("res://r02/field/knight/actor.gd")

var _failed := false


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var portrait := Portrait.new()
	var yard := Residents.new()
	var fighter := Fighter.new()
	root.add_child(portrait)
	root.add_child(yard)
	root.add_child(fighter)
	fighter.join_party(Vector2(542,316), {"hero_id":"4","slot":0}, 0, true)
	var rows := [
		{"hero_id":"5","free":true,"equipment":{"shapes":{"blade":"b"}}},
		{"hero_id":"4","free":true,"equipment":{}}
	]
	var home := {"hero_id":"4","heroes":[{"id":"4","name":"А"},{"id":"5","name":"А"}],
		"yard":{"heroes":rows}}
	for shape: String in ["a","d","a"]:
		var gear := {"wide":shape == "d","shapes":{"blade":shape}}
		rows[1].equipment = gear
		portrait.present(home,"4")
		yard.present(rows,false,0.0)
		fighter.equip(gear)
		var resident: Knight = yard._figures[yard._placements["4"]]
		for model: Knight in [portrait._figure,resident,fighter._model]:
			_expect(model.visible and model._blade_trim == Knight.BLADE_TRIM[shape]
				and model._wide == gear.wide, "Оружие должно совпадать во всех трёх сценах")
		var point := portrait._figure.transform * portrait._figure.blade_tip()
		_expect(Rect2(0,0,328,280).has_point(point), "Остриё должно оставаться в рамке")
	portrait.present(home,"5")
	_expect(not portrait._figure.visible, "Чужой выбор не должен оставлять прежнюю фигуру")
	rows.append(rows[1].duplicate(true))
	portrait.present(home,"4")
	_expect(not portrait._figure.visible, "Повтор ID не должен назначать оружие")
	quit(1 if _failed else 0)


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)
