extends RefCounted

const Research := preload("res://r02/progress/research.gd")


# Из двора переносится адрес проверки, но не ключ и не выбор новой цели.
static func capture(data: Dictionary) -> Dictionary:
	for field in ["campaign_id","hero_id","revision"]:
		if not data.get(field) is String or data[field].is_empty():
			return {}
	if data.get("storage_hold",false):
		return {}
	var pinned := data.get("focus") is Dictionary
	var row: Variant = data.get("focus" if pinned else "suggested")
	if (not row is Dictionary or not Research.BOXES.has(row.get("id")) or row.get("selected") != false
			or not row.get("cost") is Dictionary or not row.get("missing") is Dictionary
			or not row.cost.has_all(["gold","metal"]) or not row.missing.has_all(["gold","metal"])
			or not row.has_all(["title","available","ready","reason","busy_reason"])
			or (not pinned and (not row.available or int(data.get("wins",0)) < 1))):
		return {}
	return {"campaign":data.campaign_id,"hero":data.hero_id,"revision":data.revision,"pinned":pinned,
		"id":row.id,"title":row.title,"gold":row.cost.gold,"metal":row.cost.metal,
		"available":row.available,"ready":row.ready,"reason":row.reason,"busy_reason":row.busy_reason,
		"missing_gold":row.missing.gold,"missing_metal":row.missing.metal}


static func fresh(address: Dictionary, account: Dictionary, view: Dictionary) -> bool:
	if (address.is_empty() or account.get("campaign_id") != address.campaign
			or account.get("revision") != address.revision or account.get("hero_id") != address.hero
			or view.get("hero_id") != address.hero or view.get("focus_enabled") != true
			or not view.get("skills") is Dictionary or view.get("skill_offer") is Dictionary
			or (view.get("focus") is Dictionary) != address.pinned):
		return false
	var node: Variant = view.get("focus" if address.pinned else "suggested")
	if (not node is Dictionary or node.get("id") != address.id or node.get("selected") != false
			or not node.get("cost") is Dictionary or node.cost.get("gold") != address.gold or node.cost.get("metal") != address.metal):
		return false
	for row in view.skills.actions:
		if row.id != address.id:
			continue
		if row.category != "guild" or row.selected or (address.available and row.key.is_empty()):
			return false
		for field in ["title","gold","metal","available","ready","reason","busy_reason","missing_gold","missing_metal"]:
			if row.get(field) != address[field]:
				return false
		return true
	return false


static func action(address: Dictionary) -> String:
	if address.available:
		return "%d золота · %d металла · Проверить цену ›" % [address.gold,address.metal]
	if not address.busy_reason.is_empty():
		return "Условия › " + address.busy_reason
	if not address.ready:
		return "Условия › " + address.reason
	var missing := PackedStringArray()
	if address.missing_gold:
		missing.append("%d золота" % address.missing_gold)
	if address.missing_metal:
		missing.append("%d металла" % address.missing_metal)
	return "Не хватает %s · Открыть ›" % ", ".join(missing) if not missing.is_empty() else "Условия › " + address.reason
