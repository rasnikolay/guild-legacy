extends RefCounted

const ItemUI := preload("res://r02/gear/item_ui.gd")

# Номер серии может сохраниться при смене попытки. Сравниваем и места, включая пустые.
static func capture(view: Dictionary, hero: String) -> Dictionary:
	if not view.get("find_retry_enabled", false) or not view.get("won", false) or view.get("bonus", false):
		return {}
	if not view.has_all(["run_id", "attempt_id", "find_id", "route_id", "difficulty", "slots"]):
		return {}
	for id in [hero, view.run_id, view.attempt_id, view.find_id]:
		if not id is String or id.is_empty():
			return {}
	if not view.slots is Array or view.slots.size() != 5 or view.slots.count(hero) != 1:
		return {}
	if view.get("find_owner_id", "") not in ["", hero] or not view.get("has_find", true):
		return {}
	return {"run_id":view.run_id, "attempt_id":view.attempt_id, "hero_id":hero, "item_id":view.find_id,
		"route_id":view.route_id, "difficulty":view.difficulty, "slots":view.slots.duplicate()}


static func matches_route(trip: Dictionary, retry: Variant) -> bool:
	if trip.is_empty() or not retry is Dictionary:
		return false
	for field in ["attempt_id", "route_id", "difficulty", "slots"]:
		if typeof(retry.get(field)) != typeof(trip.get(field)) or not trip.has(field) or retry.get(field) != trip[field]:
			return false
	return true


static func gear_problem(trip: Dictionary, view: Dictionary) -> String:
	if trip.has("stage"):
		if trip.hero_id != "1" or view.get("hero_id") != trip.hero_id or view.get("focus_id") != trip.item_id:
			return "Изменились герой или находка. Проверьте итог заново."
		return view.get("busy_reason","")
	var retry: Variant = view.get("find_retry")
	if not matches_route(trip, retry) or view.get("hero_id") != trip.hero_id:
		return "Герой или поход изменился. Откройте исходный итог заново."
	for field in ["hero_id", "run_id", "item_id"]:
		if typeof(retry.get(field)) != typeof(trip.get(field)) or not trip.has(field) or retry.get(field) != trip[field]:
			return "Изменились герой или находка. Проверьте итог заново."
	for reason in [view.get("busy_reason", ""), retry.get("reason", "")]:
		if not reason.is_empty():
			return reason
	return ""


static func comparison(view: Dictionary, trip: Dictionary) -> Dictionary:
	var data: Variant = view.get("find_compare")
	if (view.get("focus_id") != trip.item_id or not data is Dictionary or data.get("hero_id") != trip.hero_id
			or data.get("focus_id") != trip.item_id or not data.get("worn_id") is String or not data.get("items") is Array):
		return {}
	var items := {}
	for item in data.items:
		if not item is Dictionary or not item.has_all(["id","owner_id"]) or item.id == "": return {}
		if item.id in items or item.id not in [trip.item_id, data.worn_id]:
			return {}
		if item.owner_id != (trip.hero_id if item.id == data.worn_id else ""):
			return {}
		items[item.id] = item
	if not items.has(trip.item_id) or (not data.worn_id.is_empty() and not items.has(data.worn_id)):
		return {}
	return items


# Если содержимое склада изменилось, _find мог остаться на соседней строке.
# Подпись и наличие одноимённого предмета не доказывают совпадение номера.
static func selection_problem(trip: Dictionary, view: Dictionary, chosen: Dictionary, worn: Dictionary) -> String:
	var data: Dictionary = view.find_compare
	if chosen.get("id") != trip.item_id or worn.get("id","") != data.worn_id:
		return "Находка или снаряжение изменились. Откройте итог заново."
	for item in data.items:
		if not item.has_all(["basic","hp","sets","sharpen","title","owner_name"]):
			return "Не хватает сведений для сравнения. Откройте итог заново."
	if chosen.get("id") != data.worn_id and (not chosen.get("can_equip",false) or chosen.get("key","").is_empty()):
		return chosen.get("busy_reason","") if not chosen.get("busy_reason","").is_empty() else "Сейчас эту вещь надеть нельзя."
	return ""


