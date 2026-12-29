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
	if trip.has("pair_plan"):
		if (not run.get("id") is String or run.id.is_empty() or not run.get("attempt_id") is String
				or run.attempt_id.is_empty() or run.get("order","") != "" or run.get("repeat") != false
				or not run.get("slots") is Array or run.slots.size() != 5):
			return {}
		for option in trip.pair_plan.routes:
			if run.get("route_id") == option.route_id and run.get("difficulty") == option.difficulty:
				trip.started = {"id":run.id,"attempt_id":run.attempt_id,"slots":run.slots.duplicate(),
					"route_id":option.route_id,"difficulty":option.difficulty,"grant_version":option.grant_version}
				return trip
		return {}
	if trip.get("mining",false) and (run.get("order") != "mining" or trip.route != run.get("route_id") or trip.difficulty != run.get("difficulty")):
		return {}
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
	if trip.has("campaign") and home.get("campaign_id") != trip.campaign:
		return false
	if trip.has("pair_plan"):
		return (trip.pair_plan.item_id == row.id and row.get("owner_id") == trip.pair_plan.hero_id
			and home.get("campaign_id") == trip.pair_plan.campaign_id and not row.get("key","").is_empty())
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


# Две цены заточки берём из расчётов мастерской. Обычная цена пары сюда не подходит.
static func pair_offer(view: Dictionary) -> Dictionary:
	var plan: Variant = view.get("pair_plan")
	var home: Dictionary = view.get("workshop_context",{})
	if not plan is Dictionary:
		return {}
	var preset: Variant = plan.get("preset")
	# Числа ответа JSON имеют тип float. Не округляем номер набора.
	if (not (preset is int or preset is float) or (preset != 0 and preset != 1) or plan.get("pair") != "guard"
			or not plan.get("name") is String or plan.name.is_empty() or not plan.get("study") is Dictionary
			or plan.study.get("id") != "pair_study" or not plan.study.has_all(["gold","metal"])
			or plan.get("item_id") != view.get("item_id") or plan.get("hero_id") != view.get("owner_id")
			or not plan.get("parts") is Array or plan.parts.size() != 2 or not plan.get("routes") is Array
			or plan.routes.size() != 2 or not plan.has("focus")):
		return {}
	for field in ["campaign_id","revision","hero_id"]:
		if not plan.get(field) is String or plan[field].is_empty() or plan[field] != home.get(field):
			return {}
	var ids := []
	for part in plan.parts:
		if (not part is Dictionary or not part.get("item_id") is String or part.item_id.is_empty() or part.item_id == plan.item_id
				or part.item_id in ids or part.get("level") != 0 or not part.has_all(["gold","metal","alloy"])):
			return {}
		ids.append(part.item_id)
	for funds in ["after_win","after_study","remaining"]:
		if not plan.get(funds) is Dictionary or not plan[funds].has_all(["gold","metal","alloy"]):
			return {}
	for route in plan.routes:
		if not route is Dictionary or not route.has_all(["route_id","difficulty","grant_version","gold","xp"]):
			return {}
	if plan.focus != null and (not plan.focus is Dictionary or not plan.focus.has_all(["id","missing_gold","missing_metal"])):
		return {}
	if plan.routes[0].route_id == plan.routes[1].route_id or plan.routes[0].gold != plan.routes[1].gold:
		return {}
	return plan


static func pair_routes(plan: Dictionary, home: Dictionary, view: Dictionary) -> bool:
	if plan.is_empty() or view.get("pair_plan") != plan:
		return false
	for field in ["campaign_id","revision","hero_id"]:
		if home.get(field) != plan[field]:
			return false
	var indices := []
	for option in plan.routes:
		for i in view.routes.size():
			var row: Dictionary = view.routes[i]
			if matches(row,option) and row.unlocked and not row.key.is_empty() and row.get("payout") is Dictionary:
				if row.payout.get("gold") != option.gold or row.payout.get("xp") != option.xp:
					return false
				indices.append(i)
	return indices.size() == 2 and preload("res://r02/map/task_compare.gd").partner(view.routes,indices[0]) == indices[1]


# Только ответ на смену темпа. Весь новый расчёт должен совпасть, кроме ревизии.
static func after_tempo(plan: Dictionary, previous: Dictionary, home: Dictionary, view: Dictionary) -> Dictionary:
	for field in ["campaign_id","hero_id","revision"]:
		if plan.get(field) != previous.get(field):
			return {}
	if not home.get("revision") is String or home.revision.is_empty():
		return {}
	for field in ["gold","metal"]:
		if not previous.has(field) or previous[field] != home.get(field):
			return {}
	var fresh := plan.duplicate()
	fresh.revision = home.revision
	return fresh if pair_routes(fresh,home,view) else {}


static func pair_result(trip: Dictionary, home: Dictionary, result: Dictionary) -> bool:
	if not trip.has("pair_plan") or not trip.has("started") or not home.get("revision") is String or home.revision.is_empty():
		return false
	var plan: Dictionary = trip.pair_plan
	var run: Dictionary = trip.started
	return (home.get("campaign_id") == plan.campaign_id and home.get("hero_id") == plan.hero_id
		and home.get("gold") == plan.after_win.gold and home.get("metal") == plan.after_win.metal
		and result.get("won") == true and result.get("run_id") == run.id and result.get("attempt_id") == run.attempt_id
		and result.get("route_id") == run.route_id and result.get("difficulty") == run.difficulty
		and result.get("grant_version") == run.grant_version and result.get("slots") == run.slots
		and result.get("order","") == "" and not result.get("repeat",false) and not result.get("set_target") is Dictionary)


static func pair_action(trip: Dictionary, home: Dictionary, view: Dictionary) -> bool:
	if (not trip.has("pair_plan") or not view.get("pair_plan") is Dictionary
			or not view.get("skills") is Dictionary or view.get("skill_offer") is Dictionary):
		return false
	var expected: Dictionary = trip.pair_plan.duplicate()
	if (home.get("hero_id") != expected.hero_id or view.get("hero_id") != expected.hero_id
			or home.get("campaign_id") != expected.campaign_id or home.get("revision") != trip.get("review_revision")
			or home.get("gold") != expected.after_win.gold or home.get("metal") != expected.after_win.metal):
		return false
	expected.revision = trip.review_revision
	expected.routes = []
	if expected != view.pair_plan:
		return false
	for action in view.skills.get("actions",[]):
		if action.get("id") == expected.study.id:
			return (action.get("category") == "guild" and action.get("available") == true
				and action.get("selected") == false and action.get("gold") == expected.study.gold
				and action.get("metal") == expected.study.metal and not action.get("key","").is_empty())
	return false
