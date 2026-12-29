extends "res://verification/wardrobe.gd"

# Обычные команды в пустой помеченной папке. Для двух одинаковых колец
# отдельно используем вымышленную пару из проверки гардероба.


func _geometry() -> bool:
	var window := Rect2(Vector2.ZERO,root.size).grow(1)
	var pair: Control = gear._board.pair
	var boxes: Array[Control] = []
	for button: Button in gear._board.get_children().filter(func(node): return node is Button):
		if not button.is_visible_in_tree(): continue
		var bounds := _bounds(button)
		if not _check(window.encloses(bounds),"кнопка за краем "+button.name): return false
		if button in [gear._goal,gear._fit,gear._others,gear._hold,gear._equip,gear._trial,gear._forge,
				gear._more,gear._pin,gear._filter,gear._sort]:
			var room := button.size.x - button.get_theme_stylebox("normal").get_minimum_size().x
			if button.icon != null: room -= 24
			var px := button.get_theme_font_size("font_size")
			var line := button.get_theme_font("font").get_string_size(button.text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
			if not _check(line <= room,"текст кнопки %s · %d из %d" % [button.text,line,room]): return false
		for other in boxes:
			if not _check(not bounds.intersects(_bounds(other)),"перекрытие кнопок "+button.name+" и "+other.name): return false
		boxes.append(button)
	for label: Label in pair.get_children():
		if not label.visible: continue
		var bounds := _bounds(label)
		if not _check(_bounds(pair).grow(1).encloses(bounds),"граница подписи "+label.name): return false
		for other in boxes:
			if not _check(not bounds.grow(-0.2).intersects(_bounds(other)),"перекрытие "+label.name+" и "+other.name): return false
		var font := label.get_theme_font("font")
		var px := label.get_theme_font_size("font_size")
		if not _check(font.get_height(px) <= label.size.y+1 and (font.get_string_size(label.text,
				HORIZONTAL_ALIGNMENT_LEFT,-1,px).x <= label.size.x or not label.tooltip_text.is_empty()),
				"подпись или подсказка "+label.name): return false
		boxes.append(label)
	var primary := _bounds(gear._equip)
	return _check(gear._slots.size() == 16 and _visible(gear._equip)
			and is_equal_approx(primary.size.x,_bounds(pair).size.x)
			and primary.position.y > _bounds(pair).end.y,"основное действие под обеими карточками")


func _values(item: Dictionary) -> bool:
	var pair = gear._board.pair
	if not _check(pair.visible and item.has("score") and not pair._score.is_empty(),"нужна библиотека с оценкой"): return false
	var score: Dictionary = item.score
	var color: Color = pair.get_node("Delta").get_theme_color("font_color")
	if not _check(pair.get_node("After").get_theme_color("font_color") == color
			and ((score.tone == "gain" and color.g > color.r) or (score.tone == "loss" and color.r > color.g)
			or (score.tone == "neutral" and color == pair.get_node("Before").get_theme_color("font_color"))),
			"цвет оценки и изменения"): return false
	if not _check(pair.get_node("Before").text == score.before and pair.get_node("After").text == score.after
			and pair.get_node("Delta").text == score.delta and pair.get_node("Score").tooltip_text == score.hint,
			"полоса и объяснение должны быть из одного снимка"): return false
	for i in item.comparison.size():
		var row: Dictionary = item.comparison[i]
		var left: Label = pair.get_node("WornValue"+str(i))
		var right: Label = pair.get_node("BagValue"+str(i))
		var delta: Label = pair.get_node("BagDelta"+str(i))
		var ink: Color = right.get_theme_color("font_color")
		if not _check(left.text == row.before and right.text == row.after and delta.text == row.delta
				and delta.get_theme_color("font_color") == ink,"пара значений и подписанная разница"): return false
		match row.tone:
			"gain":
				if not _check(ink.g > ink.r and delta.text.begins_with("+"),"рост"): return false
			"loss":
				if not _check(ink.r > ink.g and delta.text.begins_with("−"),"снижение"): return false
			_:
				if not _check(ink == left.get_theme_color("font_color") and delta.text == "0","без перемен"): return false
	return _geometry()


func _explanation(hint: String) -> bool:
	var focus := root.gui_get_focus_owner()
	var score: Label = gear._board.pair.get_node("Score")
	var motion := InputEventMouseMotion.new()
	motion.position = _bounds(score).get_center()
	motion.global_position = motion.position
	root.push_input(motion,false)
	await create_timer(0.85).timeout
	for window in root.get_embedded_subwindows():
		if not window.visible: continue
		for label: Label in window.find_children("*","Label",true,false):
			if label.text != hint: continue
			return _check(root.gui_get_focus_owner() == focus and label.get_line_count() == label.get_visible_line_count()
					and Rect2i(root.get_visible_rect()).encloses(Rect2i(window.position,window.size)),
					"объяснение целиком в окне без перехвата фокуса")
	return _check(false,"наведение на оценку должно объяснять расчёт")


func _live() -> bool:
	if not await _start(): return false
	var origin: Button = game.get_node("Home")._buttons.gear
	if not _tap(origin) or not await _page("gear"): return false
	gear = game.get_node("Gear")
	for width in [740,1280]:
		for zoom in [1.0,1.25]:
			await _resize(width,zoom)
			var before: Dictionary = game.snapshot.duplicate(true)
			var row: Button = gear._rows[0]
			if not _tap(row): return false
			await process_frame
			var chosen: Dictionary = gear._chosen()
			if not _values(chosen) or not await _explanation(chosen.score.hint): return false
			var point := _bounds(gear._equip).get_center()
			if zoom == 1.0:
				gear._more.grab_focus()
				_key(KEY_ENTER)
				await process_frame
				if not _check(gear._choice.visible and chosen.score.hint in gear._choice.list.get_child(0).text,
						"подсказка оценки доступна с клавиатуры"): return false
				_key(KEY_ESCAPE)
				await process_frame
				if not _check(gear._more.has_focus() and game.snapshot == before,"выход из описания"): return false
				if not _tap(gear._equip): return false
			else:
				_key(KEY_ENTER)
				if not _check(gear._equip.has_focus() and game.snapshot == before,"Enter только выбирает действие"): return false
				_key(KEY_ENTER)
			_mouse(point,true)
			if not await _page("gear"): return false
			_mouse(point,true)
			await process_frame
			if not _check(gear._worn_id == chosen.id and game.pending == "" and
					int(game.snapshot.revision) == int(before.revision)+1 and game.snapshot.gold == before.gold
					and game.snapshot.metal == before.metal,"ровно одна бесплатная замена"): return false
			if not _check(gear._board.pair._score.is_empty() and not gear._board.pair.get_node("Score").visible,
					"после замены не остаётся прошлой оценки"): return false
			print("PAIR ",width," ",zoom," ",_bounds(gear._equip))
	_key(KEY_ESCAPE)
	return await _page("home") and _check(origin.has_focus(),"возврат к исходному входу")


func _two_rings() -> bool:
	gear = Gear.instantiate()
	root.add_child(gear)
	var view := _view(12)
	var ring: Dictionary = view.rows.back()
	ring.score = {"before":"1","after":"1","delta":"0","tone":"neutral","hint":"Общая строка"}
	var rows := [
		{"label":"1 враг без щита","before":"12","after":"15","delta":"+3","tone":"gain"},
		{"label":"2 врага, цель без щита","before":"17","after":"15","delta":"−2","tone":"loss"},
		{"label":"1 враг со щитом","before":"15","after":"15","delta":"0","tone":"neutral"}]
	var first: Dictionary = ring.ring_comparisons[0]
	var second: Dictionary = ring.ring_comparisons[1]
	first.score = {"before":"30","after":"35","delta":"+5","tone":"gain","hint":"Первое"}
	second.score = {"before":"40","after":"35","delta":"−5","tone":"loss","hint":"Второе"}
	first.comparison = rows
	second.comparison = rows
	gear.present(view)
	if not _check(gear._equip.disabled,"нужно явно выбрать место"): return false
	for width in [740,1280]:
		for zoom in [1.0,1.25]:
			await _resize(width,zoom)
			for i in [1,0]:
				if not _tap(gear._rings[i]): return false
				await process_frame
				if not _check(gear.selected_item_id() == TARGET and gear._worn_id == str(13+i),
						"смена места сохраняет экземпляр"): return false
				var id: Label = gear._board.pair.get_node("BagId")
				if not _check(id.text.ends_with(TARGET.right(4)) and id.tooltip_text == "№"+TARGET,
						"последние цифры на карточке и полный номер в подсказке"): return false
				if not _values(ring.ring_comparisons[i]): return false
	second.erase("score")
	if not _tap(gear._rings[1]): return false
	if not _check(gear._board.pair._score.is_empty(),"не подменять отсутствующую оценку оценкой другой руки"): return false
	gear.free()
	return true


func _run() -> void:
	if not await _live() or not await _two_rings(): return
	print("GEAR_COMPARISON_OK")
	quit(0)
