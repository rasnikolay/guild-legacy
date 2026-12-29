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
		if button in [gear._fit_menu,gear._hold,gear._equip,gear._trial,gear._forge,
				gear._more,gear._pin,gear._filter,gear._sort,gear._inventory_tab,gear._compare_tab]:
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


func _property(key: String, title: String, expected: String, spoken: String, ink: Color) -> bool:
	var label: Label = gear._board.pair.get_node(key)
	var amount: Label = gear._board.pair.get_node(key+"Amount")
	var px := label.get_theme_font_size("font_size")
	return _check(label.is_visible_in_tree() and amount.is_visible_in_tree() and label.text == title
			and amount.text == expected and label.accessibility_name == spoken and label.position.y == amount.position.y
			and label.get_theme_color("font_color") == ink and amount.get_theme_color("font_color") == ink
			and label.get_theme_font("font").get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x <= label.size.x
			and amount.get_theme_font("font").get_string_size(expected,HORIZONTAL_ALIGNMENT_LEFT,-1,
					amount.get_theme_font_size("font_size")).x <= amount.size.x,
			"Подпись, озвучивание и цвет без обрезки · "+key+" · "+label.text+" "+amount.text)


func _properties() -> bool:
	var pair = gear._board.pair
	var old := _card("1",0,"1")
	var next := _card("2",0)
	old.stat = "Атака +5"
	old.effect = "Урон +1"
	old.condition = "У цели есть щит"
	next.stat = "Атака +2"
	next.effect = "Урон +6"
	next.condition = old.condition
	next.score = {"before":"30","after":"40","delta":"+10","tone":"gain","hint":"С учётом свойства"}
	pair.present(0,"Оружие",old,next,true,gear._board.text_scale)
	if not _property("WornStat","Атака","+5 ↑","Надето, Атака +5, больше",pair.TONES.gain) or not _property(
			"BagStat","Атака","+2 ↓ −3","В сумке, Атака +2, меньше, изменение −3",pair.TONES.loss): return false
	if not _property("WornStat1","Урон · щит","+1 ↓","Надето, Урон +1, меньше, У цели есть щит",pair.TONES.loss) or not _property(
			"BagStat1","Урон · щит","+6 ↑ +5","В сумке, Урон +6, больше, изменение +5, У цели есть щит",pair.TONES.gain): return false
	if not _geometry(): return false
	var pitch: float = pair.get_node("BagStat1").position.y - pair.get_node("BagStat").position.y
	next.stat = old.stat
	next.condition = "Живы 2+ врага"
	pair.present(0,"Оружие",old,next,true,gear._board.text_scale)
	if not _property("WornStat","Атака","+5","Надето, Атака +5",pair.Art.SOFT) or not _property(
			"BagStat","Атака","+5","В сумке, Атака +5",pair.Art.SOFT): return false
	if not _property("WornStat1","Урон · щит","+1 ↑","Надето, Урон +1, больше, У цели есть щит",pair.TONES.gain) or not _property(
			"BagStat1","Урон · щит","— −1","В сумке, Урон, нет, меньше, изменение −1, У цели есть щит",pair.TONES.loss): return false
	if not _property("WornStat2","Урон · 2+","—","Надето, Урон, нет, меньше, Живы 2+ врага",pair.TONES.loss) or not _property(
			"BagStat2","Урон · 2+","+6 ↑ +6","В сумке, Урон +6, больше, изменение +6, Живы 2+ врага",pair.TONES.gain): return false
	for i in 3:
		var y: float = pair.get_node("WornStat").position.y + i*pitch
		var suffix := str(i) if i else ""
		if not _check(pitch <= 32 and pair.get_node("WornStat"+suffix).position.y == y and pair.get_node("BagStat"+suffix).position.y == y,
				"Общая сетка характеристик должна иметь постоянный шаг"): return false
	if not _geometry(): return false
	old.stat = "Здоровье +8"
	next.stat = "Здоровье +12"
	next.score = {"before":"8","after":"12","delta":"+4","tone":"gain","hint":"Без бонусов"}
	next.effect = ""
	next.condition = ""
	pair.present(1,"Нагрудник",old,next,true,gear._board.text_scale)
	if not _property("WornStat","Здоровье","+8 ↓","Надето, Здоровье +8, меньше",pair.TONES.loss) or not _property(
			"BagStat","Здоровье","+12 ↑ +4","В сумке, Здоровье +12, больше, изменение +4",pair.TONES.gain): return false
	if not _check(not pair.get_node("Score").visible and not pair.get_node("BagStat2").visible and not pair.get_node("WornStat2Amount").visible,
			"После смены вещи не должно быть повторной оценки и старого условия"): return false
	if not _geometry(): return false
	pair.present(1,"Нагрудник",{},next,true,gear._board.text_scale)
	if not _property("BagStat","Здоровье","+12","В сумке, Здоровье +12",pair.Art.SOFT) or not _property(
			"WornStat","Здоровье","—","Надето, Здоровье, нет",pair.Art.SOFT): return false
	if not _geometry(): return false
	gear._board.refresh_pair()
	return true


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
	var merged: bool = item.comparison.size() > 1 and not item.get("metric","").is_empty()
	for row: Dictionary in item.comparison:
		var first: Dictionary = item.comparison[0]
		merged = merged and row.before == first.before and row.after == first.after and row.delta == first.delta and row.tone == first.tone
	var duplicate_hit: bool = merged and not gear._worn().is_empty() and (
			gear._worn().stat == "Атака +" + item.comparison[0].before and gear._chosen().stat == "Атака +" + item.comparison[0].after)
	for i in item.comparison.size():
		var row: Dictionary = item.comparison[i]
		if merged:
			var detail: String = gear._board.get_node("Details/Text").text
			var entry := "%s    %s   ·   после %s    (%s)" % [row.label,row.before,row.after,row.delta]
			if not _check(entry in detail and (duplicate_hit or row.label in pair.get_node("Label0").tooltip_text),
					"Все условия с точными значениями должны остаться в подробностях"): return false
			if i > 0 or duplicate_hit:
				for field in ["Label","WornValue","BagValue","BagDelta"]:
					var duplicate: Label = pair.get_node_or_null(field+str(i))
					if not _check(duplicate == null or not duplicate.visible,"Одинаковый прогноз не должен повторяться"): return false
				continue
		var title: Label = pair.get_node("Label"+str(i))
		var left: Label = pair.get_node("WornValue"+str(i))
		var right: Label = pair.get_node("BagValue"+str(i))
		var delta: Label = pair.get_node("BagDelta"+str(i))
		if not _check(title.text == (item.metric if merged else row.label) and title.visible and title.position.y == left.position.y
				and left.position.y == right.position.y and right.position.y == delta.position.y,
				"условие и оба значения с разницей должны быть в одной строке"): return false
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
	if not _check(gear.heroes.visible and gear._party.all(func(tab): return not tab.visible)
			and gear._board.portrait.face.is_visible_in_tree() and gear._board.portrait.face.portrait == gear.heroes.icon
			and gear.heroes.icon != null
			and gear._board.portrait._name.text == gear._sets.hero_name,
			"для единственного героя должны быть видны его фигура и один выбор"): return false
	for width in [740,1280]:
		for zoom in [1.0,1.25]:
			await _resize(width,zoom)
			var before: Dictionary = game.snapshot.duplicate(true)
			if not _inventory(): return false
			var row: Button = gear._rows[0]
			if not _tap(row): return false
			await process_frame
			var chosen: Dictionary = gear._chosen()
			if not _values(chosen) or not await _explanation(chosen.score.hint): return false
			var pair = gear._board.pair
			var hit: Dictionary = chosen.comparison[0]
			var better: bool = hit.tone == "gain"
			if not _check(pair.get_node("WornStat").text+" "+pair.get_node("WornStatAmount").text == gear._worn().stat + (" ↓" if better else " ↑")
					and pair.get_node("BagStat").text+" "+pair.get_node("BagStatAmount").text == chosen.stat + (" ↑ " if better else " ↓ ") + hit.delta
					and pair.get_node("WornStat").get_theme_color("font_color") == (pair.TONES.loss if better else pair.TONES.gain)
					and pair.get_node("BagStat").get_theme_color("font_color") == (pair.TONES.gain if better else pair.TONES.loss)
					and hit.delta in pair.get_node("BagStat").accessibility_name,
					"Обе карточки должны отражать направление замены выбранной вещи"): return false
			if not _properties(): return false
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
			if not _property("WornStat","Атака",chosen.stat.trim_prefix("Атака "),"Надето, "+chosen.stat,pair.Art.SOFT): return false
			print("PAIR ",width," ",zoom," ",_bounds(gear._equip))
	_key(KEY_ESCAPE)
	return await _page("home") and _check(origin.has_focus(),"возврат к исходному входу")


