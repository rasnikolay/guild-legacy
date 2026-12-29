extends "res://verification/collection_live.gd"

# Учебный экспорт с двумя семьями на одном герое. Импорт и все последующие
# команды работают в новой копии, до старта проверяются HOME, user:// и звук.
var _limit := 4


func _fourth_stage(entry: Dictionary) -> bool:
	if entry.count!=4 or Collection.capacity(entry)!=_limit: return false
	if _limit==4: return not entry.has("next_bonus") and not entry.has("next_threshold")
	return entry.get("next_threshold",0)==6 and not Collection.bonus(entry.get("next_bonus",{})).is_empty()


func _row_at(count: int) -> Dictionary:
	for item: Dictionary in game.get_node("Bag")._rows.values():
		if not item.has("part") or not item.has("collection_change"): continue
		var change: Dictionary = item.collection_change
		var before := Collection.family(change.before,int(item.part.family))
		var after := Collection.result(item)
		if before.get("count",0)==count and after.get("count",0)==count+1: return item
	return {}


func _restore_item(row: Dictionary) -> bool:
	var bag = game.get_node("Bag")
	var swap: Dictionary = row.collection_change
	var old := ""
	for item in bag._rows.values():
		if item.slot==row.slot and item.owner_id==bag._hero_id: old=item.id
	if not await _replace(row.id): return false
	if not old.is_empty():
		var reverse: Dictionary = bag._rows[old].collection_change
		if not _check(reverse.before.stats==swap.after.stats and reverse.after.stats==swap.before.stats
				and "−" in Collection.change(bag._rows[old]),"обратная примерка и потеря эффекта"): return false
		return await _replace(old)
	bag._inspect(row.id)
	if not _tap(bag._gear) or not await _page("gear"): return false
	if not _check("4/%d"%_limit in gear._board.pair.get_node("Collection").text
			and gear._equip.text=="Снять","комплект надет, доступно снятие"): return false
	gear._equip.grab_focus()
	_key(KEY_ENTER)
	if not await _page("gear"): return false
	if not _check(gear._latest.collection.bonus==swap.before.bonus
			and gear._catalog.by_id[row.id].collection_change.before.stats==swap.before.stats,
			"после снятия восстановлены показатели героя"): return false
	_key(KEY_ESCAPE)
	return await _page("bag")


func _gear_levels() -> bool:
	game._send({"op":"bag"})
	if not await _page("bag"): return false
	var fourth := _row_at(3)
	if not _check(fourth.has("thresholds"),"в архиве нужна четвёртая часть"): return false
	var after := Collection.result(fourth)
	_limit = 8 if after.has("max_threshold") and fourth.thresholds.size()==4 else 4
	if not _check(fourth.thresholds.size()==_limit/2 and _fourth_stage(after)
			and after.missing.is_empty() and "4/%d"%_limit in Collection.change(fourth),
			"после четвёртой части виден предел, но нет закрытых источников"): return false
	if not await _restore_item(fourth): return false
	var third := _row_at(2)
	if not _check(not third.is_empty() and third.collection_change.before.bonus==third.collection_change.after.bonus
			and Collection.result(third).next_threshold==4,"третья часть оставляет прежний бонус"): return false
	if not await _replace(third.id): return false
	_key(KEY_ESCAPE)
	if not await _page("home"): return false
	return _tap(game.get_node("Home")._entrances.gate) and await _page("chapters")


func _chances() -> Dictionary:
	var selected := {}
	var checked := 0
	var snapshot: Dictionary = game.snapshot.duplicate(true)
	for i in screen.view.entries.size():
		var drops: Array = screen.view.entries[i].get("drops",[])
		if drops.size()!=1 or not drops[0].item.has("part"): continue
		var row: Dictionary = drops[0]
		var part: Dictionary = row.item.part
		var family := Collection.family(screen.view.collection,int(part.family))
		if not _select_stage(screen,i+1): return {}
		if not _press("Drops"): return {}
		_key(KEY_TAB)
		_key(KEY_ENTER)
		var modal = screen.modal
		if not _check(modal.card.pinned and row.first_pct==0 and row.repeat_pct>0
				and modal.sheet.get_node("Odds0_0").text=="0 %"
				and modal.sheet.get_node("Odds0_1").text=="%d %%"%row.repeat_pct
				and modal.card.get_node("Condition").text.contains("3/%d"%_limit),
				"один источник, реальные шансы, прогресс на герое"): return {}
		if not await _card_scales(row): return {}
		_key(KEY_ESCAPE)
		if not _check(modal.sheet.get_node("Icon0").has_focus(),"фокус значка"): return {}
		_key(KEY_ESCAPE)
		if not _check(screen.labels.get_node("Drops").has_focus(),"фокус этапа"): return {}
		for missing in family.missing:
			if missing.code==part.code:
				if not _check(missing.repeat_pct==row.repeat_pct and missing.first_pct==row.first_pct
						and "%d %%"%row.repeat_pct in Collection.sources(family),
						"тот же шанс в сводке недостающих частей"): return {}
				selected=row
		checked+=1
	if not _check(checked==4 and not selected.is_empty() and snapshot==game.snapshot,
			"все доступные прогнозы открыты без боя"): return {}
	return selected


