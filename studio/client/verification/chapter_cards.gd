extends "res://verification/chapter_loot.gd"


func _move(point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position=point
	event.global_position=point
	root.push_input(event,false)


func _matches(card, row: Dictionary) -> bool:
	if not _check(_visible(card) and _visible(card.get_node("Close")),"карточка и крестик в окне"): return false
	var item: Dictionary=row.item
	if not _check(not _bounds(card).intersects(_bounds(card.source)),"значок не закрыт"): return false
	for label in card.get_children():
		if label is Label and not _check(label.get_line_count()<=label.get_visible_line_count()
				and _bounds(card).encloses(_bounds(label)),"текст помещается · "+str(label.name)): return false
		if label is Label and label.autowrap_mode==TextServer.AUTOWRAP_OFF:
			var font: Font=label.get_theme_font("font")
			var width := font.get_string_size(label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,label.get_theme_font_size("font_size")).x
			if not _check(width<=label.size.x,"полная строка · "+str(label.name)): return false
	if not _check(card.get_node("Power").text=="Сила  %s"%item.power and card.get_node("Quality").text==item.get("quality",""),
			"сила и качество из строки"): return false
	var property := str(item.get("property",""))
	if not _check(card.has_node("Property")==not property.is_empty() and
			(property.is_empty() or card.get_node("Property").text==property),"только известное свойство"): return false
	if row.has("item_id"):
		return _check(card.get_node("Number").text=="№"+row.item_id and card.get_node("Title").text==row.title
				and card.get_node("Kind").text=="%s  ·  Победа №%d"%[item.kind,row.win]
				and not card.has_node("Odds"),"фактический экземпляр без процентов")
	return _check(card.get_node("Title").text==item.kind and not card.has_node("Number")
			and card.get_node("Odds").text=="Впервые %d %%   ·   Повтор %d %%"%[row.first_pct,row.repeat_pct],
			"прогноз без номера")


func _mouse_card(icon: Button, card, row: Dictionary) -> bool:
	_move(Vector2(3,3))
	_move(_bounds(icon).get_center())
	await process_frame
	if not _matches(card,row): return false
	var from := _bounds(icon).get_center()
	var to := _bounds(card).get_center()
	for i in range(1,7):
		_move(from.lerp(to,i/6.0))
		await process_frame
	await create_timer(0.35).timeout
	if not _check(card.visible and not card.pinned,"указатель дошёл до карточки"): return false
	_mouse(to)
	_move(Vector2(4,4))
	await create_timer(0.35).timeout
	if not _check(card.visible and card.pinned and card.source==icon,"закрепление щелчком по карточке"): return false
	var cross := _bounds(card.get_node("Close")).get_center()
	_mouse(cross)
	_mouse(cross,true)
	if not _check(not card.visible and icon.has_focus(),"крестик вернул фокус без сквозного щелчка"): return false
	if not _tap(icon) or not _check(card.pinned and card.visible,"закрепление значком"): return false
	_key(KEY_ESCAPE)
	return _check(not card.visible and icon.has_focus(),"Esc вернул фокус на значок")


func _keyboard_card(icon: Button, card, row: Dictionary) -> bool:
	_key(KEY_TAB)
	await process_frame
	if not _check(icon.has_focus() and not card.pinned,"предпросмотр с клавиатуры") or not _matches(card,row): return false
	_key(KEY_ENTER)
	if not _check(card.pinned and card.get_node("Close").has_focus(),"Enter закрепляет, фокус на крестике"): return false
	_key(KEY_ESCAPE)
	return _check(not card.visible and icon.has_focus(),"Esc закрывает только карточку")


func _row_hint(row: Button) -> Rect2:
	for window in root.get_embedded_subwindows():
		if not window.visible or window.get_parent()!=row: continue
		for label in window.find_children("*","Label",true,false):
			if label.text==row.tooltip_text: return Rect2(window.position,window.size)
	return Rect2()


func _stationary_pointer(modal, chosen: Dictionary, early: bool) -> bool:
	var sheet: Control=modal.sheet
	var other: Button=sheet.get_node("Item3")
	_move(Vector2(4,4))
	sheet.get_node("Item0").grab_focus()
	if not _check(sheet.get_node("Item0").has_focus(),"фокус первой строки до наведения"): return false
	_move(_bounds(other).position+Vector2(12,9))
	await create_timer(0.12 if early else 0.7).timeout
	if not _check(root.gui_get_hovered_control()==other and _row_hint(other).has_area()!=early,
			"курсор на другой строке, подсказка ожидается или уже видна"): return false
	# Видимую подсказку проверяем в том же кадре. Для ожидающей
	# выдерживаем паузу между клавишами, не перемещая указатель.
	_key(KEY_TAB)
	if not _check(not _row_hint(other).has_area(),"подсказка исчезла при смене фокуса"): return false
	if early: await create_timer(0.10).timeout
	_key(KEY_ENTER)
	if not _check(modal.card.pinned and not _row_hint(other).has_area(),"чужой номер не закрывает выбранный"): return false
	await create_timer(0.7).timeout
	if not _matches(modal.card,chosen) or not _check(not _row_hint(other).has_area(),"после закрепления нет подсказки другой строки"): return false
	_key(KEY_ESCAPE)
	return _check(sheet.get_node("Icon1").has_focus(),"возврат к выбранной вещи без движения мыши")


func _long_win_numbers(sheet: Control) -> bool:
	for width in [740,1280]:
		for scale in [1.0,1.25]:
			await _resize(width,scale)
			for i in range(5,8):
				var button: Button=sheet.get_node("Item%d"%i)
				var description: Label=button.get_child(0)
				var count: Label=button.get_child(1)
				var font := count.get_theme_font("font")
				var size := font.get_string_size(count.text,HORIZONTAL_ALIGNMENT_LEFT,-1,count.get_theme_font_size("font_size"))
				if not _check(count.text=="Победа №%d"%(4294967293+i-5) and size.x<=count.size.x
						and description.get_rect().end.x<count.position.x and count.get_rect().end.x<=button.size.x,
						"номер победы читается полностью рядом с названием"): return false
	return true


# Одноимённые экземпляры с номерами за пределом точного целого JSON.
# Отдельная страница не отправляет в сеанс вымышленные номера.
func _identities() -> bool:
	var sample = preload("res://studio/chapters/page.gd").new()
	var view: Dictionary=screen.view.duplicate(true)
	screen.hide()
	view.receipt.first=false
	view.receipt.loot=[]
	for i in 8:
		var win := 2+i/2 if i<5 else 4294967293+i-5
		view.receipt.loot.append({"item_id":str(9007199254740993+i),"title":"Образец","stage":10,"win":win,
			"item":{"kind":"Кольцо","slot":12,"power":12+i}})
	view.receipt.loot[6].item_id="340282366920938463463374607431768211455"
	var sent := []
	sample.requested.connect(func(command): sent.append(command))
	root.add_child(sample)
	sample.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sample.present(view,screen.home)
	await process_frame
	var modal = sample.modal
	if not _tap(sample.labels.get_node("Loot")): return false
	var sheet: Control=modal.sheet
	var icon: Button=sheet.get_node("Icon1")
	for width in [740,1280]:
		for scale in [1.0,1.25]:
			await _resize(width,scale)
			for early in [false,true]:
				if not await _stationary_pointer(modal,view.receipt.loot[1],early): return false
			sheet.get_node("Item0").grab_focus()
			if not await _keyboard_card(icon,modal.card,view.receipt.loot[1]): return false
			if not await _mouse_card(icon,modal.card,view.receipt.loot[1]): return false
	if not _check(modal.visible and sent.is_empty(),"свойства не открыли сравнение"): return false
	if not _tap(icon): return false
	_move(_bounds(sheet.get_node("Icon2")).get_center())
	await process_frame
	if not _matches(modal.card,view.receipt.loot[1]) or not _tap(sheet.get_node("Next")): return false
	if not _check(not modal.card.visible and sheet.get_node("Item5").has_focus(),"листать без старой карточки"): return false
	if not await _long_win_numbers(sheet): return false
	if not await _keyboard_card(sheet.get_node("Icon6"),modal.card,view.receipt.loot[6]): return false
	_key(KEY_TAB)
	_key(KEY_ENTER)
	if not _check(sent==[{"op":"chapter_gear","key":view.key,"id":view.receipt.loot[6].item_id}],
			"строка открывает только выбранный номер"): return false
	sample.show_error("Вещи больше нет")
	if not _tap(sheet.get_node("Icon6")): return false
	view.receipt.loot=[]
	sample.present(view,screen.home)
	if not _check(not modal.visible and not modal.card.visible and not sample.labels.has_node("FoundIcon")
			and sent.size()==1,"новый итог очищает карточку без команды"): return false
	sample.free()
	screen.show()
	screen.present(screen.view,screen.home)
	await process_frame
	return true


func _actual() -> bool:
	var before: Dictionary=game.snapshot.duplicate(true)
	var row: Dictionary=screen.receipt.loot[0]
	if not _check(row.get("item") is Dictionary,"в выдаче нужны данные адаптера о вещи"): return false
	for width in [740,1280]:
		for scale in [1.0,1.25]:
			await _resize(width,scale)
			if not await _mouse_card(screen.labels.get_node("FoundIcon"),screen.card,row): return false
			if not _check(game.page=="chapters" and game.pending=="" and game.snapshot==before and screen._watching,
					"просмотр не меняет снаряжение и бой"): return false
	return await _first()


func _predictions() -> bool:
	var before: Dictionary=game.snapshot.duplicate(true)
	var modal = screen.modal
	if not _press("Drops"): return false
	for width in [740,1280]:
		for scale in [1.0,1.25]:
			await _resize(width,scale)
			modal.x_button.grab_focus()
			var rows: Array=screen.view.entries[9].drops
			if not await _keyboard_card(modal.sheet.get_node("Icon0"),modal.card,rows[0]): return false
			if not await _mouse_card(modal.sheet.get_node("Icon2"),modal.card,rows[2]): return false
			if not _check(modal.visible and game.snapshot==before,"шансы без выдачи"): return false
	_key(KEY_ESCAPE)
	if not _check(not modal.visible and screen.labels.get_node("Drops").has_focus(),"возврат из прогноза"): return false
	for n in range(10,201,10):
		screen._pick(n)
		if not _press("Drops"): return false
		var rows: Array=screen.view.entries[n-1].drops
		for i in rows.size():
			_key(KEY_TAB)
			await process_frame
			if not _matches(modal.card,rows[i]): return false
		_key(KEY_ESCAPE)
		_key(KEY_ESCAPE)
	screen._pick(10)
	return _check(game.snapshot==before and game.pending=="","прогноз всех рубежей без боя")


func _run() -> void:
	if not await _start() or not await _prepare(): return
	screen=game.get_node("Chapters")
	gear=game.get_node("Gear")
	await _resize(740,1.25)
	if not await _threshold() or not await _identities(): return
	if not await _actual() or not await _predictions(): return
	if not await _series(): return
	print("CHAPTER_CARDS_OK")
	quit(0)
