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
	if sweep.get("tick") != 76 or not sweep.get("hits") is Array or sweep.hits.size() != 2:
		return false
	for hit in sweep.hits:
		if not hit is Dictionary:
			return false
		for key in ["victim_id", "damage", "hp"]:
			var value: Variant = hit.get(key)
			if not (value is int or value is float) or int(value) != value:
				return false
		if hit.victim_id < 1 or hit.victim_id > 5 or hit.damage <= 0 or hit.hp < 0:
			return false
	if sweep.hits[0].victim_id == sweep.hits[1].victim_id:
		return false
	for id in request.get("slots", []):
		if id != "":
			return id == request.get("hero_id") and id == sweep.get("hero_id")
	return false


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
