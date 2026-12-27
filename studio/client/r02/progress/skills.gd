extends Control

signal requested(request: Dictionary)
signal travel(destination: String, goal: Dictionary)
signal closed()

const HeroPicker := preload("res://r02/hero_picker.gd")
const Marks := preload("res://r02/insignia/marks.gd")
const ORDER := ["training", "guild_drill", "sweep", "brace_hit", "momentum", "vigor", "assault", "defense"]
const GROUPS := ["Гильдия     •     Тренировка → Учения", "Второй приём     •     после тренировки",
	"Пассивное умение     •     после тренировки", "Ветвь     •     учения, уровень 5 и владение 12"]
const GOLD := Color("#ffda99")
const PALE := Color("#cee2e7")

var heroes := HeroPicker.new()
var selected := "training"
var _actions := {}
var _choices: Array[Button] = []
var _marks: Array[TextureRect] = []
var _offer := {}
var _pending := false
var _balance: Label
var _mastery: Label
var _research: Label
var _detail := RichTextLabel.new()
var _notice: Label
var _preview: Button
var _commit: Button
var _back: Button
var _map: Button
var _sets: Button


func _ready() -> void:
	set_anchors_preset(PRESET_CENTER)
	offset_left = -640
	offset_right = 640
	offset_top = -360
	offset_bottom = 360
	var background := ColorRect.new()
	background.color = Color("#101e26")
	_place(background, Rect2(0, 0, 1280, 720))
	_label("Умения", Rect2(40, 16, 158, 52), 32, GOLD)
	heroes.mount(self, Rect2(202, 20, 370, 46), "progress")
	heroes.requested.connect(_send)
	_balance = _label("", Rect2(588, 20, 408, 44), 18, PALE)
	_back = _button("К развитию   Esc", Rect2(1000, 18, 240, 48), leave)
	for row in GROUPS.size():
		var top := 84 + 108 * row
		_label(GROUPS[row], Rect2(40, top, 568, 34), 18, GOLD)
		for column in 2:
			var index := row * 2 + column
			var button := _button("", Rect2(40 + column * 288, top + 38, 278, 58), _select.bind(ORDER[index]))
			button.toggle_mode = true
			button.add_theme_font_size_override("font_size", 17)
			var mark := TextureRect.new()
			button.add_child(mark)
			mark.position = Vector2(9, 9)
			mark.size = Vector2(40, 40)
			_marks.append(mark)
			_choices.append(button)
	_research = _label("", Rect2(40, 516, 568, 28), 16, GOLD)
	_mastery = _label("", Rect2(40, 548, 568, 76), 16, PALE)
	_place(_detail, Rect2(636, 94, 604, 408))
	_detail.add_theme_font_size_override("normal_font_size", 19)
	_detail.add_theme_color_override("default_color", PALE)
	_detail.focus_mode = FOCUS_ALL
	_notice = _label("", Rect2(636, 508, 604, 100), 18, GOLD)
	_preview = _button("Посмотреть выбор", Rect2(636, 630, 286, 58), _review)
	_commit = _button("Подтвердить", Rect2(950, 630, 290, 58), _confirm)
	_map = _button("", Rect2(40, 630, 268, 58), _travel.bind("map"))
	_sets = _button("Сохранить / сменить набор", Rect2(318, 630, 304, 58), _travel.bind("gear"))


func _place(node: Control, rect: Rect2) -> void:
	add_child(node)
	node.position = rect.position
	node.size = rect.size


func _label(caption: String, rect: Rect2, font_size: int, tint: Color) -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", tint)
	label.text = caption
	_place(label, rect)
	return label


