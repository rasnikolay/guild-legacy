extends Control

# Изолированные примеры. В клиенте нет маршрута, команды и профиля галереи.
const UI := preload("ui.gd")
const Room := preload("room.gd")
const Supplies := preload("supplies.gd")
const Signs := preload("signs_preview.gd")
const Construction := preload("../construction/preview.gd")
const Sheet := preload("dialog.gd")
const Option := preload("option.gd")
const Field := preload("field.gd")
const Catalog := preload("catalog.gd")
const SEAL := preload("res://r02/progress/seal.svg")
const WALL := preload("wall.svg")
const ECHO := preload("echo.svg")
const RELIC := preload("relic.svg")
const CASES := ["Сменить имя","Навык в бою","Освоить класс","Отказ от школы","Забыть школу?"]
var page := ScrollContainer.new()
var samples := UI.column(UI.BLOCK)
var resources := UI.column()
var yard := UI.button("Панель двора")
var signs := UI.button("Вывески")
var building := UI.button("Строительство")
var entries: Array[Button] = []
var hero := "Арина"
var skill := 0
var gold := 200
var eggs := 1
var learned: Array[String] = []
var result := UI.paragraph("Данные примеров живут до закрытия галереи.", "note")
var _stock: Label
var _selection: Button

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	theme = UI.theme_for()
	var art := TextureRect.new()
	art.texture = preload("res://r02/insignia/guild_hall.png")
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	add_child(art)
	art.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(page)
	page.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	page.follow_focus = true
	page.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var center := CenterContainer.new()
	page.add_child(center)
	center.size_flags_horizontal = SIZE_EXPAND_FILL
	center.size_flags_vertical = SIZE_EXPAND_FILL
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UI.box(Color(UI.PANEL,0.96),UI.BRONZE))
	center.add_child(card)
	card.add_child(UI.inset(samples, UI.BLOCK))
	var banner := UI.row(UI.INSET)
	samples.add_child(banner)
	banner.add_child(_icon(SEAL, UI.INPUT))
	var title := UI.label("Мастерская гильдии", "page")
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	banner.add_child(title)
	var rooms := UI.button("Интерьер")
	rooms.custom_minimum_size.x = UI.ACTION * 2
	banner.add_child(rooms)
	rooms.pressed.connect(show_room.bind(rooms))
	samples.add_child(UI.rule())
	var decisions := UI.row()
	samples.add_child(decisions)
	var heading := UI.label("Окна и решения", "item")
	heading.size_flags_horizontal = SIZE_EXPAND_FILL
	decisions.add_child(heading)
	building.custom_minimum_size.x = 152
	decisions.add_child(building)
	building.pressed.connect(show_construction)
	var grid := GridContainer.new()
	grid.add_theme_constant_override("h_separation", UI.GAP)
	grid.add_theme_constant_override("v_separation", UI.GAP)
	samples.add_child(grid)
	for i in CASES.size():
		var entry := UI.button(CASES[i])
		entry.size_flags_horizontal = SIZE_EXPAND_FILL
		entry.pressed.connect(show_case.bind(i))
		grid.add_child(entry)
		entries.append(entry)
	var reset := UI.button("Сначала","plain")
	reset.pressed.connect(_reset)
	grid.add_child(reset)
	samples.add_child(result)
	samples.add_child(UI.rule())
	var stock_line := UI.row()
	samples.add_child(stock_line)
	var stock_title := UI.label("Запасы и действия", "item")
	stock_title.size_flags_horizontal = SIZE_EXPAND_FILL
	stock_line.add_child(stock_title)
	signs.custom_minimum_size.x = 104
	signs.pressed.connect(show_signs)
	stock_line.add_child(signs)
	yard.custom_minimum_size.x = 152
	yard.pressed.connect(show_supplies)
	stock_line.add_child(yard)
	samples.add_child(resources)
	if resources.get_child_count() == 0:
		_stock = UI.label("", "number", UI.GOLD)
		resources.add_child(_stock)
	var actions := UI.row()
	samples.add_child(actions)
	for pair in [["Получить","primary"],["Выбран","selected"],["Потратить","danger"],["Недоступно","normal"]]:
		var b := UI.button(pair[0],pair[1])
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		actions.add_child(b)
		match pair[1]:
			"primary": b.pressed.connect(_change_stock.bind(1))
			"selected":
				_selection = b
				b.pressed.connect(_toggle.bind(b))
			"danger": b.pressed.connect(_change_stock.bind(-1))
			_: b.disabled = true
	_update_stock()
	var fit := func():
		samples.add_theme_constant_override("separation", UI.INSET if size.y <= 600 else UI.BLOCK)
		samples.custom_minimum_size.x = minf(704, size.x - UI.PAD * 3)
		grid.columns = 3 if size.x >= 760 else 2
	resized.connect(fit)
	fit.call()
	entries[0].grab_focus()

