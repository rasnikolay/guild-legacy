extends RefCounted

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
	if not trip.has("workshop"):
		return true
	var source: Dictionary = trip.workshop
	return source.item_id == row.id and source.hero_id == trip.hero_id and source.owner_id == row.get("owner_id") and source.rank == row.get("rank")
