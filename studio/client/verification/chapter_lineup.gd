extends SceneTree

# Вымышленные данные, без открытия кампании и вызовов команд адаптера.
const Lineup := preload("res://studio/chapters/lineup.gd")
var panel := Lineup.new()
var sent := []
var closes := 0
var deadline := 0


func _initialize() -> void:
	deadline = Time.get_ticks_msec()+30000
	_run.call_deferred()


func _process(_delta: float) -> bool:
	if Time.get_ticks_msec() > deadline: quit(1)
	return false


func _check(ok: bool, detail: String) -> bool:
	if not ok:
		push_error("Подготовка боя · "+detail)
		quit(1)
	return ok


func _sample(count: int, farm := false) -> Dictionary:
	var heroes := []
	for i in count:
		heroes.append({"id":i+1,"name":"Рен" if i == 0 else "Герой %d"%(i+1),"role":"Мечник",
				"level":i+1,"busy":"","warning":""})
	return {"stage":1,"title":"Лисий брод · Уровень 1","farm":farm,"first":not farm,"limit":mini(count,5),
			"founder":1,"slots":[1,0,0,0,0],"heroes":heroes}


func _frames() -> void:
	for i in 6: await process_frame


func _resize(width: int, zoom: float) -> void:
	root.size = Vector2i(width,720)
	root.content_scale_factor = zoom
	var factor := maxf(1.0,maxf(740.0/width,0.8)*zoom)
	root.content_scale_size = Vector2i(ceili(width*factor-0.0001),ceili(720*factor-0.0001))
	await _frames()


