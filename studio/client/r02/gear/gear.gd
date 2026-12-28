extends Control

const GuildUI := preload("res://r02/insignia/interface.gd")
const ItemUI := preload("res://r02/gear/item_ui.gd")
const Nav := preload("res://studio/navigation.gd")
# Используем тот же подтверждённый снимок, что и выбор героя.
class GearPicker:
	extends "res://r02/hero_picker.gd"

	var portrait_data := {}

	func present(home: Dictionary) -> void:
		super.present(home)
		portrait_data = {"revision":home.get("revision"), "hero_id":home.get("hero_id"), "heroes":home.get("heroes", []), "yard":home.get("yard")}

	func _restore() -> void:
		super._restore()
		var marker: String = "№%s · " % current.id
		text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		text = marker + text
		tooltip_text = marker + tooltip_text
		accessibility_name = "Выбор героя. " + tooltip_text


var heroes := GearPicker.new()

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
var _indices := [0, 0, 0, 0]
var _offsets := [0, 0, 0, 0]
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
	preload("res://studio/loot.gd").mount(self, _board)
	add_child(_review)
	for i in Board.SLOTS.size():
		var place := Row.new()
		_setup(place, Rect2(48, 160 + i * 108, 228, 96), _select_slot.bind(i))
		_slots.append(place)
	for i in PAGE:
		var row := Row.new()
		_setup(row, Rect2(324, 160 + i * 108, 268, 96), _select_visible.bind(i))
		_rows.append(row)
	heroes.mount(_board, Rect2(644, 20, 352, 50), "gear")
	heroes.requested.connect(_change_hero)
	_open_sets = _action("Наборы", Rect2(402, 20, 198, 50), _show_sets)
	_open_sets.hide()
	_sets.hide()
	add_child(_sets)
	_sets.requested.connect(loadout_requested.emit)
	_sets.closed.connect(_hide_sets)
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
	_bar.focus_mode = Control.FOCUS_NONE
	_board.add_child(_wearer)
	_wearer.position = Vector2(664, 162)
	_board.add_child(_summary)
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
	_display()


func _setup(button: Button, box: Rect2, handler: Callable) -> void:
	_board.add_child(button)
	button.position = box.position
	button.size = box.size
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.focus_mode = Control.FOCUS_ALL
	if button is Row:
		button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	button.pressed.connect(handler)
	button.focus_entered.connect(_remember.bind(button))
	if button is Row:
		GuildUI.button(button, "secondary")


func _surface(button: Button, marked: bool) -> void:
	button.remove_theme_stylebox_override("normal")
	if marked:
		var frame := button.get_theme_stylebox("normal").duplicate() as StyleBoxFlat
		if frame != null:
			frame.bg_color = Color("#35352e")
			frame.border_color = Art.GOLD
			button.add_theme_stylebox_override("normal", frame)


func _action(title: String, box: Rect2, handler: Callable, primary: bool = false) -> Button:
	var button := Button.new()
	_setup(button, box, handler)
	button.text = title
	button.clip_text = true
	GuildUI.button(button, "primary" if primary else "secondary")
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
	_return_index = _start() + int(_indices[_slot]) if _stock and _start() > 0 else -1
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


func present(view: Dictionary, origin := {}) -> void:
	if not is_node_ready():
		await ready
	_reset_effect()
	_delay.stop()
	var preview := _review.visible or _origin != origin or _pending == _back
	_review.release()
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
	var first := _data.is_empty() or previous == _back
	_data = view.get("slots", [])
	_reduced_motion = view.get("reduced_motion", false)
	if first:
		_slot = 0
		_indices.fill(0)
		_offsets.fill(0)
		_stock = not _items().is_empty()
	var target: Button = null
	if not preferred.is_empty() and (paged or first or preferred != selected_id):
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
		if retained and previous == _equip and from_stock and not _stock:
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
	_restore(target)
	if previous == _equip and from_stock != _stock and not selected_id.is_empty() \
			and selected_id == _selected_id and not _reduced_motion and is_visible_in_tree():
		_flash()


func show_error(text: String) -> void:
	_suggestion = {}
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
	return _items()[_indices[_slot]] if _stock else _worn()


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
		var index := _index_of(_items(i), id)
		if index >= 0:
			_slot = i
			_indices[i] = index
			_stock = true
			return true
	return false


func _normalize() -> void:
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
		_surface(_slots[i], i == _slot)
	_bar.visible = count > PAGE
	_bar.set_block_signals(true)
	_bar.max_value = maxi(PAGE, count)
	_bar.value = _offsets[_slot]
	_bar.set_block_signals(false)
	for i in PAGE:
		var index: int = _offsets[_slot] + i
		var row := _rows[i]
		row.visible = index < count
		if row.visible:
			var marked: bool = _stock and index == _indices[_slot]
			row.size.x = 268 if _bar.visible else 288
			row.configure(_slot, "", _items()[index], marked)
			_surface(row, marked)
	_board.compare(_slot, count, _worn(), item, _stock, _start(), _total())
	var forecast := FindTrip.summary(_options, _selected_id) if _problem.is_empty() else ""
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
	_board.details.offset_top = 312 if _summary.visible else 166
	_compact = not _board.details.visible and not _summary.visible
	if _summary.visible:
		var text: Label = _board.get_node("Details/Text")
		text.text = FindTrip.details(_options, _selected_id) + "\n" + _board.item_descriptions()
		if equipped:
			text.text = "В кузнице · прогноз\n" + forecast + "\n\n" + text.text
		_board.details.show()
		_board.queue_redraw()
		if notice.is_empty():
			notice = "Наборы сохраняют прежние номера. Заточка и надевание — отдельные действия."
	if not _problem.is_empty():
		notice = _problem
	var reason: String = item.get("busy_reason", "")
	_message(notice if not notice.is_empty() else (item.get("note", "") if reason.is_empty() else reason))
	_controls()


