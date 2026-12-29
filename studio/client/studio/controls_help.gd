extends ScrollContainer

const UI := preload("res://studio/design/ui.gd")

# Каждая строка описывает реальную команду. Через | разделены клавиши,
# через / указаны два обозначения одной физической кнопки. Последнее поле
# помогает найти действие по привычному названию, на экран оно не выводится.
const SECTIONS := [
	["Быстрые переходы", preload("res://studio/shortcuts.gd").HELP],
	["Двор", [
		["WASD / ЦФЫВ", "Двигать камеру", "Стрелки тоже работают после щелчка по свободному месту.", "обзор перемещать вверх вниз влево вправо"],
		["Левая кнопка", "Передвинуть вид двора", "", "мышь камера перетаскивание"],
		["Колесо|или|+|−", "Приблизить или отдалить двор", "", "масштаб зум камера мышь"],
		["0", "Показать весь двор", "", "общий план камера"],
		["Home", "Вернуть исходный вид двора", "", "сбросить камера центр"],
		["Щелчок", "Войти в здание", "Нажмите на вход или его вывеску.", "мышь таверна кузница склад ворота"],
		["F2", "Открыть «Герой и цель»"],
		["F3|затем|Enter", "Выделить ворота и открыть карту мира"],
	]],
	["Главы и карта мира", [
		["←|→", "Выбрать доступную главу", "Внутри главы стрелки выбирают соседний этап."],
		["Enter|или|Пробел", "Открыть выбранный этап без начала боя"],
		["Левая кнопка", "Потянуть карту, чтобы сдвинуть вид", "", "мышь камера перетаскивание"],
		["Колесо|или|+|−", "Изменить масштаб карты", "", "зум камера приблизить отдалить"],
		["0", "Показать всю карту мира", "", "камера общий план"],
		["Home", "Вернуться к текущей цели"],
		["Esc", "Вернуться на шаг назад", "После первой победы дождитесь конца боя. Из главы вы вернётесь на карту, с карты во двор."],
	]],
	["Земли гильдии", [
		["←|→", "Выбрать соседний участок", "Также работает на открытой земле, когда выделена её метка."],
		["Home|End", "Первый или последний участок"],
		["Enter", "Открыть участок", "На его метке перейти к назначению караула."],
		["Esc", "Вернуться к выбранной земле на карте", "Если пришли со стройки, вернётесь к стройке."],
	]],
	["Вещи и снаряжение", [
		["←|↑|↓|→", "Выбрать вещь в снаряжении", "", "предмет сумка"],
		["Page Up|Page Down", "Перелистнуть вещи в снаряжении", "", "список страницы"],
		["Home|End", "Первая или последняя вещь"],
		["Колесо|или|+|−", "Изменить масштаб в кузнице и таверне", "На трекпаде разведите или сведите два пальца.", "камера жест зум приблизить тачпад"],
		["Home", "Вернуть общий вид кузницы или таверны", "", "камера масштаб"],
	]],
	["Карта вылазок", [
		["←|→", "Выбрать соседний путь", "Когда выделена карточка маршрута."],
		["Page Up|Page Down", "Прокрутить описание пути", "Удерживайте Shift, чтобы прокрутить сообщение."],
	]],
	["Бой в вылазке", [
		["Пробел", "Поставить бой на паузу или продолжить"],
		["1|2|4", "Продолжить бой на скорости ×1, ×2 или ×4", "", "ускорить"],
		["Esc", "Выйти из просмотра", "На паузе сначала снимает выделение бойца."],
	]],
	["Кампании", [
		["↑|↓", "Выбрать кампанию в списке", "", "стрелки сохранения"],
		["Enter", "Открыть выбранную кампанию", "", "наследие гильдии"],
		["Tab|Shift + Tab", "Перейти между полями и кнопками"],
		["Esc", "Отменить действие или вернуться назад", "При первом входе сначала выберите кампанию."],
	]],
	["Окна и настройки", [
		["Tab|Shift + Tab", "Следующая или предыдущая кнопка"],
		["Enter", "Нажать выделенную кнопку"],
		["Шестерёнка", "Открыть настройки из двора", "В списке кампаний нажмите «Настройки»."],
		["←|→", "Изменить громкость на ползунке", "", "музыка звук эффекты"],
		["←|→", "Сменить выделенную вкладку настроек"],
		["⌘ F|или|Ctrl F", "Найти действие или клавишу", "", "поиск управление"],
		["Esc", "Очистить поиск или закрыть настройки", "", "управление назад"],
	]],
]


var search := LineEdit.new()
var _stack := UI.column(0)
var _groups := []
var _empty := UI.label("Совпадений нет. Попробуйте другое слово или клавишу.","text",UI.MUTED)


