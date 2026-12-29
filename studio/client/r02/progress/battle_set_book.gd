extends Control

signal picked(id: String)
signal inspected(id: String)
signal filtered()

const UI := preload("res://studio/design/ui.gd")
const Mastery := preload("res://studio/design/mastery.gd")
const Card := preload("res://r02/progress/battle_set_card.gd")
const COLUMNS := 5
const PAGE := COLUMNS * 2
const GAP := 10

var cards: Array[Card] = []
var reduced_motion := false
var _pool: Array[Card] = []
var _available: Array[Dictionary] = []
var _heading := UI.label("На замену", "item")
var _found := UI.label("", "key", UI.GOLD)
var _empty := UI.label("", "item", UI.MUTED)
var _search := LineEdit.new()
var _filters: Array[Button] = []
var _scroll := ScrollContainer.new()
var _grid := Control.new()
var _filter := 0
var _choice := ""
var _waiting := false
var _zoom := 1.0


func _ready() -> void:
	theme = UI.theme_for()
	for node in [_heading, _found, _empty, _search, _scroll]:
		add_child(node)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_search.placeholder_text = "Название или эффект"
	_search.accessibility_name = "Поиск по названию или эффекту"
	_search.clear_button_enabled = true
	_search.text_changed.connect(_filter_cards)
	_search.text_submitted.connect(_first_result)
	for caption in ["Все", "Активные", "Пассивные"]:
		var button := UI.button(caption, "plain")
		button.custom_minimum_size.y = UI.HIT
		button.toggle_mode = true
		button.pressed.connect(_pick_filter.bind(_filters.size()))
		add_child(button)
		_filters.append(button)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_grid.size_flags_horizontal = SIZE_EXPAND_FILL
	_grid.size_flags_vertical = SIZE_EXPAND_FILL
	_scroll.add_child(_grid)


func present(skills: Dictionary, draft: Array, reset: bool) -> void:
	_choice = ""
	_available.clear()
	for id in skills:
		if id not in draft:
			_available.append(skills[id])
	var long_list := _available.size() > PAGE
	if reset or not long_list:
		_search.text = ""
		_filter = 0
	_search.visible = long_list
	_heading.visible = not long_list
	for button in _filters:
		button.visible = long_list
	_filter_cards("", reset)


func _new_card() -> Card:
	var card := Card.new()
	_grid.add_child(card)
	_pool.append(card)
	card.pressed.connect(_pick.bind(card))
	card.gui_input.connect(_navigate.bind(card))
	card.focus_entered.connect(_inspect.bind(card))
	card.mouse_entered.connect(_inspect.bind(card))
	card.focus_exited.connect(_restore)
	card.mouse_exited.connect(_restore)
	return card


func _pick_filter(index: int) -> void:
	if _waiting: return
	_filter = index
	_filter_cards()


func _filter_cards(_query := "", reset := false) -> void:
	var query := _search.text.strip_edges()
	for i in _filters.size():
		_filters[i].set_pressed_no_signal(i == _filter)
		_filters[i].theme_type_variation = UI.button_variant("selected" if i == _filter else "plain")
	cards.clear()
	for skill in _available:
		if (_filter == 1 and skill.passive) or (_filter == 2 and not skill.passive):
			continue
		if not query.is_empty() and skill.title.findn(query) < 0 and skill.effect.findn(query) < 0:
			continue
		var card := _pool[cards.size()] if cards.size() < _pool.size() else _new_card()
		card.reduced_motion = reduced_motion
		card.disabled = _waiting
		# При фильтрации узел из пула может получить другой приём.
		card.present(skill, skill.id == _choice, reset or card.skill_id != skill.id)
		card.show()
		cards.append(card)
	for i in range(cards.size(), _pool.size()):
		_pool[i].hide()
	_found.text = "Найдено %d" % cards.size() if _search.visible else "Доступно %d" % cards.size()
	_empty.visible = cards.is_empty()
	_empty.text = "Ничего не найдено. Измените запрос или фильтр." if _search.visible else "Все изученные навыки уже в наборе"
	_scroll.visible = not cards.is_empty()
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if cards.size() > PAGE else ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.scroll_vertical = 0
	queue_redraw()
	if size.x > 0:
		arrange(get_rect(), _zoom)
	for card in cards:
		if card.skill_id == _choice:
			_scroll.ensure_control_visible.call_deferred(card)
	filtered.emit()


