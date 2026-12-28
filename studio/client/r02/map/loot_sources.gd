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


static func _available(route: Dictionary, i: int) -> bool:
	if not route.get("unlocked",false) or route.get("key","").is_empty() or not route.get("payout") is Dictionary:
		return false
	if i < 0 or i >= route.get("loot",[]).size():
		return false
	var item: Dictionary = route.loot[i]
	return not item.get("goal_key","").is_empty() and _integer(item.get("percent")) and item.percent > 0 and item.percent <= 100


# Ссылку на совпавшую вещь выдаёт адаптер. Её индекс имеет смысл только
# внутри выдачи, в которой получена ссылка. Не переносим ключ защиты.
static func compare(routes: Array, current: Dictionary, context: Dictionary) -> Dictionary:
	if context.has("ordered_pair") or not context.get("workshop",{}).is_empty() or context.get("stale",false):
		return {}
	var origin: Vector2i = context.get("protected_pair",Navigator.pair(current))
	var marked: int = context.get("protected_index",-1)
	var best := {}
	var spread := -1
	var minimum := 101
	for i in current.get("loot",[]).size():
		if not _available(current,i):
			continue
		var item: Dictionary = current.loot[i]
		var relevant: bool = marked < 0 or (origin == Navigator.pair(current) and i == marked)
		var rows := []
		var low := int(item.percent)
		var high := low
		var different := false
		for link in item.get("alternatives",[]):
			if not link is Dictionary or not _integer(link.get("index")):
				continue
			for route in routes:
				if route.id != link.get("route_id") or route.difficulty != link.get("difficulty") or route.location_id != current.location_id:
					continue
				if not _available(route,int(link.index)) or Navigator.pair(route) == Navigator.pair(current):
					continue
				var caption := terms(route.payout,route.get("risk"))
				if caption.is_empty():
					continue
				var chance := int(route.loot[int(link.index)].percent)
				var line := "%s · %d%%\n%s" % [Navigator.titled(route),chance,caption]
				rows.append(line)
				different = different or route.id != current.id
				low = mini(low,chance)
				high = maxi(high,chance)
				relevant = relevant or (origin == Navigator.pair(route) and marked == link.index)
				break
		# При одинаковой разнице показываем более редкую вещь, если цель ещё не выбрана.
		if relevant and different and (high - low > spread or (high - low == spread and low < minimum)):
			minimum = low
			best = {"index":i,"rows":rows}
			spread = high - low
	return best
