extends Control

const UI := preload("res://studio/design/ui.gd")
const GuildUI := preload("res://r02/insignia/interface.gd")
const Nav := preload("res://studio/navigation.gd")
const HeroPicker := preload("res://r02/hero_picker.gd")
var heroes := HeroPicker.new()

signal close_requested()
signal requested(request: Dictionary)

const Automatic := preload("res://r02/bag/automatic.gd")
const Pair := preload("pair.gd")
const CardData := preload("res://r02/gear/card_data.gd")
const Score := preload("score.gd")
const Comparison := preload("res://r02/gear/comparison.gd")
const Grid := preload("grid.gd")
const Finish := preload("res://r02/gear/finish.gd")
const Emblems := preload("res://r02/gear/emblems.gd")
const BagMenu := preload("res://r02/bag/menu.gd")
const Art := preload("res://r02/gear/art.gd")
const Collection := preload("res://r02/gear/collection.gd")
const SLOTS := preload("res://r02/gear/board.gd").SLOTS
const PAGE := 8
const LOCKED := "Кузница откроется после первой победы."
const GOLD := Color("f1c986")
const LIGHT := Color("f7efde")
const SOFT := Color("b8ced1")

var _automatic := Automatic.new()
var _reference := preload("res://r02/bag/reference.gd").new()
var _links := MenuButton.new()
var _hero_id := ""
var _hero_names := {}
var _rules_button: Button
var _sorting: Dictionary = {}
var _hold_notice := ""
var _stage := Control.new()
var _layout := preload("res://r02/bag/layout.gd").new()
var _panel := Panel.new()
var _search := LineEdit.new()
var _slot := OptionButton.new()
var _quality := OptionButton.new()
var _fresh := OptionButton.new()
var _recent: Array = []
const Series := preload("res://r02/bag/series.gd")
var _sources := []
var _latest := []
var _update_source := {}
var _ordinary := {}
var _base_filter := 0
var _source := -1
var _list_source := {}
var _only_receipt := ""
var _refresh_find := false
var _sort := OptionButton.new()
var _filters := HBoxContainer.new()
var _scroll := ScrollContainer.new()
var _list := GridContainer.new()
var _pair := Pair.new()
var _score := Score.new()
var _reduced_motion := false
var _details := RichTextLabel.new()
var _estimate: Label
var _prices := {}
var _gold := ""
var _metal := ""
var _held := false
var _available := 0
var _title: Label
var _balance: Label
var _message: Label
var _total: Label
var _page_label: Label
var _back: Button
var _surplus_enabled := false
var _reserve := OptionButton.new()
var _extras: Button
var _expanded := false
var _surplus: Button
var _filtered_surplus: Button
var _scope_key := ""
var scope_max_bytes := 16384
var _excluded := {}
var _breakdown: Label
var _keep_label: Label
var _scope: Label
var _mode: Button
var _all: Button
var _clear: Button
var _review: Button
var _forge: Button
var _gear: Button
var _goal_art := preload("res://r02/insignia/metal_goal.gd").new()
var _narrow: Button
var _goal := {}
var _account := {}
var _scope_stale := false
var _resume_filter := {}
var _stale_goal := false
var _pin: Button
var _pin_enabled := false
var _release_only := false
var _pin_id := ""
var _prev: Button
var _next: Button
var _rows: Dictionary = {}
var _filtered: Array = []
var _chosen: Dictionary = {}
var _manual := {}
var _hidden := RichTextLabel.new()
var _offer: Dictionary = {}
var _selected := ""
var _page := 0
var _position := 0
var _previous_id := ""
var _scroll_y := 0
var _pending := false
var _live := {}
var _batch := false
var _picking := false
var _picker_context: Dictionary = {}
var _changed := false
var _report := false
var _storage := {}
var _return_id := ""
var _keep_quality := ""


func _process(_delta: float) -> void:
	if is_visible_in_tree():
		_layout.update()


func _ready() -> void:
	GuildUI.apply(self)
	var bg := ColorRect.new()
	bg.color = UI.DARK
	add_child(bg)
	bg.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_stage)
	_stage.theme = UI.theme_for()
	_stage.draw.connect(_backdrop)
	_stage.resized.connect(_stage.queue_redraw)
	_stage.set_anchors_and_offsets_preset(PRESET_CENTER)
	_stage.offset_left = -640
	_stage.offset_top = -360
	_stage.offset_right = 640
	_stage.offset_bottom = 360
	_stage.pivot_offset = _stage.size * 0.5
	_title = _label(_stage, Rect2(), 26, UI.TITLE)
	_title.add_theme_font_override("font", UI.face("page"))
	heroes.mount(_stage, Rect2(736, 18, 230, 46), "bag")
	heroes.requested.connect(_change_hero)
	_rules_button = _button(_stage, Rect2(), "Авторазбор", _show_rules, "plain")
	_rules_button.hide()
	_automatic.hide()
	add_child(_automatic)
	_automatic.requested.connect(_send)
	_automatic.closed.connect(_hide_rules)
	add_child(_reference)
	_reference.requested.connect(_send)
	_balance = _label(_stage, Rect2(), 17, LIGHT)
	_balance.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_balance.mouse_filter = MOUSE_FILTER_PASS
	_back = _button(_stage, Rect2(), "Назад   Esc", _leave, "back")
	_stage.add_child(_filters)
	_filters.add_theme_constant_override("separation", 12)
	_search.placeholder_text = "Название, № или свойство"
	_search.tooltip_text = "Например, №12, группа или щит. Номер проверяется целиком."
	_search.clear_button_enabled = true
	_search.add_theme_stylebox_override("normal", _box(UI.FIELD, UI.RULE))
	_search.add_theme_stylebox_override("focus", UI.ring())
	_search.size_flags_horizontal = SIZE_EXPAND_FILL
	_filters.add_child(_search)
	_search.text_changed.connect(_filter)
	_options(_slot, ["Все слоты"] + SLOTS)
	_options(_quality, ["Все редкости", "Серые", "Зелёные", "Синие"])
	_options(_fresh, ["Все вещи", "Новые", "Остальные"])
	_fresh.item_selected.disconnect(_filter)
	_fresh.item_selected.connect(_change_source)
	_fresh.fit_to_longest_item = false
	_fresh.clip_text = true
	_fresh.custom_minimum_size.x = 236
	_search.accessibility_name = "Поиск по сумке"
	_slot.accessibility_name = "Место снаряжения"
	_quality.accessibility_name = "Редкость"
	_fresh.accessibility_name = "Источник находок"
	_sort.accessibility_name = "Порядок вещей"
	_options(_sort, ["Сначала новые", "По названию", "По редкости", "По заточке", "По металлу"])
	_sort.item_selected.disconnect(_filter)
	_sort.item_selected.connect(_resort)
	_stage.add_child(_hidden)
	_hidden.add_theme_font_size_override("normal_font_size", 17)
	_hidden.focus_mode = FOCUS_ALL
	_hidden.hide()
	_stage.add_child(_scroll)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_scroll.add_child(_list)
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.columns = 1
	_panel.add_theme_stylebox_override("panel", _box(UI.PANEL, Color.TRANSPARENT))
	_stage.add_child(_panel)
	_panel.add_child(_goal_art)
	_panel.add_child(_pair)
	_panel.add_child(_score)
	_panel.add_child(_details)
	_details.add_theme_color_override("default_color", LIGHT)
	_details.add_theme_font_override("normal_font", UI.face("text"))
	_details.add_theme_constant_override("line_separation", 3)
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_details.focus_mode = FOCUS_ALL
	_details.accessibility_name = "Свойства выбранной вещи"
	_estimate = _label(_panel, Rect2(), 17, GOLD)
	_estimate.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_estimate.mouse_filter = MOUSE_FILTER_PASS
	_panel.add_child(_links)
	_links.get_popup().id_pressed.connect(_inspect_link)
	_links.hide()
	_forge = _button(_panel, Rect2(), "В кузницу", _open_forge, "primary")
	_narrow = _button(_panel, Rect2(), "", _check_goal, "primary")
	_narrow.hide()
	_gear = _button(_panel, Rect2(), "Сравнить", _open_gear)
	_gear.hide()
	_pin = _button(_panel, Rect2(), "Закрепить", _toggle_pin)
	_pin.hide()
	_prev = _button(_stage, Rect2(), "‹", _turn.bind(-1))
	_page_label = _label(_stage, Rect2(), 17, SOFT)
	_next = _button(_stage, Rect2(), "›", _turn.bind(1))
	_prev.accessibility_name = "Предыдущая страница"
	_next.accessibility_name = "Следующая страница"
	_total = _label(_stage, Rect2(), 19, GOLD)
	_mode = _button(_stage, Rect2(), "Разбор", _toggle_mode)
	_extras = _button(_stage, Rect2(), "Излишки", _toggle_extras)
	_keep_label = _label(_stage, Rect2(), 17, LIGHT)
	_keep_label.text = "Оставлять по"
	_stage.add_child(_reserve)
	_reserve.fit_to_longest_item = false
	_reserve.accessibility_name = "Сколько свободных одинаковых вещей оставить"
	for count in 100:
		_reserve.add_item(str(count), count)
	_reserve.select(1)
	_surplus = _button(_stage, Rect2(), "Проверить излишки", _check_surplus)
	_surplus.tooltip_text = "Со всех страниц, независимо от фильтра и отметок. Сравниваем вид, основу, редкость, свойство и заточку."
	_filtered_surplus = _button(_stage, Rect2(), "Излишки только по фильтру", _check_filtered)
	_filtered_surplus.tooltip_text = "Все страницы текущего фильтра. Запас считается внутри выборки, ручные отметки не меняются."
	_filtered_surplus.hide()
	_breakdown = _label(_stage, Rect2(), 17, LIGHT)
	_breakdown.hide()
	_scope = _label(_stage, Rect2(), 16, SOFT)
	_scope.text = "Все страницы · фильтры не учитываются"
	for node in [_keep_label, _reserve, _surplus, _scope]:
		node.hide()
	_all = _button(_stage, Rect2(), "Все доступные по фильтру", _select_all)
	_clear = _button(_stage, Rect2(), "Снять отметки", _clear_selection)
	_review = _button(_stage, Rect2(), "Проверить выбор", _review_selection, "primary")
	_message = _label(_stage, Rect2(), 17, SOFT)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	BagMenu.attach(_slot,_slot.get_popup(),BagMenu.Kind.SLOTS)
	BagMenu.attach(_quality,_quality.get_popup(),BagMenu.Kind.QUALITY)
	for menu in [heroes, _fresh, _sort, _reserve, _links]:
		BagMenu.attach(menu,menu.get_popup())
	_layout.attach(self)


