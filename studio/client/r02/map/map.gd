extends Control

const GuildUI := preload("res://r02/insignia/interface.gd")
const Navigation := preload("res://studio/navigation.gd")
var _chapter := preload("res://r02/map/chapter.gd").new()
var _forecast := preload("res://r02/map/forecast.gd").new()
var _all_paths := Button.new()
const Places := preload("res://r02/map/places.gd")
var _places := Places.new()
var _reading_source := false
var _price_return := {}
var _workshop := {}
var _search_sheet := false
var _edges: Array = []
const TaskOpening := preload("res://r02/map/task_opening.gd")
var _task_source := {}
var _place_request := {}
var _place_queries := {}
var _party_query := {}
signal inspect_opening(request: Dictionary)
signal metal_requested(address: Dictionary)
const Reports := preload("res://studio/reports.gd")
var _task_note := {}
var _resume_comparison := {}
var _resume_place := Vector2i(-1,-1)
var _more := Button.new()
var _free := Button.new()
var _suggested := []
var _speed := OptionButton.new()

const Personal := preload("res://r02/progress/personal.gd")

signal close_requested()
signal blade_requested(context: Dictionary)
signal tempo_requested(request: Dictionary)
signal depart_requested(key: String)
signal party_requested(request: Dictionary)

const RepeatPanel := preload("res://r02/map/repeat_panel.gd")
const Party := preload("res://r02/map/party.gd")
const Marks := preload("res://r02/insignia/marks.gd")
const Crest := preload("res://r02/insignia/company.gd")

const Card := preload("res://r02/map/card.gd")
const LootSheet := preload("res://r02/map/loot.gd")
const Atlas := preload("res://r02/landscapes/atlas.gd")
const LootSources := preload("res://r02/map/loot_sources.gd")
const Navigator := preload("res://r02/map/navigator.gd")
const RouteCard := preload("res://r02/map/card.tscn")

@onready var _cards: Array[Card] = [$Page/Route0, $Page/Route1, $Page/Route2]
@onready var _depart: Button = %Depart
@onready var _loot: Button = %Loot
@onready var _sheet: LootSheet = %LootSheet
@onready var _back: Button = $Page/Back
@onready var _details: ScrollContainer = $Page/Details
@onready var _notice: ScrollContainer = $Page/Notice

@onready var _rates: Array[OptionButton] = [$Page/Tempo/New, $Page/Tempo/Cleared]

const Contribution := preload("res://r02/map/contribution.gd")
var _tracked := Contribution.new()
var _tracking_enabled := false
const RepeatPaths := preload("res://r02/map/repeat_paths.gd")
var _repeat := RepeatPanel.new()
var _preset := preload("res://r02/map/preset.gd").new()
var _remember := Button.new()
var _company := {}
var _single := Button.new()
var _single_id := ""
var _ordinary_draft := false
var _saved := {}
var _review_stale := false
var _modes := MenuButton.new()
var _personal_enabled := false
const Continuation := preload("res://r02/map/continuation.gd")
var _remaining := {}
var _remaining_options := []
var _separate := {}
var _repeat_enabled := false
var _background := Button.new()
var _live := false
var _cycles := {}
var _map_runs: Array = []
var _map_focus := {}
var _intent := {}
var _stale := false
var _reopen := ""
var _goal := {}
var _set_target := {}
var _nav := Navigator.new()
var _party := Party.new()
var _comparison := preload("res://r02/map/comparison.gd").new()
var _from_report := false
var _watch_return := false
var _can_measure := false
var _can_compare := false
var _opening_enabled := false
var _opening_request := {}
var _teams_enabled := false
var _teams_routes_enabled := false
var _teams_goals_enabled := false
var _blade_enabled := false
var _watch_enabled := false
var _blade := {}
var _crest := Crest.new()
var _tempo: Dictionary = {}
var _editing := -1
var _routes: Array = []
var _training_hero := ""
var _selected := 0
var _active := -1
var _pending := false
var _closing := false
var _message := ""
var _adjusting := false
var _retrying := false
var _retry_attempt := ""
var _comparison_attempt := ""
var _retry_reason := ""
var _retry_original := []
var _retry_route := Vector2i(-1, -1)
var _changed_goal := false
var _orders := preload("res://r02/map/orders.gd").new()
var _order_button := Button.new()
var _orders_enabled := false
var _research := {}
var _order := {}
var _order_slots := []
var _order_notice := ""
var _order_route := Vector2i(-1, -1)
var _order_request := {}
var _order_return := false
var _order_command := {}
var _comparison_note := Label.new()
var _risk_icons: Array[TextureRect] = []


func _ready() -> void:
	GuildUI.apply(self)
	preload("res://studio/loot.gd").mount(self, $Page)
	GuildUI.label($Page/Title, "title")
	$Page.add_child(_chapter)
	for button: Button in [_more, _all_paths, _free, _speed]:
		$Page.add_child(button)
		button.clip_text = true
		GuildUI.button(button, "secondary")
		button.hide()
	_more.text = "Прогноз"
	_more.position = Vector2(100, 635)
	_more.size = Vector2(112, 44)
	_more.pressed.connect(_open_forecast)
	_all_paths.text = "Все пути"
	_all_paths.tooltip_text = "Осмотреть открытые места, пути и сложности"
	_all_paths.position = Vector2(846, 24)
	_all_paths.size = Vector2(184, 48)
	_all_paths.pressed.connect(_expand_paths)
	_free.position = Vector2(304, 536)
	_free.size = Vector2(252, 52)
	_free.pressed.connect(_fill_party)
	_speed.fit_to_longest_item = false
	_speed.position = Vector2(634, 24)
	_speed.size = Vector2(194, 48)
	for rate in [1, 2, 4]:
		_speed.add_item("Темп ×%d" % rate, rate)
	_speed.item_selected.connect(_set_rate)
	add_child(_forecast)
	_forecast.dismissed.connect(_more.grab_focus)
	$Page.add_child(_comparison_note)
	_comparison_note.position = Vector2(448, 148)
	_comparison_note.size = Vector2(384, 270)
	_comparison_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_comparison_note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_comparison_note.mouse_filter = MOUSE_FILTER_IGNORE
	_comparison_note.add_theme_font_size_override("font_size", 17)
	_comparison_note.add_theme_color_override("font_color", Color("#ffebba"))
	_comparison_note.hide()
	for key in ["front_risk", "back_risk", "heavy_risk"]:
		var icon := TextureRect.new()
		Marks.show_in(icon, key)
		icon.position = Vector2(176 + 40 * _risk_icons.size(), 2)
		icon.size = Vector2(32, 32)
		icon.hide()
		$Page/DangerTitle.add_child(icon)
		_risk_icons.append(icon)
	$Page.add_child(_order_button)
	_order_button.position = Vector2(62, 443)
	_order_button.size = Vector2(338, 42)
	_order_button.clip_text = true
	_style(_order_button, false)
	_order_button.add_theme_font_size_override("font_size", 17)
	_order_button.pressed.connect(_open_orders)
	_order_button.hide()
	_orders.hide()
	add_child(_orders)
	_orders.picked.connect(_pick_order)
	_orders.cancelled.connect(_close_orders)
	_preset.hide()
	add_child(_preset)
	_preset.requested.connect(_preset_request)
	_preset.closed.connect(_preset_closed)
	$Page/Tempo.add_child(_remember)
	_remember.text = "Запомнить…"
	_remember.custom_minimum_size = Vector2(188, 44)
	_remember.pressed.connect(_edit_plan)
	_style(_remember, false)
	_remember.hide()
	_party.hide()
	add_child(_party)
	_party.requested.connect(party_requested.emit)
	_party.closed.connect(_return_from_party)
	_party.formation_drawn.connect(_inspect_party)
	_party.compare.connect(compare)
	_party.swap_address = _swap_address
	_party.cycles_requested.connect(_open_cycles)
	_comparison.hide()
	add_child(_comparison)
	_comparison.requested.connect(_comparison_request)
	_comparison.closed.connect(_close_comparison)
	_comparison.sharpen_requested.connect(_visit_blade)
	_style(%Company, false)
	%Company.clip_text = true
	%Company.pressed.connect(_open_party)
	$Page.add_child(_single)
	_single.position = Vector2(334, 23)
	_single.size = Vector2(216, 52)
	_single.clip_text = true
	_single.add_theme_font_size_override("font_size", 16)
	_style(_single, false)
	_single.pressed.connect(_place_single)
	_single.hide()
	%Company.add_child(_crest)
	_crest.position = Vector2(8, 10)
	%Company.hide()
	for i in _rates.size():
		var button := _rates[i]
		_style(button, false)
		for speed in [1, 2, 4]:
			button.add_item("×%d" % speed, speed)
		button.item_selected.connect(_change_tempo.bind(i))
	for i in _cards.size():
		_bind_card(i)
	$Page.add_child(_nav)
	_nav.selected.connect(_navigate)
	_nav.browse.connect(_expand_paths)
	$Page.add_child(_places)
	_places.inspected.connect(_inspect_opening)
	_places.tasks.targets_available = _task_targets_available
	_places.picked.connect(_choose_path)
	_places.metal.pressed.connect(_review_metal)
	_places.task_chosen.connect(_choose_task)
	_places.dismissed.connect(_leave_places)
	_places.edit_requested.connect(_edit_places)
	_nav.observe.connect(_observe)
	_nav.hide()
	GuildUI.button(_back, "back")
	_style(_depart, true)
	$Page.add_child(_background)
	_background.position = Vector2(1088, 628)
	_background.size = Vector2(152, 58)
	_background.text = "В фон ×2"
	_background.tooltip_text = "Начать поход и вернуться во двор. Наблюдение можно открыть в любой момент."
	_background.pressed.connect(_confirm.bind(true))
	_style(_background, false)
	_background.hide()
	$Page.add_child(_modes)
	_modes.position = Vector2(1180, 628)
	_modes.size = Vector2(60, 58)
	_modes.text = "▾"
	_modes.flat = false
	_modes.tooltip_text = "В фон ×2 или повтор похода"
	_modes.accessibility_name = _modes.tooltip_text
	_modes.focus_mode = FOCUS_ALL
	_style(_modes, false)
	_modes.get_popup().add_item("В фон ×2", 0)
	_modes.get_popup().add_item("Повтор…", 1)
	_modes.get_popup().id_pressed.connect(_mode)
	_modes.hide()
	add_child(_repeat)
	_repeat.dismissed.connect(_cancel_repeat)
	_repeat.started.connect(_start_repeat)
	_repeat.goal_changed.connect(_show_repeat_options)
	_repeat.inspect.connect(_inspect_repeat)
	GuildUI.button(%LootBack, "back")
	_style(%ChooseGoal, false)
	_sheet.goal_changed.connect(_mark_goal)
	_style(_loot, false)
	_loot.pressed.connect(_open_loot)
	_sheet.dismissed.connect(_return_to_map)
	_depart.pressed.connect(_confirm)
	_back.pressed.connect(_close)
	_details.get_v_scroll_bar().focus_mode = FOCUS_NONE
	_notice.get_v_scroll_bar().focus_mode = FOCUS_NONE
	visibility_changed.connect(_focus_selection)


func _bind_card(index: int) -> void:
	_cards[index].focus_entered.connect(_inspect.bind(index))
	_cards[index].pressed.connect(_pick.bind(index))
	_cards[index].hide()


func _navigate(index: int) -> void:
	if _pending or _closing or _party.visible or _sheet.visible or _places.visible:
		return
	if index < 0 or index >= _routes.size() or not _routes[index].unlocked:
		return
	_select(index)
	_focus_selection()


func _observe(id: String) -> void:
	if _pending or _closing or _party.visible or _sheet.visible:
		return
	_pending = true
	_refresh()
	party_requested.emit({"op":"observe", "run_id":id})


func refresh_live(home: Dictionary, initial := false, allow_read := true) -> void:
	if _preset.visible:
		_review_stale = true
	var rows: Array = home.get("runs", [])
	_nav.show_runs(rows)
	var cycles := {}
	var changed := false
	var price_changed := false
	if not initial and _places._context.has("shift") and not Reports.same_shift(home,_places._context.shift):
		changed = true
	if initial:
		_map_runs = rows.duplicate(true)
		_map_focus = home.focus.duplicate(true) if home.get("focus") is Dictionary else {}
	else:
		var fresh: Dictionary = home.focus if home.get("focus") is Dictionary else {}
		if not _map_focus.is_empty() and home.has("focus"):
			for field in ["id","cost","have","missing","selected"]:
				if fresh.get(field) != _map_focus.get(field):
					price_changed = true
					break
		for route in _routes:
			var before := Places.joint(_map_focus,route,_map_runs)
			if not before.is_empty() and before != Places.joint(fresh,route,rows):
				changed = true
				break
	if not initial and (_orders.visible or not _order_request.is_empty() or not _order.is_empty() or not _task_source.is_empty()):
		for field in ["campaign_id","revision"]:
			if home.get(field) != _party._snapshot.get(field):
				changed = true
	if not initial and ((_ordinary_draft and _teams_goals_enabled) or ((_party.visible or _repeat.visible) and _opening_enabled)):
		# В соседнем походе может смениться только зал. Вход в редактор
		# должен обновить ключи даже при тех же местах и номере цикла.
		for field in ["campaign_id","revision"]:
			if home.get(field) != _party._snapshot.get(field):
				changed = true
				break
	for row in rows:
		cycles[row.id] = [int(row.get("cycle", 1)), row.get("slots", []).duplicate()]
	var expired: bool = not initial and not _workshop.is_empty() and _workshop.revision != home.get("revision")
	if _search_sheet and not initial and (_party._snapshot.get("revision") != home.get("revision")
			or _party._snapshot.get("campaign_id") != home.get("campaign_id") or changed or _cycles != cycles):
		_return_to_map()
		show_error("Условия изменились. Проверьте вещь в кузнице заново.")
		expired = true
	if expired:
		_workshop = {}
	var outdated: bool = not initial and (not _remaining.is_empty() or _opening_request.get("destination") == "remaining") and _party._snapshot.get("revision") != home.get("revision")
	if not initial and _separate.get("review",false) and (home.get("revision") != _separate.choice.revision or _cycles != cycles or changed or price_changed):
		_separate.review = false
		_repeat.cancel()
		show_error("Условия изменились. Откройте свежий итог.")
		outdated = true
	if not initial and (_cycles != cycles or expired or changed or outdated or price_changed):
		if not _remaining.is_empty():
			_repeat.cancel()
			show_error("Походы изменились. Откройте свежий итог.")
		_stale = true
		_orders.invalidate()
		_sheet.clear_split()
		if _repeat.visible and _repeat.preview.has("formation"):
			_repeat.describe_path({}, "Строй устарел. Откройте карту заново.")
		if _places.visible:
			if price_changed and not _places.tasks.visible and allow_read and not expired and not _pending and not _closing:
				var viewed: Dictionary = _routes[_places._selected]
				var comparison := LootSources.compare(_routes,viewed,_places._context)
				if comparison.has("prices") or not _places.price_hint(viewed).is_empty():
					_price_return = {"route":Navigator.pair(viewed),"version":viewed.get("grant_version"),
						"campaign":_party._snapshot.get("campaign_id"),"journal":_reading_source,
						"control":get_viewport().gui_get_focus_owner()}
					if comparison.has("prices"):
						_price_return.identity = _identity(viewed,comparison.index)
			_places._context.stale = true
			_places.cancel()
		if _forecast.visible:
			_forecast.close()
		if _single.visible or _chapter.visible:
			var focused := _single.has_focus() or _free.has_focus()
			_refresh()
			if focused and not %Company.disabled:
				%Company.grab_focus()
		if _party.visible or _comparison.visible:
			_party.teams.goals_enabled = false
			_party.invalidate()
		if _comparison.visible:
			_comparison.invalidate("Состав или награды изменились. Вернитесь на карту и откройте отряд заново.")
		if not _routes.is_empty():
			_show_opening(_routes[_selected])
		%Company.tooltip_text = "Поход завершён. Откройте отряд, чтобы обновить список свободных героев."
	_cycles = cycles
	if not initial and not _price_return.is_empty() and not _pending:
		_refresh_before("prices")


