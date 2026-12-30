extends Control

const Faces := preload("res://actors/portraits/portraits.gd")
const GuildUI := preload("res://r02/insignia/interface.gd")
const ItemUI := preload("res://r02/gear/item_ui.gd")
const GearMenu := preload("gear_menu.gd")
const Nav := preload("res://studio/navigation.gd")
# Используем тот же подтверждённый снимок, что и выбор героя.
class GearPicker extends GearMenu.Opener:

	var portrait_data := {}
	var selected := -1

	func describe(hero: Dictionary) -> String:
		var description := "№%s · %s · ур. %s · атака %s · здоровье %s" % [
			hero.id, hero.name, hero.level, hero.attack, hero.health]
		if not hero.busy_reason.is_empty():
			description += " · " + hero.busy_reason
		return description

	func present(home: Dictionary) -> void:
		var roster: Array = home.get("heroes", [])
		portrait_data = {"revision":home.get("revision"), "hero_id":home.get("hero_id"), "heroes":roster, "yard":home.get("yard")}
		selected = -1
		for i in roster.size():
			var hero: Dictionary = roster[i]
			if hero.id != home.get("hero_id"): continue
			selected = i
			icon = Faces.get_portrait(int(hero.id)) if roster.size() == 1 else null
			tooltip_text = describe(hero)
			accessibility_name = "Выбор героя. " + tooltip_text
			break
		visible = selected >= 0
		fit_caption()

	func fit_caption() -> void:
		if selected < 0: return
		var hero: Dictionary = portrait_data.heroes[selected]
		var suffix := " · ур. %s" % hero.level
		var caption := Portrait.display_name(hero,portrait_data.heroes)
		var room := size.x - get_theme_stylebox("normal").get_minimum_size().x
		if icon != null: room -= get_theme_constant("icon_max_width")+4
		var face := get_theme_font("font")
		if face.get_string_size(caption+suffix,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x > room:
			caption = "№%s" % hero.id
		text = caption+suffix


var heroes := GearPicker.new()

signal collection_requested(source: Button)
signal close_requested()
signal retry_requested()
signal loadout_requested(request: Dictionary)
signal equip_requested(key: String)
signal unequip_requested(key: String)
signal trial_requested(key: String)
signal pin_requested(key: String, pinned: bool)
signal forge_requested(key: String)
signal page_requested(slot: int, index: int)

const Art := preload("res://r02/gear/art.gd")
const Row := preload("res://r02/gear/row.gd")
const Board := preload("res://r02/gear/board.gd")
const PAGE := 4
const Loadouts := preload("res://r02/gear/loadouts.gd")

var _sets := Loadouts.new()
var _live_focus: Control
var _collections: Button
var _open_sets: Button
var _loadouts: Array = []
var _return_index := -1
var _return_slot := 0

@onready var _board: Board = $Board
@onready var _bar: VScrollBar = $Board/Scroll
@onready var _notice: Label = $Board/Notice/Text
@onready var _stroke: ColorRect = $Board/Stroke
@onready var _delay: Timer = $Delay
var _slots: Array[Row] = []
var _rows: Array[Row] = []
const Portrait := preload("res://r02/progress/portrait.gd")
var _receipt := {}
var _review := preload("res://r02/gear/find_review.gd").new()
var _replaced := ""
var _revision := ""
var _settled_revision := ""
var _shortcut := {}
var _wearer := preload("res://r02/insignia/wearer.gd").new()
const FindTrip := preload("res://r02/gear/find_trip.gd")
var _retry: Button
var _origin := {}
var _options := {}
var _summary := Label.new()
var _problem := ""
var _back: Button
var _equip: Button
var _trial: Button
var _pin: Button
var _forge: Button
var _more: Button
var _prev: Button
var _next: Button
var _data: Array = []
var _slot := 0
var _stock := false
var _blank := false
var _indices: Array[int] = []
var _offsets: Array[int] = []
const Stock := preload("res://r02/gear/stock.gd")
var _catalog := Stock.new()
var _layout := preload("res://r02/gear/layout.gd").new()
const Choice := preload("res://r02/gear/choice.gd")
var _choice := Choice.new()
var _fitting := Choice.new()
var _fit_menu := GearMenu.Opener.new()
var _party: Array[Button] = []
var _rings: Array[Button] = []
var _inventory_tab: Button
var _compare_tab: Button
var _from_grid := false
# На широком экране стартовый фокус принадлежит первой вещи. Сам по себе
# он не означает, что при сужении окна человек уже листал сумку.
var _browsing := false
var _filter := GearMenu.Field.new("filter")
var _quality := GearMenu.Field.new("quality")
var _sort := GearMenu.Field.new("sort")
var _reset: Button
var _goal := GearMenu.Opener.new()
var _fit: Button
var _others: Button
var _undo: Button
var _hold: Button
var _fit_key := ""
var _undo_key := ""
var _offer := {}
var _confirmed := false
var _fit_result := ""
var _busy := ""
var _latest := {}
var _guard := preload("res://studio/loot.gd").new()
var _selected_id := ""
var _worn_id := ""
var _pending: Button
var _focus: Button
var _effect: Tween
var _compact := true
var _reduced_motion := false


func _enter_tree() -> void:
	GuildUI.apply(self)


func _ready() -> void:
	_indices.resize(Board.SLOTS.size())
	_offsets.resize(Board.SLOTS.size())
	add_child(_review)
	for i in Board.SLOTS.size():
		var place := Row.new()
		_setup(place, Rect2(0,0,89,63), _select_slot.bind(i))
		_slots.append(place)
	for i in maxi(Stock.NARROW_COUNT,Stock.WIDE_COUNT):
		var row := Row.new()
		_setup(row, Rect2(0,0,50,50), _select_visible.bind(i))
		_rows.append(row)
		row.mouse_entered.connect(_hover.bind(i))
		row.focus_entered.connect(_hover.bind(i))
	_setup(heroes,Rect2(),_hero_menu)
	heroes.hide()
	heroes.expand_icon = true
	ItemUI.style(heroes,"normal")
	heroes.reserve_arrow()
	heroes.clip_text = true
	heroes.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	heroes.add_theme_font_size_override("font_size",17)
	_collections = _action("Журнал", Rect2(), func(): collection_requested.emit(_collections))
	_collections.name = "Collections"
	_collections.tooltip_text = "Журнал комплектов"
	_collections.accessibility_name = _collections.tooltip_text
	_open_sets = _action("Наборы", Rect2(402, 20, 198, 50), _show_sets)
	_open_sets.hide()
	_sets.hide()
	add_child(_sets)
	_sets.requested.connect(loadout_requested.emit)
	_sets.closed.connect(_hide_sets)
	preload("res://studio/loot.gd").mount(self,_sets)
	for i in 3:
		_party.append(_action("",Rect2(),_switch.bind(i)))
	for i in 2:
		_rings.append(_action(Board.SLOTS[12+i],Rect2(),_choose_ring.bind(12+i)))
	_inventory_tab = _action("Сумка",Rect2(),_show_inventory.bind(true))
	_compare_tab = _action("Сравнение",Rect2(),_show_inventory.bind(false))
	for field: GearMenu.Field in [_filter,_quality,_sort]:
		_setup(field,Rect2(),_menu.bind(field.kind))
	_reset = _action("Сбросить",Rect2(),_reset_filters)
	_reset.accessibility_name = "Сбросить фильтры"
	_reset.tooltip_text = "Сбросить фильтры, сохранив сортировку"
	ItemUI.style(_reset,"plain")
	_reset.add_theme_stylebox_override("disabled",StyleBoxEmpty.new())
	_setup(_fit_menu,Rect2(),_open_fitting)
	_setup(_goal,Rect2(),_menu.bind("goal"))
	for opener: GearMenu.Opener in [_fit_menu,_goal]:
		opener.set_meta("guild_role","secondary")
		ItemUI.style(opener,"normal")
		opener.reserve_arrow()
	_fit_menu.text = "Подбор"
	_fit_menu.accessibility_name = "Подбор снаряжения"
	_fit = _action("Герою",Rect2(),_fit_preview.bind(false),true)
	_others = _action("Остальным",Rect2(),_fit_preview.bind(true))
	_others.tooltip_text = "Только свободные участники строя по очереди, кроме выбранного героя"
	_undo = _action("Отменить",Rect2(),_undo_fit)
	_undo.tooltip_text = "Отменить последний подбор"
	_hold = _action("Удержать",Rect2(),_toggle_hold)
	_back = _action("Назад    Esc", Rect2(32, 22, 48, 44), _close)
	ItemUI.back(_back, "Назад · Esc")
	_retry = _action("К повтору", Rect2(856, 102, 196, 44), _retry_find)
	_retry.hide()
	_trial = _action("Испытать", Board.TRIAL_BOX, _request.bind(&"trial"))
	_trial.tooltip_text = "Сравнить с надетым в тренировочном зале"
	_pin = _action("Закрепить", Rect2(604, 632, 184, 56), _request.bind(&"pin"))
	_pin.add_theme_constant_override(&"icon_max_width", 20)
	_forge = _action("В кузницу", Rect2(804, 632, 184, 56), _request.bind(&"forge"))
	_equip = _action("Надеть", Rect2(1004, 632, 244, 56), _request.bind(&"change"), true)
	_more = _action("Подробнее", Rect2(1072, 102, 156, 44), _toggle_details)
	_more.add_theme_font_size_override(&"font_size", 18)
	_prev = _action("«", Rect2(324, 102, 44, 44), _turn_page.bind(-1))
	_next = _action("»", Rect2(568, 102, 44, 44), _turn_page.bind(1))
	_prev.tooltip_text = "Предыдущая часть склада · PgUp"
	_next.tooltip_text = "Следующая часть склада · PgDn"
	_prev.accessibility_name = _prev.tooltip_text
	_next.accessibility_name = _next.tooltip_text
	for action: Button in [_hold,_trial,_pin,_more,_collections,_others,_prev,_next]:
		ItemUI.style(action,"plain")
	_bar.focus_mode = Control.FOCUS_NONE
	_board.details.add_child(_wearer)
	_wearer.position = Vector2(664, 162)
	_board.details.add_child(_summary)
	GuildUI.label(_summary, "body")
	_summary.position = Vector2(664, 162)
	_summary.size = Vector2(564, 146)
	_summary.add_theme_color_override("font_color", Art.GOLD)
	_summary.add_theme_font_size_override("font_size", 17)
	_summary.clip_text = true
	_summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_summary.mouse_filter = MOUSE_FILTER_PASS
	_board.details.get_v_scroll_bar().focus_mode = Control.FOCUS_NONE
	$Board/Notice.get_v_scroll_bar().focus_mode = Control.FOCUS_NONE
	_bar.value_changed.connect(_scroll)
	_delay.timeout.connect(_delayed_notice)
	visibility_changed.connect(_on_visibility)
	_board.add_child(_fitting)
	_fitting.mount_fit(_fit_menu,_goal,_fit,_others)
	_board.add_child(_choice)
	_layout.attach(self)
	_display()


func _process(_delta: float) -> void:
	# При keep размер Viewport может остаться прежним, хотя окно стало шире.
	var window := _layout.window
	if window != null and (_layout.physical != window.size or _layout.zoom != window.content_scale_factor):
		_layout.update()


func _setup(button: Button, box: Rect2, handler: Callable) -> void:
	_board.add_child(button)
	button.position = box.position
	button.size = box.size
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.focus_mode = Control.FOCUS_ALL
	button.pressed.connect(handler)
	button.focus_entered.connect(_remember.bind(button))


func _surface(button: Button, marked: bool) -> void:
	ItemUI.style(button,"selected" if marked else "tab")


func _action(title: String, box: Rect2, handler: Callable, primary: bool = false) -> Button:
	var button := ItemUI.Action.new()
	_setup(button, box, handler)
	button.text = title
	button.clip_text = true
	button.set_meta("guild_role","primary" if primary else "secondary")
	ItemUI.style(button,"primary" if primary else "normal")
	return button


func editing_preset() -> int:
	return _sets._index if _sets.visible and _sets.pairs_enabled else -1


const FollowUp := preload("res://r02/progress/follow_up.gd")
var _suggestion := {}


func review_save(view: Dictionary, hero: String, save: Dictionary) -> void:
	if not FollowUp.same_set(view, hero, save):
		show_error("Герой или набор изменился. Проверьте оба набора вручную.")
		return
	open_skill_sets(int(save.preset))
	if _sets.visible and not _sets._save.disabled:
		_suggestion = {"hero":hero, "save":save}
		_sets._preview(true)


func discard_sets() -> void:
	_choice.hide()
	_fitting.hide()
	_review.release()
	_receipt = {}
	_wearer.present({}, "")
	_suggestion = {}
	_sets.hide()
	_sets.process_mode = PROCESS_MODE_INHERIT
	_sets.from_skills = false
	_sets.from_receipt = false
	_board.show()


func open_skill_sets(preset := 0, receipt := false) -> void:
	_sets.from_receipt = receipt
	_sets.from_skills = true
	_show_sets(preset)


func _change_hero(request: Dictionary) -> void:
	if _begin(heroes):
		loadout_requested.emit(request)


func _show_sets(preset := 0, choices: Array = []) -> void:
	if _pending != null or _loadouts.size() != 2:
		return
	_return_slot = _slot
	_return_index = _start() + int(_indices[_slot]) if _stock and not _catalog.full and _start() > 0 else -1
	_board.hide()
	_sets.open(_loadouts, preset, choices, not _settled_revision.is_empty())


func _hide_sets() -> void:
	_board.show()
	if _sets.from_skills:
		_sets.from_skills = false
		_sets.from_receipt = false
		_return_index = -1
		close_requested.emit()
		return
	if not _sets._reference.is_empty() and _sets._committing and _retry.visible:
		_restore(_retry)
	elif (not _sets._reference.is_empty() or not _sets._choices.is_empty()) and not _shortcut.is_empty():
		_restore(_equip)
	else:
		_restore(_open_sets)
	if _return_index >= 0 and _slot == _return_slot and _start() == 0 and _stock:
		_select_item(_return_index)
	_return_index = -1


func forge_target() -> Dictionary:
	return {} if _origin.is_empty() else _options.get(_selected_id, {})


func _retry_find() -> void:
	if _begin(_retry):
		retry_requested.emit()


# FindTrip.comparison уже проверил номера и владельца по свежему ответу.
func _receipt_notice(change: Variant) -> String:
	if not change is Dictionary or not _retry.visible or _stock or _worn_id != _selected_id:
		return ""
	if change.get("item_id") != _selected_id or change.get("hero_id") != _origin.hero_id:
		return ""
	if not _options.has(_selected_id) or _options[_selected_id].owner_id != _origin.hero_id:
		return ""
	for field in ["attack_before", "attack_after", "gold_before", "gold_after", "metal_before", "metal_after"]:
		if change.get(field) == null:
			return ""
	return "Надето №%s   ·   Атака %s → %s\nКазна   ·   Золото %s → %s   ·   Металл %s → %s" % [
		_selected_id, change.attack_before, change.attack_after, change.gold_before,
		change.gold_after, change.metal_before, change.metal_after]


func _receipt_summary() -> String:
	if _receipt.is_empty() or _receipt_notice(_receipt).is_empty():
		return ""
	var data: Dictionary = heroes.portrait_data
	if data.get("hero_id") != _receipt.hero_id or _origin.item_id != _selected_id:
		return ""
	var roster: Array = data.get("heroes", [])
	var persons: Array = roster.filter(func(person): return person.get("id") == _receipt.hero_id)
	if persons.size() != 1 or persons[0].get("attack") != _receipt.attack_after:
		return ""
	var caption: String = Portrait.display_name(persons[0], roster)
	if caption == persons[0].name:
		caption = "№%s · %s" % [_receipt.hero_id, caption]
	var lines := PackedStringArray([caption])
	var title: String = "Клинок" if _slot == 0 else Board.SLOTS[_slot]
	var cost: String = " · бесплатно" if _receipt.gold_before == _receipt.gold_after and _receipt.metal_before == _receipt.metal_after else ""
	lines.append(("%s №%s надет%s" if _slot == 0 else "%s №%s · надето%s") % [title, _selected_id, cost])
	lines.append("Атака %s → %s" % [_receipt.attack_before, _receipt.attack_after])
	var item := _worn()
	if item.get("effective_trait") == "group":
		lines.append("При 2+ врагах · обычный удар")
		lines.append("по одной цели · " + item.effect)
	elif not item.get("effect", "").is_empty():
		lines.append("%s · %s" % [item.condition, item.effect])
	return "\n".join(lines)


func income_changed(home: Dictionary) -> void:
	if _receipt.is_empty() or home.get("revision") == _revision:
		return
	_settled_revision = str(home.get("revision", ""))
	if _sets.visible:
		_sets.invalidate_reference()
	_message("Зал завершён. Перед записью заново сверим набор и вещи.", Art.GOLD)


func shortcut_available() -> bool:
	return is_visible_in_tree() and can_refresh_live() and _pending == null and _busy.is_empty() \
		and _offer.is_empty() and not _choice.visible and not _fitting.visible and not _review.visible and not _sets.visible


func can_refresh_live() -> bool:
	# У сравнения из итога свои проверка исходной вещи и возврат к отчёту.
	return _origin.is_empty() and _receipt.is_empty() and not (_sets.visible and _sets.from_skills)


func begin_refresh() -> void:
	_live_focus = get_viewport().gui_get_focus_owner()
	if not _offer.is_empty():
		_choice.hide()
	_offer = {}
	_confirmed = false
	if _sets.visible:
		_sets._draft = _sets._name.text
		_sets._committing = false
		_sets._pending = true
		_sets.process_mode = PROCESS_MODE_DISABLED
	else:
		_pending = _active_row()
		_controls()


func refresh_live(home: Dictionary, view: Dictionary) -> void:
	var focus := _live_focus
	_live_focus = null
	var fitting := _fitting.visible
	var source := _choice.source if _choice.visible else null
	var option := _choice.buttons.find(focus)
	var scroll := _choice.scroll.scroll_vertical
	var notice: int = $Board/Notice.scroll_vertical
	var start := _catalog.start
	var blank := _blank
	heroes.present(home)
	_pending = null
	present(view)
	if _sets.visible:
		if is_instance_valid(focus) and focus.is_visible_in_tree() and not (focus is Button and focus.disabled):
			focus.grab_focus()
		return
	# Для вещи из сумки present уже нашёл страницу по ID, даже если
	# добыча сдвинула строки. Для надетой вещи сохраняем саму страницу.
	if not _stock and (blank or (_catalog.full and start != _catalog.start and start < _catalog.rows.size())):
		_blank = blank
		_catalog.start = start
		_display(_busy)
	$Board/Notice.scroll_vertical = notice
	if fitting and not _fit_menu.disabled:
		_open_fitting()
		if focus in _fitting.buttons and not focus.disabled: focus.grab_focus()
	if source == _more:
		_toggle_details()
	elif source == heroes:
		_hero_menu()
	elif source in [_filter, _quality, _sort] or (source == _goal and _fitting.visible):
		_menu({_filter:"filter", _quality:"quality", _sort:"sort", _goal:"goal"}[source])
	if _choice.visible:
		if option >= 0 and option < _choice.buttons.size():
			_choice.buttons[option].grab_focus()
		_choice.scroll.scroll_vertical = scroll


func present(view: Dictionary, origin := {}) -> void:
	if not is_node_ready():
		await ready
	_reset_effect()
	_delay.stop()
	var preview := _review.visible or _origin != origin or _pending == _back
	_review.release()
	_choice.hide()
	_fitting.hide()
	var fresh: bool = _sets.hero_id != view.get("hero_id","") or _data.is_empty() or _pending in [_back,_retry] or _origin != origin
	_latest = view
	_fit_key = view.get("fit_key","")
	_undo_key = view.get("undo_fit_key","")
	_busy = view.get("busy_reason","")
	_catalog.read(view,fresh)
	if fresh or _pending in [_equip,_forge,_trial,_undo] or _confirmed:
		_board.inventory_tab = false
		_from_grid = false
		_browsing = false
	_blank = false
	var focus_id: String = view.get("focus_id","")
	if not focus_id.is_empty() and (fresh or focus_id != _selected_id or not origin.is_empty()):
		_catalog.explicit_ring = false
		_catalog.ring = 13 if view.get("focus_slot") == 13 else 12
		if _catalog.filtered() and not _catalog.reveal(focus_id):
			_catalog.clear_filters()
			_catalog.refresh()
		if _catalog.by_id.has(focus_id): _catalog.held = focus_id
	view = FindTrip.for_slot(view,_catalog.ring)
	var reviewing: bool = _sets.visible and not _sets._reference.is_empty()
	var same_trip: bool = _origin == origin
	var revision: String = str(heroes.portrait_data.get("revision", ""))
	if (reviewing and same_trip and not _sets._committing and not _receipt.is_empty()
			and not _settled_revision.is_empty() and _settled_revision == revision
			and view.get("hero_id") == _receipt.hero_id and view.get("focus_id") == _receipt.item_id):
		_revision = revision
	_settled_revision = ""
	if not reviewing or not same_trip or revision != _revision:
		_receipt = {}
		_replaced = ""
	_origin = origin
	_problem = ""
	_options = {}
	if not _origin.is_empty():
		_problem = FindTrip.gear_problem(_origin, view)
		if view.get("find_compare") is Dictionary:
			_options = FindTrip.comparison(view, _origin)
			if _problem.is_empty():
				_problem = view.find_compare.get("reason", "")
		if _options.is_empty() and _problem.is_empty():
			_problem = "Сравнение находки недоступно. Откройте итог заново."
	elif view.get("find_compare") is Dictionary and view.get("hero_id") is String and view.get("focus_id") is String:
		_options = FindTrip.comparison(view, {"hero_id":view.hero_id, "item_id":view.focus_id})
	_retry.visible = not _origin.is_empty() and _problem.is_empty() and not _options.is_empty()
	_retry.text = "К повтору"
	_retry.tooltip_text = "Сверить итог и открыть карту без отправки."
	ItemUI.back(_back, "К итогу · Esc" if not _origin.is_empty() else "Назад · Esc")
	_sets.account = heroes.portrait_data
	_sets.hero_id = view.get("hero_id", "")
	_sets.hero_name = view.get("hero_name", "")
	_sets.pairs_enabled = view.get("pairs_enabled", false)
	_loadouts = view.get("loadouts", [])
	_open_sets.visible = _loadouts.size() == 2
	var previous := _pending
	_pending = null
	var from_stock := _stock
	var selected_id := _selected_id
	var preferred: String = view.get("focus_id", "")
	var page_slot: int = view.get("page_slot", -1)
	var page_index: int = view.get("page_index", -1)
	var paged := page_slot >= 0 and page_slot < Board.SLOTS.size() and page_index >= 0
	var first: bool = fresh
	_data = view.get("slots", [])
	_reduced_motion = view.get("reduced_motion", false)
	_board.pair.reduced_motion = _reduced_motion
	_choice.reduced_motion = _reduced_motion
	_fitting.reduced_motion = _reduced_motion
	for tile: Row in _slots + _rows:
		tile.reduced_motion = _reduced_motion
	if first:
		_slot = 0
		_indices.fill(0)
		_offsets.fill(0)
		_stock = not _items().is_empty()
	if _catalog.full:
		paged = false
		if first or not _catalog.by_id.has(selected_id):
			_stock = false
			if first and preferred.is_empty() and not _catalog.rows.is_empty():
				preferred = _catalog.rows[0].id
	var target: Button = null
	if not preferred.is_empty() and (paged or first or preferred != selected_id or not origin.is_empty()):
		if not _find(preferred):
			_stock = false
	elif paged:
		_slot = page_slot
		_stock = true
		# Ответ уже содержит нужную часть. Выбор здесь не отправляет команд.
		_indices[_slot] = page_index - _start()
		_offsets[_slot] = _indices[_slot]
	elif not first:
		var retained := _find(selected_id)
		if not retained and _catalog.full and from_stock and not selected_id.is_empty():
			_blank = true
			_board.inventory_tab = _board.narrow
			_from_grid = false
			target = _filter
		elif retained and previous == _equip and from_stock and not _stock:
			# Стрелка вправо после обмена возвращает к прежней вещи.
			var old_index := _index_of(_items(), _worn_id)
			if old_index >= 0:
				_indices[_slot] = old_index
		elif retained and previous in [_forge, _pin, _trial]:
			target = previous
		elif retained and previous == null:
			target = _focus
	_normalize()
	if previous == heroes:
		target = heroes
	if previous in [_fit_menu,_undo]:
		target = previous
	# Только подтверждение текущего плана возвращает ключ его отмены.
	# Новый ответ по набору или герою заменяет и прежнее описание.
	_clear_fit_result()
	if _confirmed:
		_confirmed = false
		if not _undo_key.is_empty():
			_board.result = _fit_summary()
			_fit_result = "\n\n".join(_fit_lines())
			_catalog.held = ""
			_stock = false
			target = _undo
	_offer = view.get("fit_offer",{}) if view.get("fit_offer") is Dictionary else {}
	_refresh_party()
	var message: String = view.get("message", "")
	if previous == _equip and from_stock and preferred == selected_id and view.get("receipt_change") is Dictionary:
		_receipt = view.receipt_change
		_replaced = _worn_id
		_revision = str(heroes.portrait_data.get("revision", ""))
	if not _origin.is_empty() and preview and _problem.is_empty():
		_problem = FindTrip.selection_problem(_origin,view,_chosen(),_worn())
		if _problem.is_empty() and previous == _equip and _stock and not message.is_empty():
			_problem = message
		_retry.visible = _problem.is_empty()
	_display(view.get("busy_reason", "") if message.is_empty() else message)
	if not _receipt.is_empty() and previous == _equip:
		var notice := _receipt_notice(_receipt)
		if not notice.is_empty():
			_message(notice, Art.GOLD)
	if _sets.visible:
		var expected := _suggestion
		_suggestion = {}
		if not expected.is_empty() and not FollowUp.matches(view, expected.hero, expected.save):
			_sets.present({"loadouts":_loadouts})
			_sets.show_error("Вещи или умения изменились. Сверьте полный состав заново.")
			return
		if reviewing and (not same_trip or _origin.is_empty() or not _retry.visible or _selected_id != _origin.item_id):
			_sets.present({"loadouts":_loadouts})
			_sets.show_error("Откройте исходный итог заново.")
			return
		_sets.present(view, _shortcut)
		return
	if _retry.visible and previous == _equip and not _stock and _selected_id == _origin.item_id:
		target = _retry
	elif _retry.visible and _stock and _selected_id == _origin.item_id and previous in [null, _forge, _back]:
		target = _equip
	if preview and not _origin.is_empty():
		_review.present(_problem)
		target = _back if not _problem.is_empty() else (_equip if _stock and not _equip.disabled else _retry)
		if _problem.is_empty() and _stock and _slot in [12,13]: target = _review._rings[_slot-12]
	_restore(target)
	if not _offer.is_empty() and _origin.is_empty():
		_show_fit(_fit_menu)
	if previous == _equip and from_stock != _stock and not selected_id.is_empty() \
			and selected_id == _selected_id and not _reduced_motion and is_visible_in_tree():
		_flash()


func show_error(text: String) -> void:
	_suggestion = {}
	_confirmed = false
	if _sets.visible:
		_sets.show_error(text)
		return
	if not is_node_ready():
		await ready
	_reset_effect()
	_delay.stop()
	var target := _focus if _pending in [_prev, _next] else _pending
	_pending = null
	if _review.visible:
		_review.release()
		_problem = text
		_display()
		_review.present(text)
		_restore(_back)
		return
	_display()
	_message(text, Color("#ffad94"))
	_restore(target)


func _items(slot: int = -1) -> Array:
	var index := _slot if slot < 0 else slot
	return _data[index].get("items", []) if index < _data.size() else []


func _start() -> int:
	return maxi(0, _data[_slot].get("start", 0)) if _slot < _data.size() else 0


func _total() -> int:
	if _slot >= _data.size():
		return 0
	return maxi(_start() + _items().size(), _data[_slot].get("total", 0))


func _worn(slot: int = -1) -> Dictionary:
	var index := _slot if slot < 0 else slot
	return _data[index].get("worn", {}) if index < _data.size() else {}


func selected_item_id() -> String:
	return _selected_id


func _chosen() -> Dictionary:
	if _blank: return {}
	if _stock and _catalog.full: return _catalog.active
	if not _stock: return _worn()
	return _items()[_indices[_slot]] if _indices[_slot] < _items().size() else {}


func _index_of(items: Array, id: String) -> int:
	if not id.is_empty():
		for i in items.size():
			if items[i].get("id", "") == id:
				return i
	return -1


func _find(id: String) -> bool:
	if id.is_empty():
		return false
	for i in Board.SLOTS.size():
		if _worn(i).get("id", "") == id:
			_slot = i
			_stock = false
			return true
		if _catalog.full: continue
		var index := _index_of(_items(i), id)
		if index >= 0:
			_slot = i
			_indices[i] = index
			_stock = true
			return true
	if _catalog.full and _catalog.reveal(id):
		_pick(_catalog.by_id[id])
		return true
	return false


func _normalize() -> void:
	if _catalog.full:
		if _catalog.active.is_empty(): _stock = false
		return
	var count := _items().size()
	_stock = _stock and count > 0
	var row := clampi(_indices[_slot], 0, maxi(0, count - 1))
	_indices[_slot] = row
	_offsets[_slot] = clampi(_offsets[_slot], maxi(0, row - PAGE + 1), mini(row, maxi(0, count - PAGE)))


func _display(notice: String = "") -> void:
	var item := _chosen()
	_selected_id = item.get("id", "")
	_worn_id = _worn().get("id", "")
	var count := _items().size()
	for i in _slots.size():
		_slots[i].configure(i, Board.SLOTS[i], _worn(i), i == _slot)
	_bar.visible = not _catalog.full and count > PAGE
	_bar.set_block_signals(true)
	_bar.max_value = maxi(PAGE, count)
	_bar.value = _offsets[_slot]
	_bar.set_block_signals(false)
	_grid()
	_board.collection = _latest.get("collection",{})
	if _board.collection.get("hero_id",_sets.hero_id) != _sets.hero_id: _board.collection = {}
	_board.compare(_slot, _worn(), item, _stock)
	# При несовпадении номера надетого кольца прежний прогноз из сумки
	# не должен подменять причину отказа и попадать в «Подробнее».
	var forecast := ""
	if _problem.is_empty() and not item.get("comparison_changed",false):
		forecast = FindTrip.summary(_options, _selected_id)
	_summary.text = _receipt_summary()
	var equipped := not _summary.text.is_empty()
	_shortcut = {}
	if equipped and _slot == 0 and not _revision.is_empty() and _revision == heroes.portrait_data.get("revision"):
		_shortcut = Loadouts.replacement(_loadouts, _sets.hero_id, _replaced, _selected_id)
	if equipped:
		_wearer.present(heroes.portrait_data, _sets.hero_id)
	else:
		_wearer.present({}, "")
		_summary.text = forecast
	_summary.position.x = 812 if _wearer.visible else 664
	_summary.size.x = 416 if _wearer.visible else 564
	_summary.visible = not _summary.text.is_empty()
	_summary.tooltip_text = _summary.text
	_summary.accessibility_name = _summary.text
	_board.details.hide()
	_compact = not _board.details.visible and not _summary.visible
	if _summary.visible:
		var text: Label = _board.get_node("Details/Text")
		text.text = FindTrip.details(_options, _selected_id) + "\n" + text.text
		if equipped:
			text.text = "В кузнице · прогноз\n" + forecast + "\n\n" + text.text
		_board.details.hide()
		_board.queue_redraw()
		if notice.is_empty():
			notice = "Наборы сохраняют прежние номера. Заточка и надевание — отдельные действия."
	if not _board.inventory_tab and not _catalog.full and not _summary.visible and not _board.fits():
		_board.details.show()
		_compact = false
	if not _problem.is_empty():
		notice = _problem
	var reason: String = item.get("busy_reason", "")
	_message(notice if not notice.is_empty() else (item.get("note", "") if reason.is_empty() else reason))
	_board.refresh_pair()
	_controls()


func _controls() -> void:
	var item := _chosen()
	var busy := _pending != null
	var grid := not _board.narrow or _board.inventory_tab
	var comparison := not _board.inventory_tab
	for tab in [_inventory_tab,_compare_tab]:
		tab.visible = _board.narrow
		tab.disabled = busy
		var active: bool = (tab == _inventory_tab) == _board.inventory_tab
		_surface(tab,active)
		tab.accessibility_name = tab.text + (" · выбрано" if active else "")
	for control in [_filter,_quality,_sort,_reset]:
		control.visible = grid
	if not _review.visible:
		_equip.visible = comparison
		_more.visible = comparison
		_pin.visible = comparison
		$Board/Notice.visible = comparison
		_bar.visible = grid and not _catalog.full and _items().size() > PAGE
	heroes.disabled = busy
	_collections.disabled = busy
	_open_sets.disabled = busy
	var unavailable_item: bool = busy or item.get("key", "") == ""
	var blocked: bool = unavailable_item or not item.get("busy_reason","").is_empty()
	var ring := _stock and _slot in [12,13]
	var select_ring := ring and not _catalog.explicit_ring
	var unavailable := not _busy.is_empty()
	var conflict := not _origin.is_empty() and not _problem.is_empty()
	var removable: bool = not _stock and _slot != 0 and item.get("can_unequip", false)
	_equip.disabled = blocked or conflict or unavailable or select_ring or not (removable or (_stock and item.get("can_equip", false)))
	_trial.visible = _board.shows_trial()
	_trial.disabled = blocked or unavailable or select_ring or not _trial.visible
	_pin.disabled = blocked or not item.get("can_pin", false)
	var free_stock: bool = _stock and item.get("can_forge_from_stock",false) == true
	_forge.disabled = (unavailable_item if free_stock else blocked) or conflict or not item.get("can_forge", false)
	_pin.tooltip_text = item.get("busy_reason", "")
	_pin.icon = Art.material("pin") if _pin.tooltip_text.is_empty() else Art.material("guard")
	_forge.tooltip_text = "" if free_stock else _pin.tooltip_text
	var has_collection: bool = not _board.collection.get("families",[]).is_empty()
	_more.disabled = busy or (item.is_empty() and _board.result.is_empty() and not has_collection)
	_more.tooltip_text = "Свойства и комплекты героя" if has_collection else ""
	_prev.visible = _total() > _items().size()
	_next.visible = _prev.visible
	_prev.disabled = busy or _start() == 0
	_next.disabled = busy or _start() + _items().size() >= _total()
	_prev.text = "«"
	_next.text = "»"
	_retry.disabled = busy or not _retry.visible
	_back.disabled = _pending == _back or (busy and not _origin.is_empty())
	var pin_title := "Открепить" if item.get("pinned", false) else "Закрепить"
	_pin.accessibility_name = pin_title
	_pin.text = "" if _board.narrow else pin_title
	_pin.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER if _board.narrow else HORIZONTAL_ALIGNMENT_LEFT
	if _pin.tooltip_text.is_empty(): _pin.tooltip_text = pin_title
	_equip.text = "Надеть" if _stock or item.is_empty() else ("Снять" if removable else "Надето")
	if _stock and not _equip.disabled:
		var name_short: String = item.get("short","")
		if name_short.is_empty(): name_short = item.get("name","")
		if not name_short.is_empty() and name_short.length() <= 24:
			_equip.text += " · " + name_short
	if not _shortcut.is_empty():
		_equip.disabled = busy or conflict
		_equip.text = "В какой набор?" if _shortcut.has("choices") else "В набор %d…" % (_shortcut.index + 1)
	_trial.text = "Испытать"
	_forge.text = "В кузницу"
	_more.text = "Подробнее"
	if _catalog.full:
		_prev.visible = _catalog.rows.size() > _catalog.count
		_next.visible = _prev.visible
		_prev.disabled = busy or _catalog.start == 0
		_next.disabled = busy or _catalog.start + _catalog.count >= _catalog.rows.size()
	_prev.visible = _prev.visible and grid
	_next.visible = _next.visible and grid
	for i in 2:
		_rings[i].visible = comparison and ring and not _review.visible
		_rings[i].disabled = busy
		_surface(_rings[i],_slot == 12+i and _catalog.explicit_ring)
	if comparison and select_ring and not _review.visible and _problem.is_empty() and not unavailable:
		_message("Выберите, какое кольцо заменить.",Art.GOLD)
	for button in _party:
		button.disabled = busy
	_board.paged = _prev.visible
	_board.has_retry = _retry.visible
	_board.hint = ""
	if _stock and _catalog.full:
		_board.hint = "Щелчок удержит сравнение" if _catalog.held.is_empty() else "Сравнение удержано"
	_hold.visible = _catalog.full and not _review.visible and not (_board.narrow and _retry.visible)
	_hold.disabled = busy or not _stock
	_hold.text = "Отпустить" if not _catalog.held.is_empty() else "Удержать"
	_hold.tooltip_text = "Выбрано №" + _catalog.held if not _catalog.held.is_empty() else "Оставить сравнение при наведении на другие вещи"
	_filter.present(Stock.FILTERS[_catalog.filter],_catalog.filter != 0)
	_quality.present(Stock.QUALITIES[_catalog.quality],_catalog.quality != 0)
	_sort.present(Stock.SORTS[_catalog.sort],false)
	_filter.accessibility_name = "Фильтр вещей · " + Stock.FILTERS[_catalog.filter]
	_quality.accessibility_name = "Редкость · " + Stock.QUALITIES[_catalog.quality]
	_sort.accessibility_name = "Сортировка · " + Stock.SORTS[_catalog.sort]
	_goal.text = Stock.GOALS[_catalog.goal]
	for button in [_filter,_quality,_sort]:
		button.disabled = busy or not _catalog.full
	_reset.disabled = busy or not _catalog.full or not _catalog.filtered()
	_goal.disabled = busy
	_fit.disabled = busy or unavailable or _fit_key.is_empty() or not _origin.is_empty()
	_others.disabled = busy or _fit_key.is_empty() or not _origin.is_empty()
	_fit_menu.disabled = _fit.disabled and _others.disabled
	_fit_menu.tooltip_text = "Цель подбора · " + Stock.GOALS[_catalog.goal]
	_goal.accessibility_name = _fit_menu.tooltip_text
	_undo.disabled = busy or _undo_key.is_empty() or not _origin.is_empty()
	_undo.visible = not _undo_key.is_empty() and _origin.is_empty()
	if busy and _pending in [_equip,_forge,_trial,_pin,_prev,_next]:
		_pending.text = "…" if _pending in [_prev, _next] else "Ожидание…"
	for button: Button in _slots + _rows:
		button.disabled = busy
		button.mouse_default_cursor_shape = Control.CURSOR_ARROW if busy else Control.CURSOR_POINTING_HAND
	for button: Button in [_back, _more, _equip, _trial, _pin, _forge, _prev, _next, _filter, _quality, _sort, _reset]:
		button.mouse_default_cursor_shape = Control.CURSOR_ARROW if button.disabled else Control.CURSOR_POINTING_HAND
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE if busy else Control.MOUSE_FILTER_STOP
	_layout.size_actions()
	Nav.link([[_back]+_party+[heroes,_collections,_open_sets,_undo], [_inventory_tab,_compare_tab],
		[_filter,_quality,_retry], [_sort,_reset], [_active_row()] if _active_row() not in [_filter,_compare_tab] else [],
		[_prev,_next,_hold,_pin,_more],_rings,[_trial,_forge,_equip],[_fit_menu]])


func _message(text: String, color: Color = Art.SOFT) -> void:
	_notice.text = text
	_notice.tooltip_text = text
	_notice.add_theme_color_override(&"font_color", color)
	$Board/Notice.scroll_vertical = 0


func _delayed_notice() -> void:
	if _pending == _equip or _pending == _pin:
		_message("Сохраняем изменения…", Art.GOLD)
	elif _pending == _forge:
		_message("Открываем кузницу…", Art.GOLD)
	elif _pending == _trial:
		_message("Открываем тренировочный зал…", Art.GOLD)
	elif _pending in [_prev, _next]:
		_message("Открываем склад…", Art.GOLD)


func _begin(button: Button) -> bool:
	if _pending != null or button.disabled or not button.is_visible_in_tree():
		return false
	_pending = button
	_reset_effect()
	_controls()
	_delay.start()
	return true


func _request(action: StringName) -> void:
	if action == &"change" and not _shortcut.is_empty():
		if not _equip.disabled and _equip.is_visible_in_tree() and _pending == null:
			if _shortcut.has("choices"):
				_show_sets(0, _shortcut.choices)
				return
			_show_sets(_shortcut.index)
			_sets.preview_reference(_shortcut, not _settled_revision.is_empty())
		return
	var button: Button = {&"change": _equip, &"trial": _trial, &"pin": _pin, &"forge": _forge}[action]
	if not _begin(button):
		return
	var item := _chosen()
	var key: String = item["key"]
	match action:
		&"change":
			if _stock:
				equip_requested.emit(key)
			else:
				unequip_requested.emit(key)
		&"trial": trial_requested.emit(key)
		&"pin": pin_requested.emit(key, not item.get("pinned", false))
		&"forge": forge_requested.emit(key)


func _close() -> void:
	if _pending == _back or (_pending != null and not _origin.is_empty()) or not is_visible_in_tree():
		return
	_delay.stop()
	_reset_effect()
	_pending = _back
	_controls()
	close_requested.emit()


func _remember(button: Button) -> void:
	_focus = button


func _active_row() -> Button:
	if _board.inventory_tab:
		for row in _rows:
			if row.visible and row._item.get("id","") == _selected_id: return row
		if _rows[0].visible: return _rows[0]
		return _filter if _catalog.full else _compare_tab
	if _board.narrow and _stock: return _compare_tab
	if _catalog.full:
		if _stock:
			for row in _rows:
				if row.visible and row._item.get("id","") == _selected_id: return row
		return _slots[_slot]
	return _rows[_indices[_slot] - _offsets[_slot]] if _stock else _slots[_slot]


func _restore(target: Button = null) -> void:
	if target == null or target is Row or target.disabled or not target.visible:
		target = _active_row()
	_focus = target
	if is_visible_in_tree() and not target.disabled and focus_behavior_recursive != FOCUS_BEHAVIOR_DISABLED:
		target.grab_focus()


func _on_visibility() -> void:
	if not is_visible_in_tree():
		_delay.stop()
		_reset_effect()
	elif _pending == null:
		_restore(_focus)
	elif _pending != _back:
		_delay.start()


func _cycle(step: int) -> void:
	var order: Array[Button] = [_active_row()]
	for button: Button in _rings + [_equip,_retry,_trial,_pin,_forge,_more,_hold,_inventory_tab,_compare_tab,
			_filter,_quality,_sort,_reset,_prev,_next,_fit_menu,_undo,heroes,_collections,_open_sets] + _party + [_back]:
		if button.visible and not button.disabled and button not in order:
			order.append(button)
	var index := order.find(get_viewport().gui_get_focus_owner())
	_restore(order[posmod(index + step, order.size())])


# Обе вкладки работают с тем же каталогом. Переход не сбрасывает
# позицию страницы, фильтр или удержание при возврате из сравнения.
func _show_inventory(open: bool, from_grid := false) -> void:
	if not _board.narrow or _pending != null: return
	_browsing = open
	if open != _board.inventory_tab:
		_board.inventory_tab = open
		_from_grid = from_grid
		if from_grid:
			_display()
		else:
			_grid()
			_board.details.visible = not open and not _catalog.full and not _summary.visible and not _board.fits()
			_board.refresh_pair()
			_controls()
	if open:
		_restore()
	elif _stock and _slot in [12,13] and not _catalog.explicit_ring:
		_restore(_rings[_slot-12])
	elif from_grid:
		_restore(_compare_tab)
	else:
		_restore(_equip if not _equip.disabled else _compare_tab)


func _select_slot(index: int) -> void:
	if _pending != null:
		return
	if _catalog.full:
		_clear_hold()
		_catalog.filter = index+2
		_catalog.refresh()
		_catalog.explicit_ring = index in [12,13]
		if _catalog.explicit_ring: _catalog.ring = index
	_board.inventory_tab = false
	_from_grid = false
	_browsing = false
	_blank = false
	_slot = clampi(index, 0, Board.SLOTS.size() - 1)
	_stock = false
	_select()


func _select_visible(index: int) -> void:
	if _pending != null or not _rows[index].visible: return
	_browsing = true
	if _catalog.full:
		_pick(_rows[index]._item)
		if _board.inventory_tab:
			_clear_fit_result()
			_catalog.held = _chosen().id
			_show_inventory(false,true)
		else:
			_toggle_hold()
		return
	_select_item(_offsets[_slot] + index)
	if _board.inventory_tab: _show_inventory(false,true)


func _turn_page(step: int) -> void:
	if _catalog.full:
		if _pending != null: return
		_move_stock(_catalog.start + step*_catalog.count)
		return
	_select_item(-1 if step < 0 else _items().size())


func _select_item(index: int) -> void:
	if _pending != null or _total() == 0:
		return
	var absolute := clampi(_start() + index, 0, _total() - 1)
	var local := absolute - _start()
	if local < 0 or local >= _items().size():
		if _begin(_prev if local < 0 else _next):
			page_requested.emit(_slot, absolute)
		return
	_stock = true
	_indices[_slot] = local
	_select()


func _select() -> void:
	_reset_effect()
	_normalize()
	_display()
	_restore()


func _scroll(value: float) -> void:
	if _pending != null:
		_bar.set_value_no_signal(_offsets[_slot])
		return
	_offsets[_slot] = int(value)
	_select_item(clampi(_indices[_slot], int(value), int(value) + PAGE - 1))


func _toggle_details() -> void:
	if _more.disabled:
		return
	if not _board.result.is_empty():
		_choice.explain(_more,"Подбор применён",_fit_result)
		return
	var description: String = _board.get_node("Details/Text").text
	if _summary.visible: description = _summary.text + "\n\n" + description
	# При Enter мышь остаётся на подписи сравнения. Снимаем наведение
	# до открытия окна и возвращаем карточки под ним в том же кадре.
	var shown := _board.pair.visible
	_board.pair.hide()
	_choice.explain(_more,Board.SLOTS[_slot],description)
	_board.pair.visible = shown


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if _choice.visible:
		_choice.handle(event)
		return
	if _fitting.visible:
		_fitting.handle(event)
		return
	if _review.visible:
		_review.handle(event)
		return
	if _sets.visible:
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_sets.leave()
		return
	if _guard.second_click(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.pressed:
		_reset_effect()
		if _board.narrow and not _board.inventory_tab: return
		var bag := Rect2(331,292,489,334) if _board.narrow else Rect2(400,218,370,370)
		if _catalog.full and bag.has_point(_board.get_local_mouse_position()) and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			get_viewport().set_input_as_handled()
			var next: bool = event.button_index == MOUSE_BUTTON_WHEEL_DOWN
			if not (_next if next else _prev).disabled: _turn_page(1 if next else -1)
			return
		if bag.has_point(_board.get_local_mouse_position()) and _bar.visible:
			if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
				get_viewport().set_input_as_handled()
				if _pending == null:
					_bar.value += 1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1
		return
	if not (event is InputEventKey and event.pressed):
		return
	if event.keycode not in [KEY_ESCAPE, KEY_TAB, KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_UP,
			KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_PAGEUP, KEY_PAGEDOWN, KEY_HOME, KEY_END]:
		return
	get_viewport().set_input_as_handled()
	_reset_effect()
	if event.echo and event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_ESCAPE]:
		return
	if event.keycode == KEY_ESCAPE:
		if _pending == null and _board.narrow and _from_grid and _origin.is_empty():
			_show_inventory(true)
		elif _pending == null and not _board.inventory_tab and not _catalog.held.is_empty() and _origin.is_empty() and _latest.get("focus_id","") != _catalog.held:
			_clear_hold()
			_controls()
		else:
			_close()
		return
	if _pending != null:
		return
	var focused := get_viewport().gui_get_focus_owner()
	if _catalog.full and _catalog_key(event,focused): return
	if event.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN] and not focused is Row:
		if Nav.move(focused, event.keycode):
			return
	match event.keycode:
		KEY_TAB:
			_cycle(-1 if event.shift_pressed else 1)
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			var button := focused as Button
			if button == null:
				_restore()
			elif button is Row:
				if _board.inventory_tab and button in _rows:
					_select_visible(_rows.find(button))
				else: _cycle(1)
			elif _board.is_ancestor_of(button) and not button.disabled:
				button.pressed.emit()
		KEY_LEFT:
			_select_slot(_slot)
		KEY_RIGHT:
			if _stock or _items().is_empty():
				_cycle(1)
			else:
				_select_item(_indices[_slot])
		KEY_UP, KEY_DOWN:
			var step := 1 if event.keycode == KEY_DOWN else -1
			if _stock:
				_select_item(_indices[_slot] + step)
			else:
				_select_slot(_slot + step)
		KEY_PAGEUP, KEY_PAGEDOWN:
			var step := 1 if event.keycode == KEY_PAGEDOWN else -1
			if _board.details.visible and (_compact or not _prev.visible or event.shift_pressed):
				_board.details.scroll_vertical += step * 300
			elif _prev.visible:
				if not event.echo:
					_turn_page(step)
			else:
				_select_item(_indices[_slot] + step * PAGE)
		KEY_HOME, KEY_END:
			_select_item(-_start() if event.keycode == KEY_HOME else _total() - 1 - _start())


