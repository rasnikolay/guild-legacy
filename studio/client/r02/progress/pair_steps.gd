extends RefCounted

# Цена мастерской относится к одной вещи. Обычная заточка пары нужна
# только для сверки номеров вещей, которым ещё требуется первая ступень.
static func choice(steps: Dictionary, id: String) -> Dictionary:
	for row in steps.get("choices", []):
		if row is Dictionary and row.get("item_id") == id:
			return row
	return {}


static func current(steps: Dictionary, home: Dictionary) -> bool:
	for field in ["campaign_id", "revision", "hero_id"]:
		if not steps.get(field) is String or steps[field].is_empty() or steps[field] != home.get(field):
			return false
	return home.get("gold") is String and home.get("metal") is String and steps.get("alloy") is String


static func index_of(group: Dictionary, steps: Dictionary) -> int:
	if group.get("preset") == steps.get("preset") and group.get("name") == steps.get("name"):
		for i in group.choices.size():
			if group.choices[i].id == steps.get("pair"):
				return i
	return -1


static func available(view: Dictionary, home: Dictionary) -> bool:
	if not view.get("pair_steps") is Dictionary or not view.get("pairs_enabled", false):
		return false
	var steps: Dictionary = view.pair_steps
	if (not current(steps,home) or steps.hero_id != view.get("hero_id") or steps.get("pair") != "guard"
			or not steps.get("item_id") is String or steps.item_id.is_empty() or (steps.get("preset") != 0 and steps.get("preset") != 1)
			or not steps.get("parts") is Array or steps.parts.size() != 2 or not steps.get("choices") is Array
			or not view.get("pairs") is Array or view.pairs.size() != 2 or not steps.has("focus")):
		return false
	var group: Dictionary = view.pairs[int(steps.preset)]
	if not group.get("choices") is Array or group.choices.size() > 3:
		return false
	var focus: Dictionary = view.focus if view.get("focus") is Dictionary else {}
	if steps.focus != null and (not steps.focus is Dictionary or steps.focus.get("id","") != focus.get("id")):
		return false
	if steps.focus == null and not focus.is_empty():
		return false
	var index := index_of(group, steps)
	if index < 0:
		return false
	var pair: Dictionary = group.choices[index]
	if (not pair.get("item_ids") is Array or pair.item_ids.size() != 2 or not pair.get("items") is Array
			or pair.items.size() != 2 or not pair.get("sharpen") is Dictionary):
		return false
	var eligible := []
	var seen := [steps.item_id]
	for part in steps.parts:
		if not part is Dictionary or not part.get("item_id") is String or part.item_id.is_empty() or part.item_id in seen:
			return false
		seen.append(part.item_id)
		var pos: int = pair.item_ids.find(part.item_id)
		if pos < 0 or not pair.items[pos] is String or pair.items[pos].is_empty() or not (part.get("level") is int or part.get("level") is float):
			return false
		if part.level == 0:
			eligible.append(part.item_id)
	if not pair.sharpen.get("item_ids") is Array or eligible.size() != pair.sharpen.item_ids.size() or not eligible.all(func(id): return id in pair.sharpen.item_ids):
		return false
	for row in steps.choices:
		if not row is Dictionary or row.get("item_id") not in eligible or not row.get("remaining") is Dictionary:
			return false
		eligible.erase(row.item_id)
		for field in ["gold","metal","alloy"]:
			if not (row.get(field) is int or row.get(field) is float) or not row.remaining.get(field) is String:
				return false
		if not row.has("focus") or (row.focus == null) != (steps.focus == null) or (row.focus != null and (not row.focus is Dictionary or row.focus.get("id","") != focus.get("id"))):
			return false
	return true


static func same(trip: Dictionary, home: Dictionary) -> bool:
	return (not trip.get("stale",false) and current(trip.steps,home)
		and home.gold == trip.gold and home.metal == trip.metal)


static func bag_key(trip: Dictionary, home: Dictionary, view: Dictionary) -> String:
	if home.get("storage_hold",false) or not same(trip,home) or view.get("hero_id",home.hero_id) != trip.steps.hero_id:
		return ""
	for row in view.get("rows",[]):
		if (row.get("id") == trip.id and row.get("owner_id") == trip.steps.hero_id
				and row.get("rank") == "+0" and row.get("can_forge") == true and row.get("key") is String):
			return row.key
	return ""


static func _stock(trip: Dictionary, home: Dictionary, view: Dictionary) -> bool:
	return (same(trip,home) and view.get("pair_steps") == trip.steps
		and view.get("item_id") == trip.id and view.get("owner_id") == trip.steps.hero_id
		and view.get("alloy") == trip.steps.alloy and view.get("workshop_stock") == {"gold":trip.gold,"metal":trip.metal})


static func matches_price(trip: Dictionary, home: Dictionary, view: Dictionary) -> bool:
	if not _stock(trip,home,view) or view.get("rank") != "+0":
		return false
	var price := choice(trip.steps,trip.id)
	var row: Dictionary = view.get("alloy_sharpen",{})
	return (not price.is_empty() and row.get("allowed") == true and not row.get("key","").is_empty()
		and row.get("gold") == price.gold and row.get("metal") == price.metal
		and row.get("alloy_cost") == price.alloy and row.get("remaining") == price.remaining)


static func paid(trip: Dictionary, home: Dictionary, view: Dictionary, offer: Dictionary) -> Dictionary:
	if (offer.get("id") != "alloy_sharpen" or offer.get("key","").is_empty()
			or view.get("confirmed_token") != offer.key or view.get("rank") != "+1"
			or not view.get("pair_steps") is Dictionary or not view.pair_steps.get("choices") is Array):
		return {}
	var price := choice(trip.steps,trip.id)
	if price.is_empty():
		return {}
	var next := trip.duplicate(true)
	next.gold = price.remaining.gold
	next.metal = price.remaining.metal
	next.steps.alloy = price.remaining.alloy
	next.steps.focus = price.focus
	next.steps.revision = str(int(trip.steps.revision) + 1)
	for part in next.steps.parts:
		if part.item_id == trip.id:
			part.level = 1.0 if part.level is float else 1
	# Новые цены получаем из ответа и затем сверяем с развитием.
	next.steps.choices = view.pair_steps.choices.duplicate(true)
	return next if _stock(next,home,view) else {}