func _backdrop() -> void:
	var size_now := _stage.size
	Finish.wash(_stage,Rect2(Vector2.ZERO,size_now),Color("17323d"),Color("061820"))
	var h := 56 if _layout.compact else 70
	Finish.wash(_stage,Rect2(0,0,size_now.x,h),Color("1a3641"),Color("091a23"))
	_stage.draw_line(Vector2(0,h),Vector2(size_now.x,h),Color("98794c"),1)
	if not _layout.compact and _title.text == "Сумка":
		_stage.draw_texture(Emblems.icon("bag",26),Vector2(98,24))


func _place(parent: Control, child: Control, area: Rect2) -> void:
	parent.add_child(child)
	child.position = area.position
	child.size = area.size


func _box(fill: Color, edge: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(0 if edge == Color.TRANSPARENT else 1)
	style.set_corner_radius_all(5)
	style.corner_radius_top_left = 16
	style.corner_radius_bottom_right = 16
	style.content_margin_left = 10
	style.content_margin_right = 8
	return style


func _label(parent: Control, area: Rect2, points: int, color: Color) -> Label:
	var label := Label.new()
	GuildUI.label(label, "title" if points >= 26 else "body")
	label.add_theme_font_size_override("font_size", mini(points, 26))
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.add_theme_color_override("font_color", color)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.mouse_filter = MOUSE_FILTER_IGNORE
	_place(parent, label, area)
	return label


func _button(parent: Control, area: Rect2, caption: String, action: Callable, role := "normal") -> Button:
	var button := Button.new()
	button.text = caption
	button.add_theme_font_size_override("font_size", 17)
	button.clip_text = true
	if role == "back" or parent == _automatic or _automatic.is_ancestor_of(parent):
		GuildUI.button(button, role)
	else:
		button.theme_type_variation = UI.button_variant(role)
		button.focus_mode = FOCUS_ALL
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_place(parent, button, area)
	button.pressed.connect(action)
	return button


func _options(menu: OptionButton, options: Array) -> void:
	_filters.add_child(menu)
	menu.fit_to_longest_item = false
	menu.clip_text = true
	menu.custom_minimum_size.x = 186
	for caption in options:
		menu.add_item(caption)
	menu.item_selected.connect(_filter)


func _show_rules() -> void:
	if _held or _pending or _sorting.is_empty() or not _offer.is_empty() or _picking:
		return
	_remember()
	_stage.hide()
	_automatic.open(_sorting, [_only_receipt] if not _only_receipt.is_empty() else _recent_ids())


func _hide_rules() -> void:
	_stage.show()
	_rules_button.grab_focus()
	_scroll.set_deferred("scroll_vertical", _scroll_y)


func request_report(id: String, quality := "") -> void:
	_keep_quality = quality
	_report = true
	_return_id = id


func clear_storage() -> void:
	_storage = {}
	_reserve.select(1)
	begin(false, false)


func remember_storage() -> void:
	_remember()
	_storage = forge_context()


func forge_context() -> Dictionary:
	return {"list_source":_list_source.duplicate(true), "ordinary":_ordinary.duplicate(true), "sources":_sources.duplicate(true) if _source >= 0 else [],
		"source":_source, "recent":_recent.duplicate(), "search":_search.text, "slot":_slot.selected, "quality":_quality.selected,
		"fresh":_fresh.selected, "sort":_sort.selected, "selected":_selected, "scroll":_scroll_y,
		"position":_position, "page":_page, "batch":_batch, "chosen":_chosen.duplicate()}


func open_storage() -> void:
	restore_context(_storage)


func restore_context(saved: Dictionary) -> void:
	begin(false, false)
	if saved.is_empty():
		return
	if not saved.recent.is_empty():
		open_recent(saved.recent)
	_list_source = saved.get("list_source",{}).duplicate(true)
	_ordinary = saved.get("ordinary", {}).duplicate(true)
	_source = int(saved.get("source", -1))
	_sources = saved.get("sources", []).duplicate(true)
	_build_sources()
	_base_filter = int(_ordinary.get("fresh", saved.fresh))
	_search.text = saved.search
	_slot.select(saved.slot)
	_quality.select(saved.quality)
	_fresh.select(saved.fresh)
	_sort.select(saved.sort)
	_selected = saved.selected
	_previous_id = _selected
	_scroll_y = saved.scroll
	_position = saved.position
	_page = saved.page
	_batch = saved.batch
	_chosen = saved.chosen.duplicate()


func open_list_find(saved: Dictionary, home: Dictionary, view: Dictionary) -> bool:
	var current := Series.resolve(saved, home, view.get("groups", []))
	if current.is_empty() or home.get("storage_hold", false):
		return false
	var found: bool = view.rows.any(func(row): return row.id == saved.item)
	var receipt: bool = view.get("history", []).any(func(entry): return entry.id == saved.item and not entry.returned)
	if not found and (not receipt or saved.ids.is_empty() or not view.has("rules")):
		return false
	begin(false, false)
	_list_source = saved.duplicate(true)
	if not saved.ids.is_empty():
		_sources = [{"assignment_id":saved.assignment_id, "ids":saved.ids.duplicate(),
			"caption":"%s №%s · последние %d из %s" % [saved.title, saved.assignment_id, saved.ids.size(), saved.total]}]
		_source = 0
	if found:
		view.focus_id = saved.item
	else:
		_only_receipt = saved.item
		_search.text = "№" + saved.item
		_report = true
	return true


func shortcut_available() -> bool:
	return can_refresh_live() and not _pending and not _automatic.visible and not _reference.visible \
		and _offer.is_empty() and not _batch and not _expanded and _chosen.is_empty() and _source < 0


func can_refresh_live() -> bool:
	# Ключ уже поставленного в очередь действия тоже мог устареть.
	return _stage.is_visible_in_tree() and not _held and not _picking and not _report \
		and _reference.link.is_empty() and _list_source.is_empty() and _live.is_empty()


func begin_refresh() -> void:
	var focus := get_viewport().gui_get_focus_owner()
	var reviewing := not _offer.is_empty()
	if reviewing:
		# У предложения свои страницы. До проверки запомнили позицию в обычной сумке.
		_selected = _previous_id
	else:
		_remember()
	_live = {"id":_selected, "interrupted":reviewing or _pending,
		"details":0.0 if reviewing else _details.get_v_scroll_bar().value}
	if focus != null and not reviewing:
		if _list.is_ancestor_of(focus):
			_live.action = focus.get_index() == 1
		else:
			_live.focus = focus
	_pending = true
	process_mode = PROCESS_MODE_DISABLED
	_review.disabled = true
	_offer = {}
	_manual.clear()
	_pin_id = ""
	_goal = {}
	_resume_filter = {}
	_excluded.clear()


func refresh_live(home: Dictionary, view: Dictionary) -> void:
	var saved := _live
	_live = {}
	heroes.present(home)
	present(view, home)
	if saved.is_empty() or _held:
		return
	var same: bool = _selected == saved.id
	var focus: Control = saved.get("focus")
	if same:
		_details.get_v_scroll_bar().set_deferred("value", saved.details)
		if saved.get("action", false):
			for line in _list.get_children():
				if line.get_node("Inspect").get_meta("item") == _selected:
					focus = line.get_node_or_null("Action")
					break
	if saved.interrupted:
		_message.text = "Склад обновился. Действие отменено. Проверьте вещь и цену заново."
	elif not same:
		_message.text = "Склад обновился. Прежняя вещь недоступна с этим фильтром."
	elif is_instance_valid(focus) and focus.is_visible_in_tree() and not (focus is BaseButton and focus.disabled):
		focus.grab_focus()
	var row := get_viewport().gui_get_focus_owner()
	if row != null and _list.is_ancestor_of(row):
		# Сначала ScrollContainer применяет сохранённый сдвиг к новым строкам.
		get_tree().process_frame.connect(_reveal_row.bind(row), CONNECT_ONE_SHOT)


func income_changed(home: Dictionary) -> void:
	if not _account.is_empty() and not _same_wallet(home):
		_scope_stale = true
		_account = {}
		if not _goal.is_empty():
			_stale_goal = true
			_summary()
			_message.text = "Сумка изменилась. Отмените проверку и проверьте излишки заново."
			_back.grab_focus()
	if home.has("gold") and home.has("metal"):
		_wallet(str(home.gold), str(home.metal))
		if _rows.has(_selected) and not _prices.is_empty():
			if _layout.compact:
				var scroll := _details.get_v_scroll_bar().value
				_inspect(_selected)
				_details.get_v_scroll_bar().value = scroll
			else:
				_show_estimate(_rows[_selected])
				_layout.card()
	if _list_source.is_empty() or _source < 0 or _pending or not _offer.is_empty() or _picking:
		return
	var current := Series.current_report(_list_source, home)
	if current.is_empty():
		_latest = []
	elif current.ids == _list_source.ids:
		return
	else:
		_latest = [{"assignment_id":current.assignment_id, "ids":current.ids}]
	_build_sources()
	_fresh.tooltip_text = _update_source.get("text", "")
	if not _fresh.tooltip_text.is_empty():
		_message.text = _fresh.tooltip_text + " · прежний выбор сохранён."


func check_list_source(view: Dictionary, home: Dictionary) -> void:
	if _list_source.is_empty() or _source < 0:
		return
	var current := Series.resolve(_list_source, home, view.get("groups", []))
	if current.is_empty():
		view.groups = []
		view.message = "Источник изменился. Вернитесь к итогам."
	elif _refresh_find and view.get("code") != "changed":
		_list_source = current
		_sources = [{"assignment_id":current.assignment_id, "ids":current.ids.duplicate(),
			"caption":"%s №%s · последние %d из %s" % [current.title, current.assignment_id, current.ids.size(), current.total]}]
		_source = 0
		for id in _chosen.keys():
			if id not in current.ids:
				_chosen.erase(id)
		if not _only_receipt.is_empty():
			_search.clear()
			_only_receipt = ""
	_refresh_find = false


func open_recent(ids: Array) -> void:
	begin(false, false)
	_recent = ids.duplicate()
	_fresh.add_item("Из похода")
	_fresh.select(3)
	_base_filter = 3


func begin(new_only: bool, picking: bool) -> void:
	_expanded = false
	_live = {}
	_scope_stale = false
	_resume_filter = {}
	_goal = {}
	_account = {}
	_stale_goal = false
	_list_source = {}
	_refresh_find = false
	_only_receipt = ""
	_reference.reset()
	_pin_id = ""
	_excluded.clear()
	_scope_key = ""
	_manual.clear()
	_recent = []
	_source = -1
	_sources = []
	_latest = []
	_update_source = {}
	_ordinary = {}
	_base_filter = 1 if new_only else 0
	while _fresh.item_count > 3:
		_fresh.remove_item(3)
	_report = false
	_return_id = ""
	_keep_quality = ""
	_automatic.hide()
	_stage.show()
	_picker_context = {}
	_search.clear()
	_slot.select(0)
	_quality.select(0)
	_fresh.select(1 if new_only else 0)
	_sort.select(0)
	_chosen.clear()
	_offer = {}
	_selected = ""
	_batch = false
	_picking = picking
	_page = 0
	_position = 0
	_previous_id = ""
	_scroll_y = 0


func pick_for_forge(previous_id := "") -> void:
	_expanded = false
	_picking = true
	if not previous_id.is_empty():
		_selected = previous_id
	_picker_context = {"id":_selected, "search":_search.text, "slot":_slot.selected,
		"quality":_quality.selected, "fresh":_fresh.selected, "sort":_sort.selected,
		"position":_position, "scroll":_scroll_y}


func picking_for_forge() -> bool:
	return _picking


func _change_hero(request: Dictionary) -> void:
	_remember()
	_send(request)


func _cancel_picker() -> void:
	var saved := _picker_context
	if saved.is_empty() or not _rows.has(saved.id):
		_picking = false
		_refresh()
		_message.text = "Прежняя вещь недоступна. Выберите другую."
		return
	_search.text = saved.search
	_slot.select(saved.slot)
	_quality.select(saved.quality)
	_fresh.select(saved.fresh)
	_sort.select(saved.sort)
	_selected = saved.id
	_previous_id = saved.id
	_position = saved.position
	_scroll_y = saved.scroll
	_send(_forge_request(_rows[_selected]))


func return_from_forge() -> void:
	_picking = false


func present(view: Dictionary, home: Dictionary = {}) -> void:
	_reduced_motion = home.get("reduced_motion",view.get("reduced_motion",false)) == true
	BagMenu.set_reduced_motion(self, _reduced_motion)
	var saved_filter: Dictionary = _resume_filter
	_resume_filter = {}
	_prices = view.get("sharpen_prices", {})
	_held = view.get("storage_hold", false)
	if _held:
		_picking = false
		_report = false
		_automatic.hide()
		_reference.reset()
		_stage.show()
	_hero_id = view.get("hero_id", "")
	_hero_names.clear()
	for hero: Dictionary in home.get("heroes", []):
		_hero_names[hero.id] = HeroPicker.Portrait.display_name(hero, home.heroes)
	process_mode = PROCESS_MODE_INHERIT
	_pending = false
	_sorting = {}
	if not _held and view.get("rules") is Dictionary and view.get("history") is Array:
		_sorting = {"rules":view.rules, "history":view.history, "metal":view.metal, "message":""}
		_rules_button.text = "Авторазбор · вкл." if view.rules.automatic else "Авторазбор · выкл."
	if not _picking:
		_latest = Series.sources(view.get("groups", []), _source >= 0)
		if _source < 0:
			_sources = _latest.duplicate()
		_build_sources()
	_scope_key = view.get("scope_key", "")
	scope_max_bytes = int(view.get("scope_max_bytes", 16384))
	_excluded.clear()
	_pin_enabled = not _held and view.get("pin_enabled", false)
	var pin_id := _pin_id
	_pin_id = ""
	var marked: bool = _chosen.has(pin_id) or (not _ordinary.is_empty() and _ordinary.chosen.has(pin_id))
	_surplus_enabled = view.get("surplus_enabled", false)
	var reviewing := not _offer.is_empty()
	_rows.clear()
	for row: Dictionary in view.rows:
		_rows[row.id] = CardData.display(row)
	_hold_notice = ""
	_available = int(view.salvage_count) if view.has("salvage_count") else view.rows.filter(func(row): return row.can_salvage).size()
	_release_only = view.get("storage_hold", false) and view.get("salvage_count") == 0
	if _held and _available == 0:
		_hold_notice = "Сумка пуста." if view.rows.is_empty() else "Все вещи в сумке защищены или заняты."
		if _release_only and view.rows.any(func(row): return _can_release(row)):
			_hold_notice += " Открепите вещь вручную, затем проверьте разбор."
		else:
			_hold_notice += " Разбор недоступен. Можно выйти, сохранённый шаг останется."
	_prune(_chosen)
	if not _ordinary.is_empty():
		_prune(_ordinary.chosen)
	var old_key: String = _offer.get("key", "")
	_offer = view.offer if view.get("offer") is Dictionary else {}
	var refused := false
	if not _manual.is_empty() and not _offer.is_empty():
		if view.code != "preview" or _offer.get("key", "").is_empty() or _offer.key == old_key or not _same_batch(_offer):
			refused = true
			_offer = {}
	if _offer.is_empty():
		if view.code == "applied" and not _manual.is_empty():
			_chosen.clear()
		_manual.clear()
	_hidden.visible = not _manual.is_empty()
	_wallet(str(home.get("gold", "")), str(view.metal))
	_account = {}
	if (view.get("revision") is String and not view.revision.is_empty()
			and not _hero_id.is_empty() and home.get("revision") == view.revision
			and home.get("hero_id") == _hero_id and home.get("metal") == _metal
			and home.get("gold") is String):
		_account = home
		_scope_stale = false
	var to_forge := false
	if not _goal.is_empty():
		if not _offer.is_empty():
			if _stale_goal or view.code != "preview" or _offer.get("key", "") == old_key or not _match_goal():
				_offer = {}
				refused = true
		elif view.code == "applied" and _goal.get("confirm", false) and _rows.has(_previous_id):
			to_forge = _same_target(_rows[_previous_id]) and _metal == str(_goal.cost) and _gold == _goal.gold
	if _offer.is_empty():
		_goal = {}
		_stale_goal = false
	_changed = view.code == "changed"
	_message.text = "Партия изменилась. Проверьте отметки заново." if refused else view.message
	if not pin_id.is_empty() and _rows.has(pin_id) and _rows[pin_id].pinned and marked:
		_chosen.erase(pin_id)
		_message.text = "Вещь №%s закреплена. Отметка разбора снята, остальные сохранены." % pin_id
	if not _offer.is_empty():
		_page = 0
		_selected = _offer.ids[0]
		_message.text = view.message if not view.message.is_empty() else "Проверьте все вещи. После подтверждения они исчезнут из сумки."
	elif reviewing or not _rows.has(_selected):
		_selected = _previous_id
		_page = floori(float(_position) / PAGE)
	var reference_id: String = view.get("reference_id", "")
	if not reference_id.is_empty() and _rows.has(reference_id) and _matches(_rows[reference_id]):
		_selected = reference_id
	var focus_id: String = view.get("focus_id", "") if saved_filter.is_empty() else ""
	var restored := _automatic.visible and _automatic._record == focus_id and not focus_id.is_empty()
	if restored:
		if _rows.has(focus_id) and _matches(_rows[focus_id]):
			_selected = focus_id
	elif not focus_id.is_empty() and _rows.has(focus_id) and _offer.is_empty():
		if not _matches(_rows[focus_id]):
			_search.clear()
			_slot.select(0)
			_quality.select(0)
			if _source < 0:
				_fresh.select(0)
				_base_filter = 0
		_selected = focus_id
		if pin_id != focus_id:
			_scroll_y = 0
		_automatic.hide()
		_stage.show()
	_refresh()
	if not saved_filter.is_empty() and not _held and _offer.is_empty():
		if (view.code == "ready" and not _scope_stale and _filtered_surplus.is_visible_in_tree()
				and not _scope_key.is_empty() and saved_filter == _filter_snapshot()):
			_preview_filtered()
			return
		_message.text = "Сумка изменилась. Проверьте выбранную вещь и фильтр заново."
	if not _held and not _recent_ids().is_empty() and _filtered.is_empty() and _message.text.is_empty():
		_message.text = "Среди последних находок нет подходящих вещей. Проверьте фильтры и отчёт авторазбора."
	if _report:
		_report = false
		_show_rules()
		if _automatic.visible and not _return_id.is_empty():
			if _keep_quality.is_empty():
				_automatic.preview_return(_return_id)
			else:
				_automatic.preview_keep(_return_id, _keep_quality)
		_return_id = ""
		_keep_quality = ""
		return
	if _automatic.visible:
		_automatic.present(view)
		return
	if not _offer.is_empty():
		_back.grab_focus()
	else:
		for line in _list.get_children():
			var inspect: Button = line.get_node("Inspect")
			if inspect.get_meta("item") == _selected:
				inspect.grab_focus()
				if not focus_id.is_empty():
					_reveal_row.call_deferred(inspect)
		if _selected.is_empty():
			_search.grab_focus()
		if not pin_id.is_empty() and pin_id == _selected and _pin.visible and not _pin.disabled:
			_pin.grab_focus()
		if to_forge and _selected == _previous_id and _forge.visible and not _forge.disabled:
			_forge.grab_focus()
		if focus_id.is_empty() or pin_id == focus_id:
			_scroll.set_deferred("scroll_vertical", _scroll_y)


func _reveal_row(row: Button) -> void:
	if is_instance_valid(row) and _scroll.is_ancestor_of(row) and row.has_focus():
		_scroll.ensure_control_visible(row)


func reject_oversize() -> void:
	_pending = false
	process_mode = PROCESS_MODE_INHERIT
	if _offer.is_empty():
		_message.text = "Слишком много вещей. Сузьте фильтр. Выбор сохранён, ничего не отправлено."
		_filtered_surplus.grab_focus()
	else:
		_message.text = "Список слишком велик. Исключите ещё вещи. Ничего не отправлено."
		_review.grab_focus()


func show_error(message: String) -> void:
	_live = {}
	_resume_filter = {}
	_goal = {}
	_stale_goal = false
	_refresh_find = false
	_pin_id = ""
	process_mode = PROCESS_MODE_INHERIT
	if _automatic.visible:
		_pending = false
		_automatic.show_error(message)
		return
	_selected = _previous_id
	_pending = false
	_manual.clear()
	_hidden.hide()
	_offer = {}
	_page = floori(float(_position) / PAGE)
	_refresh()
	_message.text = message
	_scroll.set_deferred("scroll_vertical", _scroll_y)


func _prune(chosen: Dictionary) -> void:
	for id in chosen.keys():
		if not _rows.has(id) or not _rows[id].can_salvage:
			chosen.erase(id)


func _build_sources() -> void:
	var start := 3 if _recent.is_empty() else 4
	while _fresh.item_count > start:
		_fresh.remove_item(start)
	for entry in _sources:
		_fresh.add_item(entry.caption)
		_fresh.get_popup().set_item_tooltip(_fresh.item_count - 1, entry.caption)
	_update_source = {}
	if _source >= 0:
		_update_source = Series.update_for(_sources[_source], _latest)
		_fresh.select(start + _source)
		if not _update_source.is_empty():
			_fresh.set_item_text(start + _source, _update_source.text + " · " + _sources[_source].caption)
		if _update_source.has("entry"):
			_fresh.add_item("Обновить · " + _update_source.text)
			_fresh.get_popup().set_item_tooltip(_fresh.item_count - 1, _update_source.text)


func _recent_ids() -> Array:
	if _source >= 0:
		return _sources[_source].ids
	return _recent if _fresh.selected == 3 else []


func _change_source(index: int) -> void:
	if _pending or not _offer.is_empty():
		return
	var start := 3 if _recent.is_empty() else 4
	if index < start:
		if _source >= 0:
			_restore_ordinary(index)
			return
		_base_filter = index
		_filter(index)
		return
	if index == start + _sources.size() and _source >= 0 and _update_source.has("entry"):
		if not _list_source.is_empty():
			_refresh_find = true
			_fresh.select(start + _source)
			_send({"op":"bag"})
			return
		if not _only_receipt.is_empty():
			_search.clear()
			_only_receipt = ""
		_sources[_source] = _update_source.entry
		for id in _chosen.keys():
			if id not in _recent_ids():
				_chosen.erase(id)
		_build_sources()
		_refresh()
		_fresh.grab_focus()
		return
	if index >= start + _sources.size() or _source == index - start:
		return
	if _source < 0:
		_remember()
		_ordinary = forge_context()
		_ordinary.fresh = _base_filter
	_source = index - start
	_expanded = false
	_build_sources()
	_chosen.clear()
	_search.clear()
	_slot.select(0)
	_quality.select(0)
	_batch = false
	_filter(index)
	_fresh.grab_focus()


func _restore_ordinary(index := -1) -> void:
	var saved := _ordinary
	var sources := _latest if _latest.size() >= 3 else []
	# Возвращаем фильтры без смены показа. Ключ берём у актуальных строк.
	var current_scope := _scope_key
	restore_context(saved)
	_scope_key = current_scope
	_latest = sources
	_sources = sources.duplicate()
	_build_sources()
	if index >= 0 and index != _base_filter:
		_base_filter = index
		_fresh.select(index)
		_filter(index)
	else:
		_refresh()
		_scroll.set_deferred("scroll_vertical", _scroll_y)
	_fresh.grab_focus()


func _filter(_value: Variant) -> void:
	_page = 0
	_scroll_y = 0
	_selected = ""
	_message.text = ""
	_position = 0
	_refresh()


func _resort(_index: int) -> void:
	_refresh()
	_remember()


func _rarity(row: Dictionary) -> int:
	return CardData.tier(row)


static func search_matches(row: Dictionary, query: String) -> bool:
	var term := query.strip_edges().to_lower()
	if term.is_empty():
		return true
	if term.begins_with("№") or term.begins_with("#") or term.is_valid_int():
		return row.id == term.trim_prefix("№").trim_prefix("#").strip_edges()
	var traits := {"group":"группа по группе group", "shield":"щит по щиту shield"}
	var effect: String = traits.get(row.get("effective_trait", ""), "")
	return row.name.to_lower().contains(term) or effect.contains(term) or str(row.get("effect", "")).to_lower().contains(term)


func _matches(row: Dictionary) -> bool:
	if not CardData.valid_slot(row.get("slot")): return false
	if _fresh.selected >= 3 and row.id not in _recent_ids():
		return false
	var ring: bool = _slot.selected in [13,14] and CardData.is_ring(row.slot) and row.get("owner_id","") == ""
	return (_slot.selected == 0 or ring or int(row.slot) == _slot.selected - 1) \
		and (_quality.selected == 0 or _quality.selected == _rarity(row)) \
		and (_fresh.selected == 0 or _fresh.selected >= 3 or bool(row["new"]) == (_fresh.selected == 1)) \
		and search_matches(row, _search.text)


func _before(a: Dictionary, b: Dictionary) -> bool:
	match _sort.selected:
		0:
			if _fresh.selected == 3 and _source < 0:
				return _recent.find(a.id) > _recent.find(b.id)
			if a["new"] != b["new"]:
				return a["new"]
		1:
			if a.name != b.name:
				return a.name.naturalnocasecmp_to(b.name) < 0
		2:
			if _rarity(a) != _rarity(b):
				return _rarity(a) > _rarity(b)
		3:
			if a.rank != b.rank:
				return a.rank.naturalnocasecmp_to(b.rank) > 0
		4:
			if a.metal != b.metal:
				return a.metal > b.metal
	return a.id.naturalnocasecmp_to(b.id) > 0


func _refresh() -> void:
	_filtered.clear()
	if _offer.is_empty():
		for row: Dictionary in _rows.values():
			if _matches(row):
				_filtered.append(row)
		_filtered.sort_custom(_before)
		# Заточка в кузнице может перенести выбранную вещь на другую страницу.
		for i in _filtered.size():
			if _filtered[i].id == _selected:
				_page = floori(float(i) / PAGE)
				break
	else:
		for id in _offer.ids:
			_filtered.append(_rows[id])
	_draw_page()


func _turn(step: int) -> void:
	_page += step
	if _offer.is_empty():
		_position = _page * PAGE
	_selected = ""
	_draw_page()
	if _list.get_child_count() > 0:
		_list.get_child(0).get_node("Inspect").grab_focus()


func _tiles() -> bool:
	return not _batch and not _held and not _picking and _offer.is_empty()


func _draw_page() -> void:
	_layout.clear_scroll()
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	Grid.prepare(self,int(_scroll.size.x),int(_scroll.size.y))
	var count := _filtered.size()
	var pages := maxi(1, ceili(float(count) / PAGE))
	_page = clampi(_page, 0, pages - 1)
	_prev.disabled = _page == 0
	_next.disabled = _page == pages - 1
	_prev.visible = pages > 1
	_next.visible = pages > 1
	_page_label.text = "%d / %d    ·    Всего %d" % [_page + 1, pages, count] if pages > 1 else "Всего %d" % count
	_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if pages > 1 else HORIZONTAL_ALIGNMENT_LEFT
	var start := _page * PAGE
	var end := mini(start + PAGE, count)
	var visible_ids := {}
	for i in range(start, end):
		var row: Dictionary = _filtered[i]
		visible_ids[row.id] = true
		_add_row(row)
	if not visible_ids.has(_selected):
		var fallback := _position if _offer.is_empty() else start
		_selected = _filtered[clampi(fallback, start, end - 1)].id if count > 0 else ""
	_scroll.scroll_vertical = 0
	_inspect(_selected)
	_summary()


func _add_row(row: Dictionary) -> void:
	var line := Panel.new()
	_list.add_child(line)
	var inspect := _button(line, Rect2(), "", _inspect.bind(row.id))
	inspect.name = "Inspect"
	for state in UI.STATES:
		inspect.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	inspect.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	line.resized.connect(_layout.targets.bind(line))
	inspect.focus_exited.connect(_layout.hover.bind(line, false))
	inspect.mouse_entered.connect(_layout.hover.bind(line, true))
	inspect.mouse_exited.connect(_layout.hover.bind(line, false))
	inspect.focus_entered.connect(_inspect.bind(row.id))
	var worn_ring: bool = CardData.is_ring(row.slot) and not row.owner.is_empty()
	var title_name: String = row.name
	if worn_ring:
		var place: String = SLOTS[int(row.slot)]
		title_name = place if row.name == "Кольцо" else row.name + " · " + place
	var tag := Collection.tag(row)
	if not tag.is_empty(): title_name += " · " + tag
	inspect.accessibility_name = "%s %s · %s · №%s · %s" % [title_name, row.rank, row.quality, row.id, row.stat]
	if not row.effect.is_empty():
		inspect.accessibility_name += " · %s · %s" % [row.effect, row.condition]
	var protection := Art.set_protection(row)
	var reason: String = protection if not protection.is_empty() else row.reason
	var owner: String = _hero_names.get(row.get("owner_id"), row.owner) if not row.owner.is_empty() else "На складе"
	inspect.accessibility_name += " · " + owner
	if row["new"]:
		inspect.accessibility_name += " · Новая"
	if row.can_salvage:
		inspect.accessibility_name += " · Металл +%d" % int(row.metal)
	elif not reason.is_empty():
		inspect.accessibility_name += " · " + reason
	inspect.tooltip_text = inspect.accessibility_name
	inspect.set_meta("item", row.id)
	inspect.set_meta("row", row)
	inspect.draw.connect(_icon.bind(inspect, row))
	var color := Color.from_string(row.color, LIGHT)
	var title := _label(inspect, Rect2(), 17, color)
	var power := _label(inspect, Rect2(), 16, LIGHT)
	title.name = "Title"
	title.add_theme_font_override("font", UI.face("item"))
	power.add_theme_font_override("font", UI.face("control"))
	power.name = "Stat"
	power.text = row.stat
	var trait_label: String = {"group":"по группе", "shield":"по щиту"}.get(row.get("effective_trait", ""), "")
	title.text = "%s  %s" % [title_name, row.rank]
	if not trait_label.is_empty():
		power.text += "   ·   " + trait_label
	if row["new"]:
		power.text += "   ·   Новая"
	var caption := _label(inspect, Rect2(), 16, SOFT)
	caption.name = "Caption"
	var status: String = reason if not row.can_salvage else "Металл +%d" % int(row.metal)
	if not protection.is_empty():
		status = Art.set_protection(row, true)
	# Полная причина доступна в подсказке и в карточке. Общее условие
	# кузницы не должно повторяться у каждого свободного экземпляра.
	caption.text = "%s   ·   %s   №%s" % [owner, row.quality, row.id]
	if not status.is_empty() and status not in [LOCKED, "Надето"]:
		caption.text += "   ·   " + status
	if _can_narrow():
		var skip := CheckBox.new()
		skip.text = "Исключить"
		skip.accessibility_name = "Исключить №" + row.id
		skip.tooltip_text = "Оставить №%s в сумке. Металл за разбор +%d." % [row.id, int(row.metal)]
		skip.set_pressed_no_signal(_excluded.has(row.id))
		line.add_child(skip)
		skip.toggled.connect(_exclude.bind(row.id))
		caption.text = "№%s · металл +%d" % [row.id, int(row.metal)]
	elif not _offer.is_empty():
		caption.text = "№%s · металл +%d" % [row.id, int(row.metal)]
	elif _batch and not _picking:
		var mark := CheckBox.new()
		mark.text = "Отмечено" if _chosen.has(row.id) else "Отметить"
		mark.accessibility_name = "Отметка №" + row.id
		mark.disabled = not row.can_salvage
		mark.tooltip_text = reason
		mark.set_pressed_no_signal(_chosen.has(row.id))
		line.add_child(mark)
		mark.toggled.connect(_mark.bind(row.id, mark))
	elif _picking:
		var choose := _button(line, Rect2(), "В кузницу", _pick.bind(row.id))
		choose.disabled = not row.can_forge
		choose.tooltip_text = row.get("busy_reason", "") if choose.disabled else "В кузницу · №" + row.id
		choose.accessibility_name = choose.tooltip_text
	else:
		var quick := _button(line, Rect2(), "", _quick.bind(row.id), "plain")
		quick.icon = Art.material("salvage")
		quick.expand_icon = true
		quick.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		quick.add_theme_constant_override("icon_max_width", 30)
		quick.disabled = not row.can_salvage
		quick.tooltip_text = reason if quick.disabled else "Разобрать №%s · металл +%d. Сначала проверить." % [row.id, int(row.metal)]
		quick.accessibility_name = quick.tooltip_text
	if line.get_child_count() > 1:
		var action := line.get_child(1) as BaseButton
		action.name = "Action"
		action.focus_entered.connect(_inspect.bind(row.id))
	_layout.row(line)


func _icon(button: Button, row: Dictionary) -> void:
	if _tiles():
		Grid.icon(self,button,row)
		return
	var art := Art.new(button)
	var radius := 28.0 if _layout.compact else 36.0
	var center := Vector2(radius + 12, floorf(button.size.y * 0.5))
	var frame := _box(UI.FIELD, art.tint(row))
	button.draw_style_box(frame, Rect2(center - Vector2.ONE * radius, Vector2.ONE * radius * 2))
	art.tile(center, int(row.slot), row, radius - 2)


func _can_release(row: Dictionary) -> bool:
	return _release_only and row.pinned and not row.get("release_key", "").is_empty() and row.get("busy_reason", "").is_empty() and row.get("protected_by", []).is_empty()


func _wallet(gold: String, metal: String) -> void:
	_gold = gold
	_metal = metal
	_balance.text = ("Золото  %s     ·     " % gold if not gold.is_empty() else "") + "Металл  " + metal
	_balance.tooltip_text = _balance.text
	_layout.balance()


func _restrictions(row: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	var protection := Art.set_protection(row)
	if not protection.is_empty():
		lines.append(protection)
	elif not row.can_salvage and not (row.reason == "Надето" and not row.owner.is_empty()) and not row.reason.is_empty():
		lines.append(row.reason)
	var busy := str(row.get("busy_reason", ""))
	if not busy.is_empty() and not busy in lines: lines.append(busy)
	return lines


func _prepare_links(row: Dictionary) -> void:
	if _held or not _offer.is_empty() or _picking or _hero_id.is_empty() or Art.set_protection(row).is_empty():
		return
	if row.get("protected_links", []).size() != row.protected_by.size(): return
	var menu := _links.get_popup()
	menu.clear()
	for i in row.protected_links.size():
		var link: Dictionary = row.protected_links[i]
		if link.item_id == row.id and link.preset in ["first", "second"]:
			menu.add_item(row.protected_by[i], i)
	if menu.item_count > 0:
		_links.text = "Проверить набор · " + str(menu.item_count)
		_links.show()


func _show_estimate(row: Dictionary) -> void:
	_estimate.hide()
	if _held or not _offer.is_empty() or _prices.is_empty():
		return
	var reason := str(row.get("sharpen_blocked", ""))
	if not str(row.get("busy_reason", "")).is_empty() and row.get("can_forge_from_stock",false) != true:
		reason = row.busy_reason
	elif row.rank == _prices.get("limit"):
		reason = "Заточка %s · достигнут предел" % row.rank
	elif not row.can_forge:
		reason = LOCKED
	var step: Dictionary = _prices.get("by_rank", {}).get(row.rank, {})
	if not reason.is_empty():
		if reason in _restrictions(row): return
		_estimate.text = reason
	elif step.is_empty() or _gold.is_empty() or _metal.is_empty():
		return
	else:
		var stat: String = row.stat.get_slice(" +", 0)
		var gold := int(step.gold)
		var metal := int(step.metal)
		# Остатки приходят как u64. Для небольшой цены достаточно первых девяти цифр.
		var lack_gold := maxi(0, gold - int(_gold.left(9)))
		var lack_metal := maxi(0, metal - int(_metal.left(9)))
		var missing := PackedStringArray()
		if lack_gold > 0:
			missing.append("золото %d" % lack_gold)
		if lack_metal > 0:
			missing.append("металл %d" % lack_metal)
		var status := "Хватает · оплата в кузнице" if missing.is_empty() else "Не хватает · " + ", ".join(missing)
		_estimate.text = "Заточка %s → %s   ·   %s +1\nЦена · золото %d, металл %d\n%s" % [row.rank, step.next, stat, gold, metal, status]
	_estimate.tooltip_text = _estimate.text
	_estimate.show()


# Берём надетое из полного снимка. Предмет не исчезает из сравнения при отборе сумки.
func _preview(row: Dictionary) -> void:
	var hero: String = _hero_names.get(_hero_id,heroes.current.get("name",""))
	var worn := {}
	if not _hero_id.is_empty() and row.owner.is_empty():
		for candidate: Dictionary in _rows.values():
			if candidate.get("owner_id","") == _hero_id and candidate.slot == row.slot:
				worn = candidate
				break
	var shown := row.duplicate()
	shown.owner = _hero_names.get(row.get("owner_id"),row.owner) if not row.owner.is_empty() else ""
	_pair.present(worn,shown,hero,_reduced_motion)
	if not hero.is_empty() and row.owner.is_empty(): _score.present(row)


func _inspect(id: String) -> void:
	_selected = id
	for line in _list.get_children():
		var inspect: Button = line.get_node("Inspect")
		var active: bool = inspect.get_meta("item") == id
		_layout.highlight(line, active)
	_pin.disabled = id.is_empty() or not _rows[id].get("can_pin", false) or not str(_rows[id].get("busy_reason", "")).is_empty()
	if _release_only:
		_pin.disabled = id.is_empty() or not _can_release(_rows[id])
		_pin.visible = not _pin.disabled and _offer.is_empty() and not _picking
	_pin.text = "Открепить" if not id.is_empty() and _rows[id].pinned else "Закрепить"
	_pin.tooltip_text = "" if id.is_empty() else _rows[id].get("busy_reason", "")
	_forge.disabled = id.is_empty() or not _rows[id].can_forge
	_forge.tooltip_text = ""
	if not id.is_empty() and _forge.disabled:
		_forge.tooltip_text = _rows[id].get("busy_reason", "")
		if _forge.tooltip_text.is_empty():
			_forge.tooltip_text = "Кузница пока недоступна для этой вещи"
	_links.hide()
	_estimate.hide()
	_details.clear()
	_pair.clear()
	_score.present({})
	_gear_actions()
	if id.is_empty():
		_details.accessibility_name = "Результат поиска"
		_layout.card()
		_details.add_text("Нет вещей по этому фильтру. Измените поиск или выберите «Все вещи».")
		return
	var row: Dictionary = _rows[id]
	if _tiles(): _preview(row)
	# Ссылки и смета занимают место ещё до выбора между подписью на карточке
	# и текстом под ней. Учитываем их и при первом открытии.
	_prepare_links(row)
	_show_estimate(row)
	_details.accessibility_name = "Свойства · %s · №%s" % [row.name, id]
	_details.scroll_to_line(0)
	var place: String = SLOTS[int(row.slot)]
	if CardData.is_ring(row.slot) and row.owner.is_empty(): place = "Кольцо"
	_layout.card()
	var paired := _pair.shows_stat()
	if paired:
		_details.push_color(SOFT)
		_details.add_text("%s   ·   №%s" % [place,id])
		if row.has("source") and not row.has("part") and not row.source.is_empty():
			_details.add_text("   ·   " + row.source)
		_details.add_text("\n")
		_details.pop()
	else:
		var short_panel := _pair.visible and _pair.size.y <= 0
		_heading("%s · %s" % [row.name if short_panel else place, row.stat], Color.from_string(row.color, LIGHT))
		_details.push_color(SOFT)
		if short_panel: _details.add_text(place + " · ")
		_details.add_text("№%s" % id)
		if not _pair.visible or short_panel: _details.add_text("   %s   ·   %s" % [row.rank,row.quality])
		if row.owner.is_empty():
			_details.add_text("   ·   На складе\n")
		else:
			_details.add_text("   ·   Владелец · " + _hero_names.get(row.get("owner_id"),row.owner) + "\n")
		_details.pop()
	if not row.effect.is_empty():
		_details.add_text("%s · %s\n" % [row.effect, row.condition])
	var compare: bool = row.owner.is_empty() and not _held and _offer.is_empty()
	var hands: Array = row.get("ring_comparisons",[])
	# Верхняя строка кольца относится к первому месту. У каждого места
	# своё сравнение, в том числе если только второе снимает бонус.
	var change := Collection.describe_change(row,true) if compare and hands.is_empty() else ""
	if row.has("part"):
		_details.push_color(GOLD)
		_details.add_text(Collection.source(row) + "\n")
		_details.pop()
		if change.is_empty() and hands.is_empty(): _details.add_text(Collection.condition(row) + "\n")
	elif not paired and not row.get("source","").is_empty():
		_details.add_text(row.source + "\n")
	if not change.is_empty():
		_heading("\nЕсли надеть", GOLD)
		_details.add_text(change + "\n" + Collection.totals(row) + "\n")
	if row.pinned and row.reason != "Закреплено":
		_details.add_text("Закреплено\n")
	for line in _restrictions(row):
		_details.add_text(line + "\n")
	if compare and change.is_empty():
		if not paired:
			_heading("\nСравнение с надетым  ·  %s" % _hero_names.get(_hero_id, heroes.current.get("name","Герой")),GOLD)
		for part in (hands if not hands.is_empty() else [row]):
			if not hands.is_empty():
				_details.add_text(SLOTS[int(part.slot)] + " · " + ("Свободно" if part.worn_id.is_empty() else "№"+part.worn_id) + "\n")
				if part.has("collection_change"):
					var choice: Dictionary = part.duplicate()
					for field in ["part","pair_bonus","thresholds"]:
						if row.has(field): choice[field] = row[field]
					var result := Collection.describe_change(choice,true)
					if not result.is_empty():
						_details.add_text(result + "\n" + Collection.totals(choice) + "\n")
						continue
			if part.comparison.is_empty():
				_details.add_text(part.note+"\n")
			var metric: String = part.get("metric","")
			var single := not metric.is_empty() and Comparison.same_result(part.comparison)
			var values: Array = part.comparison.slice(0,1) if single else part.comparison
			for stat in values:
				var caption: String = metric if single else stat.label
				if single:
					var conditions := PackedStringArray()
					for line: Dictionary in part.comparison: conditions.append(line.label)
					_details.push_hint("\n".join(conditions))
				_details.push_color(SOFT)
				_details.add_text(caption + ("\n" if _layout.compact and caption.length()>20 else "   "))
				_details.pop()
				_details.push_font(UI.face("control"))
				_details.add_text("%s → %s  " % [stat.before, stat.after])
				var delta := str(stat.delta)
				_details.push_color(Finish.MINT if delta.begins_with("+") else Finish.CORAL if delta.begins_with("-") or delta.begins_with("−") else LIGHT)
				_details.add_text("(%s)\n" % delta)
				_details.pop()
				_details.pop()
				if single: _details.pop()
	if _layout.compact and _estimate.visible:
		_estimate.hide()
		_details.push_color(GOLD)
		_details.add_text("\n" + _estimate.text)
		_details.pop()
	_navigation()


func _heading(value: String, tone: Color) -> void:
	_details.push_font(UI.face("item"), 20 if _layout.compact else 24)
	_details.push_color(tone)
	_details.add_text(value + "\n")
	_details.pop()
	_details.pop()


func _hidden_selection() -> void:
	if _hidden.visible:
		var hidden := PackedStringArray()
		for id in _offer.ids:
			if not _excluded.has(id) and not _matches(_rows[id]):
				hidden.append("№" + id)
		_hidden.text = "Скрыто фильтром · %d   %s" % [hidden.size(), ", ".join(hidden)]
		_hidden.scroll_to_line(0)


func _navigation() -> void:
	var rows := [[_back, heroes, _rules_button], [_search, _slot, _quality, _fresh, _sort]]
	if not _offer.is_empty():
		rows.append([_hidden, _narrow, _review])
	var cols := _list.columns
	var nodes := _list.get_children()
	for first in range(0,nodes.size(),cols):
		var band := []
		for line in nodes.slice(first,first+cols):
			band.append_array(line.get_children())
		rows.append(band)
	rows.append([_details])
	rows.append([_links])
	rows.append([_gear,_forge, _pin])
	rows.append([_prev, _next])
	if _offer.is_empty():
		rows.append([_mode, _extras, _reserve, _surplus, _filtered_surplus, _all, _clear, _review])
	Nav.link(rows)
	# На правом краю ряда открываем свойства. По вертикали сохраняем столбец.
	for i in nodes.size():
		var line: Panel = nodes[i]
		var inspect: Button = line.get_node("Inspect")
		var action := line.get_node_or_null("Action") as BaseButton
		var last: BaseButton = action if action != null and action.visible and not action.disabled else inspect
		if cols > 1:
			var end := (i+1)%cols==0 or i==nodes.size()-1
			var to: Control = _details if end else nodes[i+1].get_node("Inspect")
			inspect.focus_neighbor_right = inspect.get_path_to(to)
			if i%cols>0: inspect.focus_neighbor_left = inspect.get_path_to(nodes[i-1].get_node("Inspect"))
			last.focus_neighbor_right = last.get_path_to(to)
		else:
			last.focus_neighbor_right = last.get_path_to(_details)
		for button: Control in line.get_children():
			if i>=cols:
				button.focus_neighbor_top = button.get_path_to(nodes[i-cols].get_node("Inspect"))
			if (i/cols+1)*cols<nodes.size():
				button.focus_neighbor_bottom = button.get_path_to(nodes[mini(i+cols,nodes.size()-1)].get_node("Inspect"))
		if inspect.get_meta("item") == _selected:
			_details.focus_neighbor_left = _details.get_path_to(inspect)


func _summary() -> void:
	_navigation.call_deferred()
	if not _hold_notice.is_empty():
		_message.text = _hold_notice
	_hidden_selection()
	var reviewing := not _offer.is_empty()
	heroes.visible = not _held and not heroes.current.is_empty() and not reviewing and not _picking
	_rules_button.visible = not reviewing and not _picking and not _sorting.is_empty()
	_filters.visible = not reviewing
	_fresh.disabled = _picking and not _sources.is_empty()
	_fresh.tooltip_text = _sources[_source].caption if _source >= 0 else "Источник находок"
	if _source >= 0:
		_rules_button.text = "Квитанции авторазбора"
		if not _update_source.is_empty():
			_fresh.tooltip_text += "\n" + _update_source.text
	elif not _sorting.is_empty():
		_rules_button.text = "Авторазбор · вкл." if _sorting.rules.automatic else "Авторазбор · выкл."
	_stage.queue_redraw()
	_title.text = "Проверка разбора" if reviewing else ("Кузница · Выбор вещи" if _picking else "Сумка")
	var back_caption := "Отмена   Esc" if reviewing else "Назад   Esc"
	if _source >= 0 and not reviewing and not _picking:
		back_caption = "К сумке   Esc"
	if not _list_source.is_empty() and not reviewing and not _picking:
		back_caption = "К итогам   Esc"
	if _expanded and not reviewing:
		back_caption = "Скрыть проверку излишков   Esc"
	_back.tooltip_text = back_caption
	_back.accessibility_name = back_caption
	_forge.visible = not reviewing and not _held and not _selected.is_empty()
	_pin.visible = _rows.has(_selected) and (_pin_enabled or _can_release(_rows[_selected])) and not reviewing and not _picking
	_gear_actions()
	_extras.visible = _surplus_enabled and not reviewing and not _picking and not _batch and (_source < 0 or not _scope_key.is_empty())
	_extras.text = "Скрыть" if _expanded else "Излишки"
	_extras.tooltip_text = "Скрыть проверку излишков   Esc" if _expanded else "Выбрать запас одинаковых вещей и проверить излишки"
	_extras.accessibility_name = "Скрыть проверку излишков" if _expanded else "Проверить излишки"
	var tools := _extras.visible and _expanded
	_filtered_surplus.visible = tools and not _scope_key.is_empty()
	_filtered_surplus.disabled = _filtered.is_empty()
	_keep_label.visible = tools and (_source < 0 or _filtered_surplus.visible)
	_reserve.visible = _keep_label.visible
	_surplus.visible = tools and _source < 0
	_scope.visible = _surplus.visible and not _filtered_surplus.visible
	_breakdown.visible = reviewing and _offer.has("scope_count")
	_mode.theme_type_variation = UI.button_variant("primary" if _held and not _batch else "normal")
	_mode.visible = not reviewing and not _picking
	_mode.text = "К просмотру" if _batch else "Разбор"
	_mode.tooltip_text = "Вернуться к просмотру без сброса отметок" if _batch else "Отметить несколько вещей для разбора"
	_all.visible = _batch and not reviewing and not _picking
	_clear.visible = _all.visible
	_clear.disabled = _chosen.is_empty()
	_review.visible = reviewing or (_batch and not _picking)
	_review.disabled = not reviewing and _chosen.is_empty()
	_show_goal()
	_review.theme_type_variation = UI.button_variant("normal" if _narrow.visible else "primary")
	_total.visible = reviewing or _batch or _held or (_source >= 0 and not _picking)
	_layout.footer()
	if reviewing:
		_total.text = "К разбору   %d   ·   Металл +%d" % [int(_offer.count), int(_offer.metal)]
		if _offer.has("keep"):
			_total.text += "   ·   запас по %d   ·   все страницы" % int(_offer.keep)
		if _breakdown.visible:
			_breakdown.text = "%s · всего %d · свободно %d · защищено или недоступно %d · в запасе %d · снято %d" % [
				"По фильтру" if _offer.filtered else "Вся сумка", int(_offer.scope_count), int(_offer.free_count),
				int(_offer.excluded_count), int(_offer.reserved_count), int(_offer.removed_count)]
			_breakdown.tooltip_text = _breakdown.text
			_breakdown.mouse_filter = MOUSE_FILTER_PASS
		_review.text = "Подтвердить разбор · +%d" % int(_offer.metal)
		if _stale_goal:
			_review.disabled = true
			_review.text = "Проверка устарела"
			return
		if _can_narrow() and not _excluded.is_empty():
			var left: int = _offer.ids.size() - _excluded.size()
			_total.text = "К пересчёту   %d   ·   исключено вручную   %d" % [left, _excluded.size()]
			_review.text = "Пересчитать выбор" if left > 0 else "Нет выбранных вещей"
			_review.disabled = left == 0
			_message.text = "После пересчёта проверьте новую цену и подтвердите разбор отдельно."
		return
	_review.text = "Проверить выбор"
	var total := 0
	var hidden := _chosen.size()
	for id in _chosen:
		total += int(_rows[id].metal)
	for row in _filtered:
		if _chosen.has(row.id):
			hidden -= 1
	_total.text = "Отмечено   %d   ·   Металл +%d   ·   Скрыто фильтром   %d" % [_chosen.size(), total, hidden] if _batch else ""
	if _held and not _batch:
		_total.text = "Доступно к разбору во всей сумке · %d" % _available
	elif _source >= 0 and not _batch and not _picking:
		_total.text = Series.counts(_recent_ids(), _rows, _sorting.get("history", []))


func _toggle_extras() -> void:
	_expanded = not _expanded
	_summary()
	_extras.grab_focus()


func _toggle_mode() -> void:
	_expanded = false
	_batch = not _batch
	_redraw_here()


func _mark(on: bool, id: String, button: CheckBox) -> void:
	if on:
		_chosen[id] = true
	else:
		_chosen.erase(id)
	button.text = "" if _layout.compact else ("Отмечено" if on else "Отметить")
	_summary()


func _select_all() -> void:
	for row in _filtered:
		if row.can_salvage:
			_chosen[row.id] = true
	_redraw_here()


func _clear_selection() -> void:
	_chosen.clear()
	_redraw_here()
	_all.grab_focus()


func _redraw_here() -> void:
	var y := _scroll.scroll_vertical
	_draw_page()
	_scroll.set_deferred("scroll_vertical", y)


func _remember() -> void:
	_previous_id = _selected
	_scroll_y = _scroll.scroll_vertical
	_position = 0
	for i in _filtered.size():
		if _filtered[i].id == _selected:
			_position = i
			break


func _same_batch(offer: Dictionary) -> bool:
	if offer.has("keep") or not offer.get("ids") is Array or offer.ids.size() != _manual.size():
		return false
	var seen := {}
	for id in offer.ids:
		if seen.has(id) or not _manual.has(id) or not _rows.has(id) or not _rows[id].can_salvage:
			return false
		seen[id] = true
	return true


func _manual_preview(ids: Array) -> void:
	_manual.clear()
	for id in ids:
		_manual[id] = true
	_send({"op":"salvage_preview", "ids":ids})


func _can_narrow() -> bool:
	if not _manual.is_empty():
		return not _offer.is_empty()
	return not _scope_key.is_empty() and _offer.has("keep") and _offer.has("scope_count")


func _exclude(on: bool, id: String) -> void:
	if _pending or not _can_narrow() or id not in _offer.ids:
		return
	if on:
		_excluded[id] = true
	else:
		_excluded.erase(id)
	if _excluded.is_empty():
		_message.text = "Проверьте все вещи перед подтверждением."
	_summary()


func _same_wallet(home: Dictionary) -> bool:
	return home.get("revision") == _account.get("revision") and home.get("hero_id") == _hero_id and home.get("gold") == _gold and home.get("metal") == _metal


func _metal_target() -> Dictionary:
	if _held or _picking or _source >= 0 or not _list_source.is_empty() or _account.is_empty() or not _rows.has(_previous_id):
		return {}
	var item: Dictionary = _rows[_previous_id]
	if not item.can_forge or not item.get("busy_reason", "").is_empty() or item.has("sharpen_blocked"):
		return {}
	var price: Dictionary = _prices.get("by_rank", {}).get(item.rank, {})
	if price.is_empty() or not _gold.is_valid_int() or not _metal.is_valid_int():
		return {}
	var have := int(_metal.left(9))
	if int(_gold.left(9)) < int(price.gold) or have >= int(price.metal):
		return {}
	return {"item":item, "gold":_gold, "have":have, "cost":int(price.metal), "price":price,
		"revision":_account.revision, "hero":_hero_id, "keep":_reserve.get_selected_id()}


func _same_target(item: Dictionary) -> bool:
	if _account.is_empty() or _held or _hero_id != _goal.hero or _prices.get("by_rank", {}).get(item.rank) != _goal.price:
		return false
	for field in ["id","owner_id","slot","rank","stat","detail","name","quality","effective_trait","effect","can_forge","busy_reason","pinned","protected_by"]:
		if not item.has(field) or _goal.item.get(field) != item[field]:
			return false
	return not item.has("sharpen_blocked")


# Сверяем предложение по всем страницам, без ручных отметок и подстановки соседних номеров.
func _match_goal() -> bool:
	if _account.get("revision") != _goal.revision or _gold != _goal.gold or _metal != str(_goal.have):
		return false
	if not _offer.get("filtered", false) or _offer.get("keep") != _goal.keep or _offer.get("key", "").is_empty():
		return false
	if not _rows.has(_previous_id) or not _same_target(_rows[_previous_id]):
		return false
	var ids: Array = _goal.get("ids", _rows[_previous_id].get("sharpen_ids", []))
	if ids.is_empty() or ids.any(func(id): return _chosen.has(id)):
		if _goal.has("ids"):
			return false
		_goal = {}
		return true
	var seen := {}
	var total := 0
	for id in ids:
		if id == _previous_id or seen.has(id) or not _rows.has(id) or not _rows[id].can_salvage or _offer.ids.count(id) != 1:
			return false
		seen[id] = true
		total += int(_rows[id].metal)
	if total != _goal.cost - _goal.have:
		return false
	return not _goal.has("ids") or (ids.size() == _offer.ids.size() and _offer.metal == total)


func _show_goal() -> void:
	_narrow.hide()
	_goal_art.present({}, {}, 0, 0)
	if _offer.is_empty() or _stale_goal or not _excluded.is_empty():
		return
	if _goal.is_empty():
		if _offer.get("filtered", false) and _offer.ids.has(_previous_id):
			_message.text = "В партии есть выбранная вещь №%s. Чтобы сохранить её, исключите её из разбора." % _previous_id
		return
	var item: Dictionary = _rows[_previous_id]
	var owner_home: Dictionary = _account if item.owner_id == _hero_id else {}
	_goal_art.present(item, owner_home, _goal.have, _goal.cost, int(_offer.metal))
	if not _goal_art.visible:
		return
	if _goal.has("ids"):
		_message.text = "После подтверждения вещи исчезнут. Заточка №%s оплачивается отдельно в кузнице." % _previous_id
		return
	if _offer.ids.has(_previous_id):
		_message.text = "В полной партии есть №%s. Чтобы сохранить вещь, сузьте список или исключите её." % _previous_id
	var count: int = item.sharpen_ids.size()
	var caption: String = "одну вещь" if count == 1 else ("две вещи" if count == 2 else "%d шт." % count)
	_narrow.text = "Показать %s для №%s" % [caption, _previous_id]
	_narrow.tooltip_text = _narrow.text + " · №" + ", №".join(item.sharpen_ids)
	_narrow.accessibility_name = _narrow.tooltip_text
	_narrow.show()


func _check_goal() -> void:
	if _pending or not _narrow.is_visible_in_tree() or _goal.is_empty() or _goal.has("ids") or not _excluded.is_empty():
		return
	if _stale_goal or not _match_goal() or _goal.is_empty():
		return
	_goal.ids = _rows[_previous_id].sharpen_ids.duplicate()
	_send({"op":"surplus_preview", "scope_key":_offer.key, "keep":_goal.keep, "ids":_goal.ids})


# Ключи страницы обновятся. Для повторного просмотра нужны те же
# экземпляры, доступность разбора и та же цена выбранной вещи.
func _filter_snapshot() -> Dictionary:
	var rows := []
	for row in _filtered:
		rows.append([row.id, row.get("owner_id"), row.get("rank"), row.can_salvage, row.metal,
			row.get("pinned"), row.get("protected_by"), row.get("busy_reason"), row.can_forge,
			row.get("effective_trait"), row.get("sharpen_blocked")])
	return {"hero":_hero_id, "item":_selected, "keep":_reserve.get_selected_id(),
		"gold":_gold, "metal":_metal, "prices":_prices, "rows":rows}


func _check_filtered() -> void:
	if _pending or not _filtered_surplus.is_visible_in_tree() or _scope_key.is_empty() or _filtered.is_empty() or not _offer.is_empty():
		return
	_remember()
	if _scope_stale and not _held and _source < 0 and _list_source.is_empty():
		_resume_filter = _filter_snapshot()
		_send({"op":"bag"})
		return
	_preview_filtered()


func _preview_filtered() -> void:
	_goal = _metal_target()
	var ids := []
	for row in _filtered:
		ids.append(row.id)
	_send({"op":"surplus_preview", "keep":_reserve.get_selected_id(), "scope_key":_scope_key, "ids":ids})


func _check_surplus() -> void:
	if _pending or not _surplus.is_visible_in_tree() or not _offer.is_empty():
		return
	_remember()
	_send({"op":"surplus_preview", "keep":_reserve.get_selected_id()})


func _quick(id: String) -> void:
	if _pending or _picking or _batch or id != _selected or not _offer.is_empty() \
			or not _rows.has(id) or not _rows[id].can_salvage:
		return
	_remember()
	_send({"op":"salvage_preview", "ids":[id]})


func _review_selection() -> void:
	if _pending or _review.disabled or not _review.is_visible_in_tree():
		return
	if _can_narrow() and not _excluded.is_empty():
		_goal = {}
		var ids := []
		for id in _offer.ids:
			if not _excluded.has(id):
				ids.append(id)
		if not ids.is_empty() and not _manual.is_empty():
			_manual_preview(ids)
		elif not ids.is_empty():
			_send({"op":"surplus_preview", "scope_key":_offer.key, "keep":int(_offer.keep), "ids":ids})
	elif not _offer.is_empty():
		if not _goal.is_empty() and _goal.has("ids"):
			if _stale_goal or not _match_goal():
				_stale_goal = true
				_summary()
				return
			_goal.confirm = true
		_send({"op":"confirm", "key":_offer.key})
	elif not _chosen.is_empty():
		_remember()
		_manual_preview(_chosen.keys())


func _pick(id: String) -> void:
	_selected = id
	_open_forge()


func _toggle_pin() -> void:
	if _pending or _pin.disabled or not _pin.is_visible_in_tree() or not _offer.is_empty():
		return
	if not _rows.has(_selected):
		return
	var row: Dictionary = _rows[_selected]
	if not _pin_enabled and not _can_release(row):
		return
	_remember()
	_pin_id = _selected
	if _release_only:
		_send({"op":"pin", "key":row.release_key, "pinned":false})
		return
	_send({"op":"pin", "key":row.key, "pinned":not row.pinned})


func _gear_actions() -> void:
	var row: Dictionary = _rows.get(_selected,{})
	_gear.visible = not _held and not _picking and not _batch and _offer.is_empty() and row.get("can_gear",false)
	_gear.disabled = not _gear.visible or row.get("key","").is_empty() or row.get("owner_id","") not in ["",_hero_id]
	_gear.text = "Сравнить" if row.get("owner_id","") == "" else "На герое"
	var compare := _gear.visible and not _gear.disabled
	_gear.theme_type_variation = UI.button_variant("primary" if compare else "normal")
	_forge.theme_type_variation = UI.button_variant("normal" if compare else "primary")
	_pin.theme_type_variation = UI.button_variant("plain")


func _open_gear() -> void:
	if _pending or _gear.disabled or not _gear.is_visible_in_tree() or not _rows.has(_selected): return
	var row: Dictionary = _rows[_selected]
	if not CardData.valid_slot(row.get("slot")): return
	var request := {"op":"bag_gear","key":row.key}
	if CardData.is_ring(row.slot) and row.get("owner_id","") == "":
		request.slot = 13 if _slot.selected == 14 else 12
	_remember()
	_send(request)


func _forge_request(row: Dictionary) -> Dictionary:
	var request := {"op":"forge","key":row.key}
	if _slot.selected in [13,14] and row.get("owner_id","") == "" and CardData.is_ring(row.get("slot")):
		request.slot = _slot.selected-1
	return request


func _open_forge() -> void:
	if _pending or _held or not _offer.is_empty() or not _rows.has(_selected) or not _rows[_selected].can_forge:
		return
	_remember()
	_send(_forge_request(_rows[_selected]))


func _leave() -> void:
	if _pending:
		return
	if not _offer.is_empty():
		_send({"op":"bag"})
	elif _expanded and _extras.visible:
		_toggle_extras()
	elif _picking:
		_cancel_picker()
	elif _source >= 0 and _list_source.is_empty():
		_restore_ordinary()
	else:
		close_requested.emit()


func _inspect_link(index: int) -> void:
	if _held or _pending or not _links.is_visible_in_tree() or not _rows.has(_selected):
		return
	var links: Array = _rows[_selected].protected_links
	if index < 0 or index >= links.size() or links[index].item_id != _selected:
		return
	_remember()
	_reference.begin(links[index], _hero_id)


func receive_reference(op: String, answer: Dictionary) -> bool:
	if _reference.link.is_empty() or op not in ["select_hero", "loadout_preview", "confirm"]:
		return false
	if not answer.get("ok", false) and answer.has("home"):
		_reference.reset()
		return false
	if answer.get("ok", false) and answer.page == "bag":
		_reference.finish(answer.view)
		_stage.show()
		return false
	_pending = false
	process_mode = PROCESS_MODE_INHERIT
	_stage.hide()
	_reference.receive(op, answer)
	return true


func _send(request: Dictionary) -> void:
	if _pending:
		return
	_pending = true
	process_mode = PROCESS_MODE_DISABLED
	requested.emit(request)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _pending or not event.is_action_pressed("ui_cancel"):
		return
	if _automatic.visible:
		_automatic.leave()
		get_viewport().set_input_as_handled()
		return
	if _reference.visible:
		get_viewport().set_input_as_handled()
		_reference.leave()
		return
	for menu in [heroes, _slot, _quality, _fresh, _sort, _reserve, _links]:
		if menu.get_popup().visible:
			return
	get_viewport().set_input_as_handled()
	_leave()
