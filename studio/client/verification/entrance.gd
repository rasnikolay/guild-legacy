extends SceneTree

const Founding := preload("res://r02/insignia/founding.tscn")
const Knight := preload("res://r02/field/knight/actor.gd")
const Idle := preload("res://r02/insignia/idle.gd")
const Residents := preload("res://places/a/residents.gd")
const Portrait := preload("res://r02/progress/portrait.gd")
const Yard := preload("res://places/a/yard.gd")
var _failed := false


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var cover := Founding.instantiate() as Control
	root.add_child(cover)
	var figure: Knight = cover.get_node("Founder")
	var shadow: Idle = cover.get_node("Shadow").get_child(0)
	var tip := figure.blade_tip()
	shadow._process(0.5)
	_expect(shadow.is_processing() and not tip.is_equal_approx(figure.blade_tip()),
		"За полсекунды должна измениться поза")
	shadow._process(1.5)
	_expect(tip.is_equal_approx(figure.blade_tip()), "За две секунды поза должна вернуться")
	cover.hide()
	_expect(not shadow.is_processing(), "Скрытая форма не должна обновляться")
	cover.free()
	_selection()
	_detail()
	if not _failed:
		print("STUDIO_ENTRANCE_OK")
	quit(1 if _failed else 0)


func _selection() -> void:
	var yard := Residents.new()
	var portrait := Portrait.new(true,false,true)
	root.add_child(yard)
	root.add_child(portrait)
	var rows := [{"hero_id":"5","free":true,"equipment":{}},
		{"hero_id":"4","free":true,"equipment":{"shapes":{"blade":"d"}}}]
	var home := {"hero_id":"4","heroes":[{"id":"4","name":"А"},{"id":"5","name":"А"}],
		"yard":{"heroes":rows}}
	yard.present(rows,true,0.0,"5")
	yard.present(rows,false,0.0,"4")
	portrait.present(home,"4")
	var index: int = yard._placements["4"]
	var model: Knight = yard._figures[index]
	_expect(yard._chosen == index and portrait._figure.visible and model._emblem == portrait._figure._emblem
		and model._blade_trim == portrait._figure._blade_trim, "Тёзки должны различаться по ID и оснащению")
	rows[1].free = false
	yard.present(rows,false,0.5,"4")
	_expect(yard._chosen == -1 and not model.visible, "Занятый герой не должен оставлять подсветку")
	portrait.free()
	yard.free()


func _detail() -> void:
	var yard := Yard.new()
	var state := {"stage":"complete","left_done":true,"right_done":true,"lesson":{"training":true},
		"signal":{"ready":true,"sweep_ids":["4"],"brace_hit_ids":["4"]}}
	yard.set_briefing(state)
	_expect(not yard._chimes, "Одного участника недостаточно")
	state["signal"].brace_hit_ids.append("5")
	yard.set_briefing(state)
	_expect(yard._chimes, "Два подтверждённых участника должны открыть деталь")
	yard.set_briefing(null)
	_expect(not yard._chimes, "При сбросе деталь должна исчезнуть")
	yard.free()


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failed = true
		push_error(message)