func _step(order: Dictionary) -> bool:
	game._send({"op":"chapter","key":game.get_node("Chapters").view.key,"order":order})
	if not await _page("chapters"): return false
	var page = game.get_node("Chapters")
	if page._watching:
		page.field.frame = page.receipt.last.ticks + 25
		page.field._simulate()
		await process_frame
		_key(KEY_ESCAPE)
	return not page._watching


# Два разных кольца из обычных наград. Через JSON номера мест приходят
# числами с плавающей точкой, а не целыми, как в словаре _view().
func _earn_rings() -> bool:
	await _resize(1280,1.0)
	if not _tap(game.get_node("Home")._entrances.gate) or not await _page("chapters"): return false
	var page = game.get_node("Chapters")
	if page.view.copy:
		if not _tap(page.world.get_node("Go")): return false
		if not _tap(page.labels.get_node("Action")) or not await _page("saves"): return false
		if not _tap(game.get_node("Saves")._confirm) or not await _page("chapters"): return false
	if not _tap(page.world.get_node("Go")): return false
	for n in range(10,101,10):
		for stage in range(int(page.view.goal),n):
			if not await _step({"kind":"fight","stage":stage}): return false
		if not _check(page.view.goal == n,"подход к рубежу"): return false
		for i in 2:
			for attempt in 40:
				if int(page.view.gold) >= int(page.view.prices[i]): break
				if not await _step({"kind":"repeat","stage":n-1,"count":1}): return false
				if not _check(page.view.receipt.wins > 0,"подготовка обучения"): return false
			if not _check(int(page.view.gold) >= int(page.view.prices[i]),"нет оплаты обучения"): return false
			if not await _step({"kind":"train","index":i}): return false
		if not await _step({"kind":"fight","stage":n}): return false
		if not _check(page.view.cleared == n,"победа на рубеже"): return false
		if n % 40 == 0 and not await _step({"kind":"advance"}): return false
	game._send({"op":"home"})
	if not await _page("home"): return false
	if not _tap(game.get_node("Home")._buttons.gear) or not await _page("gear"): return false
	gear = game.get_node("Gear")
	if not _tap(gear._slots[12]): return false
	if not _check(gear._catalog.rows.size() == 2,"нужны два свободных кольца"): return false
	for i in 2:
		if gear._rows[i]._item.stat == "Атака +4":
			return _tap(gear._rows[i]) and _tap(gear._equip) and await _page("gear")
	return _check(false,"нет кольца для первого места")


