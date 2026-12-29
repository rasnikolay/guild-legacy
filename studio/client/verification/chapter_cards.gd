extends "res://verification/chapter_loot.gd"

# По обе стороны 700 мс оставляем запас на границу кадра.
const BEFORE := 0.64
const AFTER := 0.78


func _move(point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position=point
	event.global_position=point
	root.push_input(event,false)


func _has_portrait(button: Button, side: int) -> bool:
	for canvas in button.get_children():
		if not canvas is Control or canvas.size!=Vector2(side,side): continue
		var calls: Array=canvas.draw.get_connections()
		return _check(canvas.is_visible_in_tree() and _bounds(button).encloses(_bounds(canvas))
				and calls.any(func(link): return link.callable.is_valid()),
				"значок должен быть видим и сохранять обработчик draw · "+str(button.name))
	return _check(false,"нет области значка · "+str(button.name))


func _portraits() -> bool:
	root.size=Vector2i(1808,1028)
	await process_frame
	if not _press("Target") or not await _to_gate(10): return false
	screen._pick(10)
	if not _press("Drops"): return false
	var modal=screen.modal
	# Дождаться рисования после выхода из _portrait. Пустая кнопка тоже принимает щелчок.
	await process_frame
	await process_frame
	for i in 3:
		var icon: Button=modal.sheet.get_node("Icon%d"%i)
		if not _has_portrait(icon,38) or not _tap(icon): return false
		await process_frame
		await process_frame
		if not _check(modal.card.pinned and modal.card.source==icon,"закреплён выбранный значок"): return false
		if not _has_portrait(modal.card,54): return false
		_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	screen._pick(1)
	return true


func _matches(card, row: Dictionary) -> bool:
	if not _check(_visible(card) and _visible(card.get_node("Close")),"карточка и крестик в окне"): return false
	if not _has_portrait(card.source,38) or not _has_portrait(card,54): return false
	var item: Dictionary=row.item
	if not _check(not _bounds(card).intersects(_bounds(card.source)),"значок не закрыт"): return false
	for label in card.get_children():
		if label is Label and not _check(label.get_line_count()<=label.get_visible_line_count()
				and _bounds(card).encloses(_bounds(label)),"текст помещается · "+str(label.name)): return false
		if label is Label and label.autowrap_mode==TextServer.AUTOWRAP_OFF:
			var font: Font=label.get_theme_font("font")
			var width := font.get_string_size(label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,label.get_theme_font_size("font_size")).x
			if not _check(width<=label.size.x,"полная строка · "+str(label.name)): return false
	if not _check(card.get_node("Power").text==item.stat and card.get_node("Quality").text==item.get("quality",""),
			"характеристика и качество из строки"): return false
	var property := str(item.get("property",""))
	if not _check(card.has_node("Property")==not property.is_empty() and
			(property.is_empty() or card.get_node("Property").text==property),"только известное свойство"): return false
	if row.has("item_id"):
		var win := "Победа №%d"%row.win
		if row.title!=item.kind: win="%s  ·  %s"%[item.kind,win]
		return _check(card.get_node("Number").text=="№"+row.item_id and card.get_node("Title").text==row.title
				and card.get_node("Kind").text==win
				and not card.has_node("Odds"),"фактический экземпляр без процентов")
	var odds := "Впервые %d %%   ·   Повтор %d %%"%[row.first_pct,row.repeat_pct]
	if row.first_pct==0 and row.repeat_pct>0: odds="Только на повторах  ·  %d %%"%row.repeat_pct
	if row.name!=item.kind and not _check(card.get_node("Kind").text==item.kind,"вид рядом с именем"): return false
	return _check(card.get_node("Title").text==row.name and not card.has_node("Number")
			and card.get_node("Odds").text==odds,
			"прогноз без номера")


func _delayed(icon: Button, card, row: Dictionary) -> bool:
	if not _check(not card.visible,"подсказка не открывается сразу"): return false
	await create_timer(BEFORE).timeout
	if not _check(not card.visible,"до 700 мс карточки ещё нет"): return false
	await create_timer(AFTER-BEFORE).timeout
	return _check(card.source==icon and not card.pinned,"после 700 мс показан выбранный значок") and _matches(card,row)


func _mouse_card(icon: Button, card, row: Dictionary) -> bool:
	_move(Vector2(3,3))
	# После перестроения фокус мог вернуться на значок до наведения.
	if icon.has_focus(): icon.release_focus()
	_move(_bounds(icon).get_center())
	if not await _delayed(icon,card,row): return false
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
	# Tab в начале кадра. Первый неполный интервал в замер не входит.
	# В --fixed-fps счёт идёт по времени движка, как и для create_timer.
	await process_frame
	var clock := {"elapsed":0.0,"shown":-1.0}
	var tick := func(): clock.elapsed+=root.get_process_delta_time()
	var mark := func():
		if card.visible: clock.shown=clock.elapsed
	process_frame.connect(tick)
	card.visibility_changed.connect(mark)
	_key(KEY_TAB)
	var preview := await _delayed(icon,card,row)
	process_frame.disconnect(tick)
	card.visibility_changed.disconnect(mark)
	if not preview or not _check(icon.has_focus(),"фокус значка"): return false
	if not _check(clock.shown>=0.7,"от Tab до появления прошло не меньше 700 мс · %s"%clock.shown): return false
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


func _stationary_pointer(modal, chosen: Dictionary, early: bool, wait_for_preview := false) -> bool:
	var sheet: Control=modal.sheet
	var other: Button=sheet.get_node("Item3")
	_move(Vector2(4,4))
	sheet.get_node("Item0").grab_focus()
	if not _check(sheet.get_node("Item0").has_focus(),"фокус первой строки до наведения"): return false
	_move(_bounds(other).position+Vector2(12,9))
	await create_timer(0.12 if early else AFTER).timeout
	if not _check(root.gui_get_hovered_control()==other and _row_hint(other).has_area()!=early,
			"курсор на другой строке, подсказка ожидается или уже видна"): return false
	# Видимую подсказку проверяем в том же кадре. Для ожидающей
	# выдерживаем паузу между клавишами, не перемещая указатель.
	_key(KEY_TAB)
	if not _check(not _row_hint(other).has_area(),"подсказка исчезла при смене фокуса"): return false
	if wait_for_preview:
		await create_timer(BEFORE).timeout
		if not _check(not modal.card.visible and not _row_hint(other).has_area(),"старый таймер строки отменён сразу по Tab"): return false
		await create_timer(AFTER-BEFORE).timeout
		if not _matches(modal.card,chosen) or not _check(not _row_hint(other).has_area(),"новый номер до Enter"): return false
	elif early:
		await create_timer(0.10).timeout
	_key(KEY_ENTER)
	if not _check(modal.card.pinned and modal.card.source==sheet.get_node("Icon1")
			and not _row_hint(other).has_area(),"Enter сразу закрепил выбранный номер"): return false
	await create_timer(AFTER).timeout
	if not _matches(modal.card,chosen) or not _check(not _row_hint(other).has_area(),"после закрепления нет подсказки другой строки"): return false
	_key(KEY_ESCAPE)
	return _check(sheet.get_node("Icon1").has_focus(),"возврат к выбранной вещи без движения мыши")


func _switch_preview(modal, chosen: Dictionary) -> bool:
	var sheet: Control=modal.sheet
	var first: Button=sheet.get_node("Icon0")
	var next: Button=sheet.get_node("Icon1")
	_move(_bounds(first).get_center())
	await create_timer(0.12).timeout
	_move(_bounds(next).get_center())
	if not await _delayed(next,modal.card,chosen): return false
	_move(_bounds(first).get_center())
	if not _check(not modal.card.visible,"старая карточка ушла при смене значка"): return false
	await create_timer(0.12).timeout
	_move(Vector2(3,3))
	await create_timer(AFTER).timeout
	if not _check(not modal.card.visible,"уход со значка отменил ожидание"): return false
	sheet.get_node("Item0").grab_focus()
	_key(KEY_TAB)
	await create_timer(0.12).timeout
	_key(KEY_TAB)
	await create_timer(AFTER).timeout
	if not _check(sheet.get_node("Item1").has_focus() and not modal.card.visible,"уход фокуса отменил ожидание"): return false
	# Меняем цель до первого тика, сразу закрепляем и закрываем её.
	_key(KEY_TAB)
	_key(KEY_LEFT)
	_key(KEY_LEFT)
	_key(KEY_ENTER)
	if not _check(modal.card.pinned and modal.card.source==next,"Enter закрепил последний значок в том же кадре"): return false
	_key(KEY_ESCAPE)
	await create_timer(AFTER).timeout
	if not _check(next.has_focus() and not modal.card.visible,"прежняя цель не всплыла после Enter и Esc"): return false
	_move(_bounds(next).get_center())
	await create_timer(0.12).timeout
	if not _tap(next) or not _check(modal.card.pinned and modal.card.source==next,"щелчок не ждёт таймера"): return false
	_key(KEY_ESCAPE)
	await create_timer(AFTER).timeout
	return _check(next.has_focus() and not modal.card.visible,"после Esc отложенная карточка не вернулась")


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
			"item":{"kind":"Кольцо","slot":12,"power":12+i,"stat":"Атака +%d"%(12+i)}})
	view.receipt.loot[6].item_id="340282366920938463463374607431768211455"
	var sent := []
	sample.requested.connect(func(command): sent.append(command))
	root.add_child(sample)
	sample.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sample.present(view,screen.home)
	sample.field.frame=sample.receipt.last.ticks+25
	sample.field._simulate()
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
			if not await _stationary_pointer(modal,view.receipt.loot[1],true,true): return false
			if not await _switch_preview(modal,view.receipt.loot[1]): return false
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
	return await _finish_first(screen)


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
			var note: Label=modal.sheet.get_node("FarmOdds")
			if not _check("На фарме" in note.text and "×5" not in note.text
					and note.get_line_count()<=note.get_visible_line_count(),"видны условия добычи на фарме"): return false
			var rows: Array=screen.view.entries[9].drops
			if not await _keyboard_card(modal.sheet.get_node("Icon0"),modal.card,rows[0]): return false
			if not await _mouse_card(modal.sheet.get_node("Icon2"),modal.card,rows[2]): return false
			if not _check(modal.visible and game.snapshot==before,"шансы без выдачи"): return false
	_key(KEY_ESCAPE)
	if not _check(not modal.visible and screen.labels.get_node("Drops").has_focus(),"возврат из прогноза"): return false
	var actual: Dictionary=screen.view
	_all_sections(screen)
	for n in range(10,201,10):
		if not _select_stage(screen,n): return false
		if not _press("Drops"): return false
		var rows: Array=screen.view.entries[n-1].drops
		for i in rows.size():
			var title: Label=modal.sheet.get_node("Title%d"%i)
			if not _check(title.text==rows[i].title and title.text.contains(rows[i].item.stat)
					and title.get_line_count()<=title.get_visible_line_count()
					and title.get_rect().end.x<=modal.sheet.get_node("Odds%d_0"%i).position.x,
					"вид, характеристика и свойство помещаются перед шансами · %d/%d"%[n,i]): return false
			_key(KEY_TAB)
			_key(KEY_ENTER)
			if not _check(modal.card.pinned,"явный просмотр прогноза без задержки"): return false
			await process_frame
			if not _matches(modal.card,rows[i]): return false
			_key(KEY_ESCAPE)
		_key(KEY_ESCAPE)
	screen.present(actual,game.snapshot,false,true)
	if not _select_stage(screen,10): return false
	return _check(game.snapshot==before and game.pending=="","прогноз всех рубежей без боя")


func _run() -> void:
	# В этой проверке ждём реальные интервалы подсказок в четырёх раскладках.
	deadline=Time.get_ticks_msec()+90000
	if not _check(is_equal_approx(ProjectSettings.get_setting("gui/timers/tooltip_delay_sec",0.7),0.7),"общая задержка 700 мс"): return
	if not await _start() or not await _prepare(): return
	screen=game.get_node("Chapters")
	gear=game.get_node("Gear")
	if not await _portraits(): return
	await _resize(740,1.25)
	if not await _threshold() or not await _identities(): return
	if not await _actual() or not await _predictions(): return
	if not await _series(): return
	print("CHAPTER_CARDS_OK")
	quit(0)