func _first_result(_text: String) -> void:
	if not _waiting and not cards.is_empty():
		cards[0].grab_focus()


func _pick(card: Card) -> void:
	if _waiting or card not in cards: return
	picked.emit(card.skill_id)


func _inspect(card: Card) -> void:
	if not _waiting and card in cards:
		inspected.emit(card.skill_id)


func _restore() -> void:
	if not is_visible_in_tree() or _waiting: return
	for card in cards:
		if card.has_focus():
			inspected.emit(card.skill_id)
			return
	inspected.emit("")


func select(id: String, waiting: bool) -> void:
	_choice = id
	_waiting = waiting
	_search.editable = not waiting
	_search.focus_mode = FOCUS_NONE if waiting else FOCUS_ALL
	for button in _filters:
		button.disabled = waiting
	for card in cards:
		card.disabled = waiting
		card.select(card.skill_id == id)


func focus_order() -> Array[Control]:
	var order: Array[Control] = []
	if _search.visible:
		order.append(_search)
		order.append_array(_filters)
	order.append_array(cards)
	return order


func _navigate(event: InputEvent, card: Card) -> void:
	if _waiting or not event is InputEventKey or not event.pressed: return
	var index := cards.find(card)
	if index < 0: return
	match event.keycode:
		KEY_HOME: index = 0
		KEY_END: index = cards.size() - 1
		KEY_PAGEUP: index = maxi(0, index - PAGE)
		KEY_PAGEDOWN: index = mini(cards.size() - 1, index + PAGE)
		_: return
	card.accept_event()
	cards[index].grab_focus()


func arrange(rect: Rect2, zoom: float) -> void:
	position = rect.position
	size = rect.size
	_zoom = zoom
	var w := size.x
	_heading.position = Vector2(5, 0)
	_heading.size = Vector2(188, 50)
	_heading.add_theme_font_size_override("font_size", roundi(23 * zoom))
	_found.position = Vector2(4 if _search.visible else 194, 0)
	_found.size = Vector2(147, 50)
	_found.add_theme_font_size_override("font_size", roundi(15 * zoom))
	_empty.position = Vector2(0, 150)
	_empty.size = Vector2(w, 54)
	_empty.add_theme_font_size_override("font_size", roundi(20 * zoom))
	if _search.visible:
		_search.position = Vector2(151, 5)
		_search.size = Vector2(w - 515, 40)
		_search.add_theme_font_size_override("font_size", roundi(15 * zoom))
		var x := w - 352
		for i in _filters.size():
			var width: int = [64, 126, 144][i]
			_filters[i].position = Vector2(x, 5)
			_filters[i].size = Vector2(width, 40)
			_filters[i].add_theme_font_size_override("font_size", roundi(15 * zoom))
			x += width + 6
	_scroll.position = Vector2(0, 50)
	_scroll.size = Vector2(w, size.y - 50)
	if cards.is_empty(): return
	var room := w - (20 if _search.visible else 0)
	var columns := mini(COLUMNS, cards.size())
	var rows := ceili(float(cards.size()) / COLUMNS)
	var width := minf(282, floorf(room / columns) - GAP)
	var height := 138 if rows == 1 else 82
	var inset := (room - columns * (width + GAP) + GAP) / 2
	var top := (_scroll.size.y - height) / 2 if rows == 1 else 5.0
	_grid.custom_minimum_size = Vector2(0, rows * (height + GAP))
	for i in cards.size():
		var x := inset + (i % columns) * (width + GAP)
		var y := top + floorf(float(i) / columns) * (height + GAP)
		cards[i].arrange(Rect2(x, y, width, height), zoom)
	queue_redraw()


func _draw() -> void:
	if _heading.visible:
		draw_line(Vector2(342, 25), Vector2(size.x - 5, 25), UI.RULE)
	if _empty.visible:
		var center := Vector2(size.x / 2, 109)
		Mastery.emblem(self, Rect2(center - Vector2.ONE * 35, Vector2.ONE * 70), 0)
		for side in [-1, 1]:
			draw_line(center + Vector2(46 * side, 0), center + Vector2(162 * side, 0), UI.BRONZE)
