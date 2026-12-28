extends RefCounted


static func rows(view: Dictionary, actions: Dictionary) -> Array:
	var result := []
	var follow: Variant = view.get("follow_up")
	if not follow is Dictionary or follow.hero_id != view.get("hero_id") or follow.hero_id.is_empty():
		return result
	for id in follow.action_ids:
		var action: Dictionary = actions.get(id, {})
		if action.get("available", false) and not action.selected and not action.key.is_empty() and follow.research_id in action.get("all_of", []):
			result.append({"kind":"skill", "id":id, "title":"Проверить · " + action.title})
	for row in follow.get("preset_actions", []):
		if row.kind in ["pair", "specialization"] and int(row.preset) in [0, 1]:
			result.append({"kind":row.kind, "id":row.id, "preset":int(row.preset),
				"title":"№%d · %s" % [int(row.preset) + 1, row.title]})
	for save in follow.saves:
		if save.available and int(save.preset) in [0, 1]:
			result.append({"kind":"save", "preset":int(save.preset), "save":save,
				"title":"Проверить запись в №%d" % (int(save.preset) + 1) + ("" if save.same_items else " · смена вещей")})
	return result


static func choice(groups: Array, preset: int, id: String) -> int:
	if groups.size() != 2 or preset not in [0, 1] or int(groups[preset].preset) != preset:
		return -1
	var options: Array = groups[preset].choices
	for i in options.size():
		var row: Dictionary = options[i]
		if row.id == id and not row.selected and row.reason.is_empty() and not row.key.is_empty():
			return i
	return -1


static func same_set(view: Dictionary, hero: String, save: Dictionary) -> bool:
	var preset := int(save.preset)
	if hero.is_empty() or view.get("hero_id") != hero or view.get("loadouts", []).size() != 2 or preset not in [0, 1]:
		return false
	var row: Dictionary = view.loadouts[preset]
	return save.available and row.name == save.name and row.items == save.before and row.skills == save.before_skills and not row.get("save_key", "").is_empty()


static func matches(view: Dictionary, hero: String, save: Dictionary) -> bool:
	if not same_set(view, hero, save) or not view.get("loadout_offer") is Dictionary:
		return false
	var offer: Dictionary = view.loadout_offer
	if not offer.get("save", false) or not offer.get("impact") is Dictionary or offer.get("key", "").is_empty():
		return false
	for field in ["name", "before", "after", "before_skills", "after_skills"]:
		if save[field] != offer.get(field):
			return false
	var impact: Dictionary = offer.impact
	return impact.get("hero_id") == hero and impact.get("name") == save.name and impact.get("preset") == ["first", "second"][int(save.preset)] and impact.get("items") is Array