func _refresh_before(panel: String) -> bool:
	if not _stale:
		return false
	_reopen = panel
	_pending = true
	_refresh()
	party_requested.emit({"op":"map", "refresh":true})
	return true


func _change_tempo(_index: int, which: int) -> void:
	if _pending or _closing or _sheet.visible or _tempo.is_empty():
		return
	_editing = which
	_pending = true
	_refresh()
	tempo_requested.emit({"op":"set_tempo", "key":_tempo.key,
		"new_speed":_rates[0].get_selected_id(), "cleared_speed":_rates[1].get_selected_id()})


func _restore_rates() -> void:
	$Page/Tempo.visible = not _tempo.is_empty()
	if not _tempo.is_empty():
		_rates[0].select(_rates[0].get_item_index(int(_tempo.new_speed)))
		_rates[1].select(_rates[1].get_item_index(int(_tempo.cleared_speed)))


func selection() -> Vector2i:
	return Navigator.pair(_routes[_selected]) if not _routes.is_empty() else Vector2i(-1, -1)


func discard() -> void:
	_resume_comparison = {}
	_party_query = {}
	_teams_goals_enabled = false
	_party.teams.goals_enabled = false
	_task_note = {}
	_opening_request = {}
	_resume_place = Vector2i(-1,-1)
	_reading_source = false
	_places.clear()
	_workshop = {}
	_edges = []
	_chapter.clear()
	_forecast.hide()
	_suggested.clear()
	_remaining = {}
	_remaining_options = []
	_separate = {}
	_tracked.clear()
	_adjusting = false
	_single.hide()
	_single_id = ""
	_ordinary_draft = false
	_nav.present([], 0)
	for card in _cards:
		card.clear_picture()
	_comparison.hide()
	_comparison._clear()
	_from_report = false
	_orders.hide()
	_order_request = {}
	_order_return = false
	_order = {}
	_order_command = {}
	_orders_enabled = false
	_research = {}
	_preset.hide()
	_saved = {}
	_company = {}
	_intent = {}
	_retry_reason = ""
	_retry_original = []
	_retry_route = Vector2i(-1, -1)
	_changed_goal = false
	_repeat.hide()
	_modes.get_popup().hide()
	_reopen = ""
	_price_return = {}
	_stale = false
	_cycles.clear()
	_map_runs = []
	_map_focus = {}
	_order_notice = ""
	_goal = {}
	_set_target = {}
	_party.discard()
	_search_sheet = false
	_sheet.hide()
	$Page.show()
	_editing = -1
	_pending = false
	_closing = false
	_routes = []
	_task_source = {}
	_place_request = {}
	_selected = 0


func present(view: Dictionary) -> void:
	_party_query = {}
	_task_note = view.note.duplicate() if view.get("note") is Dictionary else {}
	_opening_request = {}
	if not is_node_ready():
		await ready
	if _preset.visible:
		_preset.hide()
		$Page.show()
	_review_stale = false
	_saved = view.preset if view.get("preset") is Dictionary else {}
	_company = view.company if view.get("company") is Dictionary else {}
	_training_hero = view.get("training_hero", "")
	_remember.visible = view.get("preset_enabled", false) and not _company.is_empty()
	$Page/Tempo/Summary.visible = not _remember.visible
	var show_plan: bool = view.get("open_preset", false) and not _saved.is_empty() and _remember.visible
	var restore := _editing if not _closing else -1
	var panel := _reopen
	var intent := _intent
	_intent = {}
	_reopen = ""
	if panel != "prices":
		_price_return = {}
	_stale = false
	_cycles.clear()
	var keep := not show_plan and (restore >= 0 or _party.visible or not panel.is_empty())
	if panel == "task" and view.get("party_home",{}).get("campaign_id") != intent.get("campaign"):
		# В других кампаниях возможны те же номера, состав и даже та же ревизия.
		keep = false
		_task_note = {}
	if not keep:
		_resume_comparison = {}
		_resume_place = Vector2i(-1,-1)
		_changed_goal = false
		_retry_reason = ""
		_goal = {}
	var selected := Vector2i(int(view.get("selected", 0)), int(view.get("selected_difficulty", 0)))
	var repeat_view: Dictionary = view.retry if view.get("retry") is Dictionary else {}
	_retry_attempt = repeat_view.attempt_id if repeat_view.get("attempt_id") is String else ""
	if not keep:
		_ordinary_draft = not show_plan and not view.has("retry_slots") and repeat_view.is_empty()
	if keep:
		selected = Navigator.pair(_routes[_selected])
	elif not repeat_view.is_empty():
		selected = Vector2i(int(repeat_view.route_id), int(repeat_view.difficulty))
		if not view.has("retry_slots") and repeat_view.slots.size() == 5:
			view.retry_slots = repeat_view.slots.duplicate()
		_retry_original = repeat_view.slots.duplicate()
		_retry_route = selected
		_retry_reason = repeat_view.reason
	if show_plan:
		selected = Vector2i(int(_saved.route_id), int(_saved.difficulty))
		view.retry_slots = _saved.slots.duplicate()
	var scroll := _details.scroll_vertical
	_editing = -1
	_tempo = view.get("tempo", {})
	_restore_rates()
	_search_sheet = false
	_sheet.hide()
	_pending = false
	_closing = false
	_active = -1
	_live = view.has("runs")
	_personal_enabled = view.get("until_personal_enabled", false)
	_repeat_enabled = view.get("repeat_enabled", false)
	_orders_enabled = view.get("orders_enabled", false)
	_tracking_enabled = view.get("contribution_enabled", false)
	_can_measure = view.get("cycles_enabled", false)
	_can_compare = view.get("compare_enabled", false)
	_opening_enabled = view.get("opening_enabled", false)
	_teams_enabled = view.get("teams_enabled", false)
	_teams_routes_enabled = _teams_enabled and view.get("teams_routes_enabled", false) == true
	_teams_goals_enabled = _teams_enabled and view.get("teams_goals_enabled") == true
	_party.teams.focus = view.focus if view.get("focus") is Dictionary else {}
	_party.teams.personal = view.get("personal_choice", {})
	_blade_enabled = view.get("sharpen_return_enabled", false)
	_watch_enabled = view.get("sweep_watch_enabled") == true
	if _comparison.visible:
		_comparison.invalidate("Карта обновилась. Проверьте строй и выберите набор заново.")
	_research = view.focus if view.get("until_focus_enabled", false) and view.get("focus") is Dictionary else {}
	if not keep or not _orders_enabled:
		_order_notice = "Заказ снят · больше недоступен." if keep and not _order.is_empty() else ""
		_order = {}
	refresh_live(view, true)
	_message = view.get("message", "")
	_reading_source = false
	_places.clear()
	_workshop = view.workshop.duplicate(true) if view.get("workshop") is Dictionary else {}
	_edges = view.get("edges", [])
	_routes = view.get("routes", []).duplicate(true)
	_task_source = TaskOpening.source(_routes,view.get("party_home",{})) if _opening_enabled else {}
	if view.get("set_target") is Dictionary:
		_set_target = view.set_target
	elif keep and panel not in ["clear","separate"] and not _set_target.is_empty():
		_set_target.goal_key = ""
		_set_target.reason = "Обновите цель в развитии."
	else:
		_set_target = {}
	if panel == "separate":
		_separate.detached = repeat_view.is_empty() and _set_target.is_empty()
		_retrying = false
		_goal = {}
		_retry_reason = ""
	if not _set_target.is_empty():
		selected = Vector2i(int(_set_target.route_id), int(_set_target.difficulty))
		_goal = {}
	var goal_key: String = _set_target.get("goal_key", "")
	if _set_target.is_empty() and not repeat_view.is_empty() and not _changed_goal and selected == Vector2i(int(repeat_view.route_id), int(repeat_view.difficulty)):
		goal_key = repeat_view.goal_key
		_retry_reason = repeat_view.reason
		_goal = {}
	if show_plan:
		goal_key = _saved.goal_key if _saved.has_goal else ""
	var choice := 0
	while _cards.size() < _routes.size():
		var card := RouteCard.instantiate() as Card
		$Page.add_child(card)
		_cards.append(card)
		_bind_card(_cards.size() - 1)
	$Page.move_child(_nav, -1)
	for i in _routes.size():
		var route: Dictionary = _routes[i]
		if Navigator.pair(route) == selected:
			choice = i
			if not goal_key.is_empty():
				for j in route.loot.size():
					if route.loot[j].goal_key == goal_key:
						_goal = _identity(route, j)
						break
		if route.active and not _live:
			_active = i
	if not _routes.is_empty() and not _routes[choice].unlocked:
		var opened := Navigator.sequence(_routes)
		if not opened.is_empty():
			choice = opened.front()
	if not keep:
		_chapter.clear()
	if _ordinary_draft and _live and not _company.is_empty() and _set_target.is_empty() and _training_hero.is_empty():
		var chapter: Dictionary = view.chapter if view.get("chapter") is Dictionary else _chapter.data.duplicate(true)
		var home: Dictionary = view.get("party_home", {})
		if keep and not chapter.is_empty() and home.get("briefing") is Dictionary:
			chapter = home.briefing
		_chapter.configure(chapter, _routes, home)
		if _chapter.visible and choice not in _chapter.indices:
			choice = _chapter.indices[0]
	else:
		_chapter.clear()
	if view.has("retry_slots") and (_routes.is_empty() or Navigator.pair(_routes[choice]) != selected):
		view.erase("retry_slots")
	if not keep:
		_retrying = view.has("retry_slots")
	%Company.visible = view.get("company") is Dictionary
	if %Company.visible:
		_party.compare_enabled = _can_compare and not _routes.is_empty() and not _routes[choice].key.is_empty()
		_party.cycles_key = _routes[choice].key if _can_measure and not _routes.is_empty() else ""
		_party.configure(view, _active, keep)
		_show_party()
	if not keep:
		_tracked.clear()
	elif not _tracked.key.is_empty() and not _tracked.refresh(view):
		_drop_group()
	var retry: bool = view.has("retry_slots") and %Company.visible
	if _retrying:
		_message = _retry_message(_routes[choice])
	_select(choice)
	if _party.visible:
		_trial_route()
		_inspect_party()
	if show_plan and not _routes.is_empty() and Navigator.pair(_routes[choice]) == selected:
		_show_plan(_saved, view.get("message", ""))
	elif panel == "blade":
		_party.hide()
	elif panel == "separate":
		_review_separate()
	elif panel == "prices":
		_resume_prices()
	elif panel == "task":
		_resume_task(intent)
	elif panel == "paths":
		_show_places(_selected)
	elif panel == "depart":
		_resume_departure(intent)
	elif retry and not _party.retry_problem.is_empty():
		_open_party()
	elif retry and not _depart.disabled:
		_depart.grab_focus()
	elif not panel.is_empty():
		_details.scroll_vertical = scroll
		if panel == "clear":
			_focus_selection()
			_status("Цель набора снята.")
		elif panel == "remember":
			_edit_plan()
		elif panel == "party":
			_open_party()
		elif panel == "orders":
			_open_orders()
		elif panel == "repeat":
			_mode(1)
		elif not _loot.disabled:
			_open_loot()
		else:
			_focus_selection()
	elif _party.visible:
		_details.scroll_vertical = scroll
	elif not keep and _ordinary_draft and view.get("chapter") is Dictionary and view.chapter.get("stage") == "complete":
		_expand_paths()
	elif restore >= 0:
		_details.scroll_vertical = scroll
		(_speed if _speed.visible else _rates[restore]).grab_focus()
	else:
		_focus_selection()


func _retry_message(route: Dictionary) -> String:
	if _retry_route.x >= 0 and Navigator.pair(route) != _retry_route:
		return "Другой путь или сложность · без связи с исходной попыткой."
	if not _party.retry_problem.is_empty():
		return _party.retry_problem
	if not _retry_reason.is_empty() and Navigator.pair(route) == _retry_route and _party.slots == _retry_original:
		return _retry_reason
	return "Текущее снаряжение · цель защищена" if _goal_index(route) >= 0 else "Текущее снаряжение · без цели"


