extends "res://verification/chapter_cards.gd"

const Collection := preload("res://r02/gear/collection.gd")


func _import() -> bool:
	var home := OS.get_environment("HOME")
	var fixture := home.path_join("ready.glstudio")
	if not _check(DisplayServer.get_name()=="headless" and AudioServer.get_driver_name()=="Dummy"
			and home.begins_with("/private/tmp/gl-") and OS.get_environment("CFFIXED_USER_HOME")==home
			and OS.get_user_data_dir().begins_with(home+"/") and FileAccess.file_exists(fixture)
			and not DirAccess.open(home).is_link(fixture),"нужен изолированный учебный архив"): return false
	if not await _start(): return false
	game._send({"op":"saves"})
	if not await _page("saves"): return false
	game._send({"op":"preview","path":fixture})
	if not await _page("saves"): return false
	if not _tap(game.get_node("Saves")._confirm): return false
	return await _page("home")


func _fits(panel: Control) -> bool:
	for label: Label in panel.find_children("*","Label",true,false):
		if not label.is_visible_in_tree() or label.text.is_empty(): continue
		var points := label.get_theme_font_size("font_size")
		var bounds := label.get_theme_font("font").get_string_size(label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,points)
		var fits := label.get_line_count() <= label.get_visible_line_count()
		if label.autowrap_mode==TextServer.AUTOWRAP_OFF: fits = fits and bounds.x <= label.size.x
		if not _check(fits and _bounds(panel).grow(1).encloses(_bounds(label)),
				"подпись без обрезания · %s · %s" % [panel.name,label.name]): return false
	return true


func _card_scales(row: Dictionary) -> bool:
	for width in [740,1280,1600]:
		for scale in [1.0,1.25]:
			await _resize(width,scale)
			if not _matches(screen.modal.card,row) or not _fits(screen.modal.sheet): return false
	return true


func _checked_pair(row: Dictionary) -> bool:
	var swap: Dictionary = row.collection_change
	var panel = gear._board.pair
	for width in [740,1280,1600]:
		for scale in [1.0,1.25]:
			await _resize(width,scale)
			if not _check(panel.visible and _visible(gear._equip) and gear.selected_item_id()==row.id
					and panel.get_node("Collection").text==Collection.change(row),
					"эффект выбранного номера до надевания"): return false
			for i in 3:
				var metric: String = Collection.METRICS[i]
				if not _check(int(panel.get_node("WornValue%d"%i).text)==swap.before.stats[metric]
						and int(panel.get_node("BagValue%d"%i).text)==swap.after.stats[metric],
						"итог после надевания для "+metric): return false
			if not _fits(panel): return false
	return true


func _replace(id: String) -> bool:
	var bag = game.get_node("Bag")
	var row: Dictionary = bag._rows[id]
	bag._selected=id
	bag._refresh()
	await process_frame
	var index: int = bag._filtered.find(row) % bag.PAGE
	var inspect: Button = bag._list.get_child(index).get_node("Inspect")
	bag._scroll.ensure_control_visible(inspect)
	for width in [740,1280]:
		for scale in [1.0,1.25]:
			await _resize(width,scale)
			if not _check(inspect.get_meta("item")==id and _visible(inspect)
					and _visible(bag._gear) and inspect.accessibility_name.contains("часть ")==row.has("part")
					and (not row.has("part") or inspect.accessibility_name.contains(Collection.tag(row))),
					"строка сумки и переход к снаряжению"): return false
			if not _fits(inspect): return false
	if not _tap(inspect): return false
	var details: String = bag._details.get_parsed_text()
	if not _check(details.contains(Collection.change(row)) and details.contains(Collection.totals(row))
			and (not row.has("part") or details.contains(Collection.source(row))),
			"та же часть и изменение в сумке"): return false
	if not _tap(bag._gear) or not await _page("gear") or not await _checked_pair(row): return false
	if not _tap(gear._more): return false
	var description: String = gear._choice.list.get_child(0).text
	if not _check(description.contains(Collection.change(row)) and description.contains(Collection.totals(row)),
			"сравнение в подробностях"): return false
	_key(KEY_ESCAPE)
	var revision := int(game.snapshot.revision)
	if not _tap(gear._equip) or not await _page("gear"): return false
	if not _check(gear._worn_id==id and int(game.snapshot.revision)==revision+1
			and gear._latest.collection.bonus==row.collection_change.after.bonus,
			"команда должна надеть выбранный номер с обещанным бонусом"): return false
	_key(KEY_ESCAPE)
	return await _page("bag")


func _pairs() -> bool:
	game._send({"op":"bag"})
	if not await _page("bag"): return false
	var bag = game.get_node("Bag")
	var candidates: Array = bag._rows.values().filter(func(row): return row.has("part") and row.owner_id=="")
	if not _check(candidates.size()==2,"нужны две складские части учебного архива"): return false
	for candidate in candidates:
		var current: Dictionary = bag._rows[candidate.id]
		var swap: Dictionary = current.collection_change
		if not _check(swap.after.bonus!=swap.before.bonus and current.has("pair_bonus"),
				"вторая часть должна добавить эффект"): return false
		if not await _replace(current.id): return false
	var ordinary: Array = bag._rows.values().filter(func(row): return (not row.has("part") and row.owner_id==""
			and row.has("collection_change") and row.collection_change.before.bonus!=row.collection_change.after.bonus))
	if not _check(not ordinary.is_empty(),"нужна обычная вещь для замены"): return false
	if not await _replace(ordinary[0].id): return false
	return true