func _flash() -> void:
	_stroke.scale.x = 0.001
	_stroke.modulate.a = 1.0
	_stroke.show()
	_effect = create_tween()
	_effect.tween_property(_stroke, "scale:x", 1.0, 0.12)
	_effect.tween_property(_stroke, "modulate:a", 0.0, 0.08)
	_effect.tween_callback(_stroke.hide)


func _reset_effect() -> void:
	if _effect != null:
		_effect.kill()
		_effect = null
	_stroke.hide()


func _refresh_party() -> void:
	var roster: Array = heroes.portrait_data.get("heroes",[])
	_board.member = 0
	_board.hero_name = _sets.hero_name
	_board.role = ""
	for i in roster.size():
		if roster[i].id == _sets.hero_id:
			_board.member = i
			var role: Variant = roster[i].get("role")
			if role is Dictionary: _board.role = role.get("title","")
	_board.portrait.update_hero(heroes.portrait_data,_sets.hero_id,_board.role,_reduced_motion)
	_board.solo = roster.size() <= 1
	for i in _party.size():
		var tab := _party[i]
		tab.visible = not _board.solo and i < roster.size()
		if tab.visible:
			var person: Dictionary = roster[i]
			tab.text = Portrait.display_name(person,roster)
			tab.icon = Faces.get_portrait(int(person.id))
			tab.expand_icon = true
			tab.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			tab.tooltip_text = "№%s · %s · ур. %s" % [person.id,person.name,person.level]
			tab.accessibility_name = tab.tooltip_text
			_surface(tab,person.id == _sets.hero_id)


