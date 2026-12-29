extends RefCounted

const Main := preload("res://studio/main.gd")
const Escort := preload("res://r02/receipt/escort.gd")
const Result := preload("res://r02/insignia/escort_result.gd")
const Receipt := preload("res://r02/receipt/receipt.gd")


# Передать полный ответ report после загрузки вымышленной кампании.
# Одну и ту же страницу последовательно заполняем копиями. Команд нет.
static func check(root: Node, answer: Dictionary, hero: String, failed: bool) -> String:
	if (answer.get("ok") != true or answer.get("page") != "receipt" or answer.get("running", false)
			or not answer.get("home") is Dictionary or not answer.get("view") is Dictionary):
		return "Нужен ответ на открытие завершённого итога"
	var page: Receipt = preload("res://r02/receipt/receipt.tscn").instantiate()
	root.add_child(page)
	var view: Dictionary = answer.view.duplicate(true)
	view.receipt_home = answer.home.duplicate(true)
	var error := _check_page(page, view, hero, failed)
	page.free()
	return error


static func _check_page(page: Receipt, view: Dictionary, hero: String, failed: bool) -> String:
	var home: Dictionary = view.receipt_home
	var origin := Escort.origin(view, home)
	if (origin.get("protected_hero_id") != hero or origin.get("escort_failed") != failed
			or origin.get("find_id") != view.get("find_id") or origin.get("slots") != view.get("slots")
			or origin.has("key") or origin.has("order_key")):
		return "Ссылка должна описывать прошлую выдачу без ключа нового заказа"
	page._show_order(view, false)
	var box := page._order
	if box.get_child_count() < 2 or not box.get_child(0) is Result:
		return "Первой строкой должна быть охрана"
	var ordinary := 0
	var alloy := 0
	for label: Label in box.find_children("*", "Label", true, false):
		if label.text == "Обычная награда сохранена.":
			ordinary += 1
		if label.text.begins_with("Сплав за эту вылазку"):
			alloy += 1
	if ordinary != 1 or alloy != int(not failed):
		return "Обычная выдача и сплав должны остаться отдельными строками без дубля"
	for key in ["attempt_id", "protected_hero_id", "slots", "escort_failed", "archive", "campaign_id", "revision"]:
		var other := home.duplicate(true)
		if key in ["campaign_id", "revision"]:
			other[key] += "0"
		elif key == "archive":
			other.reports.clear()
		else:
			for row in other.reports:
				if row.id != view.run_id:
					continue
				match key:
					"attempt_id": row.attempt_id += "0"
					"protected_hero_id":
						row.protected_hero_id = "0"
						for id in view.slots:
							if id != "" and id != hero:
								row.protected_hero_id = id
								break
					"slots": row.slots.push_front(row.slots.pop_back())
					"escort_failed": row.escort_failed = not failed
		if not Escort.origin(view, other).is_empty():
			return "Связь с прежней охраной должна исчезнуть при изменении " + key
		var updated := Main._escort_at(view,origin,other)
		if key == "revision":
			var expected := origin.duplicate()
			expected.revision = other.revision
			if updated != expected:
				return "Смена зала должна разрешить перечитать ту же попытку"
		elif not updated.is_empty():
			return "Изменение попытки должно снять переход · " + key
	page._show_order(view, true)
	if box.get_child(0) is Result:
		return "Активная охрана не должна получить итог"
	var partial := view.duplicate(true)
	partial.erase("find_id")
	page._show_order(partial, false)
	if box.get_child_count() < 2 or box.get_child(0) is Result or not Escort.origin(partial, home).is_empty():
		return "Без номера выдачи нужен обычный итог без перехода"
	return ""
