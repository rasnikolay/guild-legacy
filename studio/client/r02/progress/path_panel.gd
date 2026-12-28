extends ColorRect

signal closed()
signal refresh()
signal proceed(step: Dictionary)

const ACTION := {"skill":"Открыть умение", "train":"Выбрать поход", "find":"К источнику",
	"sharpen":"К заточке", "equip":"К снаряжению", "save":"К сохранению набора",
	"specialize":"К специализации", "apply":"К выбору набора", "done":"Уже действует"}
var heroes := preload("res://r02/hero_picker.gd").new()
var _cost := RichTextLabel.new()
var _hero := RichTextLabel.new()
var _note := RichTextLabel.new()
var _back := Button.new()
var _update := Button.new()
var _go := Button.new()
var _step := {}


func _ready() -> void:
	set_anchors_preset(PRESET_CENTER)
	offset_left = -640
	offset_right = 640
	offset_top = -360
	offset_bottom = 360
	color = Color("#10242f")
	var title := Label.new()
	title.text = "Личный путь · Воодушевление"
	title.add_theme_font_size_override("font_size", 28)
	_place(title, Rect2(40, 20, 560, 52))
	heroes.mount(self, Rect2(610, 20, 410, 52), "progress")
	_place(_back, Rect2(1032, 20, 208, 52))
	_back.text = "Назад   Esc"
	_back.pressed.connect(closed.emit)
	for box in [_cost, _hero, _note]:
		box.focus_mode = FOCUS_ALL
		box.add_theme_font_size_override("normal_font_size", 19)
	_place(_cost, Rect2(40, 94, 580, 428))
	_place(_hero, Rect2(650, 94, 590, 428))
	_place(_note, Rect2(40, 534, 1200, 86))
	_note.add_theme_color_override("default_color", Color("#ffda99"))
	_place(_update, Rect2(40, 634, 420, 58))
	_update.text = "Обновить расчёт"
	_update.pressed.connect(refresh.emit)
	_place(_go, Rect2(486, 634, 754, 58))
	_go.clip_text = true
	_go.pressed.connect(func(): proceed.emit(_step))


func _place(node: Control, rect: Rect2) -> void:
	add_child(node)
	node.position = rect.position
	node.size = rect.size


func _price(sum: Dictionary) -> String:
	return "%d золота · %d металла" % [int(sum.gold), int(sum.metal)]


func present(view: Dictionary, account: Dictionary) -> void:
	var p: Dictionary = view.path
	heroes.present(account)
	_step = p.next.duplicate()
	var titles := {}
	for action in view.skills.actions:
		titles[action.id] = action.title
	var left := PackedStringArray(["Осталось оплатить · " + _price(p.cost),
		"Исследования · " + _price(p.study_cost), "Заточка · " + _price(p.gear_cost),
		"В казне · " + _price(p.have), "Не хватает · " + _price(p.missing), "\nИсследования гильдии"])
	for node in p.nodes:
		var state: String = "изучено" if node.selected else _price(node)
		if not node.ready and not node.selected:
			state += " · нужны условия"
		left.append("%s — %s" % [titles.get(node.id, node.id), state])
	left.append("\nРасчёт при открытии по доступным вещам. Заточка уже включена. Оплата только вручную.")
	_cost.text = "\n".join(left)
	var right := PackedStringArray(["%s · уровень %d · зачётов прикрытия %d" % [view.hero_name, int(p.level), int(p.uses)]])
	for mark in p.milestones:
		var state := "достигнут" if mark.reached else "осталось уровней %d, зачётов %d" % [int(mark.missing_level), int(mark.missing_uses)]
		right.append("%s · %d / %d — %s" % ["Страж" if mark.id == "warden" else "Воодушевление", int(mark.level), int(mark.uses), state])
	if p.has("branch"):
		right.append("Ветвь Страж · " + ("выбрана" if p.branch.selected else str(p.branch.reason) if not p.branch.reason.is_empty() else "доступна"))
	right.append("\nЧасти набора")
	for part in p.parts:
		var desc := "нужно найти"
		if not part.item_id.is_empty():
			desc = "№%s +%d · %s" % [part.item_id, int(part.level), "надето" if part.equipped else "склад"]
			if part.needed:
				desc += " · нужна заточка"
			if _step.kind == "specialize" and _step.item_id.is_empty():
				_step.item_id = part.item_id
		elif part.get("guaranteed_win") != null:
			desc = "гарантия за победу №%d на первом пути" % int(part.guaranteed_win)
		right.append(("Нагрудник" if part.slot == "chest" else "Обувь") + " · " + desc)
	right.append("\n" + p.effect)
	_hero.text = "\n".join(right)
	_go.text = ACTION.get(_step.kind, "Недоступно")
	if _step.kind == "skill":
		_go.text += " · " + str(titles.get(_step.id, _step.id))
	if _step.has("preset"):
		_go.text += " · набор %d" % (int(_step.preset) + 1)
	_go.tooltip_text = _go.text
	_go.disabled = not ACTION.has(_step.kind) or _step.kind == "done" or (not p.busy_reason.is_empty() and _step.kind not in ["skill", "find", "train"])
	_note.text = (p.busy_reason + " " + _step.reason).strip_edges()
	for box in [_cost, _hero, _note]:
		box.scroll_to_line(0)
	show()
	(_update if _go.disabled else _go).grab_focus()


func invalidate(message: String) -> void:
	_note.text = message
	var focused := _go.has_focus()
	_go.disabled = true
	if focused and is_visible_in_tree():
		_update.grab_focus()