# Как у фильтра, фон остаётся над действиями до конца жеста.
func _hero_menu() -> void:
	if heroes.disabled or heroes.selected < 0: return
	var values := []
	var ids := []
	for hero: Dictionary in heroes.portrait_data.heroes:
		values.append("№%s · %s · ур. %s" % [hero.id,hero.name,hero.level]
			+ (" · занят" if not hero.busy_reason.is_empty() else ""))
		ids.append(hero.id)
	_choice.choose(heroes,"Выбор героя",values,heroes.selected,_choose_hero.bind(ids))
	for i in ids.size():
		var description := heroes.describe(heroes.portrait_data.heroes[i])
		# В видимой строке номер идёт первым, с клавиатуры ищем по имени.
		_choice.buttons[i].set_meta("name",heroes.portrait_data.heroes[i].name)
		_choice.buttons[i].tooltip_text = description
		_choice.buttons[i].accessibility_description = description


func _choose_hero(index: int, ids: Array) -> void:
	_request_hero(ids[index])


func _switch(i: int) -> void:
	if _party[i].visible:
		_request_hero(heroes.portrait_data.heroes[i].id)


func _request_hero(id: String) -> void:
	if not heroes.disabled and id != _sets.hero_id:
		_change_hero({"op":"select_hero","id":id,"page":"gear"})