func _show_party() -> void:
	var ids := _party.members()
	_crest.present(ids)
	%Company.text = "Выбрать отряд" if ids.is_empty() else "                  Отряд  %d / 3" % ids.size()
	%Company.tooltip_text = "Приём героев, расстановка, наборы и обмен вещами"


func _single_choice(blocked: bool) -> void:
	var hero := {}
	if _ordinary_draft and _live and %Company.visible and not _stale and not _retrying and not _routes.is_empty():
		hero = _party.only_free()
	_single_id = hero.get("id", "")
	_single.visible = not _single_id.is_empty()
	_single.disabled = blocked or not _single.visible
	$Page/Tempo.offset_left = 566 if _single.visible else 484
	$Page/Tempo/NewLabel.text = "Темп · новые"
	if _single.visible:
		%Company.text = "Отряд"
		_single.text = "Поставить · %s\n%s" % [Party.PLACES[0], hero.name]
		_single.tooltip_text = "%s · %s. Можно переставить в отряде. Отправка отдельно." % [hero.name, Party.PLACES[0]]
	elif %Company.visible and _party.members().is_empty():
		%Company.text = "Выбрать отряд"
	%Company.size.x = 110 if _single.visible else 256


func _place_single() -> void:
	if not _ordinary_draft or not _single.is_visible_in_tree() or _single.disabled or _stale or _retrying or _pending or _closing:
		return
	if not _party.place_only(_single_id):
		_refresh()
		%Company.grab_focus()
		return
	_return_from_party()


func compare(id: String, room := 1, report := false, expected := Vector2i(-1, -1), attempt: Variant = "") -> void:
	_comparison_attempt = attempt if attempt is String else ""
	_from_report = report
	_watch_return = false
	var route := _party_route()
	if route.is_empty():
		show_error("Путь недоступен. Обновите карту.")
		return
	var hero := {}
	for member in _company.get("heroes", []):
		if member.id == id:
			hero = member
			break
	var problem := _party.retry_problem
	if not _can_compare or _stale or (report and Navigator.pair(route) != expected):
		problem = "Нет актуального предложения для этого пути. Обновите карту."
	elif route.key.is_empty():
		problem = "Путь недоступен. Проверьте условия и состав."
	elif hero.is_empty() or id not in _party.slots or _party.slots.size() != 5:
		problem = "Герой недоступен в этом строю."
	elif not hero.reason.is_empty():
		problem = hero.reason
	$Page.hide()
	_party.hide()
	_comparison.open(route, _party.slots, hero, room, problem, report, _blade_enabled, _watch_enabled, _party._snapshot)


func _open_cycles() -> void:
	if not _party.visible or _stale or _party.cycles_key.is_empty() or not _can_measure:
		return
	var route := _party_route()
	if route.is_empty():
		return
	_show_opening(route)
	_party.open_cycles("Прогноз · %s\n%s" % [route.title, %Danger.text])


func receive_cycles(view: Dictionary) -> void:
	_party.receive_cycles(view)


func _comparison_request(request: Dictionary) -> void:
	_watch_return = false
	if _from_report:
		_comparison._back.text = "К итогу   Esc"
	party_requested.emit(request)


func _swap_address() -> Dictionary:
	if not _can_compare or not _can_choose_task() or not _separate.is_empty() or _resume_place.x >= 0:
		return {}
	var route := _party_route()
	if route.get("unlocked") != true or not route.has("grant_version"):
		return {}
	var index := _goal_index(route)
	if index < 0 and not _goal.is_empty():
		return {}
	var key: Variant = route.key if index < 0 else route.loot[index].goal_key
	if not key is String or key.is_empty():
		return {}
	var home: Dictionary = _party._snapshot
	return {"campaign_id":home.campaign_id,"revision":home.revision,"route_id":route.id,
		"difficulty":route.difficulty,"grant_version":route.grant_version,"goal_index":index,
		"key":key,"hero_id":_party._chosen,"room":1,"slots":_party.slots.duplicate()}


func receive_comparison(view: Dictionary) -> void:
	if _party.visible and _party.receive_swap(view):
		return
	# Ответ обычного боя не подтверждает заказ или другую архивную попытку.
	if not _order.is_empty() or (_from_report and (_retry_attempt.is_empty() or _retry_attempt != _comparison_attempt)) or (_retrying and _retry_attempt.is_empty()):
		view = view.duplicate()
		view.erase("clip")
	if _comparison.visible and _comparison.receive(view, "", _party.slots):
		if _from_report and _watch_enabled and view.get("watched_preset") in [0, 1]:
			_watch_return = _comparison._watch.any(func(button): return button.visible and button.disabled)
			if _watch_return:
				_comparison._back.text = "К отряду   Esc"
		_blade = {}
		var options: Variant = view.get("sharpen_options", [view.get("sharpen")])
		if _blade_enabled and options is Array:
			for offer in options:
				if not offer is Dictionary or not offer.get("item_id") is String or not offer.has("level"):
					continue
				_blade[offer.item_id] = {"item":offer.item_id, "hero":view.hero_id, "level":int(offer.level),
					"room":int(view.room), "route":_party_pair(), "slots":_party.slots.duplicate(), "report":_from_report,"source_attempt":_comparison_attempt}


func _visit_blade(id: String) -> void:
	if _stale or _pending or _closing or not _comparison.is_visible_in_tree() or id.is_empty() or not _blade.has(id):
		return
	var context: Dictionary = _blade[id]
	if _party_pair() != context.route or _party.slots != context.slots:
		return
	_blade.clear()
	blade_requested.emit(context)


func suspend_blade() -> void:
	_comparison.hide()
	_nav.present([], 0)
	for card in _cards:
		card.clear_picture()


func resume_blade(view: Dictionary, context: Dictionary) -> void:
	_reopen = "blade"
	present(view)
	if _party_route().is_empty() or not %Company.visible:
		$Page.show()
		show_error("Сравнение больше недоступно.")
		return
	if not context.report:
		_open_party(context.hero)
	if _party_pair() != context.route or _party.slots != context.slots or context.has("error"):
		$Page.hide()
		_party.hide()
		_comparison.open(_party_route(), _party.slots, {}, context.room,
			context.get("error", "Путь или состав изменился. Проверьте отряд."), context.report)
		return
	compare(context.hero, context.room, context.report, context.route, context.get("source_attempt",""))
	_comparison.restore_sharpen_focus(context.item)


func _close_comparison() -> void:
	if _from_report and _watch_return:
		_watch_return = false
		_from_report = false
		$Page.show()
		_refresh()
		if not _depart.disabled and not _stale:
			_depart.grab_focus()
		else:
			%Company.grab_focus()
	elif _from_report:
		_close()
	else:
		_party.resume_comparison(_comparison._request.get("hero_id", ""), _comparison.return_preset)


func prepare_group(goal: Dictionary, focus: Variant) -> void:
	var pair := Vector2i(int(goal.source_route), int(goal.source_difficulty))
	if not focus is Dictionary or focus.get("id") != goal.id or not focus.get("distribution") is Dictionary or (
		goal.get("group") not in [0,1] or focus.distribution.get("groups",[]).size() != 2 or
		not focus.get("cost") is Dictionary or focus.cost.get("gold") != goal.gold or focus.cost.get("metal") != goal.metal or
		focus.get("funded",false) or focus.get("selected",false) or
		Contribution.snapshot(focus.distribution) != goal.distribution or
		selection() != pair or not _ordinary_draft or not _live or _stale or _retrying or _active >= 0
		or not %Company.visible or not _set_target.is_empty() or _routes[_selected].key.is_empty()):
		_group_changed()
		return
	var group: Dictionary = focus.distribution.groups[goal.group]
	var track: bool = goal.get("track_group", false)
	var owner: Variant = goal.get("context",{}).get("guild_hero")
	if (owner != null and owner != _party._snapshot.get("hero_id")) or Navigator.pair(_routes[_selected]) != Vector2i(int(group.route_id),int(group.difficulty)):
		_group_changed()
		return
	if track and (not _tracking_enabled or group.get("group_key","").is_empty() or not focus.get("missing") is Dictionary or focus.missing.get("gold",0) <= 0):
		_group_changed()
		return
	if _company.heroes.any(func(hero): return hero.id in group.slots and not hero.get("busy_reason","").is_empty()) or not _party.prepare_group(group.slots):
		_group_changed()
		return
	_message = "Проверьте состав и места. Отправка отдельно."
	if track:
		_tracked.choose(goal, group)
		_message = "Отряд %d · вклад в цель «%s». Места можно поменять." % [int(goal.group) + 1, goal.title]
	_show_party()
	_show_opening(_routes[_selected])
	_refresh()
	_open_party(group.get("hero_id",group.slots[0]))


func _drop_group() -> void:
	_tracked.clear()
	_message = "Изменились состав, путь или условия. Отправка больше не связана с планом."


func _check_group() -> void:
	if not _tracked.key.is_empty() and not _tracked.matches(selection(), _party.slots):
		_drop_group()


func _group_changed() -> void:
	_status("Условия изменились. Строй оставлен без изменений. Вернитесь к цели для пересчёта.", true)
	_back.grab_focus()


func adjust_party(hero_id: String, expected: Vector2i, quick := false) -> bool:
	if not _retrying or _stale or selection() != expected or not %Company.visible or hero_id.is_empty():
		return false
	if _party.slots.size() != 5 or _party.slots.count(hero_id) != 1 or not _party.retry_problem.is_empty():
		return false
	if not _company.heroes.any(func(hero): return hero.id == hero_id and hero.has("items") and hero.reason.is_empty() and hero.get("busy_reason","").is_empty()):
		return false
	_adjusting = true
	_party.quick_return = quick
	_open_party(hero_id)
	return _party.visible and _party._chosen == hero_id


# Осмотр в «Все пути» меняет только источник данных редактора. Карта хранит прежний выбор.
func _party_route() -> Dictionary:
	if _resume_place.x < 0:
		return {} if _routes.is_empty() else _routes[_selected]
	for route in _routes:
		if route.unlocked and Navigator.pair(route) == _resume_place:
			return route
	return {}


func _party_pair() -> Vector2i:
	var route := _party_route()
	return Navigator.pair(route) if not route.is_empty() else Vector2i(-1,-1)


func _trial_route() -> void:
	_party.teams.preview_only = false
	var route := _party_route()
	_party.compare_enabled = _can_compare and not route.get("key","").is_empty()
	_party.cycles_key = route.get("key","") if _can_measure else ""
	var reason := ""
	if not _opening_enabled or not route.get("cleared", false) or route.get("key", "").is_empty() or not route.unlocked:
		route = {}
	elif not _teams_enabled:
		reason = "Доступно сравнение без общей отправки."
	elif _goal_index(route) >= 0 or not _set_target.is_empty() or not _order.is_empty() or not _tracked.key.is_empty():
		reason = "Общая отправка доступна без цели вещи, заказа и группового плана."
	elif not _party.teams.personal.is_empty() or _retrying:
		_party.teams.preview_only = true
		reason = "Для общей отправки откройте обычную карту из двора."
	var alternatives := []
	if _teams_routes_enabled and not route.is_empty() and reason.is_empty() and _ordinary_draft and not _stale and _active < 0:
		for candidate: Dictionary in _routes:
			if not candidate.has_all(["id", "difficulty", "title", "key"]) or not candidate.get("cleared", false) or not candidate.get("unlocked", false):
				continue
			if not candidate.key is String or candidate.key.is_empty() or _goal_index(candidate) >= 0:
				continue
			alternatives.append(candidate)
	_party.teams.goals_enabled = (_teams_goals_enabled and _ordinary_draft and reason.is_empty()
		and not route.is_empty() and not _party.teams.preview_only and not _retrying and not _stale and _active < 0
		and _goal.is_empty() and _training_hero.is_empty() and _workshop.is_empty() and _separate.is_empty()
		and _party.retry_problem.is_empty() and _party._snapshot.has_all(["campaign_id","revision"]))
	_party.allow_trial(route, reason, alternatives)


func confirming_teams() -> bool:
	return _party.teams.confirming()


func confirming_exchange(key: String) -> bool:
	return _party.visible and _party._pending and _party._offer.has("transfer") \
		and not key.is_empty() and _party._offer.get("key") == key


func receive_teams(op: String, data: Dictionary) -> void:
	if op == "opening" and not _opening_request.is_empty():
		_receive_opening(data)
		return
	_party.teams.receive(op, data)


func _request_opening(destination: String, retry := {}) -> bool:
	if not _opening_enabled or not _can_depart() or _stale or _party.slots.size() != 5:
		return false
	var route: Dictionary = _routes[_selected]
	var current := _personal_opening()
	if current.has("slots") and current.get("hero_ids") == _party.members() and not RepeatPaths.targets(current).is_empty():
		return false
	_opening_request = {"pair":selection(),"key":route.key,"slots":_party.slots.duplicate(),"destination":destination,"retry":retry.duplicate(true)}
	_pending = true
	_refresh()
	party_requested.emit({"op":"opening","key":route.key,"slots":_party.slots.duplicate()})
	return true


func _receive_opening(data: Dictionary) -> void:
	var expected := _opening_request
	_opening_request = {}
	_pending = false
	_refresh()
	if expected.destination == "pair":
		_receive_pair(expected.option, data)
		return
	if expected.destination == "alternative":
		_receive_repeat_path(expected.option, data)
		return
	if _stale or selection() != expected.pair or _party.slots != expected.slots or _routes[_selected].key != expected.key:
		_status("Изменились условия похода. Проверьте строй.",true)
		_focus_selection()
		return
	var route: Dictionary = _routes[_selected]
	if data.get("route_id") != route.id or data.get("difficulty") != route.difficulty or data.get("slots") != expected.slots or data.get("hero_ids") != _party.members() or not data.get("opening") is Array or (expected.destination in ["remaining","group"] and RepeatPaths.targets(data).is_empty()):
		_status("Прогноз не совпадает с выбранными местами. Проверьте отряд.",true)
		_focus_selection()
		return
	var entries: Array = route.get("openings",[])
	entries.push_front(data)
	route.openings = entries
	_show_opening(route)
	if expected.destination == "group":
		%Company.grab_focus()
	elif expected.destination == "remaining":
		_show_remaining(expected.retry)
	elif expected.destination == "repeat":
		_open_repeat_panel()
	else:
		_show_forecast()


