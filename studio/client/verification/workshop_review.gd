extends SceneTree

var panel := preload("res://r02/forge/workshop.gd").new()
var calls := []


func _initialize() -> void:
	_run.call_deferred()


func _view() -> Dictionary:
	var before := {"level":0,"effective_trait":"group","group":12,"shielded":9,"health":35}
	var after := before.duplicate()
	after.merge({"effective_trait":"shield","group":9,"shielded":13},true)
	var cost := {"id":"reforge","key":"blade","allowed":true,"hero_id":"1","hero":"Ира",
		"gold":0,"metal":0,"alloy_cost":3,"remaining":{"gold":"25","metal":"5","alloy":"0"},
		"before":before,"after":after}
	var sharpen := cost.duplicate(true)
	sharpen.merge({"id":"alloy_sharpen","key":"step","gold":3,"metal":1,"alloy_cost":1,
		"remaining":{"gold":"22","metal":"4","alloy":"2"}},true)
	sharpen.after.level = 1
	sharpen.after.effective_trait = "group"
	return {"item_id":"4","id":"4","name":"Клинок","rank":"+0","owner_id":"","sources":[],
		"plan_escort":true,"plan_mining":true,"workshop_stock":{"gold":"25","metal":"5"},"alloy":"3",
		"workshop_context":{"campaign_id":"17","revision":"33","hero_id":"1"},
		"alloy_sharpen":sharpen,"reforge":cost}


func _review(change: String) -> bool:
	calls.clear()
	panel.present(_view(),0)
	if not panel._stock.visible or panel._stock._rows[2][2] != "2" or panel._stock.focus_mode != Control.FOCUS_NONE:
		return false
	panel._tabs[1].pressed.emit()
	if panel._stock._rows[2][2] != "0":
		return false
	panel._apply.pressed.emit()
	if panel._stock.visible or calls != [{"op":"reforge_preview","key":"blade"}]:
		return false
	var view := _view()
	if change == "price":
		view.reforge.alloy_cost = 2
		view.reforge.remaining.alloy = "1"
	elif change in ["hero_id","campaign_id","revision"]:
		view.workshop_context[change] = "99"
	view.reforge.key = "fresh"
	view.reforge_offer = view.reforge.duplicate(true)
	view.reforge_offer.key = "pay"
	panel.present(view,1)
	var valid := change in ["cancel","confirm"]
	if panel._stock.visible != valid or panel._apply.disabled == valid or not panel._back.has_focus():
		return false
	if change == "confirm":
		panel._apply.pressed.emit()
		return calls.size() == 2 and calls.back() == {"op":"confirm","key":"pay"}
	if not valid:
		panel._apply.pressed.emit()
	panel.leave()
	if calls.size() != 2 or calls.back() != {"op":"cancel_reforge"}:
		return false
	panel.present(_view(),1)
	return panel._tabs[1].has_focus() and panel._offer.is_empty() and panel._stock.visible


func _run() -> void:
	root.add_child(panel)
	panel.requested.connect(func(command): calls.append(command))
	await process_frame
	for change in ["cancel","price","hero_id","campaign_id","revision","confirm"]:
		if not _review(change):
			push_error("Мастерская должна сверять расход до подтверждения · " + change)
			panel.free()
			quit(1)
			return
	panel.free()
	print("GL_WORKSHOP_REVIEW_OK")
	quit()
