extends SceneTree

const Workshop := preload("res://r02/forge/workshop.gd")
const Stock := preload("res://r02/insignia/workshop_stock.gd")


func _initialize() -> void:
	_run.call_deferred()


# Two identically named blades at successive levels, as read from JSON.
func _view(second := false) -> Dictionary:
	var id := "10" if second else "9"
	var level := 1 if second else 0
	var before := {"level":level, "effective_trait":"group", "group":12, "shielded":9, "health":35}
	var after := before.duplicate()
	after.level = level + 1
	var view := {"id":id, "item_id":id, "name":"Клинок", "rank":"+%d" % level,
		"owner_id":"", "plan_escort":true, "plan_mining":true, "sources":[],
		"workshop_context":{"campaign_id":"17","revision":"33","hero_id":"1"},
		"workshop_stock":{"gold":"10","metal":"1"}, "alloy":"1",
		"alloy_sharpen":{"id":"alloy_sharpen", "key":"step-" + id, "allowed":true,
			"hero":"А", "hero_id":"1", "before":before, "after":after,
			"gold":4 if second else 3, "metal":1, "alloy_cost":1,
			"remaining":{"gold":"6" if second else "7","metal":"0","alloy":"0"}}}
	return JSON.parse_string(JSON.stringify(view))


func _empty(stock: Stock) -> bool:
	return (not stock.visible and stock._rows.is_empty() and stock._number.is_empty()
			and stock.accessibility_description.is_empty())


func _replacement(stock: Stock) -> bool:
	var a := _view()
	var b := _view(true)
	stock.present(a, a.alloy_sharpen)
	if (not stock.visible or stock._number != "№9" or stock._rows.size() != 3
			or stock._rows[0] != PackedStringArray(["10","3","7"])):
		return false
	stock.present({}, {})
	if not _empty(stock):
		return false
	stock.present(b, a.alloy_sharpen)
	if not _empty(stock):
		return false
	stock.present(b, b.alloy_sharpen)
	if (not stock.visible or stock._number != "№10" or stock._rows.size() != 3
			or stock._rows[0] != PackedStringArray(["10","4","6"])
			or stock.accessibility_description.contains("№9")):
		return false
	stock.present(a, a.alloy_sharpen)
	return stock.visible and stock._number == "№9" and stock._rows[0][2] == "7"


func _shortage(stock: Stock) -> bool:
	var first := _view()
	stock.present(first, first.alloy_sharpen)
	var other := _view()
	other.workshop_context.campaign_id = "18"
	other.alloy = "0"
	other.alloy_sharpen.merge({"allowed":false,"key":"","remaining":null,
		"missing_gold":0,"missing_metal":0,"missing_alloy":1}, true)
	stock.present(other, other.alloy_sharpen)
	if (not stock.visible or stock._rows.size() != 3
			or stock._headings[2] != "Нехватка" or stock._rows[2] != PackedStringArray(["0","1","1"])
			or not stock.accessibility_description.contains("не хватает 1")
			or stock.accessibility_description.contains("после расхода")):
		return false
	other.alloy_sharpen.erase("missing_metal")
	stock.present(other, other.alloy_sharpen)
	if not stock.visible or stock._headings[2] != "Остаток" or stock.accessibility_description.contains("не хватает"):
		return false
	for row in stock._rows:
		if row[2] != "—":
			return false
	other.alloy_sharpen = {"key":"","allowed":false,"reason":"Недоступно"}
	stock.present(other, other.alloy_sharpen)
	return _empty(stock)


func _wide_balance(panel: Workshop) -> bool:
	const MAXIMUM := "18446744073709551615"
	var view := _view()
	view.workshop_stock = {"gold":MAXIMUM, "metal":MAXIMUM}
	view.alloy = MAXIMUM
	view.alloy_sharpen.remaining = {"gold":"18446744073709551612",
		"metal":"18446744073709551614", "alloy":"18446744073709551614"}
	panel.present(view, 0)
	var text: String = panel._body.text
	if (not _empty(panel._stock) or text.count(MAXIMUM) != 3
			or not text.contains("Останется · золото 18446744073709551612, металл 18446744073709551614, сплав 18446744073709551614")):
		return false
	panel.present(_view(), 0)
	return panel._stock.visible and not panel._body.text.contains(MAXIMUM)


