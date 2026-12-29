extends "res://verification/collection_live.gd"

# Изолированный импорт ready.glstudio. GL_COLLECTION=iv или v выбирает
# учебный архив iv-before или v-before, GL_COLLECTION_SINGLE=1 — один повтор.
const IV := [[5,2],[6,2],[5,3],[6,6]]
const V := [[47,2],[48,2]]
var stage := 0
var issued := {}
var grants := []
var family_id := 0
var hand := 12


func _odds(n: int, chance: int, codes: Array) -> bool:
	if not _select_stage(screen,n): return false
	var rows: Array = screen.view.entries[n-1].drops
	if not _check(n<=screen.cleared and rows.size()==codes.size(),"источники пройденного этапа %d"%n): return false
	var snapshot: Dictionary = game.snapshot.duplicate(true)
	if not _press("Drops"): return false
	var sheet = screen.modal.sheet
	for i in rows.size():
		var row: Dictionary = rows[i]
		var item: Dictionary = row.item
		if not _check(item.part.code==codes[i] and item.part.stage==n and row.first_pct==0
				and row.repeat_pct==chance and item.thresholds.size()==4
				and sheet.get_node("Odds%d_0"%i).text=="0 %"
				and sheet.get_node("Odds%d_1"%i).text=="%d %%"%row.repeat_pct
				and sheet.get_node("Part%d"%i).text==Collection.tag(item),"шанс конкретной части · %d"%n): return false
		if not _press("Icon%d"%i) or not await _card_scales(row): return false
		if not _check(screen.modal.card.get_node("Part").text==Collection.source(item),"источник прогноза"): return false
		_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	return _check(game.snapshot==snapshot,"просмотр прогноза без боя")


func _series_drops() -> bool:
	var times := 1 if OS.get_environment("GL_COLLECTION_SINGLE")=="1" else 5
	var expected := IV if stage==128 else V
	if times==1: expected = expected.slice(0,2)
	var drops: Array = screen.view.entries[stage-1].drops
	var seen := {}
	for turn in times:
		if not _deploy() or not await _page("chapters") or not _finish_view(): return false
		var reward: Dictionary = screen.receipt.duplicate(true)
		if not _check(reward.wins==1 and reward.last.stage==stage,"один бой выбранного уровня"): return false
		for row in reward.loot:
			var i := grants.size()
			var id: String = row.item_id
			if not _check(i < expected.size() and row.stage==stage and row.win==turn+2
					and row.win==expected[i][1] and row.item.part.code==expected[i][0]
					and row.item==drops[i%2].item and not id.is_empty() and not seen.has(id),
					"порядок, номер и совпадение с прогнозом · %d"%i): return false
			seen[id]=true
			grants.append(row)
		if turn==0:
			issued=reward
			if not await _first_drops(): return false
		elif not reward.loot.is_empty():
			if not _check(reward.loot.size()==1,"один дополнительный экземпляр"): return false
			var first := issued
			issued=reward
			if not await _from_receipt(0,6,true): return false
			issued=first
		if screen.modal.visible: _key(KEY_ESCAPE)
	return _check(grants.size()==expected.size(),"полная выдача за каждую победу")


func _first_drops() -> bool:
	if not _check(issued.loot.size()==2,"две находки за первый повтор"): return false
	family_id = int(issued.loot.front().item.part.family)
	if not _press("Loot"): return false
	for i in issued.loot.size():
		var row: Dictionary = issued.loot[i]
		var button: Button = screen.modal.sheet.get_node("Item%d"%i)
		if not _check("№"+row.item_id in button.accessibility_name and Collection.tag(row.item) in button.accessibility_name,
				"номер и часть в списке находок"): return false
		if not _press("Icon%d"%i) or not await _card_scales(row): return false
		_key(KEY_ESCAPE)
	for i in issued.loot.size():
		if not await _from_receipt(i,(4 if stage==128 else 6)+i+1): return false
	return true


