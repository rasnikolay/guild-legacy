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
	var place := repeat_stage(item.part)
	return label if place.is_empty() else label + " · повтор " + place


static func repeat_stage(part: Dictionary, cleared := -1) -> String:
	if not part.get("can_repeat",true) or (part.has("repeat_pct") and part.repeat_pct<=0): return ""
	if cleared>=0 and part.get("stage",0)>cleared: return ""
	return stage(part)


static func _threshold(count: int) -> String:
	return "За %d %s" % [count,"части" if count in [2,3,4] else "частей"]


static func bonus(value: Dictionary, old := {}, compact := false) -> String:
	var result := PackedStringArray()
	for i in METRICS.size():
		var key: String = METRICS[i]
		var delta := int(value.get(key,0))-int(old.get(key,0))
		if delta:
			var label: String = ["(1 враг)","(2+ врага)","ОЗ"][i] if compact else BONUS[i]
			result.append(("%+d %s" % [delta,label]).replace("-","−"))
	return " · ".join(result)


static func _attack(value: Dictionary) -> bool:
	return value.get("single",0) != 0 or value.get("group",0) != 0


static func condition(item: Dictionary) -> String:
	if tag(item).is_empty(): return ""
	var levels: Array = item.get("thresholds",[])
	if levels.is_empty() and item.has("pair_bonus"):
		levels = [{"count":2,"bonus":item.pair_bonus}]
	if levels.is_empty(): return "Наденьте обе части на одного героя"
	var text := PackedStringArray(["Разные части на одном герое"])
	var attack := false
	for level: Dictionary in levels:
		text.append("%s · %s%s" % [_threshold(level.count),"ещё " if level.count>2 else "",bonus(level.bonus)])
		attack = attack or _attack(level.bonus)
	if attack: text.append(ACTION)
	return "\n".join(text)


static func family(view: Dictionary, id: int) -> Dictionary:
	for entry: Dictionary in view.get("families",[]):
		if entry.family == id: return entry
	return {}


# В прежней версии с двумя частями не было next_threshold и бонуса семьи.
# Размер комплекта нельзя получать из missing: там только открытые источники.
static func capacity(entry: Dictionary) -> int:
	if entry.has("max_threshold"): return int(entry.max_threshold)
	var levels: Array = entry.get("thresholds",[])
	if not levels.is_empty(): return int(levels.back().count)
	if entry.has("next_threshold") or entry.has("bonus") or entry.get("count",0)>2: return 4
	return 2


static func progress(entry: Dictionary) -> String:
	if entry.is_empty(): return ""
	return "%s %d/%d" % [entry.name,entry.count,capacity(entry)]


static func _active(entry: Dictionary, item: Dictionary) -> Dictionary:
	if entry.is_empty(): return {}
	if entry.has("bonus"): return entry.bonus
	if entry.count==2 and item.get("part",{}).get("family")==entry.family:
		return item.get("pair_bonus",{})
	return {}


static func effects(entry: Dictionary, item := {}, compact := false) -> String:
	if entry.is_empty(): return ""
	var current := bonus(_active(entry,item),{},compact)
	var lines := PackedStringArray()
	if not current.is_empty(): lines.append("Действует "+current)
	elif entry.count<2: lines.append("Без бонуса")
	var next := bonus(entry.get("next_bonus",{}),{},compact)
	if not next.is_empty():
		lines.append("%s %s%s" % [_threshold(entry.get("next_threshold",2)),"ещё " if entry.count>=2 else "",next])
	return ("   ·   " if compact else "\n").join(lines)


# У части задан вид вещи. Руку выбирают отдельно для каждого экземпляра.
static func _kind(slot: int) -> String:
	return "Кольцо" if slot in [12,13] else SLOTS[slot]


# Это список мест для повтора, не история находок. Часть может быть на складе.
static func sources(entry: Dictionary, skip := -1, cleared := -1) -> String:
	var rows := PackedStringArray()
	for part: Dictionary in entry.get("missing",[]):
		if part.code==skip: continue
		var place := repeat_stage(part,cleared)
		var slot := int(part.slot)
		if place.is_empty() or slot < 0 or slot >= SLOTS.size(): continue
		var text := "Часть %d · %s · %s" % [part.index,_kind(slot),place]
		if part.has("repeat_pct"): text += " · %d %%" % part.repeat_pct
		rows.append(text)
	if rows.is_empty(): return ""
	return "Не надето · шанс на повторе\n" + "\n".join(rows)


