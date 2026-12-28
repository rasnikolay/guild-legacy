extends ColorRect

signal closed()
signal refresh()
signal proceed(step: Dictionary)

const Personal := preload("res://r02/progress/personal.gd")
const SLOTS := {"blade":"Клинок", "chest":"Нагрудник", "gloves":"Перчатки", "boots":"Обувь"}
var choices := {}
var selector := OptionButton.new()
var _view := {}
var _paths := []
var _person := {}
var _account := {}
var _source := Button.new()
var _stale := false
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
	title.text = "Личный путь"
	title.add_theme_font_size_override("font_size", 28)
	_place(title, Rect2(40, 20, 210, 52))
	selector.fit_to_longest_item = false
	selector.clip_text = true
	selector.accessibility_name = "Выбор личного пути"
	_place(selector, Rect2(258, 20, 336, 52))
	selector.item_selected.connect(_choose)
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
	_place(_update, Rect2(40, 634, 284, 58))
	_update.text = "Обновить расчёт"
	_update.pressed.connect(refresh.emit)
	_place(_source, Rect2(336, 634, 378, 58))
	_source.pressed.connect(_open_source)
	_place(_go, Rect2(726, 634, 514, 58))
	_go.clip_text = true
	_go.pressed.connect(func():
		if not _go.disabled and not _stale:
			proceed.emit(_step)
	)


func _place(node: Control, rect: Rect2) -> void:
	add_child(node)
	node.position = rect.position
	node.size = rect.size


func _price(sum: Dictionary) -> String:
	return "золото %d · металл %d" % [int(sum.gold), int(sum.metal)]


func present(view: Dictionary, account: Dictionary) -> void:
	_view = view
	_account = account
	_stale = false
	heroes.present(account)
	_person = {}
	if account.get("hero_id") == view.hero_id and view.path.hero_id == view.hero_id and account.get("heroes") is Array:
		var roster: Array = account.get("heroes", [])
		var persons: Array = roster.filter(func(row): return row.get("id") == view.hero_id)
		if persons.size() == 1 and persons[0].get("level") is String and persons[0].level.is_valid_int():
			_person = persons[0]
	_paths = Personal.paths(view.path)
	selector.clear()
	var current := 0
	for i in _paths.size():
		selector.add_item(Personal.title(_paths[i]))
		if _paths[i].id == choices.get(view.hero_id):
			current = i
	selector.disabled = _paths.size() < 2
	selector.select(current)
	_render(current)
	show()
	(_update if _go.disabled else _go).grab_focus()


func _choose(index: int) -> void:
	choices[_view.hero_id] = _paths[index].id
	_render(index)
	selector.grab_focus()


# В ответе JSON целые числа могут прийти как float.
static func _count(value: Variant) -> int:
	if (value is int or value is float) and value >= 0 and value <= 4294967295 and int(value) == value:
		return int(value)
	return -1


# Один и тот же прогноз для ближайшего шага пути и выбранного исследования.
static func source_summary(source: Dictionary) -> String:
	var fallback: String = source.get("text", "")
	var kind: String = source.get("kind", "")
	if kind not in ["route", "salvage"] or not source.get("missing_after") is Dictionary:
		return fallback
	var after: Dictionary = source.missing_after
	var gold := _count(after.get("gold"))
	var metal := _count(after.get("metal"))
	if gold < 0 or metal < 0:
		return fallback
	var lines := PackedStringArray()
	if kind == "route":
		var reward := _count(source.get("gold"))
		var xp := _count(source.get("xp"))
		var bonus := _count(source.get("first_win_metal"))
		if reward <= 0 or xp < 0 or bonus < 0 or _count(source.get("grant_version")) <= 0 or not source.get("title") is String:
			return fallback
		var route: String = preload("res://r02/map/navigator.gd").titled(source)
		lines.append("%s\nПри победе +%d золота · каждому +%d опыта" % [route, reward, xp])
		if bonus > 0:
			lines.append("За первую победу один раз +%d металла" % bonus)
	else:
		lines.append(fallback)
	var left := PackedStringArray()
	if gold > 0:
		left.append("золото %d" % gold)
	if metal > 0:
		left.append("металл %d" % metal)
	lines.append("Останется добыть · " + " · ".join(left) if not left.is_empty() else "На этот шаг средств хватит")
	var wins := _count(source.get("gold_wins"))
	if kind == "route" and wins > 1:
		lines.append("Побед до цены в золоте при той же выплате · %d" % wins)
	if metal > 0 and kind == "route":
		lines.append("Металл отдельно · подтвердите разбор свободной вещи.")
	return "\n".join(lines)