func _placement(panel: Workshop) -> bool:
	var box: Rect2 = panel._stock.get_rect()
	# The host uses a fixed canvas with uniform stretch at both resolutions.
	return (box == Rect2(40, 480, 358, 132)
			and panel._routes[1].get_rect().end.y < box.position.y
			and box.end.y < panel._apply.position.y and box.end.x < panel._body.position.x
			and panel._stock.mouse_filter == Control.MOUSE_FILTER_IGNORE)


func _pair(panel: Workshop) -> bool:
	var strip := preload("res://r02/insignia/workshop_pair.gd").new()
	panel.add_child(strip)
	strip.position = Vector2(40,624)
	var plan: Dictionary = JSON.parse_string(JSON.stringify({
		"campaign_id":"17","revision":"33","hero_id":"1","item_id":"8","preset":0,"pair":"guard",
		"parts":[{"item_id":"12","level":0,"gold":3,"metal":1,"alloy":1},
			{"item_id":"13","level":0,"gold":3,"metal":1,"alloy":1}],
		"study":{"id":"pair_study","gold":24,"metal":3},
		"routes":[{"route_id":8,"difficulty":0,"grant_version":5,"gold":12,"xp":65},
			{"route_id":9,"difficulty":0,"grant_version":5,"gold":12,"xp":65}],
		"after_win":{"gold":"30","metal":"5","alloy":"2"},
		"after_study":{"gold":"6","metal":"2","alloy":"2"},
		"remaining":{"gold":"0","metal":"0","alloy":"0"}}))
	for change in ["item","price","reward","balance","reset"]:
		strip.present(plan)
		if (not strip.visible or not strip.accessibility_description.contains("№12 и №13 · при победе +12")
				or not strip.accessibility_description.contains("Каждая заточка · золото 3, металл 1, сплав 1")
				or not strip.accessibility_description.contains("После трат · золото 0, металл 0, сплав 0")
				or strip.get_rect().intersects(panel._apply.get_rect())
				or strip.get_rect().intersects(panel._stock.get_rect())):
			return false
		var changed: Dictionary = plan.duplicate(true)
		match change:
			"item": changed.parts[1].item_id = "12"
			"price": changed.parts[1].metal = 2
			"reward": changed.routes[1].gold = 7
			"balance": changed.remaining.erase("alloy")
			"reset": changed.clear()
		strip.present(changed)
		if strip.visible or not strip.accessibility_description.is_empty():
			return false
	return true


func _run() -> void:
	var panel := Workshop.new()
	root.add_child(panel)
	if "pair" in OS.get_cmdline_user_args():
		var ok := _pair(panel)
		panel.free()
		if ok:
			print("GL_WORKSHOP_PAIR_OK")
		else:
			push_error("Строка связки должна отличать две вещи и скрываться без общей цены и награды")
		quit(0 if ok else 1)
		return
	var failure := ""
	if not _replacement(panel._stock):
		failure = "Смена вещи должна очистить прежний остаток и восстановить только свой"
	elif not _shortage(panel._stock):
		failure = "При нехватке сплава прежний остаток не должен переходить в другую кампанию"
	elif not _wide_balance(panel):
		failure = "Длинные суммы должны целиком перейти в штатный текст и исчезнуть при возврате"
	elif not _placement(panel):
		failure = "Запас должен помещаться между путями и действием без перекрытия описания"
	panel.free()
	if not failure.is_empty():
		push_error(failure)
		quit(1)
		return
	print("GL_WORKSHOP_STOCK_OK")
	quit(0)