func _grid() -> void:
	var full := _catalog.full
	var source: Array = _catalog.rows if full else _items()
	var start: int = _catalog.start if full else _offsets[_slot]
	var per_page := _catalog.count if full else PAGE
	_board.inventory_size = source.size() if full else _total()
	_board.page_label = ""
	var names := {}
	if not source.is_empty():
		var base := 0 if full else _start()
		_board.page_label = "%d–%d из %d" % [base+start+1,base+mini(start+per_page,source.size()),_board.inventory_size]
		for i in range(start,mini(start+per_page,source.size())):
			var title := Row.item_name(source[i])
			names[title] = int(names.get(title,0))+1
	for i in _rows.size():
		var row := _rows[i]
		var occupied := i < per_page and i+start < source.size()
		row.visible = occupied and (not _board.narrow or _board.inventory_tab)
		if occupied:
			var entry: Dictionary = source[i+start]
			var marked: bool = _stock and entry.get("id","") == _selected_id
			row.configure(int(entry.get("slot",_slot)),"",entry,marked,names[Row.item_name(entry)] > 1)


func _clear_hold() -> void:
	_catalog.held = ""
	_clear_fit_result()


func _pick(row: Dictionary) -> void:
	_blank = false
	_slot = int(row.slot)
	if _slot in [12,13]:
		if _catalog.filter in [14,15]:
			_catalog.ring = _catalog.filter-2
			_catalog.explicit_ring = true
		elif _selected_id != row.id and _latest.get("focus_id","") != row.id:
			_catalog.explicit_ring = false
		_slot = _catalog.ring
	_catalog.active = _catalog.card_at(row,_worn())
	if _origin.get("item_id","") == row.id:
		# Вход из итога привязан к ключу именно его части склада.
		var index := _index_of(_items(),row.id)
		if index >= 0:
			_catalog.active = _items()[index]
	_stock = true