func _button(caption: String, rect: Rect2, callback: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.add_theme_font_size_override("font_size", 18)
	button.pressed.connect(callback)
	_place(button, rect)
	return button


func present(view: Dictionary, account: Dictionary, target: String) -> void:
	_pending = false
	heroes.present(account)
	_actions.clear()
	for action in view.skills.actions:
		_actions[action.id] = action
	selected = target if _actions.has(target) else "training"
	_offer = view.skill_offer if view.get("skill_offer") is Dictionary else {}
	_balance.text = "Золото  %s     •     Металл  %s" % [account.gold, account.metal]
	var first: Dictionary = _actions.training
	var next: Dictionary = _actions.guild_drill
	_research.text = "Золото / металл     Тренировка  %d / %d     Учения  %d / %d" % [
		int(first.gold), int(first.metal), int(next.gold), int(next.metal)]
	var m: Dictionary = view.skills.mastery
	_mastery.text = "Владение   ·   до +3 за зал за полезные действия\nОбычный удар  %s     Мощный удар  %s\nРазмах  %s / 12 → Натиск     Защитный удар  %s / 12 → Оборона" % [
		m.basic, m.power_strike, m.sweep, m.brace_hit]
	show()
	_render(view.get("message", ""))
	if _offer.is_empty():
		_choices[ORDER.find(selected)].grab_focus()
	else:
		_preview.grab_focus()


func _render(message: String) -> void:
	var reviewing := not _offer.is_empty()
	for i in ORDER.size():
		var entry: Dictionary = _actions[ORDER[i]]
		var choice := _choices[i]
		var available: bool = entry.selected or not entry.key.is_empty()
		Marks.show_in(_marks[i], entry.id, available)
		choice.text = "        " + ("✓ " if entry.selected else "") + entry.title
		choice.tooltip_text = entry.reason if not available else entry.effect
		choice.disabled = reviewing or _pending
		choice.set_pressed_no_signal(selected == entry.id)
		choice.modulate = GOLD if selected == entry.id else Color.WHITE
	var action: Dictionary = _actions[selected]
	var shown: Dictionary = _offer if reviewing else action
	var cost := "Бесплатно" if int(shown.gold) + int(shown.metal) == 0 else (
		"Золото  %d     Металл  %d" % [int(shown.gold), int(shown.metal)])
	var lines := PackedStringArray([shown.title, action.condition, shown.effect, "Цена    " + cost])
	if selected in ["sweep", "brace_hit"]:
		lines.append("Следующая ветвь    " + ("Натиск" if selected == "sweep" else "Оборона"))
	if int(action.missing_gold) + int(action.missing_metal) > 0:
		lines.append("Не хватает    золото %d    металл %d" % [int(action.missing_gold), int(action.missing_metal)])
	if not reviewing and not action.selected:
		lines.append("Источник    " + action.source)
	_detail.text = "\n\n".join(lines)
	_detail.scroll_to_line(0)
	_notice.text = message if not message.is_empty() else str(action.reason)
	if reviewing:
		_notice.text = "Применить этот выбор?" if int(shown.gold) == 0 else "Списать указанную цену из казны гильдии?"
	_map.text = "Повторить путь → Карта" if action.selected else "Источник → Карта"
	heroes.disabled = reviewing or _pending
	_map.disabled = reviewing or _pending
	_sets.disabled = reviewing or _pending
	_back.disabled = _pending
	_back.text = "Отмена   Esc" if reviewing else "К развитию   Esc"
	_preview.text = "Отмена" if reviewing else "Проверить выбор"
	_preview.disabled = _pending or (not reviewing and action.key.is_empty())
	_commit.visible = reviewing
	_commit.disabled = _pending or not reviewing


func _select(id: String) -> void:
	if not _pending and _offer.is_empty():
		selected = id
		_render("")


func _review() -> void:
	if not _offer.is_empty():
		leave()
	elif not _preview.disabled:
		_send({"op":"skill_preview", "key":_actions[selected].key})


func _confirm() -> void:
	if not _offer.is_empty():
		_send({"op":"confirm", "key":_offer.key})


func _send(request: Dictionary) -> void:
	if _pending:
		return
	_pending = true
	_render("")
	requested.emit(request)


func _travel(destination: String) -> void:
	if _pending or not _offer.is_empty():
		return
	_pending = true
	_render("")
	var action: Dictionary = _actions[selected]
	travel.emit(destination, {"id":selected, "title":action.title, "gold":int(action.gold),
		"metal":int(action.metal), "selected":action.selected,
		"source_route":action.get("source_route"), "source_difficulty":action.get("source_difficulty")})


func leave() -> void:
	if _pending:
		return
	if _offer.is_empty():
		hide()
		closed.emit()
	else:
		_send({"op":"progress"})


func show_error(message: String) -> void:
	_pending = false
	_offer = {}
	_actions[selected].key = ""
	_render(message)
	_back.grab_focus()
