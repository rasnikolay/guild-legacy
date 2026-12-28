extends RefCounted

# The rows are in strike order, not enemy ID order. Keep the exact labels
# available as plain text as well as in the two scrolling columns.
const HEADING := "Прогноз · шаг %d · Размах"
const BRANCH := "Полный второй удар даёт ветвь «Натиск»."


static func available(preview: Dictionary, request: Dictionary, route: Vector2i) -> bool:
	if route != Vector2i(1, 0) or request.get("room") != 1 or preview.get("early_win") == true:
		return false
	var opening: Variant = preview.get("opening")
	var sweep: Variant = preview.get("sweep")
	if not opening is Dictionary or opening.get("targets") != 2 or opening.get("shield") != 0:
		return false
	if not sweep is Dictionary or opening.get("room", 1) != 1:
		return false
	if sweep.get("tick") != 76 or not _valid_hits(sweep.get("hits"), false):
		return false
	for id in request.get("slots", []):
		if id != "":
			return id == request.get("hero_id") and id == sweep.get("hero_id")
	return false


static func _valid_hits(hits: Variant, actual: bool) -> bool:
	if not hits is Array or hits.size() != 2:
		return false
	var fields := ["victim_id", "damage", "hp"]
	if actual:
		fields.append_array(["actor_id", "action_id", "tick", "shield_loss", "shield"])
	for hit in hits:
		if not hit is Dictionary:
			return false
		for key in fields:
			var value: Variant = hit.get(key)
			if not (value is int or value is float) or int(value) != value or value < 0:
				return false
		if hit.victim_id < 1 or hit.victim_id > 5:
			return false
		if hit.damage == 0 and (not actual or hit.shield_loss == 0):
			return false
	if actual:
		if hits[0].action_id == 0:
			return false
		for key in ["actor_id", "action_id", "tick"]:
			if hits[0][key] != hits[1][key]:
				return false
	return hits[0].victim_id != hits[1].victim_id


static func recorded(pair: Variant, member: Dictionary, room: int, ticks: int) -> bool:
	if not pair is Dictionary or pair.get("room") != room or not pair.get("hero_id") is String:
		return false
	if pair.hero_id.is_empty() or pair.hero_id != member.get("hero_id") or not _valid_hits(pair.get("hits"), true):
		return false
	var first: Dictionary = pair.hits[0]
	return first.actor_id == member.get("actor_id") and first.tick < ticks


static func _comparable(pair: Dictionary) -> bool:
	var forecast: Variant = pair.get("forecast")
	if pair.get("same_plan") != true or not forecast is Dictionary:
		return false
	if (forecast.get("hero_id") != pair.hero_id or forecast.get("tick") != pair.hits[0].tick
			or not _valid_hits(forecast.get("hits"), false)):
		return false
	for i in 2:
		var hit: Dictionary = pair.hits[i]
		if hit.victim_id != forecast.hits[i].victim_id or hit.shield_loss != 0 or hit.shield != 0:
			return false
	return true


static func report(battle: Dictionary, members: Array, attempt: String) -> String:
	var pair: Variant = battle.get("sweep_pair")
	if attempt.is_empty() or not pair is Dictionary or pair.get("attempt_id") != attempt:
		return ""
	var author := {}
	for member in members:
		if recorded(pair, member, int(battle.room), int(battle.get("ticks", 0))):
			if not author.is_empty():
				return ""
			author = member
	if author.is_empty():
		return ""
	var compare := _comparable(pair)
	var result := PackedStringArray(["Размах · %s №%s · шаг %d" % [author.name, pair.hero_id, pair.hits[0].tick]])
	var matched := true
	for i in 2:
		var hit: Dictionary = pair.hits[i]
		result.append("%s цель №%d · здоровье −%d → %d" % [
			"Основная" if i == 0 else "Вторая", hit.victim_id, hit.damage, hit.hp])
		if hit.shield_loss > 0 or hit.shield > 0:
			result.append("Щит −%d → %d" % [hit.shield_loss, hit.shield])
		if compare:
			var plan: Dictionary = pair.forecast.hits[i]
			var same: bool = hit.damage == plan.damage and hit.hp == plan.hp
			matched = matched and same
			if not same or i == 1:
				var expectation := "По примерке · здоровье −%d → %d" % [plan.damage, plan.hp]
				if same:
					expectation += " · обе цели совпали" if matched else " · вторая цель совпала"
				result.append(expectation)
	if not compare:
		result.append("Нет сопоставимой примерки.")
	return "\n".join(result)


static func lines(sweep: Dictionary) -> PackedStringArray:
	var result := PackedStringArray([HEADING % int(sweep.tick)])
	for i in 2:
		var hit: Dictionary = sweep.hits[i]
		result.append("%s цель №%d · потеря здоровья %d · останется %d" % [
			"Основная" if i == 0 else "Вторая", hit.victim_id, hit.damage, hit.hp])
	result.append(BRANCH)
	return result


static func append_to(panel: RichTextLabel, sweep: Dictionary) -> void:
	var text := lines(sweep)
	panel.push_color(Color("#ffda99"))
	panel.add_text("\n" + text[0])
	panel.pop()
	panel.push_font_size(14)
	panel.add_text("    ● остаток здоровья после удара")
	panel.pop()
	for i in 2:
		var hit: Dictionary = sweep.hits[i]
		panel.push_font_size(16)
		panel.add_text("\n" + text[i + 1])
		panel.pop()
		# Filled dots show the share left after this hit, never the original
		# maximum. Reserve a dot for each nonzero part after rounding.
		var hp := int(hit.hp)
		var left := 0 if hp == 0 else clampi(roundi(10.0 * hp / (hp + int(hit.damage))), 1, 9)
		panel.push_font_size(13)
		panel.push_color(Color("#8de4ca"))
		panel.add_text("\n" + "●".repeat(left))
		panel.pop()
		panel.push_color(Color("#bdcfd2"))
		panel.add_text("○".repeat(10 - left))
		panel.pop()
		panel.pop()
	panel.add_text("\n" + text[3])
