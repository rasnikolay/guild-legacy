extends RefCounted

const Personal := preload("res://r02/progress/personal.gd")
const EFFECTS := {
	"assault":"усиление второго удара по паре",
	"defense":"два заряда защиты",
	"medic":"остаток лечения второму раненому",
	"warden":"прикрытие ещё одного участника",
	"breaker":"больше урона по щиту"
}


static func lines(data: Dictionary, person: Dictionary) -> PackedStringArray:
	var result := PackedStringArray()
	if data.get("storage_hold",false) or not data.get("practice") is Dictionary:
		return result
	var p: Dictionary = data.practice
	var step: Dictionary = p.get("return_step",{})
	if (p.get("hero_id","").is_empty() or p.hero_id != data.get("hero_id")
			or p.hero_id != person.get("id") or p.hero_id != step.get("hero_id")
			or not EFFECTS.has(step.get("id")) or not person.get("role") is Dictionary):
		return result
	result.append("Сейчас · №%s · %s · %s/%d" % [p.hero_id,p.skill_title,p.uses,p.required_uses])
	var branch: String = Personal.TITLES[step.id]
	var done: bool = step.status == "done"
	result.append("%s «%s» · %s" % ["Активно" if done else "Ветвь",branch,EFFECTS[step.id]])
	if done:
		result.append("Ветвь выбрана · Развитие ›")
	elif step.status == "busy" or not person.get("busy_reason","").is_empty():
		result.append("Герой занят · Посмотреть путь ›")
	elif step.kind == "skill" and p.get("cost") is Dictionary:
		var price := "%d зол. · %d мет." % [p.cost.gold,p.cost.metal]
		if p.cost.gold == 0 and p.cost.metal == 0:
			price = "бесплатно"
		result.append("%s · %s · %s ›" % [step.title,price,"Проверить" if step.status == "ready" else "Условия"])
	else:
		var need := PackedStringArray()
		if p.missing_level > 0:
			need.append("%d ур." % p.missing_level)
		if p.missing_xp > 0:
			need.append("%d опыта" % p.missing_xp)
		if p.missing_uses > 0:
			need.append("зачётов %d" % p.missing_uses)
		result.append(("Осталось · " + " · ".join(need) + " · " if not need.is_empty() else "") + "Развитие ›")
	return result