func _controls() -> void:
	var item := _chosen()
	var busy := _pending != null
	heroes.disabled = busy
	_open_sets.disabled = busy
	var blocked: bool = busy or item.get("key", "") == ""
	var conflict := not _origin.is_empty() and not _problem.is_empty()
	var removable: bool = not _stock and _slot != 0 and item.get("can_unequip", false)
	_equip.disabled = blocked or conflict or not (removable or (_stock and item.get("can_equip", false)))
	_trial.visible = _board.shows_trial()
	_trial.disabled = blocked or not _trial.visible
	_pin.disabled = blocked or not item.get("can_pin", false)
	_forge.disabled = blocked or conflict or not item.get("can_forge", false)
	_pin.tooltip_text = item.get("busy_reason", "")
	_pin.icon = Art.material("pin") if _pin.tooltip_text.is_empty() else Art.material("guard")
	_forge.tooltip_text = _pin.tooltip_text
	_more.disabled = busy or item.is_empty() or not _compact
	_prev.visible = _total() > _items().size()
	_next.visible = _prev.visible
	_prev.disabled = busy or _start() == 0
	_next.disabled = busy or _start() + _items().size() >= _total()
	_prev.text = "«"
	_next.text = "»"
	_retry.disabled = busy or not _retry.visible
	_back.disabled = _pending == _back or (busy and not _origin.is_empty())
	_pin.text = "Открепить" if item.get("pinned", false) else "Закрепить"
	_equip.text = "Надеть" if _stock or item.is_empty() else ("Снять" if removable else "Надето")
	if not _shortcut.is_empty():
		_equip.disabled = busy or conflict
		_equip.text = "В какой набор?" if _shortcut.has("choices") else "В набор %d…" % (_shortcut.index + 1)
	_trial.text = "Испытать"
	_forge.text = "В кузницу"
	_more.text = ("Сводка" if _options.has(_selected_id) else "Свернуть") if _board.details.visible else "Подробнее"
	if not _compact:
		_more.text = "Shift + PgDn" if _prev.visible else "Текст · PgDn"
	if busy and _pending != _back:
		_pending.text = "…" if _pending in [_prev, _next] else "Ожидание…"
	for button: Button in _slots + _rows:
		button.disabled = busy
		button.mouse_default_cursor_shape = Control.CURSOR_ARROW if busy else Control.CURSOR_POINTING_HAND
	for button: Button in [_back, _more, _equip, _trial, _pin, _forge, _prev, _next]:
		button.mouse_default_cursor_shape = Control.CURSOR_ARROW if button.disabled else Control.CURSOR_POINTING_HAND
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE if busy else Control.MOUSE_FILTER_STOP
	Nav.link([[_back, _open_sets, heroes], [_prev, _next, _retry, _more], [_active_row()],
		[_trial, _pin, _forge, _equip]])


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
	return _rows[_indices[_slot] - _offsets[_slot]] if _stock else _slots[_slot]


func _restore(target: Button = null) -> void:
	if target == null or target is Row or target.disabled or not target.visible:
		target = _active_row()
	_focus = target
	if is_visible_in_tree() and not target.disabled:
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
	for button: Button in [_equip, _retry, _trial, _pin, _forge, heroes, _open_sets, _more, _prev, _next, _back]:
		if button.visible and not button.disabled:
			order.append(button)
	var index := order.find(get_viewport().gui_get_focus_owner())
	_restore(order[posmod(index + step, order.size())])


func _select_slot(index: int) -> void:
	if _pending != null:
		return
	_slot = clampi(index, 0, Board.SLOTS.size() - 1)
	_stock = false
	_select()


func _select_visible(index: int) -> void:
	_select_item(_offsets[_slot] + index)


func _turn_page(step: int) -> void:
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
	_board.details.visible = not _board.details.visible
	_board.details.scroll_vertical = 0
	_board.queue_redraw()
	_controls()
	_restore(_more)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if _review.visible:
		_review.handle(event)
		return
	if _sets.visible:
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_sets.leave()
		return
	if event is InputEventMouseButton and event.pressed:
		_reset_effect()
		if Rect2(308, 154, 292, 440).has_point(_board.get_local_mouse_position()) and _bar.visible:
			if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
				get_viewport().set_input_as_handled()
				if _pending == null:
					_bar.value += 1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1
		return
	if not (event is InputEventKey and event.pressed):
		return
	if heroes.has_menu_input(event):
		return
	if event.keycode not in [KEY_ESCAPE, KEY_TAB, KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_UP,
			KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_PAGEUP, KEY_PAGEDOWN, KEY_HOME, KEY_END]:
		return
	get_viewport().set_input_as_handled()
	_reset_effect()
	if event.echo and event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_ESCAPE]:
		return
	if event.keycode == KEY_ESCAPE:
		if _pending == null and _compact and _board.details.visible:
			_toggle_details()
		else:
			_close()
		return
	if _pending != null:
		return
	var focused := get_viewport().gui_get_focus_owner()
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
				_cycle(1)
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