func _ready() -> void:
	name = "Commands"
	focus_mode = FOCUS_ALL
	accessibility_name = "Список команд"
	horizontal_scroll_mode = SCROLL_MODE_DISABLED
	vertical_scroll_mode = SCROLL_MODE_RESERVE
	add_theme_stylebox_override("focus",UI.curved_box(Color.TRANSPARENT,UI.BRONZE,12))
	var bar := get_v_scroll_bar()
	bar.focus_mode = FOCUS_NONE
	# Узкая дорожка с широкой областью захвата.
	for state in ["scroll","grabber","grabber_highlight","grabber_pressed"]:
		var ink := UI.RULE if state=="scroll" else UI.BRONZE if state=="grabber" else UI.GOLD
		var track := UI.box(ink, Color.TRANSPARENT,0)
		track.content_margin_left = UI.HIT
		track.content_margin_top = 30 if state != "scroll" else 0
		track.expand_margin_left = -22
		track.expand_margin_right = -11
		bar.add_theme_stylebox_override(state,track)
	_stack.size_flags_horizontal = SIZE_EXPAND_FILL
	add_child(_stack)
	for section in SECTIONS:
		var header := UI.label(section[0],"item",UI.TITLE)
		header.custom_minimum_size.y = 46
		_stack.add_child(header)
		var rows := []
		for command in section[1]:
			var line := _line(command)
			if section==SECTIONS[0]: _quick_icon(line,rows.size())
			_stack.add_child(line)
			var all := " ".join(command)
			if "Пробел" in command[0]: all += " space"
			if "←" in command[0]: all += " стрелки"
			rows.append([line,_normalized(command[0]),_normalized(section[0]+" "+all)])
		_groups.append([header,rows])
	_stack.add_child(_empty)
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty.custom_minimum_size.y = 80
	_empty.hide()
	search.name = "Search"
	search.placeholder_text = "Действие или клавиша"
	search.accessibility_name = "Поиск по командам"
	search.clear_button_enabled = true
	search.add_theme_font_size_override("font_size",16)
	for state in ["normal","focus"]:
		var pill := UI.box(UI.FIELD,Color("3c5661") if state=="normal" else UI.GOLD)
		pill.set_corner_radius_all(23)
		pill.content_margin_left = 40
		pill.content_margin_right = 14
		search.add_theme_stylebox_override(state,pill)
	search.text_changed.connect(_filter)
	search.text_submitted.connect(func(_value): grab_focus())


func _quick_icon(line: HBoxContainer,index: int) -> void:
	var coin := PanelContainer.new()
	coin.size_flags_vertical = SIZE_SHRINK_CENTER
	coin.custom_minimum_size = Vector2(36,36)
	coin.mouse_filter = MOUSE_FILTER_PASS
	var rim := UI.box(Color("1d3740"),Color("846840"))
	rim.set_corner_radius_all(18)
	rim.set_content_margin_all(7)
	coin.add_theme_stylebox_override("panel",rim)
	var symbol := TextureRect.new()
	symbol.mouse_filter = MOUSE_FILTER_IGNORE
	symbol.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	symbol.texture = UI.menu_icon(index+11)
	coin.add_child(symbol)
	line.add_child(coin)
	line.move_child(coin,0)


func _line(command: Array) -> HBoxContainer:
	var line := UI.row(14)
	line.custom_minimum_size.y = 48
	line.mouse_filter = MOUSE_FILTER_PASS
	var wording := UI.column(1)
	wording.size_flags_horizontal = SIZE_EXPAND_FILL
	wording.size_flags_vertical = SIZE_SHRINK_CENTER
	line.add_child(wording)
	var title := UI.label(command[1])
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	wording.add_child(title)
	if command.size()>=3 and not command[2].is_empty():
		var detail := UI.label(command[2],"text",UI.MUTED)
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		wording.add_child(detail)
		line.custom_minimum_size.y = 66
	var caps := UI.row(6)
	caps.size_flags_vertical = SIZE_SHRINK_CENTER
	line.add_child(caps)
	for code in command[0].split("|"):
		if code in ["или","затем"]:
			caps.add_child(UI.label(code,"text",UI.MUTED))
		else:
			caps.add_child(_cap(code))
	return line


func _cap(code: String) -> Label:
	var cap := UI.label(code,"control",UI.TITLE)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap.custom_minimum_size = Vector2(90 if " / " in code else 36,34)
	var frame := UI.box(Color("1d3943"),Color("48626b"))
	frame.set_corner_radius_all(8)
	frame.content_margin_left = 12
	frame.content_margin_right = 12
	frame.border_width_bottom = 3
	cap.add_theme_stylebox_override("normal",frame)
	return cap


func _normalized(value: String) -> String:
	return value.strip_edges().to_lower().replace("ё","е").replace("−","-").replace("|"," ")


func _filter(query: String) -> void:
	var needle := _normalized(query)
	var words := needle.split(" ",false)
	var found := false
	for group in _groups:
		var any := false
		for row in group[1]:
			var matches := true
			if needle.length()==1:
				matches = needle in row[1].split(" ") or (row[1].begins_with("wasd") and needle in row[1])
			else:
				for word in words:
					if word not in row[2]:
						matches = false
						break
			row[0].visible = matches
			any = any or matches
		group[0].visible = any
		found = found or any
	_empty.visible = not found
	scroll_vertical = 0


func reset() -> void:
	search.clear()
	_filter("")


func handle(event: InputEventKey) -> bool:
	if event.is_action_pressed(&"ui_cancel") and not search.text.is_empty():
		reset()
		search.grab_focus()
		return true
	if search.has_focus(): return false
	var page := int(size.y)-42
	match event.keycode:
		KEY_PAGEUP: scroll_vertical -= page
		KEY_PAGEDOWN: scroll_vertical += page
		KEY_HOME: scroll_vertical = 0
		KEY_END: scroll_vertical = ceili(get_v_scroll_bar().max_value)
		KEY_DOWN,KEY_UP:
			if not has_focus(): return false
			scroll_vertical += 48 if event.keycode==KEY_DOWN else -48
		_: return false
	return true