func _toggle(button: Button) -> void:
	var chosen := button.text == "Выбран"
	button.text = "Выбрать" if chosen else "Выбран"
	button.theme_type_variation = "GuildNormal" if chosen else "GuildSelected"

func _change_stock(delta: int) -> void:
	eggs = maxi(0, eggs + delta)
	_update_stock()

func _update_stock() -> void:
	if is_instance_valid(_stock):
		_stock.text = "Золото  %d     Яйцо перерождения  %d" % [gold,eggs]
	entries[4].disabled = not _can_pay()

func _reset() -> void:
	if _selection.text != "Выбран": _toggle(_selection)
	hero = "Арина"
	skill = 0
	learned.clear()
	gold = 200
	eggs = 1
	_update_stock()
	result.text = "Примеры восстановлены."

func set_resources(control: Control) -> void:
	for node in resources.get_children():
		resources.remove_child(node)
		node.queue_free()
	resources.add_child(control)

func show_supplies() -> Supplies:
	page.hide()
	var sample := Supplies.new()
	add_child(sample)
	sample.exited.connect(func():
		sample.hide()
		sample.queue_free()
		page.show()
		yard.grab_focus())
	return sample

func show_signs() -> Signs:
	page.hide()
	var sample := Signs.new()
	add_child(sample)
	sample.exited.connect(func():
		sample.hide()
		sample.queue_free()
		page.show()
		signs.grab_focus())
	return sample

func show_construction() -> Construction:
	page.hide()
	var sample := Construction.new()
	add_child(sample)
	sample.closed.connect(func():
		sample.queue_free()
		page.show()
		building.grab_focus())
	return sample

func _icon(texture: Texture2D, extent: int) -> TextureRect:
	var icon := TextureRect.new()
	icon.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	icon.texture = texture
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2.ONE * extent
	return icon

func show_case(index: int) -> Sheet:
	var b := entries[index]
	match index:
		0: return _name_form(b)
		1: return _compare(b)
		2:
			var catalog := Catalog.new()
			catalog.open(page,b,CASES[2],UI.LIST,hero + " · лучший уровень 6")
			catalog.build(learned)
			catalog.chosen.connect(func(value):
				learned.append(value)
				result.text = "%s · Новый класс — %s" % [hero,value])
			return catalog
		3: return _cost(page,b)
		_: return _confirm(page,b)

func _name_form(source: Button) -> Sheet:
	var dialog := Sheet.new()
	dialog.open(page,source,CASES[0])
	var hint := "Это имя будет у героя во всех классах."
	dialog.body.add_child(UI.paragraph(hint, "text", UI.MUTED))
	var field := Field.new("Имя героя", hero, 24)
	dialog.body.add_child(field)
	var error := UI.paragraph("", "note", UI.WARN)
	dialog.body.add_child(error)
	var save := func():
		if dialog.action.disabled: return
		hero = field.normalized()
		result.text = hero + " · Имя сохранено для всех классов."
		dialog.close()
	dialog.actions("Сохранить",save)
	var letters := RegEx.create_from_string("^[\\p{L}\\p{N}][\\p{L}\\p{M}\\p{N} ’'‑–-]*$")
	var validate := func(_value):
		var value := field.normalized()
		error.text = ""
		if value.is_empty(): error.text = "Введите имя."
		elif value.length() > field.limit: error.text = "Сократите имя до 24 знаков."
		elif not letters.search(value): error.text = "Допустимы буквы, цифры, пробел, апостроф и дефис."
		error.visible = not error.text.is_empty()
		field.accessibility_description = hint + " " + error.text
		dialog.action.disabled = error.visible or value == hero
	field.text_changed.connect(validate)
	field.text_submitted.connect(func(_value): save.call())
	validate.call(hero)
	field.grab_focus()
	field.select_all()
	return dialog