func _hover(index: int) -> void:
	if not _catalog.full or _pending != null or not _catalog.held.is_empty() or not _board.result.is_empty(): return
	if _board.narrow or _choice.visible or _fitting.visible or _sets.visible or _review.visible or not _rows[index].is_visible_in_tree(): return
	if _rows[index]._item.get("id","") == _selected_id: return
	_pick(_rows[index]._item)
	_display()


func _toggle_hold() -> void:
	if _pending != null or not _stock: return
	var id: String = _chosen().id
	_clear_fit_result()
	_catalog.held = "" if _catalog.held == id else id
	_display()


func _move_stock(index: int) -> void:
	if _catalog.rows.is_empty(): return
	index = clampi(index,0,_catalog.rows.size()-1)
	_board.inventory_tab = _board.narrow
	_browsing = true
	_from_grid = false
	_clear_hold()
	_catalog.start = index - index%_catalog.count
	_pick(_catalog.rows[index])
	_select()


func _catalog_key(event: InputEventKey, focused: Control) -> bool:
	match event.keycode:
		KEY_HOME,KEY_END:
			_move_stock(0 if event.keycode == KEY_HOME else _catalog.rows.size()-1)
			return true
		KEY_PAGEUP,KEY_PAGEDOWN:
			if not (_prev if event.keycode == KEY_PAGEUP else _next).disabled:
				_turn_page(-1 if event.keycode == KEY_PAGEUP else 1)
			return true
	if not focused is Row: return false
	var index := _rows.find(focused)
	if event.keycode in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]:
		if index >= 0:
			var id: String = focused._item.get("id","")
			if id.is_empty() or not _catalog.by_id.has(id) or not _catalog.accepts(_catalog.by_id[id]):
				_filter.grab_focus()
				return true
			if _board.inventory_tab:
				_select_visible(index)
				if not _equip.disabled: _restore(_equip)
				return true
			if not _catalog.held.is_empty() and id != _catalog.held:
				_restore()
				return true
			_catalog.held = id
			_clear_fit_result()
			_pick(_rows[index]._item)
			_display()
			_cycle(1)
		else: _select_slot(_slots.find(focused))
		return true
	if event.keycode not in [KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT]: return false
	var step := 1 if event.keycode in [KEY_DOWN,KEY_RIGHT] else -1
	var vertical := event.keycode in [KEY_UP,KEY_DOWN]
	if index >= 0:
		if event.keycode == KEY_LEFT and index%_catalog.columns == 0:
			_slots[_slot].grab_focus()
		else:
			_move_stock(_catalog.start + index + step*(_catalog.columns if vertical else 1))
	else:
		var slot := _slots.find(focused)
		var left := slot in Board.LEFT
		var side := Board.LEFT if left else Board.RIGHT
		var row := side.find(slot)
		if vertical:
			_slots[side[clampi(row+step,0,7)]].grab_focus()
		elif left and step == 1: _slots[Board.RIGHT[row]].grab_focus()
		elif not left and step == -1: _slots[Board.LEFT[row]].grab_focus()
		elif step == 1: _move_stock(_catalog.start)
	return true