static func summary(items: Dictionary, selected: String) -> String:
	if not items.has(selected):
		return ""
	var item: Dictionary = items[selected]
	var lines := PackedStringArray()
	for current: Dictionary in items.values():
		if not current.owner_id.is_empty():
			lines.append("Надето №%s   ·   удар %d   ·   здоровье %d" % [current.id, current.basic, current.hp])
	var stored: bool = item.owner_id.is_empty()
	if stored:
		lines.append("Если надеть №%s   ·   удар %d   ·   здоровье %d" % [selected, item.basic, item.hp])
	var offer: Dictionary = item.sharpen
	if offer.has_all(["gold", "metal", "basic", "hp"]):
		var action := "Заточить и надеть" if stored else "Заточить"
		lines.append("%s №%s   ·   удар %d   ·   здоровье %d" % [action, selected, offer.basic, offer.hp])
		lines.append("Цена · %d золота, %d металла" % [offer.gold, offer.metal])
		if offer.get("balance_after") is Dictionary:
			lines.append("Останется · %s золота, %s металла" % [offer.balance_after.gold, offer.balance_after.metal])
		elif offer.has_all(["missing_gold", "missing_metal"]):
			lines.append("Не хватает · %d золота, %d металла" % [offer.missing_gold, offer.missing_metal])
		if stored:
			lines.append("После заточки вещь останется на складе.")
	elif not offer.get("allowed", false):
		lines.append(offer.get("reason", "Заточка недоступна."))
	return "\n".join(lines)


static func details(items: Dictionary, selected: String) -> String:
	var lines := PackedStringArray(["Обычный удар по одной цели без щита · здоровье на старте"])
	var traits := {"":"нет", "group":"против группы", "shield":"против щита"}
	var blades := items.size() == 2
	for row: Dictionary in items.values():
		if row.get("issued_trait") not in traits or row.get("effective_trait") not in traits:
			blades = false
		for field in ["level","group","shielded"]:
			if typeof(row.get(field)) not in [TYPE_INT,TYPE_FLOAT] or row[field] < 0 or int(row[field]) != row[field]:
				blades = false
	var ordered := items.values()
	if items.has(selected):
		ordered.erase(items[selected])
		ordered.push_front(items[selected])
	if blades:
		lines.append("С пассивным умением героя · до поглощения")
		for blade: Dictionary in ordered:
			lines.append("№%s (+%d) · двое, цель без щита %d · один со щитом %d" % [
				blade.id, blade.level, blade.group, blade.shielded])
	for item: Dictionary in ordered:
		var marker := "Выбрано · " if item.id == selected else ""
		lines.append("%s%s · %s" % [marker, ItemUI.numbered_title(item), item.owner_name])
		if blades:
			lines.append("При выдаче · %s. Сейчас · %s." % [traits[item.issued_trait], traits[item.effective_trait]])
			if item.sets.is_empty():
				lines.append("В наборах нет")
		if not item.sets.is_empty():
			lines.append("Наборы с №%s\n%s" % [item.id, "\n".join(item.sets)])
		if item.id != selected:
			var offer: Dictionary = item.sharpen
			if offer.has_all(["gold", "metal", "basic", "hp"]):
				lines.append("Заточить №%s за %d золота, %d металла · удар %d · здоровье %d" % [
					item.id, offer.gold, offer.metal, offer.basic, offer.hp])
			if not offer.allowed:
				lines.append(offer.reason)
		lines.append("")
	return "\n".join(lines)


static func for_slot(view: Dictionary, slot: int) -> Dictionary:
	var hands: Array = view.get("ring_find_compare",[])
	if hands.size() != 2 or slot not in [12,13]: return view
	var result := view.duplicate()
	result.find_compare = hands[slot-12]
	return result
