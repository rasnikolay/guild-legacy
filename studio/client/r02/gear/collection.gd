extends RefCounted

# Знак и имя принадлежат конкретной выдаче. Ни вид вещи, ни её номер
# не указывают на комплект. Модель уже отфильтровала доступные источники.
const SLOTS := preload("item_ui.gd").SLOTS
const CHAPTERS := ["I","II","III","IV","V"]
const METRICS := ["single","group","health"]
const LABELS := ["1 враг","2+ врага","Здоровье"]
const BONUS := ["к урону при 1 враге","к урону при 2+ врагах","к здоровью"]
const ACTION := "Для обычного удара и приёмов на его основе. Стартовый мощный удар без прибавки."


static func tag(item: Dictionary) -> String:
	var part: Variant = item.get("part")
	if not part is Dictionary or not part.has_all(["name","index"]): return ""
	return "%s · часть %d" % [part.name,part.index]


static func stage(part: Dictionary) -> String:
	var n := int(part.get("stage",0))-1
	if n < 0 or n/40 >= CHAPTERS.size(): return ""
	return "%s–%d" % [CHAPTERS[n/40],n%40+1]


static func source(item: Dictionary) -> String:
	var label := tag(item)
	if label.is_empty(): return ""
	var place := stage(item.part)
	return label if place.is_empty() else label + " · повтор " + place


static func bonus(value: Dictionary, old := {}) -> String:
	var result := PackedStringArray()
	for i in METRICS.size():
		var key: String = METRICS[i]
		var delta := int(value.get(key,0))-int(old.get(key,0))
		if delta: result.append(("%+d %s" % [delta,BONUS[i]]).replace("-","−"))
	return " · ".join(result)


static func condition(item: Dictionary) -> String:
	if tag(item).is_empty(): return ""
	var value: Dictionary = item.get("pair_bonus",{})
	var effect := bonus(value)
	if effect.is_empty(): return "Наденьте обе части на одного героя"
	var text := "За обе части на герое · "+effect
	if value.get("single",0) or value.get("group",0): text += "\n" + ACTION
	return text


static func family(view: Dictionary, id: int) -> Dictionary:
	for entry: Dictionary in view.get("families",[]):
		if entry.family == id: return entry
	return {}


static func progress(entry: Dictionary) -> String:
	if entry.is_empty(): return ""
	var status := "%s %d/2" % [entry.name,entry.count]
	for part: Dictionary in entry.get("missing",[]):
		var place := stage(part)
		var slot := int(part.slot)
		if not place.is_empty() and slot >= 0 and slot < SLOTS.size():
			status += " · нужна часть %d · %s · повтор %s" % [part.index,SLOTS[slot],place]
	return status


static func worn(view: Dictionary, item: Dictionary) -> String:
	if not item.has("part"): return ""
	var entry := family(view,int(item.part.family))
	var text := progress(entry)
	var effect := bonus(item.get("pair_bonus",{}))
	if entry.get("count")==2 and not effect.is_empty(): text += " · " + effect
	return text


static func summary(view: Dictionary, selected := {}) -> String:
	var lines := PackedStringArray()
	var attack := false
	var part: Dictionary = selected.get("part",{})
	var swap: Dictionary = selected.get("collection_change",{})
	for entry: Dictionary in view.get("families",[]):
		lines.append(progress(entry))
		var next: Dictionary = entry.get("next_bonus",{})
		if next.is_empty(): continue
		attack = attack or next.get("single",0) or next.get("group",0)
		if entry.family == part.get("family") and not swap.is_empty() and swap.before.bonus != swap.after.bonus:
			continue # Прибавка уже указана в строке замены.
		lines.append("За обе части · "+bonus(next))
	var current := bonus(view.get("bonus",{}))
	if not current.is_empty():
		lines.append("Действует · "+current)
		attack = attack or view.bonus.single or view.bonus.group
	if attack: lines.append(ACTION)
	return "\n".join(lines)


# Показываем только затронутое семейство. При замене на другой экземпляр
# той же части количество не меняется и повторной прибавки нет.
static func change(item: Dictionary) -> String:
	var swap: Dictionary = item.get("collection_change",{})
	if swap.is_empty(): return ""
	var delta := bonus(swap.after.bonus,swap.before.bonus)
	for side: Dictionary in [swap.after,swap.before]:
		for entry: Dictionary in side.families:
			var id := int(entry.family)
			var was := int(family(swap.before,id).get("count",0))
			var now := int(family(swap.after,id).get("count",0))
			if was == now: continue
			if not delta.is_empty(): return "%s %d/2 · %s" % [entry.name,now,delta]
			if now == 0: return "%s 0/2 · последняя часть уйдёт на склад" % entry.name
			return progress(entry)
	if item.has("part"):
		var same := family(swap.after,int(item.part.family))
		return progress(same) + (" · эффект сохранится" if same.get("count")==2 else "")
	return ""


static func describe_change(item: Dictionary) -> String:
	var text := change(item)
	if text.is_empty(): return ""
	var swap: Dictionary = item.collection_change
	if swap.before.bonus == swap.after.bonus:
		if item.has("part"): text += "\n" + condition(item)
	elif swap.before.bonus.single != swap.after.bonus.single or swap.before.bonus.group != swap.after.bonus.group:
		text += "\n" + ACTION
	return text


static func rows(item: Dictionary) -> Array:
	var swap: Dictionary = item.get("collection_change",{})
	var result := []
	if swap.is_empty(): return result
	for i in METRICS.size():
		var key: String = METRICS[i]
		var a := int(swap.before.stats[key])
		var b := int(swap.after.stats[key])
		result.append({"label":LABELS[i],"before":str(a),"after":str(b),
			"delta":("%+d"%(b-a)).replace("-","−") if a!=b else "0","tone":"gain" if b>a else "loss" if b<a else "neutral"})
	return result


static func totals(item: Dictionary) -> String:
	var values := PackedStringArray()
	for row: Dictionary in rows(item):
		values.append("%s %s → %s" % [row.label,row.before,row.after])
	return "   ·   ".join(values)
