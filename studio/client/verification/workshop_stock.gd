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
			or stock._rows[2] != PackedStringArray(["0","1","—"])
			or stock.accessibility_description.contains("после расхода")):
		return false
	for row in stock._rows:
		if row[2] != "—":
			return false
	other.alloy_sharpen = {"key":"","allowed":false,"reason":"Недоступно"}
	stock.present(other, other.alloy_sharpen)
	return _empty(stock)


func _run() -> void:
	var panel := Workshop.new()
	root.add_child(panel)
	var failure := ""
	if not _replacement(panel._stock):
		failure = "Смена вещи должна очистить прежний остаток и восстановить только свой"
	elif not _shortage(panel._stock):
		failure = "При нехватке сплава прежний остаток не должен переходить в другую кампанию"
	panel.free()
	if not failure.is_empty():
		push_error(failure)
		quit(1)
		return
	print("GL_WORKSHOP_STOCK_OK")
	quit(0)