func _open_party(hero_id := "") -> void:
	if _pending or _closing or _sheet.visible or not %Company.visible:
		return
	if _refresh_before("party"):
		return
	$Page.hide()
	_trial_route()
	_party.open(hero_id)


func _return_from_party() -> void:
	_party_query = {}
	_party.quick_return = false
	_check_group()
	if not _party.retry_problem.is_empty():
		_message = _party.retry_problem
	elif _retrying:
		_message = _retry_message(_routes[_selected])
	_status(_message)
	$Page.show()
	_show_party()
	_show_opening(_routes[_selected])
	_refresh()
	_choice_notice()
	if _resume_place.x >= 0:
		var pair := _resume_place
		var comparing := _resume_comparison
		_resume_comparison = {}
		_resume_place = Vector2i(-1,-1)
		if not comparing.is_empty():
			var indices := _task_indices(comparing.items)
			if (not _stale and indices.size() == 2 and comparing.campaign == _party._snapshot.get("campaign_id")
					and comparing.revision == _party._snapshot.get("revision")
					and _order.is_empty() and _workshop.is_empty()):
				_reading_source = comparing.journal
				_show_places(indices[0],comparing.inspection)
				if _places.compare.is_visible_in_tree():
					_places.toggle_tasks(comparing)
					_places.edit.grab_focus()
					return
				_places.clear()
				_reading_source = false
			_status("Сравнение изменилось. Выберите задачи и вещи заново.",true)
			_back.grab_focus()
			return
		for i in _routes.size():
			if not _stale and _routes[i].unlocked and Navigator.pair(_routes[i]) == pair:
				_show_places(i)
				if _places.edit.is_visible_in_tree():
					_places.edit.grab_focus()
					return
	if not _tracked.key.is_empty() and _order.is_empty() and _request_opening("group"):
		return
	if (_adjusting or _chapter.visible) and not _depart.disabled:
		_depart.grab_focus()
	else:
		%Company.grab_focus()


func show_error(text: String) -> void:
	var from_shift: bool = _intent.has("shift") or _places._context.has("shift")
	if from_shift:
		_places.clear()
		_reading_source = false
	if _opening_request.get("destination") in ["alternative","pair"] and _repeat.visible:
		_opening_request = {}
		_pending = false
		_repeat.describe_path({}, text)
		return
	_opening_request = {}
	if _comparison.visible:
		_comparison.receive({}, text)
		return
	_order_command = {}
	_order_request = {}
	_order_return = false
	if _preset.visible:
		_preset.show_error(text)
		return
	_intent = {}
	_reopen = ""
	_price_return = {}
	if _party.visible:
		_party.show_error(text)
		return
	if not is_node_ready():
		await ready
	_search_sheet = false
	_sheet.hide()
	var restore := _editing
	_editing = -1
	_restore_rates()
	var retry := _pending
	_pending = false
	_closing = false
	_refresh()
	_status(text, true)
	if (from_shift or not _separate.is_empty()) and is_visible_in_tree():
		# На странице остался исходный путь, а подтверждали другой.
		_back.grab_focus()
	elif restore >= 0 and is_visible_in_tree():
		(_speed if _speed.visible else _rates[restore]).grab_focus()
	elif retry and is_visible_in_tree() and not _depart.disabled:
		_depart.grab_focus()
	else:
		_focus_selection()


func _select(index: int) -> void:
	_selected = index
	_check_group()
	_chapter_layout()
	_nav.present([] if _chapter.visible else _routes, index)
	var route: Dictionary = _routes[index] if not _routes.is_empty() else {}
	var indices: Array = _chapter.indices if _chapter.visible else Navigator.page(_routes, index)
	var paired: bool = not _chapter.visible and indices.size() == 2 and indices.any(func(i): return Navigator.ordered(_routes[i]))
	_comparison_note.visible = not _chapter.visible and (Navigator.approach(route) or paired) and indices.size() == 2
	if paired:
		var harder: Dictionary = _routes[indices[1]] if Navigator.ordered(_routes[indices[1]]) else _routes[indices[0]]
		_comparison_note.text = "Обычная → Свита\nПервые два зала одинаковы."
		if not harder.unlocked:
			_comparison_note.text += "\n\n" + harder.locked_reason
		else:
			var chances := PackedStringArray()
			for item in harder.loot:
				chances.append(item.chance)
			_comparison_note.text += "\n\n" + harder.danger
			if not chances.is_empty():
				_comparison_note.text += "\n\nСвита · " + " / ".join(chances)
			_comparison_note.text += "\nПовтор после победы со свитой."
	elif _comparison_note.visible:
		var gates := PackedStringArray()
		for row in _routes:
			if row.unlocked and int(row.id) in [4, 7] and int(row.difficulty) == 0:
				gates.append(("✓ " if row.cleared else "") + row.title)
		_comparison_note.text = "Две победы на обычной сложности\n%s\nЗаказы не нужны" % " + ".join(gates)
		if route.unlocked:
			_comparison_note.text += "\n\nУ воды · прикройте тыл от обхода.\nУ мастерских · два удара разом\nпо переднему ряду.\n\nПосле щита в последнем зале\nвозможен тяжёлый замах."
	# Сначала передаём картины новой странице. Несколько строк могут делить один оригинал.
	for slot in indices.size():
		var i: int = indices[slot]
		var row: Dictionary = _routes[i]
		var picture := Atlas.preview(int(row.get("scene_id", row.id)))
		_cards[i].configure(row, picture, $Page/Title.get_theme_font(&"font"))
		var x := 40 + (3 - indices.size()) * 204 + slot * 408
		_cards[i].position = Vector2(40 + slot * 816 if _comparison_note.visible else x, 86)
		if _chapter.visible:
			_cards[i].position.x = _chapter.x_for(i)
			_cards[i].get_node("Record").text = "За победу · " + str(row.get("reward", ""))
			_cards[i].get_node("Detail").text = str(row.get("danger", "")).replace(" ед. урона", "\u00a0ед.\u00a0урона")
			_cards[i].tooltip_text = "%s\n%s\n%s" % [row.title, row.get("reward", ""), row.get("danger", "")]
			_cards[i].accessibility_name = _cards[i].tooltip_text
		_cards[i].show()
	for i in _cards.size():
		if i not in indices:
			_cards[i].clear_picture()
	if not _tempo.is_empty() and not route.is_empty():
		var kind := "Пройденное" if route.cleared else "Новое"
		if not _live and route.active and route.get("run") is Dictionary:
			var status := "Пауза · затем" if route.run.paused else "В пути"
			$Page/Tempo/Summary.text = "%s ×%d" % [status, int(route.run.speed)]
		else:
			$Page/Tempo/Summary.text = "%s · старт ×%d" % [kind, int(route.start_speed)]
	%Goal.text = route.get("goal", "")
	if not str(route.get("locked_reason", "")).is_empty():
		%Goal.text = route.locked_reason
	elif route.has("repeat_reason"):
		%Goal.text += "\nПовтор · " + ("доступен" if route.repeat_reason.is_empty() else route.repeat_reason)
	%Reward.text = route.get("reward", "")
	_show_opening(route)
	%LootNote.text = route.get("loot_note", "")
	var marked := _goal_index(route)
	if marked >= 0:
		var item: Dictionary = route.loot[marked]
		%LootNote.text = "Защита от авторазбора · %s · %s" % [item.name, item.chance]
	elif route.get("run") is Dictionary and route.run.get("goal_selected", false):
		%LootNote.text = "Цель похода защищена от авторазбора."
	if not _set_target.is_empty():
		if marked < 0:
			%LootNote.text = _set_target.reason if not _set_target.reason.is_empty() else "Выбран другой источник. Esc — к выбору цели набора."
		else:
			%LootNote.text += "\n%s · набор %d · первая находка закрепится %s" % [_set_target.hero, int(_set_target.preset) + 1, "и завершит повтор" if _set_target.get("stop", true) else "без остановки повтора"]
	%LootNote.visible = not %LootNote.text.is_empty()
	_details.scroll_vertical = 0
	_refresh()
	_status(_retry_message(route) if _retrying else _message)
	_choice_notice()


func _show_opening(route: Dictionary) -> void:
	for icon in _risk_icons:
		icon.hide()
	$Page/DangerTitle.text = "ОПАСНОСТЬ"
	%Danger.text = route.get("danger", "")
	if route.get("openings", []).is_empty() or not route.unlocked:
		return
	var team := _party.members()
	if _stale or not _party.retry_problem.is_empty() or team.is_empty():
		%Danger.text += "\nУточните состав для прогноза."
		return
	var entry := _personal_opening(route)
	if entry.get("opening") is Array:
		var lines := PackedStringArray(["После первых мощных ударов", ", ".join(_party.member_names())])
		if int(route.id) == 2:
			lines.append("Пять целей · остаток здоровья по номерам")
		for room in entry.opening:
			if not room is Dictionary or not room.has_all(["room","targets","shield"]):
				continue
			lines.append("Зал %d · осталось целей %d · щит %d" % [int(room.room), int(room.targets), int(room.shield)])
			if int(route.id) == 2 and room.get("remaining", []).size() == 5:
				var hp := PackedStringArray()
				for target in room.remaining:
					hp.append("№%d · %d" % [int(target.id), int(target.hp)])
				lines.append("   ".join(hp))
			if Navigator.ordered(route) and int(room.room) == 3:
				for target in room.get("remaining", []):
					if int(target.id) == 1:
						lines.append("Предводитель · здоровье %d · щит %d" % [int(target.hp), int(target.shield)])
			if room.get("risk") is Dictionary and room.risk.has_all(["front","back","heavy"]):
				var first := Navigator.first_threat(room)
				if not first.is_empty():
					lines.append(first)
				var risk: Dictionary = room.risk
				lines.append("Перед %d · обход %d · тяжёлый %d" % [risk.front, risk.back, risk.heavy])
		if entry.opening.any(func(row): return row is Dictionary and row.get("risk") is Dictionary):
			$Page/DangerTitle.text = "РИСК РЯДОВ"
			for icon in _risk_icons:
				icon.show()
			lines.append("Урон первых замахов до защиты и прерываний. Обход бьёт по тылу, без тыла — по герою с наименьшим здоровьем. Тяжёлый удар — по герою с наибольшим.")
		if Navigator.approach(route):
			lines.append("В финале первый удар совпадает с залпом на шаге 16. Даже если залп снимет последнюю цель, удар пройдёт до учёта защиты.")
		if not %Danger.text.is_empty():
			lines.append(%Danger.text)
		%Danger.text = "\n".join(lines)
		return
	%Danger.text += "\nДля этого состава нет прогноза."


func _status(text: String, error: bool = false) -> void:
	if not error and _needs_trainee():
		var who := "№" + _training_hero
		for hero in _company.get("heroes", []):
			if hero.id == _training_hero:
				who = hero.name
				break
		text = "Для обучения добавьте героя в «Отряд» · %s. Esc — к развитию." % who
		error = true
	%Message.text = text
	%Message.visible = not text.is_empty()
	%Message.add_theme_color_override(&"font_color", Color("#ffb299") if error else Color("#dee9df"))
	$Page/Notice/Lines.move_child(%Message, 0 if error else 1)
	_notice.scroll_vertical = 0


func _choice_notice() -> void:
	var lines := PackedStringArray()
	if not _order_notice.is_empty():
		lines.append(_order_notice)
	if not _goal.is_empty() and not _routes.is_empty() and _goal_index(_routes[_selected]) < 0:
		lines.append("Защита не действует · другой путь или сложность." if _goal.route != selection() else "Добыча изменилась · выберите цель заново.")
	if lines.is_empty():
		return
	var note := " ".join(lines)
	_status(note,true)
	if _chapter.visible and not _depart.disabled:
		_chapter.state.text = note
		_chapter.state.tooltip_text = note


func _mark_goal(index: int) -> void:
	if not _set_target.is_empty():
		_reopen = "clear"
		_changed_goal = true
		_goal = {}
		_retry_reason = ""
		_pending = true
		_refresh()
		party_requested.emit({"op":"map"})
		return
	var route: Dictionary = _routes[_selected]
	_goal = {} if index < 0 else _identity(route, index)
	_changed_goal = true
	_retry_reason = ""
	_select(_selected)


func _identity(route: Dictionary, index: int) -> Dictionary:
	# Ключ живёт только до следующего ответа карты. Не переносим его в цель.
	var item: Dictionary = route.loot[index].duplicate()
	item.erase("goal_key")
	item.erase("normal_percent")
	item.erase("alternatives")
	return {"route":Navigator.pair(route), "version":route.get("grant_version", 1),
		"index":index, "item":item}


func _goal_index(route: Dictionary) -> int:
	if _goal.is_empty() or _active >= 0 or _goal.index >= route.get("loot", []).size():
		return -1
	var index: int = _goal.index
	if str(route.loot[index].get("goal_key", "")).is_empty():
		return -1
	return index if _goal == _identity(route, index) else -1


func inspect_search(trip: Dictionary, offer: Variant, home: Dictionary) -> bool:
	if _pending or _closing or _stale or _retrying or _active >= 0 or not _set_target.is_empty() or not _goal.is_empty() or not _order.is_empty():
		return false
	if _selected < 0 or _selected >= _routes.size() or _loot.disabled or _sheet.visible or _party.visible:
		return false
	var index := preload("res://r02/map/source_trip.gd").search_index(trip,offer,home,_routes[_selected])
	if index < 0 or index >= _sheet._rows.size():
		return false
	_open_loot()
	if not _sheet.visible:
		return false
	_search_sheet = true
	_sheet._rows[index].grab_focus()
	return true


func _open_loot() -> void:
	if not is_visible_in_tree() or _sheet.visible or _loot.disabled:
		return
	if _refresh_before("loot"):
		return
	_sheet.open(_routes[_selected], _goal_index(_routes[_selected]), not _set_target.is_empty(),
		_can_choose_task() and not _repeat.visible and not _party.teams.visible and not _map_focus.is_empty())
	_refresh()