func _compare(source: Button) -> Sheet:
	var dialog := Sheet.new()
	dialog.open(page,source,CASES[1],UI.CHOICE,"Ивар · Страж")
	var intro := UI.row()
	intro.add_child(UI.paragraph("Враг бьёт на 60. Навык сработает автоматически."))
	intro.add_child(UI.label("Смена бесплатна","key",UI.GOOD))
	dialog.body.add_child(intro)
	var options := UI.column(UI.GAP)
	dialog.body.add_child(options)
	options.add_child(Option.new("Заслон","Заблокирует весь удар.", WALL))
	options.add_child(Option.new("Отдача","Потеряет 20 здоровья и нанесёт 20 в ответ.", ECHO))
	var choose := func(index):
		skill = index
		for i in options.get_child_count():
			options.get_child(i).choose(i == skill, "Примерить →")
	for i in options.get_child_count():
		options.get_child(i).pressed.connect(choose.bind(i))
	choose.call(skill)
	var details := UI.button("Как считается  ▾","plain")
	details.custom_minimum_size.y = UI.HIT
	details.size_flags_horizontal = SIZE_SHRINK_BEGIN
	dialog.body.add_child(details)
	var math := UI.paragraph("Заслон блокирует 60 из 60. Отдача блокирует 40 из 60 и возвращает 20 врагу.", "note")
	math.hide()
	dialog.body.add_child(math)
	details.pressed.connect(func():
		math.visible = not math.visible
		details.text = "Как считается  ▴" if math.visible else "Как считается  ▾")
	dialog.body.add_child(UI.rule())
	var footer := UI.row()
	dialog.body.add_child(footer)
	var back := UI.button("Назад")
	back.custom_minimum_size.x = UI.ACTION * 2
	footer.add_child(back)
	back.pressed.connect(dialog.close)
	var cost := UI.button("Отказ от школы · 200 зол. и 1 яйцо","plain")
	cost.add_theme_color_override("font_color", UI.WARN)
	cost.size_flags_horizontal = SIZE_EXPAND | SIZE_SHRINK_END
	cost.pressed.connect(_cost.bind(dialog,cost))
	footer.add_child(cost)
	back.grab_focus()
	return dialog

func _cost(area: Control, source: Button) -> Sheet:
	var dialog := Sheet.new()
	dialog.open(area,source,CASES[3],UI.LIST,"Ивар")
	var columns := UI.row(UI.BLOCK)
	dialog.body.add_child(columns)
	var left := UI.column()
	var right := UI.column(UI.GAP)
	for side in [left,right]:
		side.size_flags_horizontal = SIZE_EXPAND_FILL
		columns.add_child(side)
		if side == left: columns.add_child(UI.rule(true))
	left.add_child(UI.label("Что изменится","item"))
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UI.box(UI.FIELD,UI.RULE))
	var card := UI.row()
	card.add_child(_icon(WALL, UI.HIT))
	var skill_info := UI.column(UI.STEP)
	skill_info.size_flags_horizontal = SIZE_EXPAND_FILL
	skill_info.add_child(UI.label("Страж","item"))
	skill_info.add_child(UI.paragraph("Без навыка «%s»" % ["Заслон","Отдача"][skill]))
	card.add_child(skill_info)
	panel.add_child(UI.inset(card,UI.GAP))
	left.add_child(panel)
	left.add_child(_line("После отказа","Без школы"))
	left.add_child(UI.rule())
	left.add_child(UI.label("Если враг ударит на 60","note"))
	left.add_child(_line("Потеря здоровья","%d → 60" % (20 * skill)))
	right.add_child(UI.label("Стоимость","item"))
	var price := UI.row()
	right.add_child(price)
	price.add_child(_icon(RELIC,64))
	var text := UI.column(UI.STEP)
	text.size_flags_horizontal = SIZE_EXPAND_FILL
	price.add_child(text)
	text.add_child(UI.paragraph("Яйцо перерождения","control",UI.TITLE))
	text.add_child(UI.label("−1","item",UI.GOLD))
	text.add_child(UI.paragraph("Останется %d из %d" % [eggs-1,eggs] if eggs else "Не хватает 1 яйца", "note", UI.MUTED if eggs else UI.WARN))
	var find := UI.button("Где добыть →","plain")
	find.size_flags_horizontal = SIZE_SHRINK_BEGIN
	text.add_child(find)
	var info := UI.paragraph("В походе после победы можно получить яйцо и золото.", "note")
	info.hide()
	find.pressed.connect(func(): info.visible = not info.visible)
	right.add_child(info)
	right.add_child(UI.rule())
	right.add_child(_line("Золото","−200"))
	if gold < 200: right.add_child(UI.paragraph("Не хватает золота. Пройдите поход.", "note", UI.WARN))
	right.add_child(UI.rule())
	right.add_child(UI.paragraph("Останутся ранг «Медь V», мастерство и основные навыки.", "note"))
	dialog.body.add_child(UI.rule())
	dialog.actions("Забыть школу…",func(): _confirm(dialog,dialog.action),true)
	dialog.action.disabled = not _can_pay()
	return dialog

