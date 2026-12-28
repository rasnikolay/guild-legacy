extends RefCounted


# Указатель из итога не содержит ключей действия. На складе нужен свежий ключ той же вещи.
static func from_report(view: Dictionary, home: Dictionary) -> Dictionary:
	var link: Variant = view.get("workshop_find")
	if (not link is Dictionary or link.get("mode") != 0 or view.get("has_find") != true
			or view.get("secured") != true or view.get("alloy") != "1" or view.get("bonus_pending") != false
			or view.get("order") not in ["mining","escort","blueprint"] or view.get("bonus",false)
			or view.get("set_target") is Dictionary):
		return {}
	for field in ["campaign_id","revision","hero_id","run_id","attempt_id","item_id","rank"]:
		if not link.get(field) is String or link[field].is_empty():
			return {}
	if (link.item_id != view.get("find_id") or link.get("owner_id") not in ["",link.hero_id]
			or link.owner_id != view.get("find_owner_id") or link.run_id != view.get("run_id")
			or link.attempt_id != view.get("attempt_id") or not same_find(link,home)):
		return {}
	return link.duplicate(true)


static func same_find(link: Dictionary, home: Dictionary) -> bool:
	return (link.campaign_id == home.get("campaign_id") and link.hero_id == home.get("hero_id")
		and link.revision == home.get("revision") and home.get("reports",[]).any(
			func(row): return row.get("id") == link.run_id and row.get("attempt_id") == link.attempt_id))


# Сравнение из кузницы действует только для той же выдачи карты.
static func current(trip: Dictionary, offer: Variant, home: Dictionary, routes: Array) -> bool:
	if not offer is Dictionary or trip.get("workshop") != offer or not offer.get("routes") is Array or offer.routes.size() != 2:
		return false
	for field in ["item_id","owner_id","hero_id","rank","revision"]:
		if not offer.get(field) is String:
			return false
	if offer.hero_id != home.get("hero_id") or offer.hero_id != trip.get("hero_id") or offer.item_id != trip.get("item_id") or offer.revision != home.get("revision"):
		return false
	var seen := []
	for option in offer.routes:
		if option.get("order") not in ["","mining"] or option.order in seen:
			return false
		seen.append(option.order)
		if not routes.any(func(row): return row.unlocked and not row.key.is_empty() and matches(row,option)):
			return false
	return true


static func command(request: Dictionary, trip: Dictionary, offer: Dictionary, home: Dictionary, routes: Array) -> Dictionary:
	if not trip.has("workshop") or request.op not in ["orders","depart"]:
		return request
	if not current(trip,offer,home,routes):
		return {}
	var checked := request.duplicate()
	checked.revision = offer.revision
	return checked


static func matches(row: Dictionary, option: Dictionary) -> bool:
	return row.id == option.get("route_id") and row.difficulty == option.get("difficulty") and row.has("grant_version") and row.grant_version == option.get("grant_version")


# Esc использует исходный контекст. Для отчёта запоминаем только тот
# способ, которому соответствует фактическое назначение.
static func after_departure(source: Dictionary, run: Dictionary) -> Dictionary:
	var trip := source.duplicate(true)
	if not trip.has("workshop"):
		return trip
	for option in trip.workshop.routes:
		if option.route_id != run.get("route_id") or option.difficulty != run.get("difficulty") or option.order != run.get("order",""):
			continue
		if option.order == "":
			trip.regular = true
			trip.tab = "sharpen"
		return trip
	return {}


static func can_return(trip: Dictionary, row: Dictionary, home: Dictionary) -> bool:
	if row.id != trip.item_id or not row.can_forge or home.get("hero_id") != trip.hero_id:
		return false
	if trip.has("workshop_find"):
		var link: Dictionary = trip.workshop_find
		return (same_find(link,home) and row.id == link.item_id and row.get("owner_id") == link.owner_id
			and row.get("rank") == link.rank and row.get("key") is String and not row.key.is_empty())
	if trip.has("reforge_search"):
		return trip.reforge_search.campaign_id == home.get("campaign_id")
	if not trip.has("workshop"):
		return true
	var source: Dictionary = trip.workshop
	return source.item_id == row.id and source.hero_id == trip.hero_id and source.owner_id == row.get("owner_id") and source.rank == row.get("rank")


# Кузница и карта независимо находят тот же экземпляр и предложение.
# Ключ для отправки остаётся только в свежей таблице добычи.
static func search_index(trip: Dictionary, offer: Variant, home: Dictionary, route: Dictionary) -> int:
	if not offer is Dictionary or trip.get("reforge_search") != offer or trip.get("mode") != 1:
		return -1
	for field in ["campaign_id","revision","hero_id","item_id","rank","issued_trait","effective_trait","wanted_trait","title","condition"]:
		if not offer.get(field) is String or offer[field].is_empty():
			return -1
	for field in ["route_id","difficulty","grant_version","index","percent","base"]:
		var value: Variant = offer.get(field)
		if not (value is int or value is float) or value < 0 or value != int(value):
			return -1
	for field in ["campaign_id","revision","hero_id"]:
		if offer[field] != home.get(field):
			return -1
	if not offer.get("owner_id") is String or offer.item_id != trip.get("item_id") or offer.hero_id != trip.get("hero_id"):
		return -1
	if trip.get("route") != offer.route_id or trip.get("difficulty") != offer.difficulty or not matches(route,offer):
		return -1
	if route.get("unlocked") != true or route.get("active",false) or not route.get("key") is String or route.key.is_empty():
		return -1
	if route.get("title") != offer.title or route.get("condition") != offer.condition or not route.get("loot") is Array or offer.index >= route.loot.size():
		return -1
	var item: Variant = route.loot[int(offer.index)]
	if not item is Dictionary or not item.get("goal_key") is String or item.goal_key.is_empty() or item.get("percent") != offer.percent or offer.percent < 1 or offer.percent > 100:
		return -1
	return int(offer.index)
