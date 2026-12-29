extends "res://verification/assistance.gd"


func _initialize() -> void:
	_open.call_deferred()


func _open() -> void:
	var page = preload("res://r02/receipt/receipt.tscn").instantiate()
	root.add_child(page)
	var view := _report()
	var totals := {"hero_hp":14,"damage_taken":1,"interrupted":0,"blocked":0,
		"brace_blocked":0,"useful":{},"mastery":{},"xp":1}
	view.battle.merge(totals)
	view.battle.reason = "Итог зала"
	view.battle.advice = ""
	view.briefing.text = "Двор"
	for member in view.members:
		member.merge(totals)
	for mode in ["auto","manual","other"]:
		view.manual_report = mode != "auto"
		if mode == "other":
			view.receipt_home.reports[0].attempt_id = "9"
		page.present(view)
		var line = page._assistance
		if (line.visible != (mode == "manual") or line.get_index() != page._chapter_text.get_index() + 1
				or line.focus_mode != Control.FOCUS_NONE or line._caption.text.is_empty() == line.visible):
			push_error("Заметка относится только к открытому итогу · " + mode)
			quit(1)
			return
	print("GL_ASSISTANCE_ENTRY_OK")
	quit(0)