func _menu(kind: String) -> void:
	if _pending != null: return
	match kind:
		"filter": _choice.choose(_filter,"Вещи в сумке",Stock.FILTERS,_catalog.filter,_choose.bind(kind))
		"quality": _choice.choose(_quality,"Редкость вещей",Stock.QUALITIES,_catalog.quality,_choose.bind(kind))
		"sort": _choice.choose(_sort,"Порядок вещей",Stock.SORTS,_catalog.sort,_choose.bind(kind))
		"goal": _choice.choose(_goal,"Цель подбора",Stock.GOALS,_catalog.goal,_choose.bind(kind))


func _choose(index: int, kind: String) -> void:
	_catalog.set(kind,index)
	if kind == "goal": _controls()
	else: _refresh_grid(kind != "sort")


func _reset_filters() -> void:
	if _pending != null or not _catalog.full or not _catalog.filtered(): return
	_catalog.clear_filters()
	_refresh_grid(true)
	# После сброса кнопка становится недоступной.
	_restore(_filter)


func _refresh_grid(select_first: bool) -> void:
	_browsing = true
	var held := _catalog.held
	_catalog.refresh()
	_clear_fit_result()
	if _catalog.reveal(_selected_id):
		_pick(_catalog.by_id[_selected_id])
	elif _stock or (select_first and not _catalog.rows.is_empty()):
		_stock = false
		if not _catalog.rows.is_empty(): _pick(_catalog.rows[0])
		else: _blank = true
	_display("Прежняя вещь скрыта фильтром." if held != _catalog.held else "")