static func preview(view: Dictionary, item: Dictionary, cleared := -1) -> String:
	var part: Dictionary = item.part
	var entry := family(view,int(part.family))
	if entry.is_empty(): return condition(item)
	var state := "Надето %d/%d" % [entry.count,capacity(entry)]
	if entry.worn.any(func(p): return p.code==part.code):
		state += " · эта часть уже надета"
	elif entry.missing.any(func(p): return p.code==part.code):
		state += " · эта часть подходит"
	var lines := PackedStringArray([state])
	var status := effects(entry,item)
	if not status.is_empty(): lines.append(status)
	var other := sources(entry,int(part.code),cleared)
	if not other.is_empty(): lines.append(other)
	if _attack(_active(entry,item)) or _attack(entry.get("next_bonus",{})): lines.append(ACTION)
	return "\n".join(lines)


static func summary(view: Dictionary, selected := {}) -> String:
	var lines := PackedStringArray()
	var attack := _attack(view.get("bonus",{}))
	var legacy := false
	var active_count := 0
	for entry: Dictionary in view.get("families",[]):
		lines.append(progress(entry))
		var worn := PackedStringArray()
		for part: Dictionary in entry.get("worn",[]):
			var slot := int(part.get("slot",-1))
			if slot>=0 and slot<SLOTS.size(): worn.append("%d · %s" % [part.index,_kind(slot)])
		if not worn.is_empty(): lines.append("Надето · " + ", ".join(worn))
		legacy = legacy or not entry.has("bonus")
		if not bonus(entry.get("bonus",{})).is_empty(): active_count += 1
		var status := effects(entry)
		if not status.is_empty(): lines.append(status)
		var missing := sources(entry)
		if not missing.is_empty(): lines.append(missing)
		attack = attack or _attack(entry.get("next_bonus",{}))
	if legacy or active_count>1:
		var total := bonus(view.get("bonus",{}))
		if not total.is_empty(): lines.append("Всего от комплектов · "+total)
	if attack and not _attack_change(selected): lines.append(ACTION)
	return "\n".join(lines)


# У обычного предмета, который вытесняет часть, нет собственной метки.
static func affected(item: Dictionary) -> int:
	var swap: Dictionary = item.get("collection_change",{})
	if swap.is_empty(): return -1
	if item.has("part"): return int(item.part.family)
	for entry: Dictionary in swap.before.families:
		if family(swap.after,int(entry.family)).get("count",0) != entry.count:
			return int(entry.family)
	return -1


static func result(item: Dictionary) -> Dictionary:
	var id := affected(item)
	if id<0: return {}
	return family(item.collection_change.after,id)


static func change(item: Dictionary) -> String:
	var id := affected(item)
	if id<0: return ""
	var swap: Dictionary = item.collection_change
	var before := family(swap.before,id)
	var after := family(swap.after,id)
	if after.is_empty(): return "%s 0/%d · последняя часть уйдёт на склад" % [before.name,capacity(before)]
	var was := int(before.get("count",0))
	if was==after.count:
		if capacity(after)==2 and was==2: return progress(after)+" · эффект сохранится"
		return progress(after)+" · та же часть, бонус не меняется"
	var delta := bonus(swap.after.bonus,swap.before.bonus,capacity(after)>4)
	var status := "%s %d → %d/%d" % [after.name,was,after.count,capacity(after)]
	if not delta.is_empty(): return status + " · " + delta
	return status + (" · бонус сохранится" if after.count>=2 else "")


static func describe_change(item: Dictionary, details := false) -> String:
	var text := change(item)
	if text.is_empty(): return ""
	var entry := result(item)
	var status := effects(entry,item,not details)
	if not status.is_empty(): text += "\n" + status
	if details:
		var missing := sources(entry)
		if not missing.is_empty(): text += "\n" + missing
	if _attack_change(item): text += "\n" + ACTION
	return text


static func _attack_change(item: Dictionary) -> bool:
	var swap: Dictionary = item.get("collection_change",{})
	if swap.is_empty(): return false
	var entry := result(item)
	return _attack(entry.get("next_bonus",{})) or _attack(_active(entry,item)) or (
			swap.before.bonus.single != swap.after.bonus.single or swap.before.bonus.group != swap.after.bonus.group)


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
