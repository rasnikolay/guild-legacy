extends RefCounted

# Сохраняем адрес выбора без ключей действий. Даже при одинаковом
# снаряжении наборы могут включать разные связки.
static func _address(home: Dictionary, view: Dictionary, preset: int) -> Dictionary:
	for field in ["campaign_id","revision","hero_id"]:
		if not home.get(field) is String or home[field].is_empty():
			return {}
	if (view.get("hero_id") != home.hero_id or view.get("busy_reason") != ""
			or not view.get("pairs_enabled",false) or not view.get("loadouts") is Array
			or view.loadouts.size() != 2 or preset not in [0,1]):
		return {}
	var free := false
	for hero in home.get("heroes",[]):
		if hero.get("id") == home.hero_id:
			free = hero.get("busy_reason") == ""
			break
	if not free:
		return {}
	var row: Dictionary = view.loadouts[preset]
	if (row.get("pair") not in ["guard","tempo"] or not row.get("name") is String
			or not row.get("item_ids") is Array or row.item_ids.size() not in [4,16]
			or not row.get("items") is Array or row.items.size() != row.item_ids.size() or not row.get("skills") is String):
		return {}
	for id in row.item_ids:
		if id != null and (not id is String or id.is_empty() or row.item_ids.count(id) != 1):
			return {}
	return {"campaign_id":home.campaign_id,"revision":home.revision,"hero_id":home.hero_id,
		"preset":preset,"name":row.name,"pair":row.pair,"ids":row.item_ids.duplicate(),
		"items":row.items.duplicate(),"skills":row.skills}


static func capture(home: Dictionary, view: Dictionary, preset: int, active := false) -> Dictionary:
	var address := _address(home,view,preset)
	if address.is_empty() or not view.get("pairs") is Array or view.pairs.size() != 2:
		return {}
	var group: Dictionary = view.pairs[preset]
	if (group.get("preset") != preset or group.get("name") != address.name or group.get("selected") != address.pair
			or group.get("active") != active or group.get("can_try") != (not active) or group.get("reason") != ""
			or (active and view.loadouts[preset].get("matches_current") != true)):
		return {}
	for row in group.choices:
		if row.get("id") != address.pair or row.get("selected") != true:
			continue
		if not row.get("item_ids") is Array or row.item_ids.size() != 2 or not row.get("slots") is Array or row.slots.size() != 2:
			return {}
		for i in 2:
			var slot: Variant = row.slots[i]
			if (not (slot is int or slot is float) or slot != int(slot) or slot < 0 or slot >= address.ids.size()
					or row.item_ids[i] == null or row.item_ids[i] != address.ids[int(slot)] or row.slots.count(slot) != 1):
				return {}
		address.before = "none"
		for other in view.pairs:
			if other.get("active") == true:
				address.before = other.selected
		return address
	return {}


static func matches(trial: Dictionary, home: Dictionary, view: Dictionary) -> bool:
	var address := _address(home,view,trial.preset)
	address.before = trial.before
	return address == trial


static func apply_key(trial: Dictionary, home: Dictionary, view: Dictionary) -> String:
	if not matches(trial,home,view):
		return ""
	var row: Dictionary = view.loadouts[trial.preset]
	return row.apply_key if row.get("reason") == "" and row.get("apply_key") is String else ""


static func verified(trial: Dictionary, home: Dictionary, view: Dictionary) -> bool:
	if apply_key(trial,home,view).is_empty() or not view.get("loadout_offer") is Dictionary:
		return false
	var offer: Dictionary = view.loadout_offer
	if (offer.get("preset") != trial.preset or offer.get("save") != false or offer.get("replacement") != false
			or offer.get("name") != trial.name or offer.get("after") != trial.items or offer.get("after_skills") != trial.skills
			or not offer.get("impact") is Dictionary or offer.impact.get("hero_id") != trial.hero_id
			or offer.impact.get("preset") != ["first","second"][trial.preset] or offer.get("key","").is_empty()):
		return false
	for field in ["pair_before","pair_after"]:
		if not offer.get(field) is Dictionary or offer[field].get("title","").is_empty() or offer[field].get("effect","").is_empty():
			return false
	return offer.pair_before.get("id") == trial.before and offer.pair_after.get("id") == trial.pair
