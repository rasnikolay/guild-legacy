extends SceneTree

const Share := preload("res://r02/insignia/share.gd")


func _initialize() -> void:
	var badge := Share.new()
	var ok := _changes_source(badge)
	badge.free()
	if not ok:
		push_error("Строка вклада должна сбрасывать прежнюю выдачу при смене источника")
		quit(1)
		return
	print("share_source OK")
	quit(0)


func _changes_source(badge: Share) -> bool:
	var group := {"slots":["1", "", "", "", ""], "names":["А"], "gold":6}
	var fact := {"expected_gold":"6", "assignment_id":"81", "status":"done", "gold":"6", "metal":"2"}
	var focus := {"distribution":{"groups":[group, {}]}, "contribution":{"groups":[fact, {}]}}
	if not badge.tracked(focus, 0) or not badge._credited or not badge.caption.contains("2 металла"):
		return false
	fact.metal = null
	if not badge.tracked(focus, 0) or not badge.caption.contains("золото 6 · металл неизвестен"):
		return false
	# Same forecast, new assignment, no receipt yet.
	group.slots[0] = "2"
	group.names[0] = "Б"
	focus.contribution.groups[0] = {"expected_gold":"6", "assignment_id":"82", "status":"unknown"}
	if not badge.tracked(focus, 0) or badge.names != "Б" or badge._credited or badge.caption != "Нет подтверждения":
		return false
	return (not badge.tracked({}, 0) and not badge.visible and badge.caption.is_empty()
			and badge.names.is_empty() and badge._emblems.is_empty())