func _preview_ring(slot: int, spare: String) -> bool:
	var empty := slot == 13
	var chosen: Dictionary = gear._chosen()
	var expected: Dictionary = gear._items(slot)[0]
	if not _check(chosen.id == spare and chosen.slot == slot and gear._worn(slot).is_empty() == empty
			and gear._catalog.filter == slot+2 and gear._worn_id == gear._worn(slot).get("id",""),
			"место, надетое и номер выбранного кольца"): return false
	if not _values(expected): return false
	var hit: Dictionary = expected.comparison[0]
	var score: Dictionary = expected.score
	var note := "" if empty else "Прежняя вещь вернётся на склад."
	if not _check(hit.before == "9" and hit.after == ("12" if empty else "8") and hit.delta == ("+3" if empty else "−1")
			and score.before == ("0" if empty else "20") and score.after == "15" and score.delta == ("+15" if empty else "−5")
			and gear._notice.text == note,"прогноз и возврат вещи только при замене"): return false
	if not _tap(gear._more): return false
	await process_frame
	var details: String = gear._choice.list.get_child(0).text
	_key(KEY_ESCAPE)
	return _check(gear._more.has_focus() and ("после %s    (%s)" % [hit.after,hit.delta]) in details
			and ("Оценка с бонусами   %s   ·   после 15   (%s)" % [score.before,score.delta]) in details
			and ("Пусто" in details) == empty,"подробности относятся к той же позиции")


