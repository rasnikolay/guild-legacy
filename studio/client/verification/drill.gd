extends SceneTree

const Drill := preload("res://r02/insignia/drill.gd")
const Portrait := preload("res://r02/progress/portrait.gd")
var _board := Drill.new()
var _requests: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _view(uses: int, paid: bool) -> Dictionary:
	return {"hero_id":"1", "skills":{"guild_drill":paid, "branch":"", "secondary":"sweep",
		"mastery":{"sweep":str(uses)}, "actions":[
			{"id":"guild_drill","selected":paid,"available":not paid,"reason":"","key":"study" if not paid else ""},
			{"id":"assault","selected":false,"available":paid and uses == 12,"reason":"",
				"key":"branch" if paid else "", "sweep_pair":{"before":[5,2],"after":[5,5]}}]},
		"path":{"hero_id":"1","id":"rally","alternatives":[
			{"hero_id":"1","id":"assault","level":5,"uses":uses,"milestones":[
				{"id":"assault","level":5,"uses":12,"missing_level":0,"missing_uses":12-uses}]}]}}


func _gates() -> bool:
	_board.present(_view(11,false))
	if _board._ready_move or _board._uses.text != "Размах 11/12":
		return false
	_board.present(_view(12,false))
	_board.result.pressed.emit()
	_board.mastery.pressed.emit()
	_board.guild.pressed.emit()
	if not _board._ready_move or _board._paid or _requests != ["guild_drill"]:
		return false
	_board.present(_view(12,true))
	_board.guild.pressed.emit()
	_board.result.pressed.emit()
	return _board._paid and _requests == ["guild_drill","assault"] and _board._values[1].text == "2 → 5"


func _selection() -> bool:
	var view := _view(12,true)
	var row := {"id":"sweep","category":"secondary","selected":false}
	view.skills.actions.append(row)
	_board.present(view)
	if not _board._values[1].text.is_empty():
		return false
	view.skills.secondary = "brace_hit"
	row.selected = true
	_board.present(view)
	if _board._values[1].text != "2 → 5":
		return false
	view.skills.actions.append(row.duplicate())
	_board.present(view)
	return _board._values[1].text.is_empty()


func _reset() -> bool:
	var changed := _view(12,true)
	changed.skills.branch = "assault"
	_board.present(changed)
	_board.result.pressed.emit()
	if not _board._values[1].text.is_empty() or _requests.size() != 2:
		return false
	changed = _view(12,false)
	changed.hero_id = "2"
	changed.skills.secondary = ""
	changed.skills.actions[0].key = ""
	_board.present(changed)
	_board.guild.pressed.emit()
	if _board._ready_move or _board._uses.text.contains("/") or not _board._values[0].text.is_empty():
		return false
	_board.present({})
	return not _board.visible and _requests.size() == 2


func _run() -> void:
	root.add_child(_board)
	_board.requested.connect(func(id: String): _requests.append(id))
	if not _gates() or not _selection() or not _reset():
		push_error("Условия и сброс примерки")
		quit(1)
		return
	_board.present(_view(12,true))
	_board.mastery.grab_focus()
	if _board.result.get_node(_board.result.focus_neighbor_left) != _board.mastery:
		push_error("Возврат по нижней линии")
		quit(1)
		return
	var portrait := Portrait.new(false,true)
	root.add_child(portrait)
	portrait.present({"hero_id":"1","heroes":[{"id":"1","name":"А","level":"5"}],
		"yard":{"heroes":[{"hero_id":"1","equipment":{"shapes":{"blade":"d"}}}]}},"1")
	await process_frame
	var shadow := portrait._figure.get_parent().get_child(0)
	if not shadow.is_processing() or portrait._figure._blade_trim != portrait._figure.BLADE_TRIM.d:
		push_error("Фигура и надетый клинок")
		quit(1)
		return
	portrait.hide()
	if shadow.is_processing():
		push_error("Скрытый портрет продолжает движение")
		quit(1)
		return
	print("STUDIO_DRILL_OK")
	quit()
