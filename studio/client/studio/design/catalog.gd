extends "res://studio/design/dialog.gd"

signal chosen(value: String)
const Option := preload("option.gd")
const SEAL := preload("res://r02/progress/seal.svg")
const CHOICES := [
	["Маг","Ледяное эхо","Посох и книга",preload("res://r02/insignia/focus.svg")],
	["Копейщица","Дальний выпад","Копьё и щит",preload("res://r02/insignia/power_strike.svg")],
	["Целительница","Живой свет","Жезл и мантия",preload("res://r02/insignia/mend.svg")],
	["Дуэлянтка","Рипост","Рапира и плащ",preload("res://r02/insignia/sweep.svg")],
]
const LOCKED := ["Хранительница","Чародейка","Следопыт","Жрица","Берсерк","Ловчая","Солнцевед","Страж"]
var options: Array[Button] = []
var selected := -1
var list := ScrollContainer.new()
var emblem := TextureRect.new()
var subject := UI.paragraph("Выберите класс","title")
var info := UI.paragraph("Сравните оружие и навыки","note")
var learn := UI.button("Освоить класс","primary")

func build(learned: Array[String], total := 12) -> void:
	var columns := UI.row(UI.INSET)
	body.add_child(columns)
	list.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list.follow_focus = true
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	list.size_flags_stretch_ratio = 0.88
	columns.add_child(list)
	var rows := UI.column(UI.STEP)
	var frame := UI.inset(rows,UI.STEP)
	frame.size_flags_horizontal = SIZE_EXPAND_FILL
	list.add_child(frame)
	var available := UI.label("","key",UI.GOOD)
	rows.add_child(available)
	for item in CHOICES:
		if item[0] in learned: continue
		var b := Option.new(item[0],item[1],item[3],true)
		b.pressed.connect(_select.bind(options.size()))
		b.gui_input.connect(_navigate.bind(options.size()))
		b.set_meta("skip_tab", not options.is_empty())
		options.append(b)
		rows.add_child(b)
		rows.add_child(UI.rule())
	available.text = "Доступные · %d" % options.size()
	var count := clampi(total - CHOICES.size(), 0, LOCKED.size())
	if count:
		rows.add_child(UI.label("Закрытые · %d" % count, "key", UI.GOOD))
		for i in count:
			var b := Option.new(LOCKED[i],"Нужен %d-й уровень" % (12 + 6 * (i / 2)),SEAL,true)
			b.disabled = true
			b.focus_mode = FOCUS_NONE
			rows.add_child(b)
	columns.add_child(UI.rule(true))
	var right := UI.column(UI.TIGHT if size.y <= 600 else UI.GAP)
	right.size_flags_horizontal = SIZE_EXPAND_FILL
	columns.add_child(right)
	right.add_child(UI.label("Свободный выбор","key",UI.GOLD))
	emblem.texture = SEAL
	emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	emblem.custom_minimum_size.y = UI.INPUT if size.y <= 600 else UI.HIT * 2
	right.add_child(emblem)
	right.add_child(subject)
	right.add_child(info)
	right.add_child(UI.rule())
	right.add_child(UI.paragraph("Новый класс начнёт с первого уровня","item",UI.GOLD))
	right.add_child(UI.paragraph("Освоенные классы, золото и руны сохранятся."))
	right.add_child(UI.rule())
	right.add_child(UI.paragraph("До 6-го уровня обучение идёт вдвое быстрее. Освоение бесплатно.", "note"))
	for child in right.get_children():
		if child is Label: child.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	learn.name = "Learn"
	learn.disabled = true
	learn.pressed.connect(_learn)
	right.add_child(learn)
	scroll.follow_focus = false
	if not options.is_empty():
		options[0].grab_focus()
	else:
		subject.text = "Нет доступных классов"
		info.text = "Все доступные классы уже освоены."
	scroll.set_deferred("follow_focus", true)

func _select(index: int) -> void:
	selected = index
	var b := options[index]
	for i in options.size():
		options[i].set_meta("skip_tab", i != index)
		options[i].choose(i == index)
	b.grab_focus()
	subject.text = b.title.text
	for item in CHOICES:
		if item[0] == subject.text:
			info.text = item[2] + " · " + item[1]
			emblem.texture = item[3]
	learn.disabled = false

func _navigate(event: InputEvent, index: int) -> void:
	if event is InputEventKey and event.pressed and event.keycode in [KEY_UP,KEY_DOWN]:
		get_viewport().set_input_as_handled()
		_select(posmod(index + (1 if event.keycode == KEY_DOWN else -1), options.size()))

func _learn() -> void:
	if selected >= 0 and visible:
		chosen.emit(subject.text)
		close()