func _choose_ring(slot: int) -> void:
	if _pending != null or not _stock or _slot not in [12,13] or slot not in [12,13]: return
	var review := _review.visible
	if review: _review.release()
	_catalog.ring = slot
	_catalog.explicit_ring = true
	if _catalog.filter in [14,15]: _catalog.filter = slot+2
	if _catalog.full:
		_pick(_catalog.by_id[_selected_id])
	else:
		var index := _index_of(_items(slot),_selected_id)
		if index < 0: return
		_slot = slot
		_indices[slot] = index
		_normalize()
	var view := FindTrip.for_slot(_latest,slot)
	if view.get("focus_id") == _selected_id:
		_options = FindTrip.comparison(view,{"hero_id":_sets.hero_id,"item_id":_selected_id})
	if review:
		_problem = FindTrip.gear_problem(_origin,view)
		if _problem.is_empty():
			_problem = "Сравнение изменилось." if _options.is_empty() else FindTrip.selection_problem(_origin,view,_chosen(),_worn())
	_display()
	if review:
		_review.present(_problem)
		_restore(_equip if _problem.is_empty() else _back)
	else:
		_restore(_rings[slot-12])


func item_request(key: String, op: String) -> Dictionary:
	var request := {"op":op,"key":key}
	if _stock and _slot in [12,13] and op in ["trial","equip","forge"]:
		request.slot = _slot
	return request


