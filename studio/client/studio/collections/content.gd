extends RefCounted

const UI := preload("res://studio/design/ui.gd")
const Collection := preload("res://r02/gear/collection.gd")


static func active(bonus: Dictionary) -> String:
	var text := Collection.bonus(bonus)
	return "нет прибавки" if text.is_empty() else text


static func effects(body: VBoxContainer, family: Dictionary) -> void:
	body.add_child(UI.paragraph("Найдено в гильдии %d   ·   Надето разных частей %d" % [family.found,family.count]))
	body.add_child(UI.paragraph("Действует сейчас · " + active(family.bonus),"text",UI.GOOD))
	var next := true
	for level: Dictionary in family.thresholds:
		if level.count <= family.count: continue
		var text := "%s за %d · %s" % ["Дальше" if next else "Затем",level.count,Collection.bonus(level.bonus)]
		body.add_child(UI.paragraph(text,"text",UI.GOLD if next else UI.MUTED))
		next = false
	if next and not family.thresholds.is_empty():
		body.add_child(UI.paragraph("Все прибавки действуют","text",UI.GOOD))


static func locations(part: Dictionary, hero_id: String) -> String:
	if not part.found: return "Пока не найдено"
	var rows := PackedStringArray()
	for wearer: Dictionary in part.owners:
		var who := "На герое" if wearer.hero_id == hero_id else "Носит"
		var count := " ×%d" % wearer.count if wearer.count > 1 else ""
		rows.append("%s · %s №%s%s" % [who,wearer.name,wearer.hero_id,count])
	if part.stored > 0: rows.append("На складе ×%d" % part.stored)
	return "Найдено раньше · экземпляров нет" if rows.is_empty() else "\n".join(rows)


static func source(part: Dictionary) -> String:
	var place := Collection.stage(part)
	if place.is_empty() or not part.has_all(["first_pct","repeat_pct","can_repeat"]): return ""
	if part.can_repeat: return "Повтор · %d%%" % part.repeat_pct
	if part.first_pct > 0: return "Впервые %d%% · повтор %d%%" % [part.first_pct,part.repeat_pct]
	if part.repeat_pct > 0: return "Только после победы · повтор %d%%" % part.repeat_pct
	return ""


static func row(part: Dictionary, hero_id: String, visit: Callable) -> HBoxContainer:
	var line := UI.row()
	line.name = "Part%d" % part.code
	var text := UI.column(UI.STEP)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(text)
	var slot := int(part.slot)
	var kind: String = "Кольцо" if slot in [12,13] else Collection.SLOTS[slot]
	var title := "%d · %s" % [part.index,kind]
	text.add_child(UI.paragraph(title,"text",UI.GOLD if part.found else UI.MUTED))
	text.add_child(UI.paragraph(locations(part,hero_id),"text",UI.GOOD if part.worn else UI.INK))
	var chance := source(part)
	if not chance.is_empty():
		text.add_child(UI.paragraph(chance,"text",UI.MUTED))
		var jump := UI.button("К этапу " + Collection.stage(part))
		jump.name = "Source%d" % part.code
		jump.accessibility_name = title + " · " + jump.text + " · " + chance
		jump.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		jump.custom_minimum_size.x = 152
		jump.pressed.connect(visit.bind(int(part.stage),int(part.code)))
		line.add_child(jump)
	return line
