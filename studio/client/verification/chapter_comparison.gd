extends "res://verification/chapter_loot.gd"

# Получаем экземпляры только командами игры в новом профиле.
func _advance_to(stage: int) -> bool:
	var needs_gold := false
	for attempt in 60:
		if screen.cleared == stage: return true
		var view: Dictionary = screen.view
		var train := -1
		for i in 2:
			if view.lessons[i] < view.limit and int(view.gold) >= view.prices[i]:
				train = i
				break
		if train >= 0:
			screen._order({"kind":"train","index":train})
			if not await _page("chapters"): return false
			needs_gold = false
		elif needs_gold:
			screen._pick(screen.cleared)
			for i in 5:
				if not _deploy() or not await _page("chapters") or not _finish_view(): return false
			needs_gold = false
		else:
			screen._pick(int(view.goal))
			if not _deploy() or not await _page("chapters"): return false
			needs_gold = screen.receipt.last.status != "win"
			if not _finish_view(): return false
	return _check(false,"не удалось пройти к проверяемому рубежу")


func _compare(stage: int, previous: String) -> String:
	var rows: Array = screen.view.entries[stage-1].drops
	var preview: Dictionary = rows[2]
	if not _check(preview.first_pct == 0 and preview.repeat_pct > 0 and not preview.item.property.is_empty(),
			"для сверки нужна вещь со свойством только на повторах"): return ""
	screen._pick(stage)
	# Шанс и последовательность принадлежат модели. Не подбираем номер победы.
	var index := -1
	for attempt in 150:
		if not _deploy() or not await _page("chapters") or not _finish_view(): return ""
		index = screen.receipt.loot.find_custom(func(row): return row.item == preview.item)
		if index >= 0: break
	if not _check(index >= 0,"выдача должна совпасть с прогнозом по всем свойствам"): return ""
	var found: Dictionary = screen.receipt.loot[index]
	if not _check(found.win > 1 and found.title == preview.name and found.item_id != previous,
			"новый номер и предсказанное имя"): return ""
	var issued: Dictionary = screen.receipt.duplicate(true)
	var before: Dictionary = game.snapshot.duplicate(true)
	if not _press("Loot"): return ""
	if issued.loot.size() > 1:
		for i in range(index/5):
			if not _press("Next"): return ""
		var button: Button = screen.modal.sheet.get_node("Item%d"%index)
		if not _check(button.get_node("Stat").text.contains(found.item.property),
				"условие должно быть видно уже в списке находок"): return ""
		if not _press("Item%d"%index): return ""
	if not await _page("gear"): return ""
	var review = gear._review
	if not _check(review._right.id == found.item_id and review._right.name == found.title
			and review._right.shape == found.item.shape and review._right.stat == found.item.stat
			and review._right.effective_trait == found.item.effective_trait
			and review._right.effect+" · "+review._right.condition == found.item.property,
			"сравнение должно открыть тот же экземпляр с действующим свойством"): return ""
	if previous != "" and not _check(review._left.id == previous,"на герое должна остаться старая вещь"): return ""
	for width in [740,1280]:
		for scale in [1.0,1.25]:
			await _resize(width,scale)
			var labels: Array = review._labels.get_children()
			for text in [found.title+"  "+review._right.rank,found.item.property,found.item.stat]:
				var pos := labels.find_custom(func(label): return label.text == text)
				if not _check(pos >= 0 and labels[pos].tooltip_text.is_empty()
						and _bounds(review).encloses(_bounds(labels[pos])),"подпись должна помещаться · "+text): return ""
	_key(KEY_ESCAPE)
	if not await _page("chapters"): return ""
	if not _check(screen.receipt == issued and game.snapshot == before,"возврат без повторной выдачи"): return ""
	if screen.modal.visible: _key(KEY_ESCAPE)
	screen.inspect_reward(index)
	if not await _page("gear") or not _tap(gear._equip) or not await _page("gear"): return ""
	if not _check(gear._worn_id == found.item_id and not gear._equip.visible,"надет выданный номер"): return ""
	if not _tap(gear._retry) or not await _page("chapters"): return ""
	return found.item_id


func _run() -> void:
	deadline = Time.get_ticks_msec()+60000
	if not await _start() or not await _prepare(): return
	screen = game.get_node("Chapters")
	gear = game.get_node("Gear")
	if not await _threshold() or not await _first(): return
	var ids := PackedStringArray()
	var previous := ""
	for stage in [20,30]:
		if not await _advance_to(stage): return
		previous = await _compare(stage,previous)
		if previous == "": return
		ids.append(previous)
	game._send({"op":"bag"})
	if not await _page("bag"): return
	var bag = game.get_node("Bag")
	for width in [740,1280]:
		for scale in [1.0,1.25]:
			await _resize(width,scale)
			for id in ids:
				bag._inspect(id)
				var row: Dictionary = bag._rows[id]
				var details: String = bag._details.get_parsed_text()
				if not _check(details.contains(row.stat) and details.contains(row.effect+" · "+row.condition)
						and details.count(row.source) == 1 and (row.owner_id == game.snapshot.hero_id) == (id == ids[1]),
						"сумка должна различать надетую и заменённую вещи"): return
	print("CHAPTER_COMPARISON_OK")
	quit(0)