func _line(key: String, value: String) -> HBoxContainer:
	var line := UI.row()
	line.add_child(UI.paragraph(key))
	line.add_child(UI.label(value,"control",UI.GOLD))
	return line

func _can_pay() -> bool:
	return eggs > 0 and gold >= 200

func _confirm(area: Control, source: Button) -> Sheet:
	var dialog := Sheet.new()
	dialog.open(area,source,CASES[4])
	dialog.body.add_child(UI.paragraph("Ивар забудет школу «Страж». Её можно изучить снова."))
	dialog.body.add_child(UI.paragraph("Вы потратите 200 золота и 1 яйцо перерождения.","text",UI.GOLD))
	dialog.body.add_child(UI.rule())
	var pay := func():
		if not dialog.visible or not _can_pay(): return
		eggs -= 1
		gold -= 200
		_update_stock()
		result.text = "Ивар забыл школу «Страж». Списано 200 золота и 1 яйцо."
		dialog.close()
		var layer := area
		while layer is Sheet:
			var parent: Control = layer._under
			layer.close()
			layer = parent
	dialog.actions("Да, забыть",pay,true)
	dialog.action.disabled = not _can_pay()
	return dialog

# Модель помещения на учебных данных, без заказов и изменений игры.
func show_room(source: Button) -> Room:
	page.hide()
	var room := Room.new()
	add_child(room)
	room.exited.connect(func():
		room.hide()
		room.queue_free()
		page.show()
		source.grab_focus())
	var tabs := UI.row(UI.STEP)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel",UI.box(UI.DARK,UI.RULE))
	frame.add_child(UI.inset(tabs,UI.STEP))
	room.details.add_child(frame)
	var heading := UI.label("","item",UI.GOLD)
	var text := UI.paragraph("")
	room.details.add_child(heading)
	room.details.add_child(text)
	room.details.add_child(UI.rule())
	room.details.add_child(UI.label("Стоимость","control",UI.TITLE))
	var estimate := UI.row(UI.TIGHT)
	room.details.add_child(estimate)
	for item in [["gold","Золото",180,20],["metal","Металл",35,10],["wood","Брёвна",47,15]]:
		var path := "res://studio/design/resources/%s.svg" % item[0]
		var texture := load(path) as Texture2D if ResourceLoader.exists(path) else null
		var stock := UI.row(UI.TIGHT)
		if texture: stock.add_child(_icon(texture,UI.PAD))
		var figures := UI.column(0)
		figures.add_child(UI.label(item[1],"note"))
		figures.add_child(UI.label(str(item[2]),"amount",UI.TITLE))
		stock.add_child(figures)
		room.slots.add_child(stock)
		if estimate.get_child_count(): estimate.add_child(UI.rule(true))
		var bill := UI.column(UI.STEP)
		bill.size_flags_horizontal = SIZE_EXPAND_FILL
		var line := UI.row(UI.TIGHT)
		line.alignment = BoxContainer.ALIGNMENT_CENTER
		if texture: line.add_child(_icon(texture,UI.BLOCK))
		else: line.add_child(UI.label(item[1],"note"))
		line.add_child(UI.label(str(item[3]),"amount",UI.TITLE))
		bill.add_child(line)
		var remaining := UI.label("Останется %d" % (item[2]-item[3]),"note")
		remaining.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bill.add_child(remaining)
		estimate.add_child(bill)
	var preview := UI.paragraph("Учебный пример. Запасы не изменятся.","note")
	room.details.add_child(preview)
	var action := UI.button("Проверить смету","primary")
	room.details.add_child(action)
	action.pressed.connect(func(): preview.text = "Запасов хватает. Списаний нет.")
	var choose := func(index):
		for i in tabs.get_child_count():
			UI.select_tab(tabs.get_child(i), index == i)
		heading.text = ["Услуги зала","Развитие зала"][index]
		text.text = ["Здесь можно сравнить стоимость работ и запасы гильдии.",
			"Перед улучшением проверьте, сколько ресурсов останется в гильдии."][index]
	for title in ["Услуги","Развитие"]:
		var tab := UI.tab(title)
		tab.pressed.connect(choose.bind(tabs.get_child_count()))
		tabs.add_child(tab)
	choose.call(1)
	return room
