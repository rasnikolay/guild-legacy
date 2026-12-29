extends RefCounted

const Navigator := preload("res://r02/map/navigator.gd")


static func _integer(value: Variant) -> bool:
	return (value is int or value is float) and value >= 0 and value <= 9007199254740991 and int(value) == value


static func terms(pay: Dictionary, risk: Variant) -> String:
	if not _integer(pay.get("gold")) or not _integer(pay.get("xp")):
		return ""
	var text := "%d золота · %d опыта каждому" % [pay.gold,pay.xp]
	if risk is Dictionary and _integer(risk.get("final_shield")) and _integer(risk.get("hp_bonus_percent")):
		text += " · щит %d" % risk.final_shield
		if risk.hp_bonus_percent > 0:
			text += " · ОЗ врагов +%d%%" % risk.hp_bonus_percent
	return text


static func _available(route: Dictionary, i: int, inspect := false) -> bool:
	if not route.get("unlocked",false) or (not inspect and route.get("key","").is_empty()) or not route.get("payout") is Dictionary:
		return false
	if i < 0 or i >= route.get("loot",[]).size():
		return false
	var item: Dictionary = route.loot[i]
	return (inspect or not item.get("goal_key","").is_empty()) and _integer(item.get("percent")) and item.percent > 0 and item.percent <= 100


static func repeat_options(routes: Array, current: Dictionary, index: int, links: Array, revision: String) -> Array:
	if revision.is_empty() or not _available(current,index) or not current.repeat_reason.is_empty():
		return []
	var item: Dictionary = current.loot[index]
	var result := []
	for link in links:
		if not link is Dictionary or not _integer(link.get("index")) or link not in item.get("alternatives",[]):
			continue
		for route in routes:
			if route.id != link.get("route_id") or route.difficulty != link.get("difficulty") or route.location_id != current.location_id:
				continue
			if not _available(route,int(link.index)) or Navigator.pair(route) == Navigator.pair(current) or route.get("repeat_reason") != "":
				continue
			var target: Dictionary = route.loot[int(link.index)]
			var price := terms(route.payout,route.get("risk"))
			if price.is_empty() or target.goal_key == item.goal_key:
				continue
			var title := Navigator.titled(route)
			var line := "%s · %d%% · %s" % [title,target.percent,price]
			var left: Variant = route.payout.get("missing_after")
			if left is Dictionary and _integer(left.get("gold")) and _integer(left.get("metal")):
				line += "\nДо общей цели останется %d золота и %d металла." % [left.gold,left.metal]
			result.append({"caption":"Новая серия · " + line.get_slice("\n",0), "goal":{}, "key":target.goal_key,
				"reason":"", "revision":revision, "title":title, "link":link.duplicate(), "grant":route.get("grant_version"),
				"warning":"До находки · %s. Без привязки к набору и личного рубежа.\nПри победе · %s" % [item.name,line]})
			break
	return result


# Остаток даёт карта для одной победы. Проверяем согласованность с ценой,
# не восстанавливаем отсутствующее значение и не учитываем соседние серии.
static func balance(focus: Dictionary, pay: Dictionary) -> String:
	if focus.get("selected") == true or not focus.get("id") is String or focus.id.is_empty() or not focus.get("title") is String or focus.title.strip_edges().is_empty():
		return ""
	var after: Variant = pay.get("missing_after")
	if not after is Dictionary or not focus.get("missing") is Dictionary or not focus.get("cost") is Dictionary or not focus.get("have") is Dictionary:
		return ""
	var parts := PackedStringArray()
	for key in ["gold","metal"]:
		var left: Variant = after.get(key)
		var gain: Variant = pay.get(key)
		var need: Variant = focus.missing.get(key)
		var cost: Variant = focus.cost.get(key)
		var have: Variant = focus.have.get(key)
		if not _integer(left) or not _integer(gain) or not _integer(need) or not _integer(cost) or not _integer(have):
			return ""
		if need != maxi(0,int(cost)-int(have)) or left != maxi(0,int(need)-int(gain)):
			return ""
		if left > 0:
			parts.append(("%d золота" if key == "gold" else "%d металла") % left)
	if not parts.is_empty():
		return "Не хватит " + ", ".join(parts)
	return "Средств уже хватает" if focus.missing.gold == 0 and focus.missing.metal == 0 else "На покупку хватит"


static func _summary(route: Dictionary, chance: int, focus: Dictionary) -> Dictionary:
	var risk: Variant = route.get("risk")
	var reward := "+%d золота" % route.payout.gold
	if _integer(route.payout.get("metal")) and route.payout.metal > 0:
		reward += " · +%d металла" % route.payout.metal
	if risk is Dictionary and _integer(risk.get("final_shield")):
		reward += " · щит %d" % risk.final_shield
		if _integer(risk.get("hp_bonus_percent")) and risk.hp_bonus_percent > 0:
			reward += " · ОЗ врагов +%d%%" % risk.hp_bonus_percent
	else:
		reward += " · " + str(route.get("danger",""))
	return {"title":Navigator.titled(route),"chance":chance,"reward":reward,"balance":balance(focus,route.payout)}


# Ссылку на совпавшую вещь выдаёт адаптер. Её индекс имеет смысл только
# внутри выдачи, в которой получена ссылка. Не переносим ключ защиты.
static func compare(routes: Array, current: Dictionary, context: Dictionary) -> Dictionary:
	if context.has("ordered_pair") or not context.get("workshop",{}).is_empty() or context.get("stale",false):
		return {}
	var origin: Vector2i = context.get("protected_pair",context.get("inspect_pair",Navigator.pair(current)))
	var marked: int = context.get("protected_index",context.get("inspect_index",-1))
	var focus: Dictionary = context.focus if context.get("focus") is Dictionary else {}
	var inspect := context.has("inspect_pair") and not context.has("protected_pair")
	var best := {}
	var spread := -1
	var minimum := 101
	for i in current.get("loot",[]).size():
		if not _available(current,i,inspect):
			continue
		var item: Dictionary = current.loot[i]
		var relevant: bool = marked < 0 or (origin == Navigator.pair(current) and i == marked)
		var rows := []
		var prices := []
		var low := int(item.percent)
		var high := low
		var different := false
		for link in item.get("alternatives",[]):
			if not link is Dictionary or not _integer(link.get("index")):
				continue
			for route in routes:
				if route.id != link.get("route_id") or route.difficulty != link.get("difficulty") or route.location_id != current.location_id:
					continue
				if not _available(route,int(link.index),inspect) or Navigator.pair(route) == Navigator.pair(current):
					continue
				var caption := terms(route.payout,route.get("risk"))
				if caption.is_empty():
					continue
				var chance := int(route.loot[int(link.index)].percent)
				var line := "%s · %d%%\n%s" % [Navigator.titled(route),chance,caption]
				rows.append(line)
				if not focus.is_empty():
					prices.append(_summary(route,chance,focus))
				different = different or route.id != current.id
				low = mini(low,chance)
				high = maxi(high,chance)
				relevant = relevant or (origin == Navigator.pair(route) and marked == link.index)
				break
		# При одинаковой разнице показываем более редкую вещь, если цель ещё не выбрана.
		if relevant and (different or (context.has("inspect_pair") and not rows.is_empty())) and (high - low > spread or (high - low == spread and low < minimum)):
			minimum = low
			best = {"index":i,"rows":rows}
			if not prices.is_empty() and _integer(current.payout.get("gold")):
				prices.push_front(_summary(current,int(item.percent),focus))
				if prices.any(func(row): return not row.balance.is_empty()):
					best.prices = prices
			spread = high - low
	return best