func _return_to_map() -> void:
	_search_sheet = false
	_sheet.hide()
	_refresh()
	if is_visible_in_tree() and not _pending:
		_loot.grab_focus()


func _needs_trainee() -> bool:
	return not _training_hero.is_empty() and _active < 0 and _training_hero not in _party.slots


func _can_depart() -> bool:
	if _needs_trainee():
		return false
	if _party.visible or _sheet.visible or _pending or _closing or _routes.is_empty():
		return false
	var route: Dictionary = _routes[_selected]
	if not _party.retry_problem.is_empty():
		return false
	if not _set_target.is_empty() and _goal_index(route) < 0:
		return false
	if %Company.visible and _active < 0 and _party.slots.size() == 5 and _party.members().is_empty():
		return false
	return route.unlocked and not route.key.is_empty() and (_active < 0 or _active == _selected)


func _refresh() -> void:
	var order: Array[Button] = []
	var blocked := _pending or _closing or _sheet.visible or _party.visible
	for i in _cards.size():
		var card := _cards[i]
		card.mark(i == _selected)
		card.disabled = blocked
		if i == _selected and card.visible and not card.disabled:
			order.append(card)
	_loot.disabled = blocked or _routes.is_empty() or _routes[_selected].get("loot", []).is_empty()
	_loot.mouse_default_cursor_shape = CURSOR_ARROW if _loot.disabled else CURSOR_POINTING_HAND
	_depart.text = "Продолжить" if _active == _selected else "Отправиться"
	_background.visible = _live and _active < 0 and not _repeat_enabled
	_modes.visible = _live and _active < 0 and _repeat_enabled
	_depart.position.x = 874 if _background.visible else 976
	_depart.size.x = 202 if _background.visible else 264
	_notice.size.x = 370 if _background.visible else 468
	if (_background.visible or _modes.visible) and not _routes.is_empty():
		_depart.text = "В поход ×%d" % int(_routes[_selected].start_speed)
	if _modes.visible:
		_depart.position.x = 958
		_depart.size.x = 212
		_notice.size.x = 458
	_depart.disabled = not _can_depart()
	_modes.disabled = blocked or _routes.is_empty() or _needs_trainee()
	_modes.get_popup().set_item_disabled(0, _depart.disabled)
	var popup := _modes.get_popup()
	if _saved.is_empty() or not _remember.visible:
		if popup.item_count > 2:
			popup.remove_item(2)
	elif popup.item_count == 2:
		popup.add_item("Открыть связку", 2)
	_remember.disabled = _depart.disabled
	if not _order.is_empty() and (_order_route != selection() or _order_slots != _party.slots):
		_order_notice = "Заказ снят · изменился путь или сложность." if _order_route != selection() else "Заказ снят · изменился строй."
		_order = {}
	_order_button.visible = _orders_enabled and selection() in [Vector2i(4, 0), Vector2i(7, 0)] and _active < 0
	$Page/GoalTitle.visible = not _chapter.visible and not _order_button.visible
	_order_button.position = Vector2(40, 89) if _chapter.visible else Vector2(62, 443)
	_order_button.text = _order.get("caption", "Заказ гильдии · без заказа")
	_order_button.tooltip_text = _order.get("risk", "Условия заказа и награда за него")
	_order_button.disabled = _depart.disabled
	if _order_button.visible and not _order_button.disabled:
		order.append(_order_button)
	if _remember.visible and not _remember.disabled:
		order.append(_remember)
	_background.disabled = _depart.disabled or not _background.visible
	_depart.mouse_default_cursor_shape = CURSOR_ARROW if _depart.disabled else CURSOR_POINTING_HAND
	_back.disabled = _closing or _sheet.visible or _pending
	order.append_array(_nav.controls(blocked))
	%Company.disabled = blocked
	_single_choice(blocked)
	_refresh_chapter(blocked)
	if %Company.visible and not blocked:
		order.append(%Company)
		if _single.visible:
			order.append(_single)
	if not _loot.disabled:
		order.append(_loot)
	for button in _rates:
		button.disabled = blocked or _tempo.is_empty()
		if not button.disabled:
			order.append(button)
	if not _depart.disabled:
		order.append(_depart)
	if not _background.disabled:
		order.append(_background)
	if _modes.visible and not _modes.disabled:
		order.append(_modes)
	if not _back.disabled:
		order.append(_back)
	for i in order.size():
		order[i].focus_next = order[i].get_path_to(order[(i + 1) % order.size()])
		order[i].focus_previous = order[i].get_path_to(order[i - 1])


func _focus_selection() -> void:
	if not is_visible_in_tree() or _closing or _pending or _party.visible:
		return
	if _sheet.visible:
		_sheet.focus_current()
	elif _needs_trainee() and %Company.visible:
		%Company.grab_focus()
	elif _routes.is_empty():
		_back.grab_focus()
	else:
		_cards[_selected].grab_focus()


func _inspect(index: int) -> void:
	if not _sheet.visible and not _pending and not _closing and index != _selected and index < _routes.size():
		_select(index)


func _pick(index: int) -> void:
	if _sheet.visible or _pending or _closing or index >= _routes.size():
		return
	_inspect(index)
	if not _depart.disabled:
		_depart.grab_focus()
	elif _chapter.visible:
		%Company.grab_focus()
	elif not _loot.disabled:
		_loot.grab_focus()
	else:
		_focus_selection()


func _edit_plan() -> void:
	if not _remember.visible or _remember.disabled or _refresh_before("remember"):
		return
	_show_plan({}, "")


func _show_plan(review: Dictionary, message: String) -> void:
	var route: Dictionary = _routes[_selected]
	var index := _goal_index(route)
	var key: String = route.key if index < 0 else route.loot[index].goal_key
	var target := _set_target
	var team := _party.slots
	if not review.is_empty():
		key = review.goal_key
		team = review.slots
		target = review.target if review.get("target") is Dictionary else {}
	$Page.hide()
	_review_stale = false
	_preset.open(route, _company, team, key, target, review, message, not _saved.is_empty())


func refresh_queued_plan() -> void:
	party_requested.emit({"op":"preset_open"})


func _preset_request(request: Dictionary) -> void:
	if request.op == "preset_depart" and not _training_hero.is_empty() and _training_hero not in _saved.get("slots", []):
		_preset.show_error("В связке нет героя для обучения. Вернитесь к отряду.")
	elif request.op == "preset_depart" and _review_stale:
		refresh_queued_plan()
	else:
		party_requested.emit(request)


func _preset_closed() -> void:
	$Page.show()
	_refresh()
	if not _remember.disabled:
		_remember.grab_focus()
	else:
		_focus_selection()


func inspect_escort(origin: Dictionary, retry: Dictionary) -> bool:
	if (_stale or _pending or _closing or not _retrying or _retry_attempt != origin.attempt_id
			or not _orders_enabled or _order_button.disabled or not _order_button.is_visible_in_tree()
			or not _order.is_empty() or not _set_target.is_empty() or _party.slots != origin.slots
			or _party._snapshot.get("campaign_id") != origin.campaign_id or _party._snapshot.get("revision") != origin.revision
			or retry.get("reason") != "" or not retry.get("goal_key") is String or _routes.is_empty()):
		return false
	var route: Dictionary = _routes[_selected]
	var index := _goal_index(route)
	if (route.id != origin.route_id or route.difficulty != origin.difficulty
			or route.get("grant_version") != origin.grant_version
			or retry.goal_key != (route.loot[index].goal_key if index >= 0 else "")):
		return false
	_order_return = true
	_open_orders()
	return _pending


func _open_orders() -> void:
	if _order_button.disabled or not _order_button.visible or _refresh_before("orders"):
		return
	var route: Dictionary = _routes[_selected]
	var index := _goal_index(route)
	_query_orders(route.key if index < 0 else route.loot[index].goal_key, {})


func _query_orders(key: String, command: Dictionary) -> void:
	_order_request = {"key":key,"slots":_party.slots.duplicate(),"pair":selection(),
		"revision":_party._snapshot.get("revision"),"campaign":_party._snapshot.get("campaign_id"),
		"version":_routes[_selected].get("grant_version")}
	_order_command = command
	_pending = true
	_refresh()
	var request := {"op":"orders", "key":key, "slots":_party.slots.duplicate(),
		"repeat":command.get("repeat", false), "away":command.get("away", false)}
	if _order_request.revision is String and not _order_request.revision.is_empty():
		request.revision = _order_request.revision
	if command.has("until_personal"):
		request.until_personal = command.until_personal
	if command.has("until_focus"):
		request.until_focus = command.until_focus
	party_requested.emit(request)


func _same_order_request() -> bool:
	if _stale or _order_request.is_empty() or _routes.is_empty() or selection() != _order_request.pair:
		return false
	var route: Dictionary = _routes[_selected]
	var index := _goal_index(route)
	var key: String = route.key if index < 0 else route.loot[index].goal_key
	return (_order_request.key == key and not key.is_empty() and _order_request.slots == _party.slots
		and _party.slots.size() == 5 and _order_request.version == route.get("grant_version")
		and _order_request.campaign == _party._snapshot.get("campaign_id")
		and _order_request.revision == _party._snapshot.get("revision"))


func receive_orders(view: Dictionary) -> void:
	var command := _order_command
	_order_command = {}
	_pending = false
	_refresh()
	if not _same_order_request() or view.get("key") != _order_request.key or not view.get("orders") is Array:
		show_error("Условия изменились. Проверьте заказ ещё раз.")
		return
	var keys := []
	var targets := []
	for row in view.orders:
		if (not row is Dictionary or not row.has_all(["id","key","protected_hero_id","allowed","risk","plan","alloy","reason"])
				or not row.key is String or (row.id == "escort" and (row.protected_hero_id == ""
				or _party.slots.count(row.protected_hero_id) != 1))):
			show_error("Участники заказа изменились. Проверьте строй заново.")
			return
		keys.append(row.key)
		targets.append([row.id,row.protected_hero_id])
	if command.is_empty():
		if _order_return and not view.orders.any(func(row):
			return (row.id == "escort" and row.allowed == true and not row.key.is_empty()
				and keys.count(row.key) == 1 and targets.count([row.id,row.protected_hero_id]) == 1)):
			show_error("Охрана для этого строя сейчас недоступна.")
			return
		$Page.hide()
		_orders.open(view.orders, _company.heroes, _routes[_selected])
		return
	var checked := _order_request
	_order_request = {}
	for row in view.orders:
		if row.id == _order.get("id") and row.protected_hero_id == _order.protected_hero_id:
			if (command.slots != checked.slots or command.key != checked.key or row.allowed != true
					or row.key.is_empty() or keys.count(row.key) != 1 or targets.count([row.id,row.protected_hero_id]) != 1
					or row.risk != _order.risk or row.alloy != _order.alloy or row.plan != _order.plan):
				break
			command.order_key = row.key
			if checked.revision is String and not checked.revision.is_empty():
				command.revision = checked.revision
			_pending = true
			_refresh()
			party_requested.emit(command)
			return
	show_error("Заказ изменился. Выберите его заново или снимите.")


func _pick_order(row: Dictionary) -> void:
	if not _orders.visible or not _same_order_request():
		_orders.invalidate()
		return
	_order_return = false
	_order_notice = ""
	_order = row
	_order_slots = _party.slots.duplicate()
	_order_route = selection()
	_close_orders()
	_status(row.get("risk", "Без заказа"))
	if not _depart.disabled:
		_depart.grab_focus()


func _close_orders() -> void:
	_orders.hide()
	_order_request = {}
	$Page.show()
	if _order_return:
		_order_return = false
		_close()
		return
	_refresh()
	_order_button.grab_focus()


func _mode(id: int) -> void:
	if not _modes.visible or _modes.disabled or _repeat.visible or not is_visible_in_tree():
		return
	if id == 2:
		if _remember.visible and not _saved.is_empty():
			_pending = true
			_refresh()
			party_requested.emit({"op":"preset_open"})
		return
	if id == 0:
		_confirm(true)
		return
	if _refresh_before("repeat") or (_personal_enabled and _request_opening("repeat")):
		return
	_open_repeat_panel()


func _open_repeat_panel() -> void:
	var route: Dictionary = _routes[_selected]
	var group := _party.member_names()
	var allowed := _can_depart()
	$Page.hide()
	_repeat.open(route, group, _goal_index(route), allowed, _set_target.get("stop", true), _order, _research, _personal_goals())


func _personal_opening(route := {}) -> Dictionary:
	if _stale or not _party.retry_problem.is_empty() or _routes.is_empty():
		return {}
	if route.is_empty():
		route = _routes[_selected]
	var team := _party.members()
	if not route.unlocked or team.is_empty():
		return {}
	var legacy := {}
	var exact := false
	for entry in route.get("openings", []):
		if entry.has("slots"):
			exact = true
			if _party.slots.size() == 5 and entry.slots == _party.slots and Navigator.matches_team(route,entry.hero_ids,team):
				return entry
		elif Navigator.matches_team(route,entry.hero_ids,team):
			legacy = entry
	return {} if exact else legacy


func _personal_goals() -> Array:
	var result := []
	if _personal_enabled:
		var entry := _personal_opening()
		var excluded := not entry.has("personal_warnings") and Navigator.sweep_excluded(entry.get("opening", []))
		for hero in _company.get("heroes", []):
			if hero.id not in _party.slots or not hero.get("path") is Dictionary or hero.path.hero_id != hero.id:
				continue
			var seen := {}
			for data in Personal.paths(hero.path):
				for mark in data.milestones:
					if seen.has(mark.id):
						continue
					seen[mark.id] = true
					var skill: String = data.get("skill_title", "Прикрытие")
					if data.get("in_reserve", false):
						skill += " (резерв)"
					var person := "№%s · %s" % [hero.id,hero.name]
					var caption := "%s · %s · ур. %d/%d · %s %d/%d" % [person,
						Personal.title(mark), int(data.level), int(mark.level), skill, int(data.uses), int(mark.uses)]
					var reason: String = data.busy_reason if not data.busy_reason.is_empty() else mark.reason
					var warning := ""
					var badge := {}
					for alert in entry.get("personal_warnings", []):
						if alert.hero_id == hero.id and alert.id == mark.id and not alert.warning.is_empty():
							warning = "%s · прогноз · %s" % [person, alert.warning]
							if entry.get("slots") == _party.slots and entry.hero_ids == _party.members() and alert.get("skill") in ["cover","sweep"] and alert.get("missing_uses",0) > 0:
								badge = {"title":"№%s · %s %d/%d" % [hero.id, skill, int(data.uses), int(mark.uses)],
									"rooms":RepeatPaths.targets(entry)}
							break
					if excluded and not mark.get("sweep_warning", "").is_empty():
						warning = "%s · прогноз · %s" % [person, mark.sweep_warning]
					result.append({"caption":caption, "goal":{"hero_id":hero.id, "id":mark.id}, "reason":reason, "warning":warning, "badge":badge})
	return result