func _repeat_part() -> bool:
	_key(KEY_ESCAPE)
	if not await _page("home"): return false
	if not _tap(game.get_node("Home")._entrances.gate) or not await _page("chapters"): return false
	var stage := 50
	if not _select_stage(screen,stage): return false
	var drops: Array = screen.view.entries[stage-1].drops
	var index := drops.find_custom(func(row): return row.item.has("part"))
	if not _check(index>=0,"метка доступного источника"): return false
	var preview: Dictionary = drops[index]
	if not _press("Drops"): return false
	var modal = screen.modal
	if not _press("Icon%d"%index): return false
	if not await _card_scales(preview): return false
	if not _check(modal.card.get_node("Part").text==Collection.source(preview.item)
			and modal.card.get_node("Odds").text.contains("%d %%"%preview.repeat_pct),
			"название и шанс прогноза"): return false
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	var chosen := -1
	for attempt in 5:
		if not _deploy() or not await _page("chapters") or not _finish_view(): return false
		if not _check(screen.receipt.wins==1 and screen.receipt.last.stage==stage, "один повтор пройденного этапа"): return false
		chosen = screen.receipt.loot.find_custom(func(row): return row.item.has("part"))
		if chosen>=0: break
	if not _check(chosen>=0,"нужна реальная выдача"): return false
	var issued: Dictionary = screen.receipt.duplicate(true)
	var row: Dictionary = issued.loot[chosen]
	var ids := {}
	for grant in issued.loot:
		if not _check(not ids.has(grant.item_id),"каждый номер отдельный"): return false
		ids[grant.item_id]=true
	if not _check(row.item==preview.item,"выданная часть должна совпасть с прогнозом"): return false
	var state: Dictionary = game.snapshot.duplicate(true)
	if issued.loot.size()>1:
		if not _press("Loot"): return false
		for i in range(chosen/5):
			if not _press("Next"): return false
		if not _press("Icon%d"%chosen): return false
		if not await _card_scales(row): return false
		if not _check(modal.card.get_node("Number").text=="№"+row.item_id
				and modal.card.get_node("Part").text==Collection.source(row.item),
				"номер и часть проверяемого экземпляра"): return false
		_key(KEY_ESCAPE)
		if not _press("Item%d"%chosen): return false
	elif not _press("Loot"): return false
	if not await _page("gear"): return false
	for width in [740,1280]:
		for zoom in [1.0,1.25]:
			await _resize(width,zoom)
			var review = gear._review
			if not _fits(review._labels): return false
			if not _check(review._right.id==row.item_id and review._right.part==row.item.part
					and review._note.text==Collection.describe_change(review._right)
					and review._labels.has_node("Before") and review._labels.has_node("After")
					and review._note.get_line_count()<=review._note.get_visible_line_count(),
					"сравнение из итога без обрезания"): return false
	_key(KEY_ESCAPE)
	if not await _page("chapters"): return false
	if not _check(issued==screen.receipt and state==game.snapshot,"в том же итоге нет повторной выдачи"): return false
	if not _press("Item%d"%chosen if issued.loot.size()>1 else "Loot") or not await _page("gear"): return false
	var predicted: Dictionary = gear._review._right.collection_change.after.bonus
	if not _tap(gear._equip) or not await _page("gear"): return false
	if not _check(gear._worn_id==row.item_id and gear._latest.collection.bonus==predicted
			and gear._review._note.text.contains(Collection.bonus(row.item.pair_bonus))
			and not gear._equip.visible and int(game.snapshot.revision)==int(state.revision)+1,
			"после надевания показан эффект выданной части"): return false
	var equipped: Dictionary = game.snapshot.duplicate(true)
	if not _tap(gear._retry) or not await _page("chapters"): return false
	if not _check(issued==screen.receipt and screen.view.collection.bonus==predicted,
			"возврат к этапу с тем же итогом и новым эффектом"): return false
	for field in ["revision","gold","metal","equipment"]:
		if not _check(game.snapshot[field]==equipped[field],"без повторной выдачи · "+field): return false
	return true


func _run() -> void:
	deadline = Time.get_ticks_msec()+60000
	if not await _import(): return
	screen = game.get_node("Chapters")
	gear = game.get_node("Gear")
	if OS.get_environment("GL_TEST_OLD")=="1":
		game._send({"op":"bag"})
		if not await _page("bag"): return
		if not _check(game.get_node("Bag")._rows.values().all(func(row): return not row.has("part")),
				"старым экземплярам нельзя назначать часть задним числом"): return
		print("COLLECTION_OLD_OK")
	else:
		if not await _pairs() or not await _repeat_part(): return
		print("COLLECTION_LIVE_OK")
	quit(0)