func _key(code: Key, shift := false) -> void:
	for down in [true,false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.shift_pressed = shift
		event.pressed = down
		root.push_input(event,true)


func _repeat_enter() -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_ENTER
	event.pressed = true
	event.echo = true
	root.push_input(event,true)


func _tap(button: Button, outside := false) -> bool:
	if not _check(button.is_visible_in_tree() and not button.disabled,"Нужно доступное действие "+button.name): return false
	var center := button.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = center
	motion.global_position = center
	root.push_input(motion,true)
	for down in [true,false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.position = center if down or not outside else Vector2(4,4)
		event.global_position = event.position
		root.push_input(event,true)
	return true


func _geometry() -> bool:
	var box := panel.sheet.get_global_rect().grow(0.1)
	if not _check(root.get_visible_rect().encloses(box),"Панель должна помещаться в окно"): return false
	var used: Array[Control] = []
	for child: Control in panel.sheet.get_children():
		if not child.is_visible_in_tree(): continue
		var rect := child.get_global_rect()
		if not _check(box.encloses(rect),"За границей панели "+child.name+" "+str(rect)): return false
		for other in used:
			if not _check(not rect.intersects(other.get_global_rect()),"Перекрытие "+child.name+" "+str(rect)+" и "+other.name+" "+str(other.get_global_rect())): return false
		used.append(child)
		if child is Button and not child.disabled:
			if not _check(not child.accessibility_name.is_empty(),"У действия нужно имя "+child.name): return false
	for label: Label in panel.sheet.find_children("*","Label",true,false):
		if not label.is_visible_in_tree() or label.text.is_empty(): continue
		if not _check(label.get_line_count() == label.get_visible_line_count(),"Обрезано по высоте · %s %s %s %s"%[label.text.left(24),label.size,label.get_line_count(),label.get_visible_line_count()]): return false
		if label.autowrap_mode == TextServer.AUTOWRAP_OFF:
			var px := label.get_theme_font_size("font_size")
			var length := label.get_theme_font("font").get_string_size(label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
			if not _check(length <= label.size.x+1,"Обрезано по ширине · "+label.text.left(24)): return false
	for card in panel._cards.values():
		if card.is_visible_in_tree() and not _check(card.get_global_rect().grow(1).encloses(card._body.get_global_rect()),
				"Подписи и причины должны помещаться в карточку %s · %s · %s"%[card.name,card.get_global_rect(),card._body.get_global_rect()]): return false
	for button in [panel.cancel,panel.start]:
		var px: int = button.get_theme_font_size("font_size")
		if not _check(button.get_theme_font("font").get_string_size(button.text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x < button.size.x,
				"Текст действия не помещается"): return false
	return true


func _solo() -> bool:
	for farm in [false,true]:
		var data := _sample(1,farm)
		panel.open(data)
		await _frames()
		if not _check(panel.start == panel.get_node("Sheet/Start") and panel.start.has_focus()
				and panel._solo.visible and not panel._scroll.visible and panel._solo.identity == 1
				and panel.start.text == ("Начать фарм" if farm else "Начать бой")
				and ("Один бой в минуту до отзыва" in panel._context.text) == farm,
				"У одиночки должны быть личный портрет, верный режим и одно основное действие"): return false
		if not _geometry(): return false
		_repeat_enter()
		if not _check(panel.visible and sent.is_empty(),"Удержание Enter не должно начинать бой"): return false
		if farm:
			_key(KEY_ENTER)
		elif not _tap(panel.start): return false
		panel.start.pressed.emit()
		if not _check(sent == [[data.slots,false]] and not panel.visible and closes == 0,
				"Должна уйти ровно одна команда без предупреждения"): return false
		sent.clear()
	return true


func _solo_places() -> bool:
	var data := _sample(1)
	data.slots = [0,0,1,0,0]
	panel.open(data)
	await _frames()
	for i in 5:
		var place := panel._places[i]
		if not _check(place.visible and place.identity == data.slots[i] and not place.disabled,
				"Одиночке нужны все пять мест с текущей позицией"): return false
	if not _check(panel._places[0].position.y == panel._places[1].position.y
			and panel._places[2].position.y == panel._places[4].position.y
			and panel._places[0].position.y < panel._places[2].position.y,
			"Нужно два места впереди и три сзади"): return false
	if not _tap(panel._places[0]): return false
	if not _check(panel._draft == [1,0,0,0,0] and panel._places[0].has_focus(),
			"Одиночка должен переходить на выбранное место сразу"): return false
	_key(KEY_RIGHT)
	_key(KEY_ENTER)
	if not _check(panel._draft == [0,1,0,0,0] and panel._places[1].identity == 1
			and panel._places[0].identity == 0 and "текущее место" in panel._places[1].accessibility_name,
			"После перестановки с клавиатуры должна обновиться отмеченная позиция"): return false
	if not _tap(panel.start): return false
	if not _check(sent == [[[0,1,0,0,0],false]] and data.slots == [0,0,1,0,0],
			"В бой должна уйти выбранная позиция одиночки"): return false
	sent.clear()
	return true


func _subtitle() -> bool:
	for count in [1,5]:
		var data := _sample(count,true)
		data.title = "Условный пример очень длинного названия для проверки переноса подзаголовка на следующую строку · Уровень 10"
		panel.open(data)
		await _frames()
		if not _geometry(): return false
		if not _check(panel._stage.text == data.title and panel._stage.position.x == panel._heading.position.x
				and panel._stage.position.y >= panel._heading.get_rect().end.y
				and panel._context.position.y >= panel._stage.get_rect().end.y
				and data.title in panel.start.accessibility_name,
				"Длинное название должно целиком помещаться под заголовком слева, перед пояснением фарма"): return false
		panel.dismiss()
	return true


func _move() -> bool:
	var data := _sample(4)
	data.limit = 2
	data.heroes[2].busy = "Занят в мастерской"
	data.heroes[2].warning = "  "
	var original := data.duplicate(true)
	panel.open(data)
	await _frames()
	if not _check(panel._cards[1].disabled and panel._cards[3].disabled and panel._cards[3].reason.visible,
			"Нужны обязательный основатель и причина недоступности"): return false
	if not _tap(panel._cards[2]): return false
	if not _check(panel._draft == [1,2,0,0,0] and panel._cards[4].disabled,"Достигнут предел группы"): return false
	if not _tap(panel._places[1]) or not _tap(panel._cards[4]): return false
	if not _check(panel._draft == [1,4,0,0,0],"Замена должна работать при заполненном составе"): return false
	panel._places[0].grab_focus()
	_key(KEY_ENTER)
	_key(KEY_RIGHT)
	_key(KEY_SPACE)
	if not _check(panel._draft == [4,1,0,0,0],"Две выбранные позиции должны поменяться местами"): return false
	if not _tap(panel._places[1]) or not _tap(panel._places[3]): return false
	if not _check(panel._draft == [4,0,0,1,0] and panel._cards[1].disabled,"Основателя можно переместить, но нельзя снять"): return false
	if not _tap(panel._cards[4]) or not _tap(panel._places[4]) or not _tap(panel._cards[2]): return false
	if not _check(panel._draft == [0,0,0,1,2] and data == original and sent.is_empty(),
			"Снятие и добавление не должны изменять исходный состав"): return false
	panel.back()
	if not _check(not panel.visible and closes == 1 and sent.is_empty(),"Отмена должна только закрыть панель"): return false
	panel.dismiss()
	closes = 0
	data.slots = [0,2,0,0,0]
	panel.open(data)
	if not _check(panel.start.disabled,"Начать новый этап без основателя нельзя"): return false
	data.first = false
	panel.open(data)
	await _frames()
	if not _tap(panel._cards[2]) or not _check(panel.start.disabled,"Нельзя начать с пустой группой"): return false
	if not _tap(panel._cards[2]) or not _tap(panel.start): return false
	if not _check(sent == [[[2,0,0,0,0],false]],"Повтор может проводиться без основателя"): return false
	sent.clear()
	return true


func _large() -> bool:
	var data := _sample(13,true)
	data.heroes[2].name = "Герой 2"
	data.heroes[6].busy = "Недоступен до возвращения группы из похода"
	data.heroes[11].name = "Участник с длинным именем для проверки переноса строки"
	data.heroes[12].name = "Александра Сергеевна"
	panel.open(data)
	await _frames()
	if not _geometry(): return false
	if not _check(panel._cards.size() == 13 and panel._scroll.get_v_scroll_bar().visible
			and panel._cards[2].heading.text != panel._cards[3].heading.text,
			"Нужны все герои с различимыми именами и прокруткой"): return false
	_key(KEY_END)
	await _frames()
	if not _check(panel._cards[13].has_focus() and panel._scroll.scroll_vertical > 0
			and panel._scroll.get_global_rect().grow(1).encloses(panel._cards[13].get_global_rect()),
			"Последний герой должен быть видим и доступен с клавиатуры"): return false
	_key(KEY_ENTER)
	if not _check(panel._draft == [1,13,0,0,0],"Герой из конца списка не добавился"): return false
	await _frames()
	if not _geometry(): return false
	if not _check(data.heroes[12].name in panel._places[1].accessibility_name,
			"У занятого места должно быть полное имя участника"): return false
	_key(KEY_HOME)
	await _frames()
	if not _check(panel._cards[1].has_focus() and panel._scroll.scroll_vertical == 0,"Home должен показать начало списка"): return false
	panel.dismiss()
	return _check(sent.is_empty() and closes == 0,"dismiss не должен отправлять сигналы")


func _locked_list() -> bool:
	var data := _sample(13)
	data.limit = 1
	data.heroes[12].busy = "Занят в мастерской"
	panel.open(data)
	await _frames()
	_key(KEY_END)
	await _frames()
	if not _check(panel._cards[13].disabled and panel._cards[13].reason.visible
			and panel._scroll.get_global_rect().grow(1).encloses(panel._cards[13].get_global_rect())
			and not panel.start.has_focus(),"При заполненном отряде нужны причины в конце списка"): return false
	_key(KEY_HOME)
	_key(KEY_PAGEDOWN)
	if not _check(panel._scroll.scroll_vertical > 0 and panel._draft == data.slots,
			"Прокрутка недоступных действий не должна менять состав"): return false
	panel.dismiss()
	return true


func _short_warning() -> bool:
	var data := _sample(1,true)
	data.heroes[0].busy = "В походе"
	data.heroes[0].warning = "Герой покинет группу. Задание остановится."
	panel.open(data)
	await _frames()
	if not _geometry(): return false
	_key(KEY_ENTER)
	await _frames()
	if not _geometry(): return false
	if not _check(panel.sheet.size.y < 330 and not panel._review.get_v_scroll_bar().visible
			and panel.cancel.has_focus(),"Короткому предупреждению нужна компактная панель без прокрутки"): return false
	_repeat_enter()
	if not _check(panel._confirming and panel.cancel.has_focus() and sent.is_empty(),
			"Повтор Enter при открытии не должен ни менять задания, ни закрывать предупреждение"): return false
	_key(KEY_TAB)
	_repeat_enter()
	if not _check(panel.start.has_focus() and panel._confirming and sent.is_empty(),
			"Для подтверждения нужно новое нажатие"): return false
	if not _tap(panel.start,true): return false
	if not _check(panel._confirming and sent.is_empty(),"Отпускание вне кнопки не должно подтверждать команду"): return false
	if not _tap(panel.cancel): return false
	if not _check(panel.visible and panel._solo.visible and not panel._confirming and sent.is_empty(),
			"Кнопка возврата должна открыть исходный состав без отправки"): return false
	panel.dismiss()
	return true


func _warnings() -> bool:
	var data := _sample(5,true)
	data.slots = [1,2,0,0,0]
	var same := "Оба участника будут отозваны. Задание остановится."
	for i in 2:
		data.heroes[i].warning = same
		data.heroes[i].busy = "В походе"
	data.heroes[3].busy = "На задании"
	data.heroes[3].warning = "Задание героя завершится. "+"Условный пример длинного предупреждения. ".repeat(30).strip_edges()
	var original := data.duplicate(true)
	panel.open(data)
	await _frames()
	if not _tap(panel._cards[4]) or not _tap(panel.start): return false
	await _frames()
	var text := panel._warning.text
	if not _check(panel._confirming and panel.cancel.has_focus() and sent.is_empty() and closes == 0
			and text.count(same) == 1 and "Рен · В походе" in text and "Герой 2 · В походе" in text
			and "Герой 4 · На задании" in text and data.heroes[3].warning in text,
			"Нужны все имена, задачи и последствия, общая причина должна прозвучать один раз"): return false
	if not _geometry(): return false
	_key(KEY_END)
	if not _check(panel._review.scroll_vertical > 0,"Длинное предупреждение должно прокручиваться"): return false
	panel.back()
	await _frames()
	if not _check(panel.visible and not panel._confirming and panel.start.has_focus() and panel._draft == [1,2,4,0,0]
			and sent.is_empty() and data == original and closes == 0,"Возврат с предупреждения должен сохранить черновик"): return false
	_key(KEY_ENTER)
	_key(KEY_TAB)
	_key(KEY_ENTER)
	if not _check(sent == [[[1,2,4,0,0],true]] and not panel.visible and data == original,
			"Только второе явное подтверждение должно разрешить изменение заданий"): return false
	sent.clear()
	return true


func _run() -> void:
	root.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.submitted.connect(func(slots,confirmed): sent.append([slots,confirmed]))
	panel.closed.connect(func(): closes += 1)
	if not _check(not panel.visible,"До вызова open панель должна быть скрыта"): return
	for width in [740,1280]:
		for zoom in [1.0,1.25]:
			await _resize(width,zoom)
			if not await _solo() or not await _solo_places() or not await _subtitle(): return
			if not await _move() or not await _large(): return
			if not await _locked_list() or not await _short_warning() or not await _warnings(): return
			print("LINEUP ",width," ",zoom," ",root.get_visible_rect().size)
	print("CHAPTER_LINEUP_OK")
	quit(0)