func _repeat(row: Dictionary) -> bool:
	if not _select_stage(screen,int(row.item.part.stage)): return false
	for series in 12:
		if not _press("Single"): return false
		if screen.modal.visible and not _press("Go"): return false
		if not await _page("chapters"): return false
		if not _check(screen.receipt.wins>0,"нужна победа на выбранном этапе"): return false
		if not screen.receipt.loot.is_empty(): break
	var issued: Dictionary = screen.receipt.duplicate(true)
	if not _check(not issued.loot.is_empty() and issued.loot.all(func(grant): return grant.item==row.item),
			"все экземпляры получены по прогнозу"): return false
	var id: String = issued.loot[0].item_id
	var before: Dictionary = game.snapshot.duplicate(true)
	if not _press("Loot"): return false
	if issued.loot.size()>1 and not _press("Item0"): return false
	if not await _page("gear"): return false
	var review = gear._review
	var expected := Collection.result(review._right)
	if not _check(review._right.id==id and _fourth_stage(expected) and "4/%d"%_limit in review._note.text,
			"сравнение четвёртой части из результата"): return false
	for width in [740,1280,1600]:
		for scale in [1.0,1.25]:
			await _resize(width,scale)
			if not _fits(review._labels) or not _check(_visible(gear._equip),"кнопка надевания"): return false
	_key(KEY_ESCAPE)
	if not await _page("chapters"): return false
	if not _check(screen.receipt==issued and game.snapshot==before,"возврат без начислений"): return false
	_key(KEY_ENTER)
	if not await _page("gear"): return false
	if not _tap(gear._equip) or not await _page("gear"): return false
	if not _check(gear._worn_id==id and gear._review._note.text.contains(Collection.bonus(expected.bonus))
			and not gear._review._note.text.contains("За 4")
			and gear._review._note.text.contains("За 6 частей")==(_limit>4),"действующие прибавки надетого комплекта"): return false
	var revision: String = str(game.snapshot.revision)
	if not _tap(gear._retry) or not await _page("chapters"): return false
	return _check(issued==screen.receipt and revision==str(game.snapshot.revision) and
			Collection.family(screen.view.collection,int(row.item.part.family)).count==4,
			"тот же результат с обновлённым снаряжением")


func _duplicate(part: Dictionary) -> bool:
	_key(KEY_ESCAPE)
	if not _check(screen.world.visible,"из главы к карте"): return false
	_key(KEY_ESCAPE)
	if not await _page("home"): return false
	game._send({"op":"bag"})
	if not await _page("bag"): return false
	var bag = game.get_node("Bag")
	for item: Dictionary in bag._rows.values():
		if item.get("part",{}).get("code")!=part.code or not item.owner_id.is_empty(): continue
		var swap: Dictionary = item.collection_change
		if not _check(swap.after.bonus==swap.before.bonus and Collection.result(item).count==4
				and "та же часть" in Collection.change(item),"складской дубль не открывает ещё один бонус"): return false
		return await _replace(item.id)
	return _check(false,"нужна ещё одна копия выданной части")


func _run() -> void:
	deadline = Time.get_ticks_msec()+60000
	if not await _import(): return
	screen = game.get_node("Chapters")
	gear = game.get_node("Gear")
	if not await _gear_levels(): return
	var target := await _chances()
	if target.is_empty() or not await _repeat(target) or not await _duplicate(target.item.part): return
	print("COLLECTION_LEVELS_OK")
	quit(0)
