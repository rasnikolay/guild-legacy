extends "res://verification/wardrobe.gd"

const Art := preload("res://r02/gear/art.gd")
const LONG_NAME := "Рен с очень длинным именем для проверки раскладки"
# 19 вещей от №119 до №101. В обеих сетках последняя страница неполная.
const NAMES := ["Меч","Меч","Бастион","Вихрь","Латы","Венец","Струна","Факел",
	"Волна","Зенит","Рубеж","Шпоры","Око","Луна","Отлив","Знак","Пик","Лук","Клык"]


func _present(title: String) -> void:
	home.heroes = [{"id":"1","name":title,"role":{"title":"Мечник"},"level":1,
			"attack":12,"health":40,"busy_reason":""}]
	gear.heroes.present(home)
	var view := _view(12)
	for key in ["focus_id","focus_slot","find_compare","ring_find_compare"]:
		view.erase(key)
	view.hero_name = title
	view.rows.clear()
	for i in NAMES.size():
		var card := _card(str(119-i),0 if i < 2 else i%16)
		card.name = "Вещь " + card.id
		card.short = NAMES[i]
		view.rows.append(card)
	gear.present(view)


func _portrait(title: String) -> bool:
	var portrait = gear._board.portrait
	var name_label: Label = portrait._name
	var role: Label = portrait._rank
	if not _check(name_label.text == title and title in portrait.accessibility_name and role.text == "Мечник"
			and not name_label.get_rect().intersects(role.get_rect()),
			"Под портретом должны быть отдельные строки имени и роли"): return false
	for label: Label in [name_label,role]:
		var rect := _bounds(label)
		var font := label.get_theme_font("font")
		var text := font.get_string_size(label.text,0,-1,label.get_theme_font_size("font_size"))
		var clipped := label.clip_text and label.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS
		if not _check(label.is_visible_in_tree() and _bounds(portrait).encloses(rect)
				and label.get_visible_line_count() == 1 and text.y <= label.size.y
				and (text.x <= label.size.x or (label == name_label and title == LONG_NAME and clipped)),
				"Роль должна помещаться целиком, длинное имя допускает многоточие"): return false
		for button: Button in gear._slots + [gear._fit_menu,gear._trial,gear._forge,gear._equip]:
			if button.is_visible_in_tree() and not _check(not rect.intersects(_bounds(button)),
					"Подпись героя не должна задевать кнопку " + button.name): return false
	return true


func _grid(columns: int, count: int, start := 0) -> bool:
	var shown := mini(count,NAMES.size()-start)
	if not _check(gear._catalog.start == start and gear._catalog.count == count and gear._rows.size() >= shown
			and gear._board.page_label == "%d–%d из %d" % [start+1,start+shown,NAMES.size()],
			"Диапазон страниц должен совпадать с сеткой"): return false
	for i in gear._rows.size():
		var tile = gear._rows[i]
		if not _check(tile.is_visible_in_tree() == (i < shown), "За концом страницы не должно быть старых вещей"): return false
		if i >= shown: continue
		var cell: Rect2 = tile.get_rect()
		if not _check(not cell.intersects(gear._prev.get_rect()) and not cell.intersects(gear._next.get_rect()),
				"Нижний ряд не должен перекрывать стрелки страниц"): return false
		if i % columns != 0:
			var left: Rect2 = gear._rows[i-1].get_rect()
			if not _check(cell.position.y == left.position.y and cell.position.x >= left.end.x,
					"Вещи в одной строке должны стоять рядом"): return false
		if i >= columns:
			var above: Rect2 = gear._rows[i-columns].get_rect()
			if not _check(cell.position.x == above.position.x and cell.position.y >= above.end.y,
					"Следующий ряд должен начинаться под предыдущим"): return false
		var id := str(119-start-i)
		var expected: String = NAMES[start+i]
		if start+i < 2: expected += " №" + id
		var caption: String = tile.caption(Art.new(tile))
		var font: Font = tile.get_theme_font("font","Button")
		if not _check(_visible(tile) and tile.size.y >= 60 and tile._item.id == id and caption == expected
				and font.get_string_size(caption,0,-1,12).x <= tile.size.x and "№" + id in tile.accessibility_name,
				"У одноимённых вещей рядом с названием должен быть номер · " + expected): return false
	return true


func _pages(columns: int, count: int) -> bool:
	_key(KEY_HOME)
	if not _grid(columns,count) or not _check(gear._prev.disabled,"В начале нельзя листать назад"): return false
	if not _tap(gear._next) or not _grid(columns,count,count): return false
	if not _check(gear._next.disabled and gear._rows[0].has_focus(),
			"На последней странице фокус должен перейти к первой вещи, стрелка вперёд недоступна"): return false
	if not _tap(gear._prev): return false
	for step in range(count / columns): _key(KEY_DOWN)
	if not _check(gear._catalog.start == count and gear.selected_item_id() == str(119-count),
			"Стрелка вниз должна пройти через нижний ряд к следующей странице"): return false
	_key(KEY_UP)
	return _check(gear._catalog.start == 0 and gear._rows[count-columns].has_focus(),
			"Стрелка вверх должна вернуть фокус в нижний ряд той же колонки")


func _actions() -> bool:
	_key(KEY_HOME)
	if not _tap(gear._fit_menu) or not _check(gear._fitting.visible,"Подбор должен открываться"): return false
	_key(KEY_ESCAPE)
	var buttons := {"trial":gear._trial,"forge":gear._forge,"equip":gear._equip}
	for action in buttons:
		if action == "equip" and gear._board.narrow:
			if not _tap(gear._rows[0]): return false
		if not _tap(buttons[action]) or not _check(commands == [[action,"item-119"]],
				"Кнопка должна передать ключ выбранной вещи один раз · " + action): return false
		commands.clear()
		gear.show_error("Отклонено")
	return true


func _selection(zoom: float) -> bool:
	_key(KEY_HOME)
	if not _tap(gear._next) or not _tap(gear._rows[0]): return false
	# Семнадцатая вещь переезжает со второй страницы на первую и обратно.
	for width in [740,1280]:
		await _resize(width,zoom)
		var row = gear._rows[16 if width == 740 else 0]
		if not _check(gear._catalog.start == (0 if width == 740 else 16)
				and gear._catalog.held == "103" and gear.selected_item_id() == "103"
				and row._item.id == "103" and row._marked and row.has_focus(),
				"При смене сетки выделение и фокус должны следовать за вещью №103"): return false
	return true


func _run() -> void:
	gear = Gear.instantiate()
	root.add_child(gear)
	gear.trial_requested.connect(func(key): commands.append(["trial",key]))
	gear.forge_requested.connect(func(key): commands.append(["forge",key]))
	gear.equip_requested.connect(func(key): commands.append(["equip",key]))
	for zoom in [1.0,1.25]:
		for width in [1280,740]:
			await _resize(width,zoom)
			for title in ["Рен",LONG_NAME]:
				_present(title)
				if not _inventory() or not _portrait(title): return
			if not _pages(4 if width == 1280 else 6,16 if width == 1280 else 18): return
			if not _actions(): return
			if width == 1280 and not await _selection(zoom): return
	gear.free()
	print("GEAR_FINISH_OK")
	quit(0)