func _milestone(mark: Dictionary) -> String:
	var title: String = Personal.title(mark)
	var levels := _count(mark.get("missing_level"))
	var needed := _count(mark.get("missing_uses"))
	var uses := _count(mark.get("uses"))
	var level := _count(mark.get("level"))
	if levels < 0 or needed < 0 or uses < needed or level <= levels or not mark.get("reached") is bool:
		return title
	var line := "%s · ур. %d · зачёты %d/%d" % [title, level, uses - needed, uses]
	if mark.reached:
		return line + " · достигнут"
	var left := PackedStringArray()
	if levels > 0:
		var missing := _count(mark.get("missing_xp"))
		if not _stale and missing > 0:
			left.append("До уровня — %d опыта" % missing)
		else:
			left.append("Осталось уровней — %d" % levels)
	if needed > 0:
		left.append("Осталось зачётов — %d" % needed)
	return line + ("\n" + " · ".join(left) if not left.is_empty() else "")


func _render(index: int) -> void:
	var p: Dictionary = _paths[index]
	var view := _view
	_step = p.next.duplicate(true)
	_step.path_id = p.id
	_step.title = Personal.title(p)
	var titles := {}
	var benefit := ""
	var step: Dictionary = p.get("return_step", {})
	var current: bool = (not _stale and view.path.hero_id == view.hero_id and p.hero_id == view.hero_id
		and (not p.has("return_step") or (step.get("hero_id") == view.hero_id and step.get("id") == p.id
			and step.get("kind") == _step.kind and step.get("action_id") == _step.id)))
	var only_metal := false
	var price := ""
	for action in view.skills.actions:
		titles[action.id] = action.title
		if _step.kind == "skill" and action.id == _step.id and current:
			var cost: Variant = _step.get("cost")
			if cost is Dictionary:
				var gold := _count(cost.get("gold"))
				var metal := _count(cost.get("metal"))
				if (gold < 0 or metal < 0 or gold != action.get("gold") or metal != action.get("metal")
						or (step.get("status") == "ready" and (action.get("available") != true or str(action.get("key", "")).is_empty()))):
					current = false
					break
				price = "бесплатно" if gold == 0 and metal == 0 else _price(cost)
			benefit = str(action.get("effect", ""))
			only_metal = action.get("ready") == true and _count(action.get("missing_gold")) == 0 and _count(action.get("missing_metal")) > 0
	if _step.kind == "skill" and _step.has("cost") and price.is_empty():
		current = false
	var left := PackedStringArray()
	if not benefit.is_empty():
		left.append("%s · %s" % [titles[_step.id], benefit])
	if not price.is_empty():
		var label: String = "Можно подтвердить" if step.get("status") == "ready" else "Ближайший шаг"
		left.append("%s · %s" % [label, price])
	if price.is_empty() or p.cost != _step.cost:
		left.append("Осталось оплатить за весь путь · " + _price(p.cost))
	if not p.parts.is_empty():
		left.append("Исследования · " + _price(p.study_cost))
		left.append("Заточка · " + _price(p.gear_cost))
	left.append("В казне · " + _price(p.have))
	left.append("Не хватает · " + _price(p.missing))
	if current and _step.get("source") is Dictionary and _step.source.get("missing_after") is Dictionary:
		left.append("\n" + source_summary(_step.source))
	var single: bool = (p.parts.is_empty() and p.nodes.size() == 1 and not benefit.is_empty()
		and p.nodes[0].id == _step.id and p.nodes[0].ready and not p.nodes[0].selected
		and p.nodes[0].gold == p.cost.gold and p.nodes[0].metal == p.cost.metal)
	if not single:
		left.append("\nИсследования гильдии")
		for node in p.nodes:
			var state: String = "изучено" if node.selected else _price(node)
			if not node.ready and not node.selected:
				state += " · нужны условия"
			left.append("%s — %s" % [titles.get(node.id, node.id), state])
	if p.parts.is_empty():
		left.append("\nЗаточка для ветви не требуется. Оплата только вручную.")
	else:
		left.append("\nРасчёт при открытии по доступным вещам. Заточка уже включена. Оплата только вручную.")
	_cost.text = "\n".join(left)
	var status := "в резерве" if p.get("in_reserve", false) else "приём не выбран"
	if p.get("skill_selected", p.get("cover_selected", false)):
		status = "приём выбран"
	var current_level: String = _person.get("level", str(int(p.level)))
	var right := PackedStringArray(["№%s · %s · уровень %s" % [view.hero_id, view.hero_name, current_level],
		"%s · %s" % [p.get("skill_title", "Прикрытие"), status]])
	var total := _count(p.get("uses"))
	if total >= 0:
		right[1] += " · всего зачётов %d" % total
	for mark: Dictionary in p.milestones:
		right.append(_milestone(mark))
	for key in ["change_hint", "resume_hint"]:
		if not p.get(key, "").is_empty():
			right.append(p[key])
	if p.has("branch"):
		var branch := Personal.title(p.branch) if p.branch.has("id") else "Страж"
		var state := "выбрана" if p.branch.selected else str(p.branch.reason)
		right.append("Ветвь %s · %s" % [branch, "доступна" if state.is_empty() else state])
	if not p.parts.is_empty():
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
		right.append(str(SLOTS.get(part.slot, part.slot)) + " · " + desc)
	right.append("\n" + p.effect)
	if _step.get("missing") is Dictionary:
		right.append("На ближайшую заточку не хватает · " + _price(_step.missing))
	_hero.text = "\n".join(right)
	_go.text = ACTION.get(_step.kind, "Недоступно")
	if _step.kind == "skill":
		_go.text += " · " + str(titles.get(_step.id, _step.id))
	if _step.has("preset"):
		_go.text += " · набор %d" % (int(_step.preset) + 1)
	_go.disabled = not ACTION.has(_step.kind) or _step.kind == "done" or (not p.busy_reason.is_empty() and _step.kind not in ["skill", "find", "train"])
	if (current and _step.kind == "done" and _step.id == "defense" and p.id == "defense"
			and p.busy_reason.is_empty() and p.get("skill_selected") == true
			and p.get("branch",{}).get("id") == "defense" and p.branch.selected):
		var choice := Personal.defense_choice(view)
		if not choice.is_empty() and not Personal.reaction_address(view,_account,choice).is_empty():
			_step.kind = "skill"
			_step.id = choice
			_go.disabled = false
			_go.text = "Оба заряда себе · бесплатно" if choice == "reaction_none" else "Реакция «Оборона» · бесплатно"
	_go.tooltip_text = _go.text
	var source: Dictionary = _step.source if _step.get("source") is Dictionary else {}
	var kind: String = source.get("kind", "")
	_source.visible = _step.kind != "find" and kind in ["route", "salvage", "node"]
	var busy: bool = step.get("status") == "busy"
	if busy:
		_go.disabled = true
	_source.disabled = not current or busy
	_source.text = {"route":"Источник на карте", "salvage":"Проверить разбор", "node":"К условию"}.get(kind, "")
	if kind == "salvage":
		var number: Variant = source.get("item_id")
		if (not number is String or not number.is_valid_int() or number.left(1) in ["0", "-", "+"]
				or _count(source.get("metal")) <= 0):
			_source.disabled = true
		else:
			_source.text = "Проверить разбор №" + number
	elif kind == "route" and only_metal and _count(source.get("first_win_metal")) == 0:
		_source.text = "Искать вещь на карте"
	_source.clip_text = true
	_source.tooltip_text = _source.text
	var hint: String = source.get("text", "")
	if source.get("missing_after") is Dictionary:
		hint = "Расчёт для ближайшего шага. Оплата отдельно."
	_note.text = (p.busy_reason + " " + _step.reason + " " + hint).strip_edges()
	if _step.kind == "find" and kind != "route" and view.path.has("alternatives"):
		_go.disabled = true
		_note.text += " Доступного источника сейчас нет."
	if not str(view.get("message", "")).is_empty():
		_note.text = view.message + " " + _note.text
	if not current:
		_go.disabled = true
		_note.text = "Состояние изменилось. Обновите расчёт."
	for box in [_cost, _hero, _note]:
		box.scroll_to_line(0)


func _open_source() -> void:
	if _stale or _source.disabled or not _source.is_visible_in_tree():
		return
	var jump := _step.duplicate(true)
	match jump.source.kind:
		"node":
			jump.kind = "skill"
			jump.id = jump.source.id
		"salvage":
			jump.kind = "salvage"
			jump.item_id = jump.source.item_id
		"route":
			jump.kind = "find"
		_:
			return
	proceed.emit(jump)


func invalidate(message: String) -> void:
	var focused := _go.has_focus() or _source.has_focus()
	_stale = true
	if selector.selected >= 0 and selector.selected < _paths.size():
		_render(selector.selected)
	_note.text = message
	_source.disabled = true
	_go.disabled = true
	if focused and is_visible_in_tree():
		_update.grab_focus()