func _open_fitting() -> void:
	if _pending == null and not _fit_menu.disabled:
		_fitting.show_fit()


func _fit_preview(others: bool) -> void:
	if not _fitting.visible or (_others if others else _fit).disabled: return
	_fitting.finish()
	if _begin(_fit_menu):
		loadout_requested.emit({"op":"fit_preview","key":_fit_key,"goal":Stock.KEYS[_catalog.goal],"others":others})


func _clear_fit_result() -> void:
	_board.result = ""
	_fit_result = ""


func _recipient(row: Dictionary) -> String:
	if not row.has("hero_id"): return row.hero_name
	return "№%s · %s" % [row.hero_id,row.hero_name]


func _fit_summary() -> String:
	var names := PackedStringArray()
	for row: Dictionary in _offer.rows:
		var name := _recipient(row)
		if name not in names: names.append(name)
	return "%s · заменено вещей — %d" % [", ".join(names),_offer.rows.size()]


func _fit_lines() -> PackedStringArray:
	var lines := PackedStringArray()
	for row: Dictionary in _offer.get("rows",[]):
		lines.append("%s · %s\n%s → %s" % [_recipient(row),Board.SLOTS[int(row.slot)],row.before,row.after])
	return lines


func _show_fit(anchor: Button) -> void:
	var lines := _fit_lines()
	var reason: String = _offer.get("reason","")
	var allowed: bool = not lines.is_empty() and not _offer.get("key","").is_empty() and reason.is_empty()
	if not reason.is_empty(): lines.append(reason)
	if lines.is_empty(): lines.append("Подходящих замен нет.")
	_choice.explain(anchor,"Подбор · "+Stock.GOALS[_catalog.goal],"\n\n".join(lines),
		_confirm_fit.bind(anchor) if allowed else Callable(),_cancel_fit.bind(anchor))


func _cancel_fit(anchor: Button) -> void:
	if _begin(anchor):
		loadout_requested.emit({"op":"gear"})


func _confirm_fit(_index: int, anchor: Button) -> void:
	if not _offer.is_empty() and _begin(anchor):
		_confirmed = true
		loadout_requested.emit({"op":"confirm","key":_offer.key})


func _undo_fit() -> void:
	if _begin(_undo):
		loadout_requested.emit({"op":"undo_fit","key":_undo_key})
