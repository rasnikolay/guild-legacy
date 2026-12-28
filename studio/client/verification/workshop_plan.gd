extends "res://verification/workshop_review.gd"

const Trip := preload("res://r02/map/source_trip.gd")
var travel := []


func _prepared() -> Dictionary:
	var view := _view()
	view.owner_id = "1"
	view.workshop_stock = {"gold":"18","metal":"5"}
	view.alloy = "2"
	view.reforge.merge({"key":"","allowed":false,"remaining":null,"missing_alloy":1,"missing_gold":0,"missing_metal":0},true)
	view.sources = [{"route_id":4,"difficulty":0,"order":"mining","title":"Путь","risk":"Условие",
		"danger":"Угроза","locked_reason":"","repeat_reason":"","gold":7,"xp":40,"loot":[],"can_order":true}]
	view.pair_plan = {"campaign_id":"17","revision":"33","hero_id":"1","item_id":"4","preset":0,"name":"Первый",
		"pair":"guard","parts":[{"item_id":"5","level":0,"gold":3,"metal":1,"alloy":1},
			{"item_id":"6","level":0,"gold":3,"metal":1,"alloy":1}],
		"study":{"id":"pair_study","gold":24,"metal":3},"focus":null,
		"routes":[{"route_id":8,"difficulty":0,"grant_version":4,"gold":12,"xp":65},
			{"route_id":9,"difficulty":0,"grant_version":5,"gold":12,"xp":65}],
		"after_win":{"gold":"30","metal":"5","alloy":"2"},"after_study":{"gold":"6","metal":"2","alloy":"2"},
		"remaining":{"gold":"0","metal":"0","alloy":"0"}}
	return JSON.parse_string(JSON.stringify(view))


func _wire_preset() -> bool:
	var view := _prepared()
	for preset in [0,1,0.5,1.5,"0",null]:
		view.pair_plan.preset = preset
		var wire: Dictionary = JSON.parse_string(JSON.stringify(view))
		var offer := Trip.pair_offer(wire)
		if preset is int:
			if not wire.pair_plan.preset is float or offer.get("preset") != preset:
				return false
		elif not offer.is_empty():
			return false
	return true


func _roads() -> bool:
	var view := _prepared()
	panel.present(view,1)
	if panel._routes[0].text != "К заказу за сплавом" or not panel._apply.disabled or not panel._pair.visible:
		return false
	panel._routes[0].pressed.emit()
	if travel.size() != 1 or travel[0].source.order != "mining" or panel._pair.visible:
		return false
	view.sources[0].erase("can_order")
	panel.present(view,1)
	if not panel._routes[0].text.begins_with("Карта"):
		return false
	panel._tabs[0].pressed.emit()
	if panel._pair.visible:
		return false
	panel._tabs[1].pressed.emit()
	panel._compare.pressed.emit()
	if travel.size() != 2 or travel[1].source.get("pair_plan") != view.pair_plan or panel._pair.visible:
		return false
	view.plan_mining = false
	panel.present(view,1)
	return not panel._pair.visible and not panel._compare.visible and calls.is_empty()


func _study() -> bool:
	var view := _prepared()
	var plan := Trip.pair_offer(view)
	if plan.is_empty():
		return false
	var atlas := {"pair_plan":plan,"routes":[]}
	for option in plan.routes:
		atlas.routes.append({"id":option.route_id,"difficulty":0,"unlocked":true,"key":"open",
			"grant_version":option.grant_version,"location_id":3,"loot":[{}],"payout":{"gold":12,"xp":65},
			"tasks":[{"route_id":17-option.route_id,"difficulty":0}]})
	if not Trip.pair_routes(plan,view.workshop_context,atlas):
		return false
	var previous: Dictionary = view.workshop_context.duplicate()
	previous.merge(view.workshop_stock,true)
	var next := previous.duplicate()
	next.revision = "34"
	var updated := atlas.duplicate(true)
	updated.pair_plan.revision = next.revision
	if Trip.after_tempo(plan,previous,next,updated) != updated.pair_plan or plan.revision != "33":
		return false
	for field in ["hero_id","parts","focus","study"]:
		var other := updated.duplicate(true)
		other.pair_plan.erase(field)
		if not Trip.after_tempo(plan,previous,next,other).is_empty():
			return false
	atlas.routes[1].grant_version += 1
	if Trip.pair_routes(plan,view.workshop_context,atlas):
		return false
	var run := {"id":"81","attempt_id":"92","route_id":9,"difficulty":0,"slots":["1","","","",""],"repeat":false}
	var trip := Trip.after_departure({"pair_plan":plan},run)
	var home := {"campaign_id":"17","revision":"37","hero_id":"1","gold":"30","metal":"5"}
	var result := {"run_id":"81","attempt_id":"92","route_id":9,"difficulty":0,"slots":run.slots,"grant_version":5,"won":true}
	if not Trip.pair_result(trip,home,result):
		return false
	for field in ["attempt_id","run_id","grant_version","won","slots"]:
		var other := result.duplicate()
		other.erase(field)
		if Trip.pair_result(trip,home,other):
			return false
	trip.review_revision = home.revision
	var progress := {"hero_id":"1","pair_plan":plan.duplicate(true),"skills":{"actions":[
		{"id":"pair_study","category":"guild","available":true,"selected":false,"key":"fresh","gold":24,"metal":3}]}}
	progress.pair_plan.revision = home.revision
	progress.pair_plan.routes = []
	if not Trip.pair_action(trip,home,progress):
		return false
	for field in ["name","preset","hero_id","campaign_id","revision","parts","focus","after_win"]:
		var changed := progress.duplicate(true)
		changed.pair_plan.erase(field)
		if Trip.pair_action(trip,home,changed):
			return false
	progress.skills.actions[0].gold += 1
	return not Trip.pair_action(trip,home,progress)


func _run() -> void:
	root.add_child(panel)
	panel.requested.connect(func(command): calls.append(command))
	panel.travel.connect(func(source,id): travel.append({"source":source,"id":id}))
	await process_frame
	var ok := _wire_preset()
	if not ok:
		push_error("Номер набора из JSON должен быть целым и соответствовать вкладке")
	elif not _roads():
		ok = false
		push_error("Оба пути должны открываться отдельно без оплаты")
	elif not _study():
		ok = false
		push_error("Условия изучения должны относиться к той же попытке и набору")
	panel.free()
	if ok:
		print("GL_WORKSHOP_PLAN_OK")
	quit(0 if ok else 1)
