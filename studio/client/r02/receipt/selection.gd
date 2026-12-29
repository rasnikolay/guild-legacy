extends RefCounted

# Те же коды, что у Selection::with_slots. Старые строки без панели
# используют первое место и резерв отдельно.
const MOVES := {"sweep":2, "brace_hit":3, "cover":4, "sunder":5, "mend":6}


static func paired(main: Variant, reserve: Variant) -> bool:
	return (main == "sweep" and reserve == "brace_hit") or (main == "brace_hit" and reserve == "sweep")


static func valid(facts: Dictionary) -> bool:
	var main: Variant = facts.get("secondary")
	var reserve: Variant = facts.get("reserve")
	if (main != null and not MOVES.has(main)) or (reserve != null and not paired(main, reserve)):
		return false
	if not facts.has("belt"):
		return true
	var slots: Variant = facts.belt
	if not slots is Array or slots.size() != 5:
		return false
	var seen := {}
	var first := 0
	var passive := 0
	for raw in slots:
		if typeof(raw) not in [TYPE_INT, TYPE_FLOAT] or raw < 0 or raw > 10 or int(raw) != raw:
			return false
		var code := int(raw)
		if code != 0 and seen.has(code):
			return false
		seen[code] = true
		if first == 0 and code >= 2 and code <= 6:
			first = code
		if passive == 0 and code >= 7:
			passive = code
	# У прежнего порядка нет отдельного поля belt (Build::from_slots).
	if slots[0] == 1 and slots[1] == first and slots[2] == passive and slots[3] == 0 and slots[4] == 0:
		return false
	return (MOVES.get(main, 0) == first
		and (reserve == null or (seen.has(0) and not seen.has(MOVES[reserve])))
		and facts.get("sunder_equipped", seen.has(5)) == seen.has(5)
		and facts.get("guard_equipped", seen.has(9)) == seen.has(9))


static func selected(facts: Dictionary, key: String) -> bool:
	if not facts.has("belt"):
		return facts.get("secondary") == key
	# JSON хранит номера как float, а Array.has сравнивает и тип.
	for code in facts.belt:
		if int(code) == MOVES[key]:
			return true
	return false