func _empty_ring() -> bool:
	var worn: String = gear._worn(12).id
	var spare: String = gear._items(13)[0].id
	var state: Dictionary = game.snapshot.duplicate(true)
	for width in [1280,740]:
		for zoom in [1.25,1.0]:
			await _resize(width,zoom)
			if not _tap(gear._slots[12]) or not _inventory() or not _tap(gear._rows[0]): return false
			if not await _preview_ring(12,spare): return false
			if zoom == 1.25:
				gear._rings[0].grab_focus()
				_key(KEY_RIGHT)
				_key(KEY_ENTER)
			elif not _tap(gear._rings[1]): return false
			if not _check(gear._rings[1].has_focus(),"фокус у второго места"): return false
			if not await _preview_ring(13,spare): return false
			if not _check(game.snapshot == state and game.pending == "","смена позиции без надевания"): return false
	if not _tap(gear._equip) or not await _page("gear"): return false
	if not _check(gear._worn(12).id == worn and gear._worn(13).id == spare
			and gear._worn(13).comparison[0].before == "12" and int(game.snapshot.revision) == int(state.revision)+1,
			"обе вещи на герое, результат совпадает с прогнозом для пустого места"): return false
	if not _tap(gear._equip) or not await _page("gear"): return false
	for slot in [12,13]:
		if not _tap(gear._slots[slot]): return false
		if not _inventory(): return false
		if not _check(gear._total() == 1 and gear._board.inventory_size == 1 and _visible(gear._rows[0])
				and gear._rows[0]._item.id == spare and not gear._rows[1].visible,
				"снятое кольцо видно ровно один раз в фильтре "+str(slot)): return false
	_key(KEY_ESCAPE)
	return await _page("home")


func _two_rings() -> bool:
	gear = Gear.instantiate()
	root.add_child(gear)
	var view: Dictionary = JSON.parse_string(JSON.stringify(_view(12)))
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
	var saved_score: Dictionary = second.score
	second.erase("score")
	if not _tap(gear._rings[1]): return false
	if not _check(gear._board.pair._score.is_empty(),"не подменять отсутствующую оценку оценкой другой руки"): return false
	second.score = saved_score
	second.worn_id = first.worn_id
	if not _tap(gear._rings[0]) or not _tap(gear._rings[1]): return false
	if not _check(gear._equip.disabled and gear._trial.disabled and gear._board._lines.is_empty() and not gear._summary.visible
			and gear._board.pair._score.is_empty() and "Сравнение изменилось" in gear._notice.text,
			"при несовпадении номера надетого кольца обе команды и старый прогноз недоступны"): return false
	if not _tap(gear._more): return false
	var description: String = gear._choice.list.get_child(0).text
	_key(KEY_ESCAPE)
	if not _check("Оценка с бонусами" not in description and "Если надеть" not in description,
			"после отказа подробности не должны показывать прежний прогноз"): return false
	gear.free()
	return true


func _run() -> void:
	if not await _live() or not await _earn_rings() or not await _empty_ring() or not await _two_rings(): return
	print("GEAR_COMPARISON_OK")
	quit(0)