func open_remaining(expected: Dictionary, retry: Variant) -> void:
	if _stale or not retry is Dictionary or not _retrying or not _repeat_enabled or not _can_depart() or _active >= 0 or not _order.is_empty() or not _tracked.key.is_empty() or not Continuation.same_source(expected, retry, selection(), _party.slots):
		show_error("Серия или состав изменились. Откройте свежий итог.")
		return
	var personal: Variant = retry.continuation.get("personal")
	if _personal_enabled and personal is Dictionary and not personal.reached and _request_opening("remaining", retry):
		return
	_show_remaining(retry)


func _remaining_choices(retry: Dictionary) -> Array:
	var route: Dictionary = _routes[_selected]
	var options := Continuation.choices(retry, route, _personal_goals())
	var index := _goal_index(route)
	var loot: Variant = retry.continuation.get("loot")
	var revision: Variant = _party._snapshot.get("revision")
	if index < 0 or route.loot[index].goal_key != retry.goal_key or not revision is String:
		return options
	if not loot is Dictionary or loot.get("reached") != false or loot.get("available") != true or loot.get("reason") != "" or not loot.get("alternatives") is Array:
		return options
	var bound := not _set_target.is_empty()
	if bound and not Continuation.matches_target(_set_target,retry):
		return options
	if not bound and not str(loot.get("hero_id","")).is_empty():
		return options
	var others := LootSources.repeat_options(_routes,route,index,loot.alternatives,revision)
	if bound:
		for other in others:
			other.separate = true
			other.warning += "\nОткроется обычная карта. Для старта нужно отдельное подтверждение."
	if not others.is_empty():
		var original: Dictionary = options.back()
		original.caption = "Продолжить · %s · %d%% · %s" % [Navigator.titled(route),route.loot[index].percent,
			LootSources.terms(route.payout,route.get("risk"))]
		options.append_array(others)
	return options


func _show_remaining(retry: Dictionary) -> void:
	var route: Dictionary = _routes[_selected]
	var options := _remaining_choices(retry)
	if options.is_empty():
		show_error("Оставшихся условий нет.")
		return
	_remaining = retry.duplicate(true)
	_remaining_options = options.duplicate(true)
	$Page.hide()
	_repeat.open_remaining(route, _party.member_names(), retry.continuation, options)


func _repeat_choices() -> Array:
	if _stale or not _ordinary_draft or not _can_depart() or not _order.is_empty() or not _tracked.key.is_empty() or not _goal.is_empty() or not _set_target.is_empty():
		return []
	var goal := _repeat.personal_goal()
	if not _personal_goals().any(func(row): return row.goal == goal and row.reason.is_empty()):
		return []
	return RepeatPaths.choices(_routes, _selected, _party.slots, _party.members(), goal, _opening_enabled)


func _show_repeat_options() -> void:
	var options := _repeat_choices()
	var pair := _pair_option()
	if not pair.is_empty():
		options.push_front(pair)
	_repeat.show_paths(options)


func _pair_option(answer := {}) -> Dictionary:
	if (not _ordinary_draft or not _live or _retrying or _stale or not _opening_enabled or not _repeat_enabled
			or _active >= 0 or not _can_depart() or not _order.is_empty() or not _tracked.key.is_empty()
			or not _set_target.is_empty() or not _remaining.is_empty() or not _separate.is_empty()
			or _repeat._away.button_pressed or _party._stale or _party._pending or _party._locked):
		return {}
	var snapshot: Dictionary = _party._snapshot
	for field in ["campaign_id","revision"]:
		if not snapshot.get(field) is String or snapshot[field].is_empty():
			return {}
	var free := _party._free_ids()
	for id in _party.members():
		if id not in free:
			return {}
	var goal := _repeat.personal_goal()
	if goal.is_empty() or not _personal_goals().any(func(row): return row.goal == goal and row.reason.is_empty() and not row.warning.is_empty()):
		return {}
	var route: Dictionary = _routes[_selected]
	var index := _goal_index(route)
	if (not route.get("cleared",false) or not route.has("grant_version") or route.get("repeat_reason") != ""
			or not route.get("openings") is Array or (index < 0 and not _goal.is_empty())):
		return {}
	var key: String = route.key if index < 0 else route.loot[index].goal_key
	var trial := route.duplicate()
	if not answer.is_empty():
		trial.openings = [answer] + route.openings
	var formation := preload("res://r02/map/repeat_pair.gd").preview(trial,_party.slots,goal)
	if formation.is_empty():
		return {}
	return {"formation":formation,"slots":formation.slots,"rooms":formation.rooms,"goal":goal.duplicate(),
		"pair":selection(),"original":_party.slots.duplicate(),"version":route.grant_version,"origin":route.key,
		"key":key,"target":_goal.duplicate(true),"campaign":snapshot.campaign_id,"revision":snapshot.revision,
		"answer":answer}


func _receive_pair(expected: Dictionary, data: Dictionary) -> void:
	if not _repeat.visible:
		return
	if (expected != _pair_option() or data.get("route_id") != expected.pair.x
			or data.get("difficulty") != expected.pair.y or data.get("slots") != expected.slots
			or data.get("hero_ids") != expected.slots.slice(0,2) or not data.get("personal_warnings") is Array
			or RepeatPaths.targets(data).is_empty()):
		_repeat.describe_path({}, "Прогноз не совпал. Проверьте строй и рубеж.")
		return
	var option := _pair_option(data.duplicate(true))
	if option.is_empty() or option.rooms.is_empty():
		_repeat.describe_path({}, "Пара не подтверждена. Измените строй в разделе «Отряд».")
		return
	_display_pair(option,false)


func _display_pair(option: Dictionary, applied: bool) -> void:
	for hero: Dictionary in _company.heroes:
		if hero.id == option.formation.home_id:
			var home := hero.duplicate()
			home.party_ids = _party.members()
			_repeat.describe_pair(option,home,_map_focus,applied)
			return
	_repeat.describe_path({}, "Состав изменился. Проверьте отряд.")


func _inspect_repeat(option: Dictionary) -> void:
	if not _repeat.visible or _pending:
		return
	if option.has("formation"):
		if option != _pair_option(option.answer):
			_repeat.describe_path({}, "Условия изменились. Проверьте строй и рубеж.")
		elif not option.answer.is_empty():
			_display_pair(option,true)
		else:
			_repeat.checking(true)
			_pending = true
			_opening_request = {"destination":"pair","option":option}
			party_requested.emit({"op":"opening","key":option.key,"slots":option.slots.duplicate()})
		return
	if option not in _repeat_choices():
		_repeat.describe_path({}, "Условия изменились. Проверьте строй и рубеж.")
	elif option.rooms.is_empty():
		_repeat.checking(true)
		_pending = true
		_opening_request = {"destination":"alternative","option":option}
		party_requested.emit({"op":"opening","key":option.key,"slots":option.slots.duplicate()})
	else:
		_repeat.describe_path(option)


func _receive_repeat_path(option: Dictionary, data: Dictionary) -> void:
	if not _repeat.visible:
		return
	if option not in _repeat_choices() or data.get("route_id") != option.pair.x or data.get("difficulty") != option.pair.y or data.get("slots") != option.slots or data.get("hero_ids") != _party.members() or RepeatPaths.targets(data).is_empty():
		_repeat.describe_path({}, "Прогноз не совпал с путём или строем. Проверьте отряд.")
		return
	var route: Dictionary = _routes[option.index]
	var entries: Array = route.get("openings", [])
	entries.push_front(data)
	route.openings = entries
	for choice in _repeat_choices():
		if choice.index == option.index:
			_repeat.describe_path(choice)
			return
	_repeat.describe_path({}, "В каждом зале после залпа меньше двух целей.")


func _cancel_repeat() -> void:
	_dismiss_repeat()
	if _separate.get("review",false):
		_separate.review = false
		_close()


func _open_separate(source: Dictionary, choice: Dictionary, away: bool) -> void:
	var route: Dictionary = _routes[_selected]
	var option := choice.duplicate(true)
	option.erase("key")
	option.erase("separate")
	option.erase("warning")
	_separate = {"source":source.continuation.duplicate(true),"choice":option,
		"original":_identity(route,_goal_index(route)),"away":away,"review":false,"expired_key":choice.key}
	_reopen = "separate"
	_pending = true
	_refresh()
	party_requested.emit({"op":"map"})


func _fresh_separate() -> Dictionary:
	var source: Dictionary = _separate.source
	var choice: Dictionary = _separate.choice
	var item: Dictionary = _separate.original
	if _stale or not _repeat_enabled or not _can_depart() or not _set_target.is_empty() or not _order.is_empty() or not _tracked.key.is_empty():
		return {}
	if not _separate.get("detached",false) or _party._snapshot.get("revision") != choice.revision or _party.slots != source.slots or _retry_attempt != "":
		return {}
	if not _party._snapshot.get("reports",[]).any(func(row): return row.get("id") == source.assignment_id and row.get("attempt_id") == source.attempt_id and row.get("slots") == source.slots):
		return {}
	var route: Dictionary = _routes[_selected]
	if item.index >= route.loot.size() or _identity(route,item.index) != item:
		return {}
	for option in LootSources.repeat_options(_routes,route,item.index,[choice.link],choice.revision):
		var fresh: Dictionary = option.duplicate()
		fresh.erase("key")
		fresh.erase("warning")
		if fresh == choice and option.key != _separate.expired_key:
			return option
	return {}


func _review_separate() -> void:
	var option := _fresh_separate()
	if not option.is_empty():
		for route in _routes:
			if route.id == option.link.route_id and route.difficulty == option.link.difficulty:
				_separate.review = true
				_separate.key = option.key
				$Page.hide()
				_repeat.review_separate(route,_party.member_names(),int(option.link.index),_separate.away)
				return
	show_error("Условия изменились. Вернитесь к итогу и выберите путь заново.")


func _dismiss_repeat() -> void:
	_remaining = {}
	_remaining_options = []
	$Page.show()
	_modes.grab_focus()


func _start_repeat(away: bool, until_focus := "") -> void:
	if not _repeat.visible or not _repeat_enabled:
		return
	var source := _remaining
	var displayed := _remaining_options
	var choice := _repeat.preview
	if choice.has("formation"):
		if away or not _repeat._applied or choice != _pair_option(choice.answer) or not _party.prepare_group(choice.slots):
			_repeat.hide()
			_dismiss_repeat()
			show_error("Проверьте состав и личный рубеж заново.")
			return
		_repeat.hide()
		_dismiss_repeat()
		_confirm(true,true,false,until_focus,choice.goal,true,choice.revision)
		return
	var changed := not choice.is_empty() and choice not in _repeat_choices()
	_repeat.hide()
	_dismiss_repeat()
	if _separate.get("review",false):
		_separate.review = false
		var fresh := _fresh_separate()
		if fresh.is_empty() or fresh.key != _separate.key:
			show_error("Условия изменились. Откройте свежий итог.")
			return
		_pending = true
		_refresh()
		party_requested.emit(Continuation.departure(_separate.source,fresh,away))
		return
	if not source.is_empty():
		var route: Dictionary = _routes[_selected]
		var options := _remaining_choices(source)
		var index := _repeat.personal.selected - 1
		if not _can_depart() or _stale or options != displayed or not _order.is_empty() or not _tracked.key.is_empty() or not route.repeat_reason.is_empty() or index < 0 or index >= options.size() or not Continuation.same_source(source.continuation, source, selection(), _party.slots):
			show_error("Условия изменились. Откройте свежий итог.")
			return
		if options[index].get("separate",false):
			_open_separate(source,options[index],away)
			return
		var command := Continuation.departure(source.continuation, options[index], away)
		if command.is_empty() or options[index].goal != _repeat.personal_goal():
			show_error("Проверьте условие заново.")
			return
		_pending = true
		_refresh()
		party_requested.emit(command)
		return
	if changed:
		show_error("Условия изменились. Проверьте путь и личный рубеж заново.")
		return
	if not choice.is_empty():
		_choose_path(choice.index)
	_confirm(true, true, away, until_focus, _repeat.personal_goal(), not choice.is_empty())


func refresh_queued_departure() -> bool:
	return not _intent.is_empty() and _refresh_before("depart")


# Перевыпуск ключа, новый рекорд и чужой доход не меняют условий этой отправки.
func _departure_terms(route: Dictionary, background: bool) -> Dictionary:
	var payout: Dictionary = route.payout if route.get("payout") is Dictionary else {}
	return {"joint":Places.joint(_map_focus,route,_map_runs) if _tracked.key.is_empty() and _order.is_empty() else {},"speed":2 if background else int(route.get("start_speed", 1)),
		"grant":route.get("grant_version", 1), "gold":payout.get("gold"),
		"metal":payout.get("metal"), "xp":payout.get("xp")}


