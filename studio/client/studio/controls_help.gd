extends Panel

# Справочник описывает ввод экранов. Клавиши вне справочника обрабатывают
# сами экраны, здесь действуют только возврат и прокрутка.
const UI := preload("res://studio/design/ui.gd")
const Navigation := preload("res://studio/navigation.gd")
const SECTIONS := [
	["Быстрые переходы", preload("res://studio/shortcuts.gd").HELP],
	["Двор", [
		["Щелчок по зданию", "Нажмите на вход или вывеску. Ворота открывают карту мира, склад — сумку, кузница — снаряжение."],
		["F2", "Открыть «Герой и цель»."],
		["F3, затем Enter", "Выделить ворота и открыть карту мира."],
		["Колесо или + и −", "Приблизить или отдалить двор."],
		["W A S D  ·  Ц Ф Ы В", "Сдвинуть камеру. После щелчка по свободному месту работают и стрелки."],
		["Левая кнопка мыши", "Удерживайте и тяните за свободное место во дворе, чтобы сдвинуть вид."],
		["0", "Показать весь двор."],
		["Home", "Вернуть исходный вид двора."],
	]],
	["Главы и карта мира", [
		["←  →", "На пути выбрать соседний этап. На самой карте мира — соседнюю доступную главу."],
		["Home", "Вернуться к текущей цели."],
		["Колесо или + и −", "Изменить масштаб карты мира. Перетаскивайте карту левой кнопкой мыши."],
		["0", "Показать всю карту мира."],
		["Enter или пробел", "На карте мира открыть выбранный этап без начала боя."],
		["Esc", "Из записи боя вернуться к этапу, из главы — к карте, с карты — во двор."],
	]],
	["Земли гильдии", [
		["←  →", "Выбрать участок на карте земель или перейти к соседнему, когда выделена метка участка."],
		["Home  ·  End", "Перейти к первому или последнему участку."],
		["Enter", "На карте открыть участок. На метке участка перейти к кнопке назначения караула."],
		["Esc", "Вернуться к последней выбранной земле на карте. Если пришли со стройки, вернуться к стройке."],
	]],
	["Списки и снаряжение", [
		["Tab  ·  Shift + Tab", "Перейти к следующей или предыдущей кнопке."],
		["Стрелки", "Переместить выделение между вещами."],
		["Page Up  ·  Page Down", "Перелистнуть страницу вещей в снаряжении."],
		["Home  ·  End", "Перейти к первой или последней вещи в списке."],
		["Enter", "Нажать выделенную кнопку."],
	]],
	["Карта вылазок", [
		["←  →", "На карточках маршрутов выбрать соседний путь."],
		["Page Up  ·  Page Down", "Прокрутить описание. Удерживайте Shift, чтобы прокрутить сообщение."],
	]],
	["Бой в вылазке", [
		["Пробел", "Поставить бой на паузу или продолжить."],
		["1  ·  2  ·  4", "Продолжить бой на скорости ×1, ×2 или ×4."],
		["Esc", "Выйти из просмотра. На паузе с выбранным бойцом сначала снимается выделение."],
	]],
	["Настройки и возврат", [
		["Шестерёнка", "Открыть настройки из двора. В списке кампаний нажмите «Настройки»."],
		["←  →", "На ползунке изменить громкость выбранного канала."],
		["Esc", "Из справочника вернуться к настройкам. Ещё раз — к прежнему экрану."],
	]],
]

signal returned
var back := UI.button("Назад  ·  Esc")
var scroll := ScrollContainer.new()
var _title := UI.label("Управление","title")
var _hint := UI.label("Прокрутка    Колесо мыши  ·  ↑ ↓  ·  Page Up / Page Down","text",UI.MUTED)


func _ready() -> void:
	hide()
	name = "ControlsHelp"
	add_theme_stylebox_override("panel",UI.box(UI.PANEL,UI.BRONZE,2))
	add_child(back)
	back.pressed.connect(returned.emit)
	add_child(_title)
	add_child(scroll)
	scroll.theme = UI.theme_for()
	scroll.focus_mode = FOCUS_ALL
	scroll.accessibility_name = "Список команд"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.focus_entered.connect(_outline.bind(true))
	scroll.focus_exited.connect(_outline.bind(false))
	_outline(false)
	var bar := scroll.get_v_scroll_bar()
	# ScrollContainer вычитает ширину дорожки по теме при переносе строк.
	var track := UI.box(UI.FIELD,UI.FIELD,0)
	track.content_margin_left = UI.HIT
	bar.add_theme_stylebox_override("scroll",track)
	# Область захвата шире видимого ползунка.
	for state in ["grabber","grabber_highlight","grabber_pressed"]:
		var thumb := UI.box(UI.BRONZE if state=="grabber" else UI.GOLD,UI.FIELD,0)
		thumb.expand_margin_left = -15
		thumb.expand_margin_right = -15
		thumb.content_margin_top = 20
		bar.add_theme_stylebox_override(state,thumb)
	bar.focus_mode = FOCUS_NONE
	var list := VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation",10)
	scroll.add_child(list)
	for section in SECTIONS:
		list.add_child(UI.label(section[0],"item",UI.TITLE))
		for pair in section[1]:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation",16)
			var key := UI.label(pair[0],"control",UI.GOLD)
			key.custom_minimum_size.x = 188
			row.add_child(key)
			var action := UI.label(pair[1])
			action.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			action.size_flags_horizontal = SIZE_EXPAND_FILL
			row.add_child(action)
			list.add_child(row)
		if section!=SECTIONS.back():
			var gap := Control.new()
			gap.custom_minimum_size.y = 6
			list.add_child(gap)
	add_child(_hint)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	get_parent_control().resized.connect(_layout)
	get_window().size_changed.connect(_layout)


func _outline(focused: bool) -> void:
	var box := UI.box(UI.FIELD,UI.FOCUS if focused else UI.RULE,2)
	box.content_margin_left = 16
	box.content_margin_top = 8
	box.content_margin_bottom = 8
	scroll.add_theme_stylebox_override("panel",box)


func _layout() -> void:
	if not visible: return
	# У узкого окна соотношение сторон холста сохраняется. Считаем
	# доступную высоту внутри него и не уменьшаем шрифт вместе с холстом.
	var area := get_parent_control().size
	var pixels := get_viewport().get_final_transform().get_scale()
	scale = Vector2.ONE * get_window().content_scale_factor / pixels
	size = (area / scale - Vector2(24,20)).min(Vector2(960,800)).floor()
	position = ((area - size * scale) / 2).round()
	back.position = Vector2(16,12)
	back.size = Vector2(148,48)
	_title.position = Vector2(188,12)
	_title.size = Vector2(size.x-204,48)
	scroll.position = Vector2(16,72)
	scroll.size = size-Vector2(32,118)
	_hint.position = Vector2(12,size.y-41)
	_hint.size = Vector2(size.x-24,34)


func open() -> void:
	show()
	_layout()
	scroll.scroll_vertical = 0
	Navigation.link([[back],[scroll]])
	back.grab_focus()


func handle(event: InputEventKey) -> bool:
	var bar := scroll.get_v_scroll_bar()
	match event.keycode:
		KEY_ESCAPE:
			if not event.echo: returned.emit()
		KEY_UP, KEY_DOWN:
			bar.value += 34 if event.keycode==KEY_DOWN else -34
		KEY_PAGEUP, KEY_PAGEDOWN:
			bar.value += maxf(34,bar.page-32) * (1 if event.keycode==KEY_PAGEDOWN else -1)
		KEY_HOME: bar.value = 0
		KEY_END: bar.value = bar.max_value
		_: return false
	return true
