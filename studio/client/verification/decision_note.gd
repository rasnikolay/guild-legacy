extends SceneTree

const Decisions := preload("res://r02/receipt/decisions.gd")
const Page := preload("res://r02/receipt/receipt.tscn")


func _saved() -> Dictionary:
	return {"won":true, "attempt_id":"5", "slots":["1","2","","",""],
		"members":[{"hero_id":"1"}, {"hero_id":"2", "useful":{"cover":0}, "mastery":{"cover":0},
		"facts":{"secondary":"sweep","belt":[1,2,4,0,0],"sunder_equipped":false},
		"mastery_reason":{"cover":"single_target"}}]}


func _note() -> bool:
	var report := _saved()
	var page := Page.instantiate()
	root.add_child(page)
	page._attempt = report
	var member: Dictionary = report.members[1]
	var result := true
	for goal in ["warden", "rally"]:
		page._attempt.until_personal = {"hero_id":"2","id":goal}
		var line: String = page._skill_note(member, report.members)
		result = result and line.contains("полезных применений нет") and line.contains("одна цель")
	member.erase("mastery_reason")
	var plain: String = page._skill_note(member, report.members)
	page.free()
	return result and plain.contains("полезных применений нет") and not plain.contains("одна цель")


func _selection() -> bool:
	var row := {"facts":{"secondary":"sweep","belt":[1,2,5,0,0],"sunder_equipped":true},
		"useful":{"sunder":0,"cover":0,"brace_hit":0},"mastery":{"sunder":0,"cover":0,"brace_hit":0}}
	if (not Decisions.skill_note(row,"sunder").contains("полезных применений нет")
			or not Decisions.skill_note(row,"cover").contains("не был выбран")):
		return false
	row.facts.sunder_equipped = false
	if not Decisions.skill_note(row,"sunder").is_empty():
		return false
	row.facts.erase("belt")
	if not Decisions.skill_note(row,"brace_hit").is_empty():
		return false
	row.facts.reserve = "brace_hit"
	if not Decisions.skill_note(row,"brace_hit").begins_with("Резерв"):
		return false
	row.facts.belt = [1,2,3,0,0]
	return Decisions.skill_note(row,"brace_hit").is_empty()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not _note() or not _selection():
		quit(1)
		return
	print("GL_DECISION_NOTE_OK")
	quit(0)