func _resume_departure(intent: Dictionary) -> void:
	if intent.get("alternative", false):
		_status("Поход завершён. Проверьте новый прогноз перед повтором.", true)
		_focus_selection()
		return
	var route: Dictionary = _routes[_selected]
	var index := _goal_index(route)
	if intent.get("order",{}) != _order:
		_status("Заказ изменился. Проверьте участника и подтвердите отправку заново.",true)
		_focus_selection()
		return
	if intent.get("tracked", false) != (not _tracked.key.is_empty()) or not _can_depart() or intent.pair != selection() or intent.slots != _party.slots or (
			intent.protected != (index >= 0)) or (intent.repeating and not route.repeat_reason.is_empty()):
		_status("Условия изменились. Проверьте отряд, цель и доступность повтора.", true)
		_focus_selection()
		return
	var terms := _departure_terms(route, intent.background)
	if intent.terms.get("joint",{}).is_empty():
		terms.joint = {}
	if terms != intent.terms:
		var reason := "Изменилась награда. Проверьте условия и подтвердите поход заново."
		if terms.joint != intent.terms.get("joint",{}):
			reason = "Общий прогноз изменился. Проверьте цель и второй отряд перед стартом."
		elif terms.speed != intent.terms.speed:
			reason = "Темп изменился с ×%d на ×%d. Подтвердите поход заново." % [intent.terms.speed, terms.speed]
		_status(reason, true)
		if _chapter.visible:
			_chapter.state.text = reason
			_chapter.state.tooltip_text = reason
		if intent.background:
			(_modes if _modes.visible else _background).grab_focus()
		else:
			_depart.grab_focus()
		return
	_confirm(intent.background, intent.repeating, intent.away, intent.until_focus, intent.personal)


func _confirm(background := false, repeating := false, away := false, until_focus := "", personal := {}, alternative := false, revision := "") -> void:
	if not is_visible_in_tree() or _repeat.visible or _orders.visible or not _can_depart():
		return
	if not _order.is_empty() and (_order_slots != _party.slots or _order_route != selection()):
		_refresh()
		_status("Проверьте заказ для нового строя и пути.",true)
		return
	var route: Dictionary = _routes[_selected]
	var index := _goal_index(route)
	if repeating and (not _repeat_enabled or not route.repeat_reason.is_empty() or _party.slots.size() != 5):
		return
	if not until_focus.is_empty() and (not repeating or _research.get("id") != until_focus or not _research.ready or _research.funded or _research.selected):
		_status("Цель или остаток изменились. Проверьте условия повтора.", true)
		return
	if not personal.is_empty() and (not repeating or not _personal_goals().any(func(row): return row.goal == personal and row.reason.is_empty())):
		_status("Личный рубеж или состав изменился. Проверьте условия повтора.", true)
		_focus_selection()
		return
	_intent = {"order":_order.duplicate(),"alternative":alternative, "terms":_departure_terms(route, background), "tracked":not _tracked.key.is_empty(), "personal":personal, "until_focus":until_focus, "pair":selection(), "slots":_party.slots.duplicate(), "protected":index >= 0,
		"background":background, "repeating":repeating, "away":away}
	if _refresh_before("depart"):
		return
	if index >= 0 and not repeating and _can_choose_task() and not _party.teams.visible and route.get("payout") is Dictionary and route.payout.get("check_salvage") == true:
		_intent.research = {"id":_map_focus.get("id"), "cost":_map_focus.get("cost")}
	var key: String = route.key if index < 0 else route.loot[index].goal_key
	_pending = true
	_refresh()
	if %Company.visible and _active < 0 and _party.slots.size() == 5:
		var command := {"op":"depart", "key":key, "slots":_party.slots.duplicate()}
		if not revision.is_empty():
			command.revision = revision
		if _tracking_enabled and not _tracked.key.is_empty() and _tracked.matches(selection(), _party.slots):
			command.group_key = _tracked.key
		if background:
			command.background = true
		if repeating:
			command["repeat"] = true
			command.away = away
			if not personal.is_empty():
				command.until_personal = personal
			if not until_focus.is_empty():
				command.until_focus = until_focus
		if not _order.is_empty():
			_query_orders(key, command)
		else:
			party_requested.emit(command)
	else:
		depart_requested.emit(key)


func _close() -> void:
	if _sheet.visible or _pending or _closing or not is_visible_in_tree():
		return
	_closing = true
	_refresh()
	close_requested.emit()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventKey:
		return
	if _places.visible:
		get_viewport().set_input_as_handled()
		_places.handle(event)
		return
	if _forecast.visible:
		if event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			_forecast.close()
		elif event.pressed and Navigation.details(event, _forecast.back, _forecast.body):
			get_viewport().set_input_as_handled()
		return
	if _comparison.visible:
		if _comparison._player.visible:
			_comparison._player.handle(event)
			return
		if event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			_comparison.leave()
		return
	if _orders.visible:
		if event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			_close_orders()
		return
	if _preset.visible:
		if event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			_preset.leave()
		return
	if _repeat.visible:
		if _repeat.personal.get_popup().visible or _repeat.paths.get_popup().visible:
			return
		if event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			_repeat.cancel()
		return
	if _modes.get_popup().visible or _speed.get_popup().visible:
		return
	if _party.visible:
		if event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			# Вложенные просмотры закрываются первыми. Кнопка «К карте» оставляет строй для отправки.
			var quick := _party.quick_return
			_party.leave()
			if quick and not _party.visible:
				_close()
		return
	if _sheet.visible:
		_sheet.handle_key(event)
		return
	var owner_control := get_viewport().gui_get_focus_owner()
	if _nav.handles(event, null):
		return
	if event.pressed and not _pending and not _closing and event.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_TAB]:
		var selected: Control = _cards[_selected] if not _routes.is_empty() else null
		var bottom := [_back, _more, _loot, _depart, _background, _modes]
		if _chapter.visible:
			Navigation.link([[_speed, _all_paths, _nav.watch], [_order_button], [selected], [%Company, _single, _free], bottom])
		else:
			Navigation.link([[%Company, _single, _rates[0], _rates[1], _remember], _nav.controls(false), [selected], [_order_button], bottom])
		if owner_control is Card and event.keycode in [KEY_LEFT, KEY_RIGHT]:
			get_viewport().set_input_as_handled()
			var indices: Array = _chapter.indices if _chapter.visible else Navigator.sequence(_routes)
			var pos := indices.find(_selected) + (1 if event.keycode == KEY_RIGHT else -1)
			if pos >= 0 and pos < indices.size():
				_navigate(indices[pos])
			return
		if _chapter.visible and owner_control is Card and event.keycode == KEY_DOWN:
			get_viewport().set_input_as_handled()
			if _free.visible:
				_free.grab_focus()
			elif _single.visible:
				_single.grab_focus()
			else:
				%Company.grab_focus()
			return
		if Navigation.move(owner_control, event.keycode):
			get_viewport().set_input_as_handled()
			return
	if owner_control in [_speed, _modes] and event.keycode != KEY_ESCAPE:
		return
	if _nav.handles(event, owner_control):
		return
	if owner_control is OptionButton and owner_control in _rates and event.keycode != KEY_ESCAPE:
		return
	for button in _rates:
		if button.get_popup().visible:
			return
	match event.keycode:
		KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER, KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_PAGEUP, KEY_PAGEDOWN:
			get_viewport().set_input_as_handled()
		_:
			return
	if _closing or not event.pressed or event.echo:
		return
	if event.keycode == KEY_ESCAPE:
		_close()
		return
	if _pending:
		return
	match event.keycode:
		KEY_LEFT, KEY_RIGHT:
			if not _routes.is_empty():
				var step := 1 if event.keycode == KEY_RIGHT else -1
				_nav.move(step)
		KEY_UP:
			_focus_selection()
		KEY_DOWN:
			if not _loot.disabled and owner_control is Card and owner_control in _cards:
				_loot.grab_focus()
			elif not _depart.disabled:
				_depart.grab_focus()
			else:
				_back.grab_focus()
		KEY_ENTER, KEY_KP_ENTER:
			if owner_control == _back:
				_close()
			elif owner_control in [_all_paths, _nav._browse]:
				_expand_paths()
			elif owner_control == _more:
				_open_forecast()
			elif owner_control == _free:
				_fill_party()
			elif owner_control == _order_button:
				_open_orders()
			elif owner_control == _remember:
				_edit_plan()
			elif owner_control == _single:
				_place_single()
			elif owner_control == %Company:
				_open_party()
			elif owner_control == _loot:
				_open_loot()
			elif owner_control == _background:
				_confirm(true)
			elif owner_control == _depart:
				_confirm()
			elif owner_control is Card and owner_control in _cards:
				_pick(_cards.find(owner_control))
			else:
				_focus_selection()
		KEY_PAGEUP, KEY_PAGEDOWN:
			var pane := _notice if event.shift_pressed else _details
			pane.scroll_vertical += 72 if event.keycode == KEY_PAGEDOWN else -72


func _style(button: Button, primary: bool) -> void:
	GuildUI.button(button, "primary" if primary else "secondary")


func _chapter_layout() -> void:
	var guided := _chapter.visible
	$Page/Title.text = _chapter.data.title if guided else "Карта"
	$Page/Title.size.x = 502 if guided else 88
	$Page/Title.clip_text = true
	$Page/Tempo.visible = not guided and not _tempo.is_empty()
	for node in [$Page/DangerTitle, $Page/RewardTitle, _details]:
		node.visible = not guided
	%Company.position = Vector2(40, 536) if guided else Vector2(212, 23)
	_single.position = Vector2(304, 536) if guided else Vector2(334, 23)
	if guided and _nav.watch.get_parent() == _nav:
		_nav.watch.reparent($Page, false)
		_nav.watch.position = Vector2(1050, 24)
		_nav.watch.size = Vector2(190, 48)
	elif not guided and _nav.watch.get_parent() != _nav:
		_nav.watch.reparent(_nav, false)


func _refresh_chapter(blocked: bool) -> void:
	_more.visible = not _routes.is_empty()
	_more.disabled = blocked
	_all_paths.visible = _chapter.visible
	_all_paths.disabled = blocked
	_speed.visible = _chapter.visible and not _tempo.is_empty()
	_speed.disabled = blocked
	_free.hide()
	_suggested = []
	if not _chapter.visible:
		return
	_nav.watch.disabled = blocked
	_chapter.describe(_company, _party.slots, _stale, _party._occupied)
	if _speed.visible:
		var cleared: bool = _routes[_selected].cleared
		_speed.select(_rates[int(cleared)].selected)
		_speed.tooltip_text = "Скорость для пройденных путей" if cleared else "Скорость для новых путей"
	if _stale or not _ordinary_draft or _retrying or _single.visible:
		return
	_suggested = _party.free_draft()
	if not _suggested.is_empty() and _suggested != _party.slots:
		_free.text = "Все свободные · %d" % (5 - _suggested.count(""))
		_free.tooltip_text = "Заполнить свободные места. Поход начнётся только после отправки."
		_free.disabled = blocked
		_free.show()


func _fill_party() -> void:
	if not _free.is_visible_in_tree() or _free.disabled or _pending or _closing or _stale:
		return
	if _suggested.is_empty() or _suggested != _party.free_draft() or not _party.prepare_group(_suggested):
		_refresh()
		_status("Состав изменился. Проверьте свободных героев.", true)
		%Company.grab_focus()
		return
	_return_from_party()


func _set_rate(index: int) -> void:
	if not _speed.is_visible_in_tree() or _speed.disabled or _pending or _closing:
		return
	var which := int(_routes[_selected].cleared)
	_rates[which].select(index)
	_change_tempo(index, which)


func _expand_paths() -> void:
	if _pending or _closing or _routes.is_empty() or _places.visible:
		return
	if not _all_paths.is_visible_in_tree() and not _nav.is_visible_in_tree():
		return
	if not _refresh_before("paths"):
		_show_places(_selected)


func _resume_prices() -> void:
	var saved := _price_return
	_price_return = {}
	for i in _routes.size():
		var route: Dictionary = _routes[i]
		if Navigator.pair(route) != saved.route or not route.unlocked:
			continue
		if _party._snapshot.get("campaign_id") != saved.campaign or route.get("grant_version") != saved.version:
			break
		var context := {}
		if saved.has("identity"):
			var item: Dictionary = saved.identity
			if (item.index >= route.loot.size() or _identity(route,item.index) != item
					or (not saved.journal and (route.key.is_empty() or route.loot[item.index].goal_key.is_empty()))):
				break
			context = {"inspect_pair":item.route,"inspect_index":item.index,"journal":saved.journal}
			if LootSources.compare(_routes,route,context).get("index") != item.index:
				break
		_show_places(i,context)
		_reading_source = saved.journal and _places.visible
		var control: Variant = saved.control
		if is_instance_valid(control) and control is Button and control.is_visible_in_tree() and not control.disabled and _places.is_ancestor_of(control):
			control.grab_focus()
		return
	_focus_selection()
	_status("Источник изменился. Сравните доступные пути заново.",true)


# Только осмотр. Выбор пути остаётся за обычной кнопкой карты.
func inspect_source(link: Dictionary) -> bool:
	if _pending or _closing or _stale or _places.visible or not _goal.is_empty() or not _order.is_empty():
		return false
	for i in _routes.size():
		var route: Dictionary = _routes[i]
		if route.id != link.get("route_id") or route.difficulty != link.get("difficulty") or not route.has("grant_version") or route.grant_version != link.get("grant_version"):
			continue
		var index: Variant = link.get("index")
		if not (index is int or index is float) or index < 0 or index >= route.loot.size() or int(index) != index:
			return false
		if not link.get("color") is String or route.loot[int(index)].get("color") != link.color:
			return false
		var context := {"inspect_pair":Navigator.pair(route),"inspect_index":int(index),"journal":true}
		if link.get("tasks") == true:
			if Places.TaskCompare.partner(_routes,i) < 0:
				return false
			_show_places(i,context)
			if not _places.compare.is_visible_in_tree():
				_places.clear()
				return false
			_places.toggle_tasks()
			_reading_source = _places.tasks.visible
			return _reading_source
		if LootSources.compare(_routes,route,context).get("index") != index:
			return false
		_show_places(i,context)
		_reading_source = _places.visible
		return _reading_source
	return false


func _metal_address() -> Dictionary:
	if (_stale or _pending or _closing or not _ordinary_draft or not _order.is_empty() or not _tracked.key.is_empty()
			or not _set_target.is_empty() or not _workshop.is_empty() or not _training_hero.is_empty()
			or not _map_focus.get("source") is Dictionary or not _map_focus.get("missing") is Dictionary):
		return {}
	var source: Dictionary = _map_focus.source
	if (source.get("kind") != "salvage" or not source.get("item_id") is String or source.item_id.is_empty()
			or not Places._positive_number(source.get("metal")) or _map_focus.missing.get("gold") != 0
			or not Places._positive_number(_map_focus.missing.get("metal")) or _map_focus.get("ready") != true
			or _map_focus.get("busy_reason") != "" or _map_focus.get("available") != false):
		return {}
	var home: Dictionary = _party._snapshot.duplicate()
	home.focus = _map_focus
	var address := preload("res://studio/guild_goal.gd").capture(home)
	if not address.is_empty():
		address.salvage = source.duplicate(true)
	return address