func _from_receipt(index: int, count: int, duplicate := false) -> bool:
	var row: Dictionary = issued.loot[index]
	var before: Dictionary = game.snapshot.duplicate(true)
	if not screen.modal.visible and not _press("Loot"): return false
	if issued.loot.size()>1 and not _press("Item%d"%index): return false
	if not await _page("gear"): return false
	var review = gear._review
	if int(row.item.slot) in [12,13]:
		if not _check(gear._equip.disabled,"кольцо требует явной позиции"): return false
		for slot in [25-hand,hand]:
			if not _tap(review._rings[slot-12]) or not _check(gear._slot==slot and review._right.id==row.item_id
					and review._left.get("id","")==gear._worn(slot).get("id",""),"примерка на выбранную руку"): return false
	var chosen: Dictionary = review._right
	var after := Collection.result(chosen)
	if not _check(chosen.id==row.item_id and chosen.part==row.item.part and after.count==count
			and after.max_threshold==8 and after.worn.size()==count
			and review._note.text==Collection.describe_change(chosen)
			and review._labels.has_node("Before") and review._labels.has_node("After"),
			"сравнение выбранного номера · %d/8"%count): return false
	for width in [740,1280,1600]:
		for scale in [1.0,1.25]:
			await _resize(width,scale)
			if not _fits(review._labels) or not _check(_visible(gear._equip),"кнопка надевания"): return false
	if duplicate:
		if not _check("та же часть" in review._note.text and chosen.collection_change.before.bonus==
				chosen.collection_change.after.bonus,"дубль не даёт ещё одной части"): return false
		_key(KEY_ESCAPE)
		if not await _page("chapters"): return false
		return _check(issued==screen.receipt and before==game.snapshot and screen.labels.get_node("Loot").has_focus(),"возврат к дублю без расхода и повторной выдачи")
	if not _tap(gear._equip) or not await _page("gear"): return false
	if not _check(gear._worn_id==row.item_id and not gear._equip.visible and int(game.snapshot.revision)==int(before.revision)+1
			and gear._latest.collection.bonus==chosen.collection_change.after.bonus
			and Collection.bonus(after.bonus) in review._note.text and "%d/8"%count in review._note.text
			and ("За 8 частей" in review._note.text)==(count in [6,7]),"эффект выбранной части на герое"): return false
	if not _fits(review._labels): return false
	if int(row.item.slot) in [12,13] and not _check(gear._worn(hand).id==row.item_id
			and gear._worn(25-hand).get("id")!=row.item_id,"номер занят только на выбранной руке"): return false
	var equipped: Dictionary = game.snapshot.duplicate(true)
	# session/focus.rs добавляет campaign_id для gear, в chapters его нет.
	equipped.erase("campaign_id")
	if not _tap(gear._retry) or not await _page("chapters"): return false
	var actual := Collection.family(screen.view.collection,family_id)
	return _check(issued==screen.receipt and actual==after and game.snapshot==equipped,
			"сохранён итог и фактический состав без повторного начисления")


func _protection() -> bool:
	if screen.modal.visible: _key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	if not _check(screen.world.visible,"из главы к карте"): return false
	_key(KEY_ESCAPE)
	if not await _page("home"): return false
	game._send({"op":"bag"})
	if not await _page("bag"): return false
	var bag = game.get_node("Bag")
	for i in grants.size():
		var row: Dictionary = bag._rows[grants[i].item_id]
		if not _check(row.part==grants[i].item.part and (row.owner_id=="1" and not row.can_salvage
				if i<2 else row.owner_id.is_empty()),"надетые защищены, дубли остаются на складе"): return false
	if stage!=128: return true
	await _resize(1280,1.0)
	var snapshot: Dictionary = game.snapshot.duplicate(true)
	if not _tap(bag._rules_button): return false
	var rules = bag._automatic
	rules._enabled.button_pressed = true
	for menu in rules._menus: menu.select(1)
	if not _tap(rules._trial) or not await _page("bag"): return false
	var checked := []
	for line in rules._offer.rows:
		var part: Dictionary = bag._rows[line.id].get("part",{})
		if int(part.get("code",0)) not in [5,6,7,8]: continue
		if not _check(line.keep and not line.reason.is_empty(),"проба авторазбора сохраняет оставшиеся части"): return false
		checked.append(int(part.code))
	_key(KEY_ESCAPE)
	if not await _page("bag"): return false
	_key(KEY_ESCAPE)
	return _check(checked.has(7) and checked.has(8) and snapshot==game.snapshot,"отмена пробы сохраняет имущество")


