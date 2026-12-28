extends "res://verification/wardrobe.gd"

const NAMES := [
	"Искусственный пример длинного имени героя для проверки доступности надписей",
	"Длинное имя первого кольца из набора для проверки переноса строки",
	"Длинное имя второго кольца из набора для проверки полного сравнения"
]


func _move_pointer(start: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = start
	motion.global_position = start
	root.push_input(motion,false)


func _hover(label: Label) -> bool:
	_move_pointer(_bounds(label).get_center())
	return _check(root.gui_get_hovered_control() == label and label.mouse_filter == Control.MOUSE_FILTER_PASS,
			"длинная подпись должна получать наведение")


func _change_target(first: Label, second: Label) -> bool:
	if not _hover(first): return false
	await create_timer(0.4).timeout
	if not _hover(second): return false
	await create_timer(0.4).timeout
	if not _hint_closed(first.text,"смены цели") or not _hint_closed(second.text,"перехода с другой подписи"):
		return false
	_move_pointer(Vector2(1,1))
	await create_timer(0.4).timeout
	return _hint_closed(second.text,"ухода мыши")


func _hover_label(label: Label, limited := false, keep_open := false) -> bool:
	var start := _bounds(label).get_center()
	var focus := root.gui_get_focus_owner()
	if not _hover(label): return false
	await create_timer(0.6).timeout
	if not _hint_closed(label.text,"0,6 с наведения"): return false
	await create_timer(0.2).timeout
	var tooltip: Label
	for window in root.get_embedded_subwindows():
		if not window.visible: continue
		for node in window.find_children("*","Label",true,false):
			if node.text == label.text:
				tooltip = node
				if label.text == NAMES[0] or limited or label.text.length() == 180:
					print("HINT ",label.text.length()," ",root.get_visible_rect().size," ",window.position," ",window.size," ",tooltip.get_visible_line_count(),"/",tooltip.get_line_count())
				if not _check(Rect2i(root.get_visible_rect()).encloses(Rect2i(window.position,window.size)),
						"подсказка должна помещаться в окно"): return false
	if not _check(tooltip != null and tooltip.get_line_count() > 1
			and (tooltip.get_visible_line_count() < tooltip.get_line_count()) == limited
			and tooltip.size.x <= (520 if limited or label.text.length() == 180 else 360),
			"обычные имена помещаются целиком, для предельных нужен просмотр"): return false
	if not keep_open: _mouse(start)
	return _check(gear._review.visible and commands.is_empty() and focus.has_focus(),
			"подсказка не должна перехватывать действия или фокус")


func _hint_closed(value: String, step: String) -> bool:
	for window in root.get_embedded_subwindows():
		if not window.visible: continue
		for node in window.find_children("*","Label",true,false):
			if node.text == value:
				var hint := Rect2(Vector2(window.position),Vector2(window.size))
				var overlap := hint.intersection(gear._review._reader.scroll.get_global_rect())
				return _check(false,"после %s осталась подсказка, перекрытие %s" % [step,overlap.size])
	return true


func _read_full(value: String) -> bool:
	var review = gear._review
	var reader = review._reader
	var owner := root.gui_get_focus_owner()
	if not _check(_visible(review._names),"для сокращённого имени нужен доступ без мыши"): return false
	_key(KEY_F1)
	for i in 3: await process_frame
	if not _hint_closed(value,"F1"): return false
	if not _check(reader.visible and reader.buttons[0].has_focus() and
			Rect2(Vector2.ZERO,root.size).encloses(_bounds(reader.sheet)),"окно имён и фокус"): return false
	var body: Label = reader.list.get_child(0)
	var area := _bounds(reader.scroll).grow(2)
	if not _check(value in body.text and NAMES[1] in body.text and NAMES[2] in body.text and
			body.get_visible_line_count() == body.get_line_count() and _bounds(body).size.x <= area.size.x,
			"доступны полные строки героя и обоих колец"): return false
	_key(KEY_TAB)
	if not _check(reader.buttons[0].has_focus(),"фокус остаётся внутри"): return false
	_key(KEY_PAGEDOWN)
	if not _check(reader.scroll.scroll_vertical > 0,"прокрутка с клавиатуры"): return false
	_key(KEY_END)
	for i in 2: await process_frame
	if not _hint_closed(value,"End"): return false
	if not _check(_bounds(body).end.y <= area.end.y,"видна последняя строка"): return false
	_key(KEY_HOME)
	await create_timer(0.8).timeout
	if not _hint_closed(value,"Home"): return false
	_key(KEY_ESCAPE)
	if not _check(not reader.visible and owner.has_focus() and commands.is_empty(),"возврат к прежнему действию"): return false
	if not _tap(review._names): return false
	for i in 2: await process_frame
	var inside := _bounds(reader.buttons[0]).get_center()
	var retry := _bounds(gear._retry)
	var outside := Vector2(retry.get_center().x,retry.end.y-4)
	if not _check(not _bounds(reader.sheet).has_point(outside),"точка на фоне"): return false
	_edge(inside,true)
	_edge(outside,false)
	_edge(outside,true)
	_edge(inside,false)
	if not _check(reader.visible and commands.is_empty(),"смешанный жест не закрывает окно"): return false
	_mouse(outside)
	if not _check(not reader.visible and review._names.has_focus() and commands.is_empty(),
			"щелчок по фону закрывает только текст"): return false
	_key(KEY_ENTER)
	if not _check(reader.visible,"повторное открытие клавишей Enter"): return false
	var width := root.size.x
	_edge(outside,true)
	await _resize(740 if width == 1280 else 1280,root.content_scale_factor)
	_edge(outside,false)
	if not _check(reader.visible and reader.buttons[0].has_focus() and value in reader.list.get_child(0).text
			and commands.is_empty(),"смена ширины прерывает жест, оставляя полный текст"): return false
	await _resize(width,root.content_scale_factor)
	_key(KEY_ESCAPE)
	return _check(not reader.visible and review._names.has_focus(),"фокус после изменения размера")


func _limits(view: Dictionary, origin: Dictionary) -> bool:
	# State::validate ограничивает имя основателя 1024 байтами UTF-8.
	for value: String in ["Ш".repeat(180),"Ш".repeat(512),"W".repeat(1024)]:
		view.hero_name = value
		gear.present(view,origin)
		await process_frame
		var label: Label = gear._review._labels.get_child(2)
		# Перед F1 указатель остаётся над подписью, без щелчка и движения.
		var keep_open := value.length() == 1024
		if not await _hover_label(label,value.length() > 180,keep_open): return false
		if keep_open and not await _read_full(value): return false
	gear.present(_view(12),origin)
	_key(KEY_F1)
	return _check(not gear._review._names.visible and not gear._review._reader.visible and commands.is_empty(),
			"короткие имена обходятся без отдельной кнопки")


func _run() -> void:
	if not _check(is_equal_approx(ProjectSettings.get_setting("gui/timers/tooltip_delay_sec"),0.7),
			"общая задержка подсказок должна быть 0,7 с"): return
	gear = Gear.instantiate()
	root.add_child(gear)
	gear.loadout_requested.connect(commands.append)
	gear.equip_requested.connect(func(key): commands.append(gear.item_request(key,"equip")))
	gear.close_requested.connect(func(): commands.append("close"))
	gear.retry_requested.connect(func(): commands.append("retry"))
	var origin := {"stage":10,"hero_id":"1","item_id":TARGET,"win":1}
	var view := _view(12)
	view.slots[12].worn.name = NAMES[1]
	view.rows.back().name = NAMES[2]
	for hand in [12,13]:
		for item in view.slots[hand].items:
			if item.id == TARGET: item.name = NAMES[2]
	for width in [740,1280]:
		for zoom in [1.25,1.0]:
			await _resize(width,zoom)
			view.hero_name = NAMES[0]
			gear.present(view,origin)
			await process_frame
			var labels: Array[Label] = []
			for label: Label in gear._review._labels.get_children():
				if label.text.split("  ")[0] in NAMES: labels.append(label)
			if not _check(labels.size() == 3,"нужны имя героя и обе вещи"): return
			if width == 740 and zoom == 1.25 and not await _change_target(labels[0],labels[1]): return
			for label in labels:
				if not await _hover_label(label): return
			if not _tap(gear._review._rings[0]) or not _check(gear._equip.has_focus() and commands.is_empty(),
					"действие после подсказки"): return
			if not await _limits(view,origin): return
	gear.free()
	print("GEAR_TOOLTIP_OK")
	quit(0)