func _review_metal() -> void:
	if not _places.metal.is_visible_in_tree() or not metal_requested.has_connections():
		return
	var address := _metal_address()
	if address.is_empty() or address.salvage != _places._context.get("salvage"):
		return
	metal_requested.emit(address)


func _show_places(index: int, inspection := {}) -> void:
	$Page.move_child(_places,-1)
	_place_queries = {}
	_place_request = {}
	var context := {"workshop":_workshop,"focus":_map_focus,"runs":_map_runs,"slots":_party.slots.duplicate(),"members":_party.members()}
	context.merge(inspection)
	if not inspection.get("journal",false) and not inspection.has("tasks") and metal_requested.has_connections():
		context.salvage = _metal_address().get("salvage",{})
	if not _stale and _order.is_empty() and _workshop.is_empty():
		context.tasks = _can_choose_task()
		if _goal.is_empty() and _map_focus.is_empty() and _set_target.is_empty():
			context.note = _task_note
	if not _stale and not _goal.is_empty():
		for candidate in _routes:
			if candidate.unlocked and _goal_index(candidate) >= 0:
				context.protected_pair = Navigator.pair(candidate)
				context.protected_index = _goal.index
				break
	if not _tracked.key.is_empty():
		context.runs = []
	if _stale:
		context.stale = true
		context.focus = {}
		context.runs = []
	if _stale or not _party.retry_problem.is_empty():
		context.slots = []
	if not _order.is_empty():
		context.ordered_pair = _order_route
	_places.open(_routes,index,_edges,_party.members(),_party._snapshot,%Company.visible and not %Company.disabled,context)


func _shift_items(shift: Dictionary) -> Array:
	if not Reports.same_shift(_party._snapshot,shift) or not _can_choose_task() or not _goal.is_empty():
		return []
	var items := []
	var keys := []
	if not _company.get("slots") is Array or _company.slots.size() != 5:
		return []
	for link in shift.compare:
		for route in _routes:
			if route.id != link.route_id or route.difficulty != link.difficulty:
				continue
			var index := int(link.index)
			if (route.get("grant_version") != link.grant_version or not route.unlocked or route.get("active",false)
					or route.key.is_empty() or route.key in keys or index >= route.loot.size()):
				return []
			keys.append(route.key)
			var loot: Dictionary = route.loot[index]
			if loot.get("color") != link.color or loot.get("goal_key","").is_empty() or loot.goal_key in keys:
				return []
			keys.append(loot.goal_key)
			items.append(_identity(route,index))
			break
	return items if items.size() == 2 else []


func inspect_shift(shift: Dictionary) -> bool:
	var items := _shift_items(shift)
	if items.is_empty() or _places.visible:
		return false
	var indices := _task_indices(items)
	if indices.is_empty():
		return false
	_show_places(indices[0],{"shift":shift.duplicate(true),"tasks":true})
	_places.toggle_tasks({"items":items})
	if not _places.tasks.visible or _places.tasks.indices != indices:
		_places.clear()
		return false
	_reading_source = true
	return true


func _can_choose_task() -> bool:
	var home: Dictionary = _party._snapshot
	return (_ordinary_draft and not _retrying and not _stale and not _pending and not _closing
		and _active < 0 and _set_target.is_empty() and _tracked.key.is_empty() and _order.is_empty()
		and _training_hero.is_empty() and _workshop.is_empty() and _party.retry_problem.is_empty()
		and _party.slots.size() == 5 and not _party.members().is_empty()
		and home.get("campaign_id") is String and not home.campaign_id.is_empty()
		and home.get("revision") is String and not home.revision.is_empty())


func _choose_task(indices: Array, items: Array, side: int) -> void:
	if not _places.tasks.visible:
		return
	if not _can_choose_task() or _places._context.slots != _party.slots:
		if _places._context.has("shift"):
			show_error("Условия изменились. Откройте итоги заново.")
		return
	var home: Dictionary = _party._snapshot
	var identities := []
	for i in 2:
		identities.append(_identity(_routes[indices[i]],items[i]))
	_intent = {"campaign":home.campaign_id,"revision":home.revision,"slots":_party.slots.duplicate(),
		"side":side,"items":identities,"previous":_goal.duplicate(true)}
	if _places._context.has("shift"):
		_intent.shift = _places._context.shift
		_intent.company_slots = _company.slots.duplicate()
		if _shift_items(_intent.shift) != identities:
			show_error("Запись изменилась. Откройте итоги заново.")
			return
	_places.clear()
	_pending = true
	_reopen = "task"
	_refresh()
	party_requested.emit({"op":"map","refresh":true})


func _task_indices(items: Array) -> Array:
	var indices := []
	for identity in items:
		for i in _routes.size():
			var route: Dictionary = _routes[i]
			if Navigator.pair(route) != identity.route or identity.index >= route.loot.size():
				continue
			if route.unlocked and _identity(route,identity.index) == identity:
				indices.append(i)
			break
	if indices.size() != 2 or Places.TaskCompare.partner(_routes,indices[0]) != indices[1]:
		return []
	return indices


func _resume_task(intent: Dictionary) -> void:
	var home: Dictionary = _party._snapshot
	var same: bool = _can_choose_task() and home.campaign_id == intent.campaign and home.revision == intent.revision
	if intent.has("shift"):
		same = same and intent.company_slots == _company.get("slots") and intent.items == _shift_items(intent.shift)
	var indices := _task_indices(intent.items) if same and _party.slots == intent.slots and _goal == intent.previous else []
	if indices.size() == 2:
		var chosen: int = indices[intent.side]
		var row: Dictionary = _routes[chosen]
		var item: int = intent.items[intent.side].index
		if not row.get("active",false) and not row.key.is_empty() and not row.loot[item].goal_key.is_empty():
			if chosen not in _chapter.indices:
				_chapter.clear()
			_selected = chosen
			_mark_goal(item)
			_status("Цель выбрана · " + row.loot[item].name + ". Проверьте строй перед отправкой.")
			_loot.grab_focus()
			return
	_status("Условия изменились. Сравните задачи заново.",true)
	_back.grab_focus()


func _formation_route() -> Dictionary:
	if (not _opening_enabled or not _live or _closing or _pending or _stale or _active >= 0
			or not _party._formation.is_visible_in_tree() or _party._stale or _party._pending
			or not _party.retry_problem.is_empty() or not _order.is_empty() or _party.slots.size() != 5
			or _party.members().is_empty() or _selected < 0 or _selected >= _routes.size()):
		return {}
	var home: Dictionary = _party._snapshot
	for field in ["campaign_id","revision"]:
		if not home.get(field) is String or home[field].is_empty():
			return {}
	var route := _party_route()
	if (route.get("unlocked") != true or not route.get("key") is String or route.key.is_empty()
			or not route.has("grant_version") or not route.get("openings") is Array):
		return {}
	return route


func _inspect_party() -> void:
	var route := _formation_route()
	if route.is_empty():
		return
	var slots: Array = _party.slots.duplicate()
	for entry in route.openings:
		if entry is Dictionary and entry.get("slots") == slots:
			var comparing := not _resume_comparison.is_empty()
			var checked := comparing and not _task_source.is_empty() and _task_source == TaskOpening.source(_routes,_party._snapshot)
			var forecast := TaskOpening.forecast(route,slots,checked)
			if comparing and forecast.get("first_target",{}).get("hero_id") != _party.members().front():
				forecast = {}
			_party.show_threat(forecast)
			return
	if not _party_query.is_empty():
		return
	var request := {"op":"opening","key":route.key,"slots":slots}
	_party_query = {"request":request,"campaign":_party._snapshot.campaign_id,
		"revision":_party._snapshot.revision,"version":route.grant_version,"pair":Navigator.pair(route)}
	inspect_opening.emit(request)


func _party_answer(request: Dictionary, data: Dictionary) -> void:
	if not is_same(_party_query.get("request"),request):
		return
	var expected := _party_query
	_party_query = {}
	var route := _formation_route()
	if (route.is_empty() or route.key != request.key or Navigator.pair(route) != expected.pair
			or route.grant_version != expected.version or _party._snapshot.campaign_id != expected.campaign
			or _party._snapshot.revision != expected.revision):
		return
	# Пока шёл осмотр, разрешено менять места. Запрашиваем только последний строй.
	if request.slots != _party.slots:
		_inspect_party()
		return
	if (data.get("route_id") != route.id or data.get("difficulty") != route.difficulty
			or data.get("slots") != request.slots or data.get("hero_ids") != _party.members()
			or data.get("campaign_id",expected.campaign) != expected.campaign or data.get("revision",expected.revision) != expected.revision
			or data.get("key",request.key) != request.key or data.get("grant_version",expected.version) != expected.version
			or not data.get("opening") is Array or data.opening.is_empty()):
		return
	# Этот ответ увидит и обычная карта при закрытии редактора.
	for room in data.opening:
		if not room is Dictionary or not room.has_all(["room","targets","shield"]):
			return
		if room.get("risk") is Dictionary and not room.risk.has_all(["front","back","heavy"]):
			return
	route.openings.push_front(data)
	_inspect_party()


func _task_targets_available() -> bool:
	if (_task_source.is_empty() or not _can_choose_task() or _places._context.get("slots") != _party.slots
			or _task_source != TaskOpening.source(_routes,_party._snapshot)):
		return false
	for i in _places.tasks.indices:
		var row: Dictionary = _routes[i]
		if row.difficulty != 0 or _task_source.routes.get(int(row.id)) != row.key:
			return false
	return true


func _inspect_opening(index: int) -> void:
	if not _opening_enabled or _stale or not _places.visible or _places._context.slots.size() != 5 or _party.members().is_empty():
		return
	var route: Dictionary = _routes[index]
	var rows := [route,_places.normal_route(route)]
	if _places.tasks.visible:
		rows = [_routes[_places.tasks.indices[0]],_routes[_places.tasks.indices[1]]]
	for row: Dictionary in rows:
		if row.is_empty() or _places._context.get("ordered_pair") == Navigator.pair(row) or not row.unlocked or row.key.is_empty():
			continue
		if _places.tasks.visible:
			if not TaskOpening.forecast(row,_party.slots).is_empty():
				continue
		elif not row.get("risk") is Dictionary or Places._positive_number(row.risk.get("final_shield")) == 0 or _places.final_shield(row) >= 0:
			continue
		if not _place_request.is_empty():
			return
		if _place_queries.has(row.key):
			continue
		_place_queries[row.key] = true
		_place_request = {"op":"opening","key":row.key,"slots":_party.slots.duplicate()}
		inspect_opening.emit(_place_request)
		return


func inspected_opening(request: Dictionary, data: Dictionary) -> void:
	if _party.visible:
		_party_answer(request,data)
		return
	# Старый запрос может совпасть по содержимому после повторного открытия.
	if not is_same(request,_place_request):
		return
	_place_request = {}
	if _stale or not _places.visible or _party.slots != request.slots or _places._context.slots != request.slots:
		return
	var route: Dictionary = _routes[_places._selected]
	for row: Dictionary in _routes:
		if not row.unlocked or row.get("key") != request.key:
			continue
		if (data.get("route_id") == row.id and data.get("difficulty") == row.difficulty
				and data.get("slots") == request.slots and data.get("hero_ids") == _party.members()
				and data.get("opening") is Array and data.get("key",request.key) == request.key
				and data.get("grant_version",row.get("grant_version")) == row.get("grant_version")
				and data.get("campaign_id",_party._snapshot.get("campaign_id")) == _party._snapshot.get("campaign_id")
				and data.get("revision",_party._snapshot.get("revision")) == _party._snapshot.get("revision")):
			var entries: Array = row.get("openings",[])
			entries.push_front(data)
			row.openings = entries
			if _places.tasks.visible:
				_places.tasks.render(_routes,_party.slots)
			if row.key == route.key or row.key == _places.normal_route(route).get("key"):
				_places._show_facts(route)
		break
	_inspect_opening(_places._selected)


func _edit_places(pair: Vector2i, comparing := false) -> void:
	_resume_comparison = {}
	if comparing:
		var tasks = _places.tasks
		var items := []
		for side in 2:
			items.append(_identity(_routes[tasks.indices[side]],tasks.items[side]))
		var inspection := {}
		if _places._context.has("inspect_pair"):
			inspection = {"inspect_pair":_places._context.inspect_pair,"inspect_index":_places._context.inspect_index,"journal":true}
		_resume_comparison = {"campaign":_party._snapshot.get("campaign_id"),"revision":_party._snapshot.get("revision"),"items":items,
			"side":tasks.side,"journal":_reading_source,"inspection":inspection}
	_reading_source = false
	_resume_place = pair
	_open_party()


func _leave_places() -> void:
	if _reading_source and not _stale:
		_reading_source = false
		_close()
		return
	_reading_source = false
	if _all_paths.is_visible_in_tree():
		_all_paths.grab_focus()
	else:
		_nav._browse.grab_focus()


func _choose_path(index: int) -> void:
	_reading_source = false
	if _stale or index < 0 or index >= _routes.size() or not _routes[index].unlocked:
		_status("Карта изменилась. Проверьте отряд.", true)
		_focus_selection()
		return
	if index not in _chapter.indices:
		_chapter.clear()
	_select(index)
	if not _depart.disabled:
		_depart.grab_focus()
	elif %Company.visible:
		%Company.grab_focus()
	else:
		_focus_selection()


func _open_forecast() -> void:
	if not _more.is_visible_in_tree() or _more.disabled or _routes.is_empty():
		return
	if not _request_opening("forecast"):
		_show_forecast()


func _show_forecast() -> void:
	_forecast.open(_routes[_selected], %Goal.text, %Reward.text, %Danger.text)