func _finish_and_reverse() -> bool:
	var bag = game.get_node("Bag")
	for code in [7,8]:
		var index: int = bag._rows.values().find_custom(func(r): return r.get("part",{}).get("code")==code)
		if not _check(index>=0,"нужна недостающая часть %d"%code): return false
		var row: Dictionary = bag._rows.values()[index]
		var after := Collection.result(row)
		if not _check(after.count==code and after.max_threshold==8 and after.worn.size()==code
				and after.missing.size()==8-code and ("За 8 частей" in Collection.effects(after))==(code==7),
				"состав и следующая цель · %d/8"%code): return false
		var old := ""
		for current in bag._rows.values():
			if current.slot==row.slot and current.owner_id=="1": old=current.id
		if not await _replace(row.id): return false
		if code==7: continue
		var swap: Dictionary = row.collection_change
		if not _check(bag._rows.has(old) and not bag._rows[old].has("part"),"прежняя вещь на складе"): return false
		var reverse: Dictionary = bag._rows[old].collection_change
		if not _check(reverse.before==swap.after and reverse.after==swap.before
				and "−" in Collection.change(bag._rows[old]),"обратная замена снимает последнюю прибавку"): return false
		if not await _replace(old): return false
		if not _check(bag._rows[row.id].collection_change==swap,"восстановлены оба расчёта примерки"): return false
	return true


func _other_hero() -> bool:
	var bag = game.get_node("Bag")
	var id: String = issued.loot[1].item_id
	var other: Dictionary = game.snapshot.heroes.filter(func(h): return h.id!="1").front()
	bag._change_hero({"op":"select_hero","id":other.id,"page":"bag"})
	if not await _page("bag"): return false
	var row: Dictionary = bag._rows[id]
	bag._inspect(id)
	var text: String = bag._details.get_parsed_text()
	var owner: String = bag._hero_names.get("1",row.owner)
	return _check(bag._hero_id==other.id and row.owner_id=="1" and row.slot==hand and bag._gear.disabled
			and "№"+id in text and "Владелец · "+owner in text and Collection.tag(row) in text
			and Collection.SLOTS[hand]+" · " in text and Collection.SLOTS[25-hand]+" · " not in text,
			"для другого героя видны владелец, номер и фактическая рука без подмены")


func _run() -> void:
	deadline = Time.get_ticks_msec()+90000
	var scenario := OS.get_environment("GL_COLLECTION")
	if not _check(scenario in ["iv","v"],"нужен GL_COLLECTION=iv или v"): return
	stage = 128 if scenario=="iv" else 199
	hand = 13 if OS.get_environment("GL_COLLECTION_SINGLE")=="1" else 12
	if not await _import(): return
	screen = game.get_node("Chapters")
	gear = game.get_node("Gear")
	if not _tap(game.get_node("Home")._entrances.gate) or not await _page("chapters"): return
	if not await _odds(115,20,[12]): return
	if stage==128:
		if not await _odds(128,10,[5,6]): return
	elif not await _odds(199,8,[47,48]): return
	if not await _series_drops(): return
	if not await _protection(): return
	if stage==128 and (not await _finish_and_reverse() or not await _other_hero()): return
	print("COLLECTION_DROPS_OK ",scenario)
	quit(0)
