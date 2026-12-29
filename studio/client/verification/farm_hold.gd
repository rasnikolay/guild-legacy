extends SceneTree

const Dispatch := preload("res://studio/chapters/dispatch.gd")

class Board extends Control:
	var home := {"farm_hold":true,"farms":[{"hero":1,"next_at_ms":0}]}
	var _panel := "Farms"
	var modal := {"visible":true,"sheet":Control.new()}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var page := Board.new()
	root.add_child(page)
	page.add_child(page.modal.sheet)
	var list := Control.new()
	list.name="List"
	page.modal.sheet.add_child(list)
	var rows := Control.new()
	rows.name="Rows"
	list.add_child(rows)
	var timer := Label.new()
	timer.name="Timer1"
	rows.add_child(timer)
	var stop := Button.new()
	stop.name="Stop1"
	rows.add_child(stop)
	for reason in ["space","item_ids"]:
		page.home.farm_hold_reason=reason
		var dispatch := Dispatch.new()
		dispatch.tick(page)
		var message := dispatch.hold_note(page.home)
		var ids: bool=reason=="item_ids"
		if not stop.disabled or ("номеров" in timer.text)!=ids or ("номеров" in message)!=ids or ("сумке" in message)==ids:
			quit(1)
			return
	print("GL_FARM_HOLD_OK")
	quit(0)
