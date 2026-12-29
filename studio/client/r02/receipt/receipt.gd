extends Control

const Interface := preload("res://r02/insignia/interface.gd")
const Marks := preload("res://r02/insignia/marks.gd")
const Overview := preload("res://r02/receipt/overview.gd")
var _overview := Overview.new()
var adjust_origin := {}
var escort_origin := {}
var _cover_choice := {}
var _quick := {}
var _details := Button.new()
var _journal := Button.new()
var _peer := Button.new()
var _shown_link := {}
var _shown_peer := false
var _training := Button.new()
var _chapter_text := Label.new()
var _assistance := preload("res://r02/insignia/assistance_note.gd").new()

signal adjust_requested(hero_id: String, attempt: String)
signal chapter_requested(pair: Vector2i)
signal journal_requested(id: String)
signal peer_requested()
signal forecast_requested(hero_id: String, room: int)
signal path_requested(hero_id: String, path_id: String)

const Personal := preload("res://r02/progress/personal.gd")
var path_choices := {}
var _path_id := ""
var _running := false
const Volley := preload("res://r02/map/volley.gd")
var _volley := Volley.new()
var _inspect := Button.new()
const Episodes := preload("res://r02/receipt/episodes.gd")
var _episodes := VBoxContainer.new()
var _origin: Button
var _saved_scroll := 0
var _path := Button.new()
signal compare_requested(hero_id: String)
signal decline_requested()
signal workshop_requested()
signal replacement(item: Dictionary)
signal close_requested()
signal gear_requested()
signal bag_requested()
signal retry_requested()
signal remaining_requested()
var remaining := {}
var _resume := Button.new()
signal progress_requested()
signal metal_requested()
signal report_requested(id: String)
signal keep_requested(id: String, quality: String)

const Automatic := preload("res://r02/bag/automatic.gd")
var _keep := Button.new()
var _receipt_info := {}

const Research := preload("res://r02/progress/research.gd")
var research_id := ""
var _study := Label.new()
var _default_develop := ""
var _study_origin := {}
var _has_focus_goal := false
var _metal := Button.new()
var metal_goal := {}
const Decisions := preload("res://r02/receipt/decisions.gd")
const Recipient := preload("res://r02/insignia/recipient.gd")
var _attempt := {}
var find_origin := {}
var _tabs: Array[Button] = []
var _adjust := Button.new()
var _results := Label.new()
var _moment := {}
var _sign := preload("res://r02/insignia/moment.gd").new()
var _care := preload("res://r02/insignia/care.gd").new()
var _care_row := HBoxContainer.new()
var _care_text := Label.new()
var _forecast := Button.new()
var _compare := Button.new()
var _person := 0
const Income := preload("res://r02/receipt/income.gd")
var income := Income.new()
var _grant_row := HBoxContainer.new()
var _grant_party := preload("res://r02/insignia/share.gd").new()
var _grant_title := Label.new()
const Art := preload("res://r02/gear/art.gd")
const GearBoard := preload("res://r02/gear/board.gd")
const VICTORY := preload("res://r02/receipt/victory.svg")
const DEFEAT := preload("res://r02/receipt/defeat.svg")
const BODY_LIMIT := 324.0
const REVEAL_SECONDS := 0.19

@onready var _scroll: ScrollContainer = %Scroll
@onready var _body: VBoxContainer = %Body
@onready var _icon: TextureRect = %Icon
@onready var _parcel: Texture2D = _icon.texture
@onready var _art := Art.new(_icon)
@onready var _back: Button = %Back
@onready var _retry: Button = %Retry
@onready var _gear: Button = %Gear

var _slot := -1
var _appearance: Dictionary = {}
var _primary: Button
var _target := {}
var _impact := preload("res://r02/gear/impact.gd").new()
var _comparison := Label.new()
var _order := VBoxContainer.new()
var _decline := Button.new()
var _workshop := Button.new()
var workshop_find := {}
var _replace := Button.new()
var _sent := false
var _auto := false
var _return_id := ""
var _other_owner := false
var _gear_hero := ""
var _reveal: Tween


func _ready() -> void:
	Interface.apply(self)
	%Battle.get_node("Moment").add_child(_sign)
	var tabs := HBoxContainer.new()
	%Battle.add_child(tabs)
	%Battle.move_child(tabs, 1)
	for i in 3:
		var tab := Button.new()
		tab.clip_text = true
		tab.custom_minimum_size.y = 44
		tab.size_flags_horizontal = SIZE_EXPAND_FILL
		tab.add_theme_font_size_override("font_size", 17)
		tab.pressed.connect(_pick_person.bind(i))
		tabs.add_child(tab)
		_tabs.append(tab)
	%Battle.add_child(_compare)
	%Battle.move_child(_compare, 2)
	_compare.custom_minimum_size.y = 44
	_compare.pressed.connect(_compare_hero)
	%Battle.add_child(_forecast)
	%Battle.move_child(_forecast, 3)
	_forecast.custom_minimum_size.y = 44
	_forecast.clip_text = true
	_forecast.pressed.connect(_forecast_hero)
	%Battle.add_child(_path)
	%Battle.move_child(_path, 4)
	_path.custom_minimum_size.y = 46
	_path.clip_text = true
	_path.pressed.connect(_path_hero)
	%Battle.add_child(_inspect)
	%Battle.move_child(_inspect, 5)
	_inspect.text = "Кого задел залп"
	_inspect.custom_minimum_size.y = 46
	_inspect.pressed.connect(_open_volley)
	%Battle.add_child(_results)
	%Battle.move_child(_results, 2)
	_results.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_results.add_theme_font_size_override("font_size", 17)
	%Battle.add_child(_adjust)
	%Battle.move_child(_adjust, 3)
	%Battle.add_child(_care_row)
	%Battle.move_child(_care_row, 2)
	_care_row.add_theme_constant_override("separation", 10)
	_care_row.add_child(_care)
	_care_row.add_child(_care_text)
	_care_text.size_flags_horizontal = SIZE_EXPAND_FILL
	_care_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_care_text.add_theme_font_size_override("font_size", 17)
	_care_text.add_theme_color_override("font_color", Color("#a0ffbd"))
	_care_row.hide()
	_adjust.clip_text = true
	_adjust.custom_minimum_size.y = 46
	_adjust.pressed.connect(_adjust_hero)
	add_child(_impact)
	_impact.cancelled.connect(_cancel_target)
	_impact.accepted.connect(_accept_target)
	add_child(_volley)
	_volley.closed.connect(_resume_volley)
	_body.add_child(_resume)
	_resume.custom_minimum_size.y = 48
	_resume.pressed.connect(_request.bind(remaining_requested))
	_body.add_child(income)
	_body.move_child(income, 1)
	_body.move_child(_resume, 2)
	_body.add_child(_comparison)
	_body.move_child(_comparison, 1)
	_comparison.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_comparison.add_theme_font_size_override("font_size", 18)
	_body.add_child(_replace)
	_body.move_child(_replace, 2)
	_body.add_child(_workshop)
	_body.move_child(_workshop, 1)
	_body.add_child(_order)
	_body.move_child(_order, 1)
	_body.add_child(_decline)
	_body.move_child(_decline, 2)
	_decline.custom_minimum_size.y = 48
	_decline.text = "Отказаться от добавки и сохранить обычную награду"
	_decline.add_theme_font_size_override("font_size", 17)
	_decline.pressed.connect(_request.bind(decline_requested))
	_workshop.custom_minimum_size.y = 48
	_workshop.text = "Вернуться к вещи в мастерской"
	_workshop.icon = Art.material("reforge")
	_workshop.add_theme_constant_override("icon_max_width", 26)
	_workshop.pressed.connect(_request.bind(workshop_requested))
	_replace.custom_minimum_size.y = 48
	_replace.text = "Подтвердить замену только в этом наборе"
	_replace.pressed.connect(_review_target)
	income.remaining.pressed.connect(_remaining_path)
	income.finds.pressed.connect(_request.bind(bag_requested))
	income.returns.pressed.connect(_report.bind(""))
	%Amounts.get_node("gold/Icon").texture = Art.material("gold")
	%Amounts.get_node("metal/Icon").texture = Art.material("metal")
	%Amounts.get_node("experience/Icon").texture = Art.material("xp")
	_body.add_child(_grant_row)
	_body.move_child(_grant_row, %Amounts.get_index())
	_grant_row.add_theme_constant_override("separation", 10)
	_grant_row.add_child(_grant_party)
	_grant_row.add_child(_grant_title)
	_grant_title.size_flags_horizontal = SIZE_EXPAND_FILL
	_grant_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_grant_title.add_theme_font_size_override("font_size", 17)
	_grant_title.add_theme_color_override("font_color", Art.PAPER)
	_grant_row.hide()
	_icon.draw.connect(_draw_icon)
	_icon.get_parent().add_child(_journal)
	_journal.text = "В журнале"
	_journal.custom_minimum_size = Vector2(136, 48)
	_journal.size_flags_vertical = SIZE_SHRINK_CENTER
	Interface.button(_journal, "secondary")
	_journal.hide()
	_journal.pressed.connect(_open_journal)
	_back.pressed.connect(_request.bind(close_requested))
	_retry.pressed.connect(_request.bind(retry_requested))
	_body.add_child(_keep)
	_body.move_child(_keep, %Recovery.get_index() + 1)
	_keep.custom_minimum_size.y = 48
	_keep.pressed.connect(_keep_rule)
	_body.add_child(_study)
	_body.move_child(_study, %Develop.get_index())
	_study.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_study.add_theme_font_size_override("font_size", 17)
	_body.add_child(_metal)
	_body.move_child(_metal, %Develop.get_index())
	_metal.custom_minimum_size.y = 48
	_metal.clip_text = true
	_metal.add_theme_font_size_override("font_size", 18)
	_metal.pressed.connect(_request.bind(metal_requested))
	%Develop.clip_text = true
	%Develop.pressed.connect(_request.bind(progress_requested))
	%Bag.pressed.connect(_bag_action)
	_gear.pressed.connect(_gear_action)
	%Stats.mouse_filter = MOUSE_FILTER_PASS
	_scroll.get_v_scroll_bar().focus_mode = FOCUS_NONE
	_body.resized.connect(_fit_body)
	resized.connect(_fit_body)
	_body.add_child(_episodes)
	_body.move_child(_episodes, 1)
	_episodes.hide()
	_overview.custom_minimum_size.y = BODY_LIMIT
	_overview.hide()
	_body.add_child(_overview)
	_body.move_child(_overview, 0)
	_overview.jump.pressed.connect(_follow_result)
	_overview.selected.connect(_open_chapter)
	_chapter_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	Interface.label(_chapter_text, "body")
	_body.add_child(_chapter_text)
	_body.move_child(_chapter_text, 1)
	_body.add_child(_assistance)
	_body.move_child(_assistance, 2)
	_overview.add_child(_peer)
	_overview.move_child(_peer, _overview._reward.get_index() + 1)
	_peer.custom_minimum_size.y = 48
	Interface.button(_peer, "secondary")
	_peer.pressed.connect(_open_peer)
	_peer.hide()
	var footer := _back.get_parent()
	footer.add_child(_details)
	footer.add_child(_training)
	_training.hide()
	_training.text = "К умениям"
	_training.tooltip_text = "Проверить цену открытия первых умений для гильдии. Оплата отдельно."
	_training.size_flags_horizontal = SIZE_EXPAND_FILL
	_training.add_theme_font_size_override("font_size", 17)
	_training.pressed.connect(_request.bind(progress_requested))
	_details.hide()
	_chapter_text.hide()
	footer.move_child(_details, _retry.get_index())
	_details.size_flags_horizontal = SIZE_EXPAND_FILL
	_retry.size_flags_stretch_ratio = 1.4
	_details.pressed.connect(_toggle_details)
	_scroll.get_v_scroll_bar().value_changed.connect(_details_caption)
	_back.custom_minimum_size.x = 48
	_back.size_flags_horizontal = SIZE_SHRINK_BEGIN
	Interface.button(_back, "back")
	for button: Button in [_details, _retry, _gear, %Bag]:
		button.clip_text = true
		button.add_theme_font_size_override("font_size", 17)
	visibility_changed.connect(_on_visibility)
	_on_visibility()


# Одна выбранная цель и одна конкретная вещь. Предложение без цели сюда не попадает.
func _issued_metal(view: Dictionary, node: Dictionary) -> Dictionary:
	if (view.get("won") != true or view.get("goal_met") != false or view.get("has_find") != true
			or not view.get("salvage_find") is Dictionary or view.get("bonus",false)
			or view.get("order","") != "" or view.get("repeat",false) or view.get("set_target") is Dictionary):
		return {}
	var find: Dictionary = view.salvage_find
	for field in ["run_id","attempt_id","find_id"]:
		if not _positive_id(view.get(field)):
			return {}
	var metal := preload("res://r02/insignia/goal_strip.gd")._amount(find,"metal")
	if (metal <= 0 or find.get("item_id") != view.find_id or find.get("focus_id") != node.id
			or not find.get("remaining") is Dictionary):
		return {}
	for field in ["gold","metal"]:
		var left: Variant = find.remaining.get(field)
		if not left is String or not left.is_valid_int() or str(int(left)) != left or int(left) < 0:
			return {}
	return {"id":node.id, "item_id":view.find_id, "metal":metal, "cost":node.cost, "have":node.have,
		"effect":node.effect, "direct":true, "remaining":find.remaining,
		"run_id":view.run_id, "attempt_id":view.attempt_id}


func metal_candidate(view: Dictionary) -> Dictionary:
	if not view.get("focus") is Dictionary:
		return {}
	var node: Dictionary = view.focus
	if not node.get("ready", false) or node.get("selected", true) or not node.busy_reason.is_empty():
		return {}
	if int(node.missing.gold) != 0 or int(node.missing.metal) != 1:
		return {}
	if view.get("goal_selected") == true:
		return _issued_metal(view,node)
	var source: Dictionary = node.source
	if source.get("kind") != "salvage" or int(source.get("metal", 0)) <= 0:
		return {}
	if not source.get("item_id") is String or source.item_id.is_empty():
		return {}
	return {"id":node.id, "item_id":source.item_id, "metal":int(source.metal),
		"cost":node.cost, "have":node.have, "effect":node.effect, "direct":true}


static func _route_fields(row: Dictionary) -> bool:
	for key in ["route_id", "difficulty"]:
		var value: Variant = row.get(key)
		if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or value < 0 or value > 255 or value != int(value):
			return false
	return true


# В карточке только открываем выбор. Актуальный ключ и доступность
# каждого источника карта проверяет по свежей выдаче.
func _remaining_caption(view: Dictionary) -> void:
	_resume.text = "К оставшимся целям"
	_resume.tooltip_text = ""
	var loot: Variant = remaining.get("loot")
	if not loot is Dictionary or loot.get("reached") != false:
		return
	if loot.get("reason") is String:
		_resume.tooltip_text = loot.reason
	if (view.get("goal_selected") != true or view.get("goal_met") != false
			or view.get("order", "") != "" or view.get("bonus", false)
			or loot.get("available") != true or loot.get("reason") != ""
			or not _route_fields(remaining) or not loot.get("alternatives") is Array):
		return
	for key in ["run_id", "attempt_id"]:
		var id: Variant = view.get(key)
		if not id is String or not id.is_valid_int() or int(id) <= 0 or str(int(id)) != id:
			return
	for row in loot.alternatives:
		if not row is Dictionary or not _route_fields(row):
			continue
		var index: Variant = row.get("index")
		if typeof(index) not in [TYPE_INT, TYPE_FLOAT] or index < 0 or index > 9007199254740991 or int(index) != index:
			continue
		if row.route_id == remaining.route_id and row.difficulty == remaining.difficulty:
			continue
		_resume.text = "Выбрать путь к цели"
		_resume.tooltip_text = "Продолжить на прежнем пути с прежними условиями или открыть карту для отдельного похода. На другом пути нет привязки к набору и личной цели. Отправка после подтверждения."
		return


func present(view: Dictionary, goal := "", hero_id := "", active := false, workshop := false) -> void:
	if not is_node_ready():
		await ready
	_volley.hide()
	_impact.hide()
	$Center.show()
	_show_order(view, active)
	workshop_find = {}
	if not active and not workshop:
		workshop_find = preload("res://r02/map/source_trip.gd").from_report(view,view.get("receipt_home",{}))
	_workshop.visible = not active and (workshop or not workshop_find.is_empty())
	_workshop.text = "Вернуться к вещи в мастерской" if workshop_find.is_empty() else (
		"Мастерская · проверить заточку №%s" % workshop_find.item_id)
	_workshop.tooltip_text = "Открыть мастерскую. Расход подтверждается отдельно."
	_running = active
	adjust_origin = {}
	_cover_choice = {}
	_adjust.disabled = false
	_quick = {}
	income.present(view, active)
	remaining = {}
	if not active and view.get("continuation") is Dictionary:
		var source: Dictionary = view.continuation
		if source.get("assignment_id", "") != "" and source.assignment_id == view.get("run_id") and source.get("attempt_id", "") != "" and source.attempt_id == view.get("attempt_id") and source.get("slots", []).size() == 5 and source.slots == view.get("slots") and source.get("route_id") == view.get("route_id") and source.get("difficulty") == view.get("difficulty"):
			for kind in ["personal", "loot"]:
				if source.get(kind) is Dictionary and source[kind].get("reached") == false:
					remaining = source.duplicate(true)
	_remaining_caption(view)
	_resume.visible = not remaining.is_empty()
	_resume.accessibility_description = _resume.tooltip_text
	_target = view.set_target if not active and view.get("set_target") is Dictionary else {}
	_comparison.visible = not _target.is_empty()
	_replace.disabled = false
	_replace.visible = not str(_target.get("key", "")).is_empty()
	_replace.text = "Проверить замену в наборе" if _target.has("impact") else "Подтвердить замену только в этом наборе"
	if _target.has("impact") and not _target.impact is Dictionary:
		_replace.hide()
	if _comparison.visible:
		var t := _target
		var lines := PackedStringArray(["%s · набор %d · %s" % [t.hero, int(t.preset) + 1, t.set_name]])
		if t.get("actual") is Dictionary:
			lines.append("По этому назначению · побед %s, совпадений с целью %s" % [t.actual.wins, t.actual.targets])
		lines.append("%s → %s" % [t.previous if not t.previous.is_empty() else "Свободное место", t.name if not t.id.is_empty() else "не найдено"])
		if not t.owner.is_empty():
			lines.append("Носит · " + t.owner)
		if not t.before.is_empty() and not t.id.is_empty():
			lines.append("Было · " + t.before + "\nСтанет · " + t.after)
		lines.append(t.reason if not t.reason.is_empty() else "Экипировка изменится только после применения набора.")
		if t.has("impact") and not t.impact is Dictionary:
			lines.append("Не удалось проверить затронутые вещи. Откройте свежий итог.")
		_comparison.text = "\n".join(lines)
	var won: bool = view.get("won", false)
	%Emblem.visible = not active
	_retry.text = "Подготовить повтор" if not active and view.get("route_id") != null and int(view.route_id) >= 0 else "Карта"
	%Emblem.texture = VICTORY if won else DEFEAT
	%Outcome.text = "Победа" if won else "Поражение"
	%Outcome.modulate = Color("#ffdd9d") if won else Color("#ffad94")
	%Stats.accessibility_description = ""
	var hall := "Зал %d из 3" % view.room if int(view.room) in [1, 2, 3] else "Зал %d" % view.room
	if active:
		%Outcome.text = "Поход на паузе" if view.paused else "Поход продолжается"
		%Outcome.modulate = Color("#ffdd9d")
		%Stats.text = "%s   ·   %s   ·   ×%d" % [view.title, hall, int(view.speed)]
		%Stats.tooltip_text = %Stats.text
	else:
		var duration := Income.combat_time(view)
		%Stats.text = hall if duration.is_empty() else hall + " · " + duration
		%Stats.tooltip_text = %Stats.text
		if view.get("steps") is String and view.steps.is_valid_int() and int(view.steps) > 0:
			%Stats.accessibility_description = "Последний поход · шагов " + view.steps
			%Stats.tooltip_text += "\n" + %Stats.accessibility_description
	var message: String = view.get("message", "")
	if view.has("difficulty"):
		%Stats.text += "    ·    " + ("Повышенная сложность" if int(view.difficulty) > 0 else "Базовая сложность")
		if view.has("grant_version"):
			%Stats.tooltip_text += "\nМаршрут №%d · таблица наград %d" % [int(view.route_id) + 1, int(view.grant_version)]
	var outcome := Overview.loot_outcome(view)
	if not active and not outcome.is_empty():
		if view.goal_met:
			outcome += ". Защищена от авторазбора."
		message = (outcome + "\n" + message).strip_edges()
	if not active and not Overview.solo_loss(view).is_empty() and not view.get("goal_selected", false):
		message = "Перед повтором можно изменить строй или набор героя."
	_fill_rewards(view if won else {})
	_grant_party.clear()
	_grant_title.text = ""
	_grant_row.visible = not active and %Amounts.visible and _grant_party.receipt(view)
	if _grant_row.visible:
		_grant_title.text = "Зачислено за эту вылазку · " + _grant_party.names
	_attempt = view
	_show_peer(view, active)
	_journal.visible = not _journal_id().is_empty()
	_journal.tooltip_text = "Открыть запись о находке №%s · %s" % [view.find_id, view.title] if _journal.visible else ""
	if _journal.visible and view.journal_link.get("tasks") == true:
		_journal.tooltip_text += ". Сравнить задачи без смены цели."
		var note: Variant = view.journal_link.get("text")
		if (view.get("goal_selected") == true and view.get("goal_met") == false
				and note is String and not note.strip_edges().is_empty()):
			message = (message + "\n" + note.strip_edges()).strip_edges()
			_journal.tooltip_text += " " + note.strip_edges()
	_fill(%Message, message)
	_journal.accessibility_description = _journal.tooltip_text
	_show_episodes()
	find_origin = {} if active else preload("res://r02/gear/find_trip.gd").capture(view, hero_id)
	if view.get("journal_id") == "shift" and (view.get("has_find") != true or not _positive_id(view.get("find_id"))):
		find_origin = {}
	_moment = Decisions.moment(view)
	_person = 0
	var preferred: String = view.get("review_hero", _moment.get("hero", ""))
	for i in view.get("members", []).size():
		if view.members[i].hero_id == preferred:
			_person = i
			break
	_adjust.visible = not active and view.get("can_adjust", false)
	_show_battle(view.get("battle"), view.get("members", []))
	_default_develop = "Изучить и настроить" if goal.is_empty() else goal + "    ·    Изучить и настроить"
	var origin: Variant = view.get("study_origin")
	_study_origin = {}
	if (origin is Dictionary and origin.get("id") is String and not origin.id.is_empty()
			and origin.get("title") is String and not origin.title.is_empty()):
		_study_origin = origin
	_show_study(view)
	_scroll.show()
	_scroll.scroll_vertical = 0
	var amount := str(view.get("auto_metal", ""))
	_auto = not amount.is_empty()
	_return_id = ""
	var owner: String = view.get("find_owner_id", "")
	_gear_hero = "№" + hero_id if not hero_id.is_empty() else ""
	var home: Variant = view.get("receipt_home")
	if not _gear_hero.is_empty() and home is Dictionary and home.get("hero_id") == hero_id and home.get("hero_name") is String:
		_gear_hero += " " + home.hero_name.strip_edges()
	_other_owner = not owner.is_empty() and owner != hero_id
	_fill(%Recovery, ("Авторазбор · металл +%s. %s" % [amount, view.get("auto_reason", "")]) if _auto else "")
	_receipt_info = {}
	_keep.hide()
	if not active and view.get("return_info") is Dictionary:
		var info: Dictionary = view.return_info
		if (_positive_id(info.get("id")) and info.id == view.get("find_id") and info.get("by_quality") == true
				and info.get("status") is String and info.get("reason") is String and Decisions.counter(info, "metal") > 0):
			_receipt_info = info
			_fill(%Recovery, "Авторазбор №%s · %s" % [info.id, Automatic.receipt_caption(info)])
			_keep.text = Automatic.keep_caption(info)
			_keep.visible = not _keep.text.is_empty() and (income.recent.is_empty() or info.id in income.recent)
	# Старая выдача без квитанции использовала только auto_available.
	# При наличии квитанции чужой или уже возвращённый экземпляр исключён.
	if (_auto and not active and won and view.get("auto_available") == true
			and view.get("has_find") == false and _positive_id(view.get("find_id"))):
		if not view.has("return_info") or (_receipt_info.get("status") == "available"
				and _receipt_info.get("returned") == false and str(int(_receipt_info.metal)) == amount):
			_return_id = view.find_id
	_overview.visible = not active and view.get("won") is bool
	_details.visible = _overview.visible
	_details.accessibility_description = ""
	if not _overview.visible:
		_overview.goal_strip.present({})
	_chapter_text.hide()
	_assistance.present(preload("res://r02/receipt/assistance.gd").note(view)
		if _overview.visible and view.get("manual_report") == true else {})
	if _overview.visible:
		var linked: bool = chapter_requested.has_connections() and not view.get("bonus", false)
		for key in ["run_id", "attempt_id"]:
			linked = linked and view.get(key) is String and not view[key].is_empty()
		_overview.present(view, _moment, linked)
		_describe_focus()
		_details_caption(0)
		if view.get("briefing") is Dictionary and not str(view.briefing.get("text", "")).is_empty():
			_fill(_chapter_text, "Двор сейчас\n" + view.briefing.text)
		var jump := _overview.jump
		jump.accessibility_description = ""
		_quick = _quick_origin()
		Interface.button(jump, "secondary" if _quick.is_empty() else "primary")
		if not _quick.is_empty():
			jump.text = "Подготовить №" + _quick.hero_id
			jump.show()
		elif _resume.visible:
			jump.text = _resume.text
			jump.accessibility_description = _resume.tooltip_text
			jump.show()
		elif _overview.participant >= 0 and _overview.participant < _tabs.size():
			jump.text = "Личный итог · " + _tabs[_overview.participant].text
			jump.show()
		jump.tooltip_text = jump.text if _quick.is_empty() else "Тот же путь и сложность · изменить строй или набор без отправки"
		if not jump.accessibility_description.is_empty():
			jump.tooltip_text = jump.accessibility_description
	_training.visible = _study_origin.is_empty() and not active and won and goal.is_empty() and not _auto and not _resume.visible and _can_train(view, hero_id)
	_arrange_actions(won, view.get("has_find", true), active)
	_sent = false
	if visible:
		_on_visibility()
	else:
		show()


func _show_study(view: Dictionary) -> void:
	_has_focus_goal = view.get("focus") is Dictionary
	%Develop.text = _default_develop
	_study.text = ""
	_metal.tooltip_text = ""
	var research: Variant = view.focus if view.get("focus") is Dictionary else view.get("suggested")
	research_id = ""
	_study.visible = research is Dictionary
	if _study.visible:
		research_id = research.id
		var title := "Цель гильдии" if view.get("focus") is Dictionary else "Для текущего набора"
		_study.text = "%s · %s\n%s\nЗолото %s/%s · металл %s/%s · %s" % [title, research.title,
			research.effect, research.have.gold, research.cost.gold, research.have.metal, research.cost.metal,
			Research.caption(research)]
		if view.get("contribution_enabled", false) and view.get("focus") is Dictionary and research.get("contribution") is Dictionary:
			var totals := preload("res://r02/map/contribution.gd").totals(research.contribution)
			_study.text += "\nВклад в текущую цель\n" + "\n".join(totals)
		%Develop.text = ("Проверить цену · " if research.available else "К условиям · ") + research.title
	metal_goal = {} if _running else metal_candidate(view)
	_metal.visible = not metal_goal.is_empty()
	if _metal.visible:
		_metal.text = "Проверить разбор №%s · +%d металла" % [metal_goal.item_id, metal_goal.metal]
		if metal_goal.has("remaining"):
			_metal.tooltip_text = "Другая находка №%s. После разбора и отдельной оплаты «%s» останется %s золота и %s металла." % [
				metal_goal.item_id, view.focus.title, metal_goal.remaining.gold, metal_goal.remaining.metal]
		else:
			_metal.tooltip_text = view.focus.source.text
		_metal.accessibility_description = _metal.tooltip_text
		_study.text += "\n" + _metal.tooltip_text
	if not _study_origin.is_empty():
		research_id = _study_origin.id
		%Develop.text = "К условиям · " + _study_origin.title
	%Develop.tooltip_text = %Develop.text



# Выплата другой группы меняет только текущий запас. Снимок открытой
# попытки, кнопки и выбранный герой остаются прежними.
func refresh_focus(focus: Dictionary) -> void:
	if _overview.visible:
		_overview.refresh_focus(focus)
		_describe_focus()
		if not _has_focus_goal and focus.is_empty():
			return
		var restore := _metal.has_focus() or _training.has_focus()
		_show_study({"focus":null if focus.is_empty() else focus, "goal_selected":_attempt.get("goal_selected",false),
			"contribution_enabled":_attempt.get("contribution_enabled", false)})
		_training.hide()
		_arrange_actions(_attempt.won, _attempt.get("has_find", true))
		if restore and %Develop.is_visible_in_tree():
			%Develop.grab_focus()


func _describe_focus() -> void:
	_details.accessibility_description = ""
	if _overview.goal_strip.visible:
		_details.accessibility_description = "Сейчас в казне\n" + _overview.goal_strip.accessibility_description


static func _can_train(view: Dictionary, hero_id: String) -> bool:
	if hero_id.is_empty() or view.get("focus") != null or view.get("set_target") is Dictionary or view.get("goal_selected", false):
		return false
	if view.get("until_personal") is Dictionary or view.get("bonus", false) or view.get("order", "") != "":
		return false
	var research: Variant = view.get("suggested")
	if not research is Dictionary or research.get("id") != "training" or research.get("available") != true:
		return false
	if research.get("ready") != true or research.get("funded") != true or research.get("busy_reason") != "":
		return false
	var home: Variant = view.get("receipt_home")
	if not home is Dictionary or home.get("hero_id") != hero_id or home.get("storage_hold", false):
		return false
	for hero in home.get("heroes", []):
		if hero.get("id") == hero_id:
			return hero.get("busy_reason") == ""
	return false


func _show_order(view: Dictionary, active: bool) -> void:
	escort_origin = {}
	if not active and view.get("receipt_home") is Dictionary and not view.get("set_target") is Dictionary:
		escort_origin = preload("res://r02/receipt/escort.gd").origin(view,view.receipt_home)
	for child in _order.get_children():
		_order.remove_child(child)
		child.queue_free()
	_decline.visible = view.get("bonus", false) and view.get("can_decline", false)
	var kind: String = view.get("order", "")
	_order.visible = kind in ["escort", "mining", "blueprint"]
	if not _order.visible:
		return
	if kind == "escort":
		var result := preload("res://r02/insignia/escort_result.gd").new()
		if not active and result.present(view):
			_order.add_child(result)
		else:
			result.free()
			var who := "Охрана · герой №" + str(view.get("protected_hero_id", ""))
			if view.get("escort_failed", false):
				_order_line("escort_failed", who + " выбыл. Бонус за охрану потерян.")
			else:
				_order_line(kind, who + (" под защитой" if active else ""))
	elif kind == "mining":
		_order_line(kind, "Заказ гильдии · добыча")
	else:
		_order_line(kind, "За чертежом · дополнительная встреча без второй обычной выдачи")
	if _decline.visible:
		_order_line("blueprint", "Добавка на паузе." if view.get("paused", false) else "Добавка продолжается.")
	if view.get("secured", false):
		_order_line("secured", "Обычная награда сохранена.")
	if int(view.get("alloy", "0")) > 0:
		_order_line("alloy", "Сплав за эту вылазку · +" + str(view.alloy))
	if view.get("plan_escort", false):
		_order_line("plan_escort", "Получен чертёж за охрану.")
	if view.get("plan_mining", false):
		_order_line("plan_mining", "Получен чертёж за добычу.")
	if view.get("bonus_won") != null:
		_order_line("blueprint", "Дополнительная встреча выиграна." if view.bonus_won else "Добавка завершена без нового чертежа.")


func _order_line(key: String, text: String) -> void:
	var line := HBoxContainer.new()
	_order.add_child(line)
	line.add_theme_constant_override("separation", 12)
	var icon := TextureRect.new()
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(26, 26)
	icon.texture = Art.material(key)
	line.add_child(icon)
	var label := Label.new()
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.text = text
	line.add_child(label)


# Текущий максимум берём у участника, а не у выбранного во дворе героя.
static func _free_member(home: Variant, id: String) -> Dictionary:
	if id.is_empty() or not home is Dictionary or not home.get("heroes") is Array:
		return {}
	var found := {}
	for hero in home.heroes:
		if hero is Dictionary and hero.get("id") == id:
			if not found.is_empty() or hero.get("busy_reason") != "":
				return {}
			found = hero
	return found


func _forecast_caption(member: Dictionary, room: int) -> void:
	_forecast.text = "Сравнить в зале %d · %s" % [room, member.name]
	_forecast.tooltip_text = ""
	if (_running or not _forecast.visible or _attempt.get("won") != false
			or _attempt.get("room") != room or member.get("room") != room
			or member.get("hero_hp") != 0 or _attempt.get("bonus", false)
			or _attempt.get("order", "") != "" or not member.get("hero_id") is String):
		return
	var current := _free_member(_attempt.get("receipt_home"), member.hero_id)
	var hp: Variant = current.get("health")
	if not hp is String or not hp.is_valid_int() or int(hp) <= 0 or str(int(hp)) != hp:
		return
	_forecast.text = "№%s · зал %d · в конце 0 ОЗ · сейчас до %s ОЗ · сравнить наборы" % [
		member.hero_id, room, hp]
	_forecast.tooltip_text = "Сейчас с надетыми вещами и умениями — до %s ОЗ. Проверить два набора в этом зале без отправки." % hp


func _skill_note(member: Dictionary, members: Array) -> String:
	var id: String = member.hero_id
	if (_running or id.is_empty() or not _attempt.get("won") is bool
			or not _attempt.get("attempt_id") is String or _attempt.attempt_id.is_empty()
			or not _attempt.get("slots") is Array or _attempt.slots.size() != 5
			or _attempt.slots.count(id) != 1 or members.filter(func(m): return m.hero_id == id).size() != 1):
		return ""
	var stop: Variant = _attempt.get("until_personal")
	var goal := ""
	if stop is Dictionary and stop.get("hero_id") == id:
		goal = Income.GOAL_SKILL.get(stop.get("id"), "")
		if goal.is_empty():
			return ""
	return Decisions.skill_note(member, goal)


func _show_battle(report: Variant, members: Array) -> void:
	for child in %Battle.get_children():
		if child is Recipient:
			%Battle.remove_child(child)
			child.queue_free()
	_sign.present({}, "")
	_care.clear()
	_care_text.text = ""
	_care_row.hide()
	%Battle.visible = report is Dictionary
	for i in _tabs.size():
		_tabs[i].visible = %Battle.visible and i < members.size()
		if _tabs[i].visible:
			_tabs[i].text = "№%s %s" % [members[i].hero_id, members[i].name]
			_tabs[i].tooltip_text = _tabs[i].text
			_tabs[i].modulate = Color("#ffda99") if i == _person else Color.WHITE
	_compare.visible = %Battle.visible and not members.is_empty()
	_path.hide()
	_inspect.visible = %Battle.visible and report.get("volley_hits") is Array and not report.volley_hits.is_empty()
	_forecast.visible = _compare.visible and _attempt.get("compare_enabled", false) and int(report.room) in [1, 2, 3]
	if not %Battle.visible:
		return
	var heading := "Зал %d · %s" % [int(report.room), report.reason]
	if not members.is_empty() and _sign.present(_attempt, members[_person].hero_id) and not _moment.is_empty():
		heading += "\n" + str(_moment.text)
	_fill(%Battle.get_node("Moment/Heading"), heading)
	_results.hide()
	var lines := PackedStringArray()
	if not members.is_empty():
		var member: Dictionary = members[_person]
		var ticks := int(report.get("ticks", 0))
		if _care.present(member, members, ticks):
			_care_text.text = "Зал %d · %s" % [report.room, _care.caption]
			_care_row.show()
		var preferred: String = path_choices.get(member.hero_id, "")
		var stop: Variant = _attempt.get("until_personal")
		if stop is Dictionary and stop.hero_id == member.hero_id:
			preferred = stop.id
		var path := Personal.return_path(member, preferred)
		_path.visible = not path.is_empty()
		if _path.visible:
			_path_id = path.id
			var missing: Variant = path.get("missing")
			var caption := Personal.title(path)
			var priced := Decisions.counter(missing, "gold") >= 0 and Decisions.counter(missing, "metal") >= 0
			if priced and (missing.gold > 0 or missing.metal > 0):
				caption += " · при открытии не хватало %d золота и %d металла" % [int(missing.gold), int(missing.metal)]
			_path.text = caption
			if path.has("return_step") or not priced:
				_path.text = Personal.caption(path) + " · " + member.name
			_path.tooltip_text = caption + ". Нажмите для пересчёта."
		_adjust.text = "Изменить строй или набор · " + member.name
		_adjust.tooltip_text = "Тот же маршрут и сложность. Отправка отдельно."
		var note := _skill_note(member, members)
		var effect := "" if _running else Decisions.pair_effect(_attempt, member)
		var history := Decisions.comparison(_attempt, _person)
		if not effect.is_empty():
			history += "\nПопытка №%s · %s" % [_attempt.attempt_id, effect]
		if not note.is_empty():
			history += "\nПоследний зал · " + note
		_fill(_results, history)
		_compare.text = ("Настроить наборы · " if _forecast.visible else "Сравнить наборы · ") + member.name
		_compare.tooltip_text = ""
		if (not note.is_empty() or not effect.is_empty()) and not _free_member(_attempt.get("receipt_home"), member.hero_id).is_empty():
			_compare.text = "№%s · проверить приёмы в наборах" % member.hero_id
			_compare.tooltip_text = "%s №%s · сравнить текущие наборы без применения." % [member.name, member.hero_id]
			if not effect.is_empty() and member.get("pair") == "guard":
				_compare.text = "№%s · проверить нагрудник и обувь в наборах" % member.hero_id
				_compare.tooltip_text += " Для связки «Защита» нужны нагрудник и обувь от +1. Срабатывает раз за зал при первом дошедшем обходе."
			elif note.is_empty():
				_compare.text = "№%s · проверить связки в наборах" % member.hero_id
				_compare.tooltip_text += " Проверьте связку и обе вещи перед выбором."
		_compare.accessibility_description = _compare.tooltip_text
		_forecast_caption(member, int(report.room))
		_compare.clip_text = true
		lines.append("%s №%s · +%d опыта за вылазку" % [member.name, member.hero_id, int(member.xp)])
		if not _running:
			var action := Episodes.personal(_attempt, member)
			if not action.is_empty():
				lines.append(action)
		var healing := Income.healing_line(member)
		if not healing.is_empty():
			lines.append("За вылазку · " + healing)
		if int(member.get("shield_bonus", 0)) > 0:
			lines.append("За вылазку · дополнительно снято щита пробитием %s" % member.shield_bonus)
		lines.append("Последний зал")
		var links: Array[Dictionary] = []
		lines.append_array(Decisions.personal(member, _attempt.won, members, ticks, links))
		Decisions.cover_links(member.hero_id, members, ticks, links)
		if not _running:
			for entry in Episodes.rooms(_attempt, true):
				Decisions.cover_links(member.hero_id, entry.members, int(entry.battle.ticks), links, true)
		for link in links:
			var recipient := Recipient.new(link, link.get("author_id", member.hero_id), members)
			if link.hero_id == member.hero_id and link.has("author_id"):
				recipient.hero_id = link.author_id
				recipient.button.text = "Итог · %s №%s" % [link.author_name, link.author_id]
				recipient.button.tooltip_text = recipient.button.text
			if link.get("previous_room", 0) > 0:
				var contact := Episodes.cover_contact(_attempt, link.previous_room, link.author_id)
				recipient.set_meta("cover_contact", contact)
				recipient.button.focus_entered.connect(_choose_cover.bind(contact))
			%Battle.add_child(recipient)
			%Battle.move_child(recipient, %Battle.get_node("Summary").get_index())
			recipient.button.pressed.connect(_pick_recipient.bind(recipient))
		lines.append_array(_facts(member, not _running, note))
		if not _running and not preferred.is_empty() and member.get("path") is Dictionary and member.path.hero_id == member.hero_id:
			var current := Personal.choose(member.path, preferred)
			if current.id == preferred:
				var progress := _current_progress(current)
				if not progress.is_empty():
					lines.append(progress)
		lines.append("Отряд · всего за последний зал")
		if Decisions.counter(member.get("facts"), "shield_left") >= 0:
			lines.append("Щит у оставшихся врагов · %d" % member.facts.shield_left)
	lines.append_array(_facts(report))
	_fill(%Battle.get_node("Summary"), "\n".join(lines))
	_fill(%Battle.get_node("Advice"), report.advice if Overview.solo_loss(_attempt).is_empty() else "")
	if not %Stats.text.contains("Разбор боя"):
		%Stats.text += "    ·    Разбор боя ниже ↓"


func _pick_recipient(row: Recipient) -> void:
	if _sent or not row.is_visible_in_tree() or _impact.visible or _volley.visible:
		return
	var contact: Dictionary = row.get_meta("cover_contact", {})
	if row.has_meta("cover_contact") and (contact.is_empty()
			or Episodes.cover_contact(_attempt, contact.room, contact.author) != contact):
		return
	for i in _attempt.members.size():
		if _attempt.members[i].hero_id == row.hero_id and i < _tabs.size() and _tabs[i].visible:
			_pick_person(i)
			if not contact.is_empty():
				for child in %Battle.get_children():
					if child is Recipient and child.get_meta("cover_contact", {}) == contact:
						child.button.grab_focus()
						return
			_tabs[i].grab_focus()
			return


func _pick_person(index: int) -> void:
	if _sent or index < 0 or index >= _attempt.members.size():
		return
	if not _cover_choice.is_empty():
		_cover_choice = {}
		_adjust.disabled = false
		_adjust.visible = not _running and _attempt.get("can_adjust", false)
	_person = index
	_show_battle(_attempt.battle, _attempt.members)
	_arrange_actions(_attempt.won, _attempt.get("has_find", true), _running)


func _episode_button(caption: String) -> Button:
	var button := Button.new()
	button.text = caption
	button.tooltip_text = caption
	button.clip_text = true
	button.custom_minimum_size.y = 44
	button.add_theme_font_size_override("font_size", 16)
	_episodes.add_child(button)
	return button


func _show_episodes() -> void:
	_origin = null
	for child in _episodes.get_children():
		_episodes.remove_child(child)
		child.queue_free()
	var window := Episodes.rear(_attempt)
	if not window.is_empty():
		if _running:
			var line := Label.new()
			line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			line.text = "В фоне · " + Episodes.caption(window)
			_episodes.add_child(line)
		else:
			for i in _attempt.members.size():
				var member: Dictionary = _attempt.members[i]
				if member.hero_id == window.hero_id and i < _tabs.size():
					var caption := "В фоне · " + Episodes.caption(window) + " · Итог · " + str(member.name)
					var hero := _episode_button(caption)
					hero.pressed.connect(_pick_episode.bind(hero, i))
					break
	for entry in Episodes.rooms(_attempt):
		var title := "Предыдущий зал"
		if entry == _attempt.get("watched_room"):
			title = "Выбранный зал"
		var button := _episode_button("%s %d · разобрать залп" % [title, entry.battle.room])
		var pair: Variant = entry.battle.get("sweep_pair")
		if pair is Dictionary and not preload("res://r02/insignia/sweep_preview.gd").report(entry.battle, entry.members, entry.attempt_id).is_empty():
			for member in entry.members:
				if pair.hero_id == member.hero_id:
					button.text += " и Размах · " + str(member.name)
					button.tooltip_text = button.text
					break
		button.pressed.connect(_open_volley.bind(entry, button))
	_episodes.visible = _episodes.get_child_count() > 0


func _pick_episode(button: Button, index: int) -> void:
	if _sent or not button.is_visible_in_tree() or _running:
		return
	var window := Episodes.rear(_attempt)
	if window.get("hero_id") == _attempt.members[index].hero_id:
		_pick_person(index)
		_tabs[index].grab_focus()


func _open_personal_room() -> void:
	var hero: Dictionary = _attempt.members[_person]
	var fact := Episodes.fact(_attempt, hero, true)
	if not fact.has("entry"):
		return
	var source: Dictionary = fact.entry
	var hits: Variant = source.battle.get("volley_hits")
	if not Volley.valid_hits(hits):
		return
	var note: String = fact.line
	if _attempt.get("income") is Dictionary:
		note = "Последний поход серии · №%d\n" % int(_attempt.cycle) + note
	var member: Dictionary = fact.member
	if typeof(member.get("hero_hp")) in [TYPE_INT, TYPE_FLOAT] and member.hero_hp >= 0:
		note += "\nЗдоровье в конце зала · %d" % member.hero_hp
	_origin = _tabs[_person]
	_saved_scroll = _scroll.scroll_vertical
	$Center.hide()
	_volley.report(source.battle, source.members, _origin.text, source.attempt_id,
			{"hero_id":hero.hero_id, "actor_id":member.actor_id, "line":note})


func _open_volley(entry: Dictionary = {}, button: Button = null) -> void:
	var origin := _inspect if button == null else button
	if _sent or not origin.is_visible_in_tree() or (button != null and entry not in Episodes.rooms(_attempt)):
		return
	_origin = origin
	_saved_scroll = _scroll.scroll_vertical
	var source := _attempt if button == null else entry
	var members: Array = source.get("members", [])
	var who: String = members[_person].name if button == null and not members.is_empty() else "Отряд"
	$Center.hide()
	_volley.report(source.battle, members, who, source.get("attempt_id", ""))


func _resume_volley() -> void:
	$Center.show()
	if is_instance_valid(_origin) and _origin.is_visible_in_tree():
		_origin.grab_focus()
		if _origin in _tabs:
			_scroll.ensure_control_visible(_origin)
			_origin = null
			return
	_origin = null
	_scroll.set_deferred("scroll_vertical", _saved_scroll)


func expected_action(hero: String, id: String) -> String:
	for member in _attempt.get("members", []):
		if member.hero_id == hero:
			var path := Personal.return_path(member, id)
			var step: Dictionary = path.get("return_step", {})
			if step.get("status") == "ready" and step.kind == "skill":
				return step.action_id
	return ""


func _remaining_path() -> void:
	if _sent or not income.remaining.is_visible_in_tree() or income.personal_path.is_empty():
		return
	_sent = true
	path_requested.emit(income.personal_path.hero_id, income.personal_path.id)


func _path_hero() -> void:
	if not _sent and _path.is_visible_in_tree():
		_sent = true
		path_requested.emit(_attempt.members[_person].hero_id, _path_id)


func _origin_for(id: String, quick: bool) -> Dictionary:
	for key in ["run_id", "attempt_id"]:
		if not _attempt.get(key) is String or _attempt[key].is_empty():
			return {}
	if not _route_fields(_attempt):
		return {}
	if (not _attempt.get("slots") is Array or _attempt.slots.size() != 5
			or id.is_empty() or _attempt.slots.count(id) != 1):
		return {}
	return {"run_id":_attempt.run_id, "attempt_id":_attempt.attempt_id, "hero_id":id,
		"route_id":_attempt.route_id, "difficulty":_attempt.difficulty,
		"slots":_attempt.slots.duplicate(), "quick":quick}


func _quick_origin() -> Dictionary:
	if (_running or not _adjust.visible or _resume.visible or _auto or not adjust_requested.has_connections()
			or _attempt.get("can_adjust") != true or _attempt.get("income") is Dictionary
			or _attempt.get("repeat", false) or _attempt.get("away", false)):
		return {}
	var loss := Overview.solo_loss(_attempt)
	var home: Variant = _attempt.get("receipt_home")
	if loss.is_empty() or _free_member(home, loss.hero_id).is_empty():
		return {}
	var origin := _origin_for(loss.hero_id, true)
	if origin.is_empty() or _attempt.get("id", origin.run_id) != origin.run_id:
		return {}
	if not home.get("reports") is Array:
		return {}
	# Порядок отчётов меняется, пока другие отряды завершают походы.
	for report in home.reports:
		if report is Dictionary and report.get("id") == origin.run_id and report.get("attempt_id") == origin.attempt_id:
			if report.get("slots") == origin.slots and report.get("won") == false and report.get("room") == loss.room:
				return origin
	return {}


func _cover_origin(id: String, contact: Dictionary) -> Dictionary:
	var origin := _origin_for(id, false)
	var home: Variant = _attempt.get("receipt_home")
	if (origin.is_empty() or not home is Dictionary or not home.get("campaign_id") is String or home.campaign_id.is_empty()
			or contact.is_empty() or id not in [contact.author, contact.hit.victim_id]
			or Episodes.cover_contact(_attempt, contact.room, contact.author) != contact):
		return {}
	var ids := []
	for member in _attempt.members:
		if not _positive_id(member.hero_id) or member.hero_id in ids:
			return {}
		ids.append(member.hero_id)
	if origin.slots.filter(func(slot): return slot != "") != ids:
		return {}
	origin.cover_contact = contact
	origin.campaign_id = home.campaign_id
	return origin


func _cover_problem(id: String) -> String:
	if _cover_choice.get("origin", {}).is_empty() or _cover_choice.origin != _cover_origin(id, _cover_choice.contact):
		return "Запись изменилась. Откройте итог заново."
	if _attempt.get("can_adjust") != true or _running:
		return "Для этого итога доступен только просмотр."
	if _free_member(_attempt.receipt_home, id).is_empty():
		return "Герой №%s недоступен для подготовки." % id
	return ""


func _choose_cover(contact: Dictionary) -> void:
	var id: String = _attempt.members[_person].hero_id
	_cover_choice = {"contact":contact, "origin":_cover_origin(id, contact)}
	var reason := _cover_problem(id)
	_adjust.visible = true
	_adjust.disabled = not reason.is_empty()
	_adjust.text = reason if _adjust.disabled else "Изменить строй или набор · %s №%s" % [_attempt.members[_person].name, id]
	_adjust.tooltip_text = reason if _adjust.disabled else "Тот же маршрут и сложность. Esc вернёт к эпизоду."


func _adjust_hero(quick := false) -> void:
	if _sent or not _adjust.is_visible_in_tree():
		return
	if quick and (_quick.is_empty() or _quick != _quick_origin() or _person != 0):
		show_error("Условия изменились. Откройте итог заново.")
		return
	var id: String = _attempt.members[_person].hero_id
	if not quick and not _cover_choice.is_empty():
		var reason := _cover_problem(id)
		if not reason.is_empty():
			_fill(%Message, reason)
			_adjust.text = reason
			_adjust.disabled = true
			return
		adjust_origin = _cover_choice.origin
	else:
		adjust_origin = _origin_for(id, quick)
	_sent = true
	adjust_requested.emit(id, _attempt.attempt_id)


func _forecast_hero() -> void:
	if not _sent and _forecast.is_visible_in_tree():
		_sent = true
		forecast_requested.emit(_attempt.members[_person].hero_id, int(_attempt.battle.room))


func _compare_hero() -> void:
	if _sent or not _compare.is_visible_in_tree():
		return
	_sent = true
	compare_requested.emit(_attempt.members[_person].hero_id)


func resume_comparison(hero_id: String, forecast := false, personal := false, adjusting := false, origin := {}) -> void:
	if adjusting and origin.has("cover_contact"):
		var contact: Dictionary = origin.cover_contact
		if origin == _cover_origin(hero_id, contact):
			for i in _attempt.members.size():
				if _attempt.members[i].hero_id == hero_id:
					_pick_person(i)
					break
			for child in %Battle.get_children():
				if child is Recipient and child.get_meta("cover_contact", {}) == contact:
					child.button.grab_focus()
					return
		show_error("Не удалось подтвердить прежний эпизод. Проверьте итог.")
		return
	if adjusting and not origin.is_empty():
		var quick: bool = origin.get("quick", false)
		if origin != _origin_for(hero_id, quick) or (quick and origin != _quick_origin()):
			if quick:
				show_error("Условия изменились. Откройте итог заново.")
			_retry.grab_focus()
			return
		if quick:
			_scroll.scroll_vertical = 0
			_overview.jump.grab_focus()
			return
	for i in _attempt.get("members", []).size():
		if _attempt.members[i].hero_id == hero_id:
			_pick_person(i)
			if adjusting and _adjust.visible:
				_adjust.grab_focus()
			elif personal and _path.visible:
				_path.grab_focus()
			elif forecast and _forecast.visible:
				_forecast.grab_focus()
			else:
				_compare.grab_focus()
			return


# Текущий счёт из карточки героя, даже если итог открыли спустя несколько походов.
static func _current_progress(current: Dictionary) -> String:
	var marks: Variant = current.get("milestones")
	if not marks is Array:
		return ""
	var matches: Array = marks.filter(func(mark): return mark is Dictionary and mark.get("id") == current.id)
	if matches.size() != 1:
		return ""
	var missing := Decisions.counter(matches[0], "missing_uses")
	if missing < 0:
		return ""
	var uses := Decisions.counter(current, "uses")
	var required := Decisions.counter(matches[0], "uses")
	var title := Personal.title(current)
	if uses >= 0 and required > 0:
		if missing != maxi(0, required - uses):
			return ""
		title += " · зачёты %d/%d" % [uses, required]
	return "При открытии итога · %s · осталось зачётов %d" % [title, missing]


func _facts(report: Dictionary, personal := false, note := "") -> PackedStringArray:
	var lines := _threats(report.get("threat_report"))
	lines.append_array(PackedStringArray([
		"Здоровье в конце  %d     Получено урона  %d     Своими ударами прервано атак  %d" % [
			int(report.hero_hp), int(report.damage_taken), int(report.interrupted)],
		"Заблокировано  %d    ·    из них защитным ударом  %d" % [
			int(report.blocked), int(report.brace_blocked)],
		"",
	]))
	var skills := {"basic":"Обычный удар", "power_strike":"Мощный удар",
		"sweep":"Размах", "brace_hit":"Защитный удар",
		"cover":"Прикрытие", "sunder":"Пробой"}
	var reasons := {"room_limit":"Достигнут предел за зал.", "reserve_spent":"Резерв использован.",
		"volley_end":"Зал завершился залпом.", "single_target":"После залпа осталась одна цель."}
	for key in skills:
		var uses := Decisions.counter(report.get("useful"), key)
		var gain := Decisions.counter(report.get("mastery"), key)
		if uses < 0 or gain < 0:
			continue
		var explanation := ""
		if personal and report.get("mastery_reason") is Dictionary:
			explanation = reasons.get(report.mastery_reason.get(key, ""), "")
			if not explanation.is_empty() and note.contains(explanation):
				explanation = ""
		if uses > 0 or gain > 0 or not explanation.is_empty():
			lines.append("%s    ·    полезных применений  %d    ·    мастерство +%d" % [skills[key], uses, gain])
			if not explanation.is_empty():
				lines.append(explanation)
	return lines


static func _threats(value: Variant) -> PackedStringArray:
	var lines := PackedStringArray()
	if not value is Dictionary:
		return lines
	var names := {"pressure":"Давление", "flank":"Обход", "heavy":"Тяжёлый удар"}
	var hit: Variant = value.get("fatal")
	if hit is Dictionary:
		var who := "Выбыл герой №%s" % hit.hero_id if hit.has("hero_id") else "Герой выбыл"
		var phase := "последний рубеж" if hit.phase == "last_stand" else "начало боя"
		lines.append("%s · %s · враг №%d · %s · шаг %d" % [
			who, names.get(hit.threat, "Удар"), int(hit.actor_id), phase, int(hit.tick)])
	for key in names:
		var row: Dictionary = value.get(key, {})
		if int(row.get("contacts", 0)) + int(row.get("interrupted", 0)) == 0:
			continue
		lines.append("Входящие · %s · попаданий %d · потеря здоровья %d · блок %d · сорвано атак врага %d" % [
			names[key], int(row.contacts), int(row.hp_loss), int(row.blocked), int(row.interrupted)])
	return lines


func _fill(label: Label, value: String) -> void:
	label.text = value
	label.visible = not value.strip_edges().is_empty()


func _fill_rewards(reward: Dictionary) -> void:
	_fill(%ItemName, reward.get("title", ""))
	%Item.visible = %ItemName.visible
	_set_appearance(reward if %Item.visible else {})
	_fill(%Description, reward.get("description", "") if %Item.visible else "")
	%Amounts.hide()
	for entry in %Amounts.get_children():
		var label: Label = entry.get_node("Value")
		_fill(label, reward.get(String(entry.name), ""))
		entry.visible = label.visible
		if entry.visible:
			%Amounts.show()


func _set_appearance(item: Dictionary) -> void:
	var quality: String = item.get("quality", "")
	var color: String = item.get("color", "")
	var slot: Variant = item.get("slot")
	_slot = -1
	# JSON может передать целый номер как float.
	if (slot is int or slot is float) and slot >= 0 and slot < GearBoard.SLOTS.size() \
			and slot == int(slot):
		_slot = int(slot)
		var caption: String = GearBoard.SLOTS[_slot]
		quality = caption if quality.is_empty() else "%s  ·  %s" % [caption, quality]
	_appearance = {"color": color, "wide": item.get("wide", false), "shape": item.get("shape", "")}
	_icon.texture = _parcel if _slot < 0 else null
	_icon.queue_redraw()
	var tint := Art.GOLD if color.is_empty() else _art.tint(_appearance)
	%Quality.add_theme_color_override(&"font_color", tint)
	_fill(%Quality, quality)


func _draw_icon() -> void:
	if _slot >= 0:
		_art.icon(_icon.size * 0.5, _slot, _appearance, 40.0)


func _fit_body() -> void:
	# Заголовок и нижние действия остаются на месте, прокручивается только итог.
	var fixed: float = $Center/Frame/Rows/Header.size.y + $Center/Frame/Rows/Footer.get_combined_minimum_size().y
	var limit := clampf(size.y - fixed - 26, 32, BODY_LIMIT)
	_scroll.custom_minimum_size.y = minf(_body.size.y, limit)


func _keep_rule() -> void:
	if not _sent and _keep.is_visible_in_tree() and not _receipt_info.is_empty():
		_sent = true
		keep_requested.emit(_receipt_info.id, _receipt_info.quality_key)


func _bag_action() -> void:
	if not %Bag.is_visible_in_tree():
		return
	if _auto:
		if not _return_id.is_empty():
			_report(_return_id)
	else:
		_request(bag_requested)


func _gear_action() -> void:
	if not _gear.is_visible_in_tree():
		return
	if _auto:
		_report("")
	else:
		_request(bag_requested if _other_owner else gear_requested)


func _report(id: String) -> void:
	if not _sent and is_visible_in_tree():
		_sent = true
		report_requested.emit(id)


func _review_target() -> void:
	if _sent or not _replace.is_visible_in_tree():
		return
	if not _target.has("impact"):
		_accept_target()
		return
	_saved_scroll = _scroll.scroll_vertical
	$Center.hide()
	_impact.open(_target)


func _cancel_target() -> void:
	if _sent or not _impact.visible:
		return
	_impact.hide()
	$Center.show()
	_replace.grab_focus()
	_scroll.set_deferred("scroll_vertical", _saved_scroll)


func _accept_target() -> void:
	var checking: bool = _impact.is_visible_in_tree() if _target.has("impact") else _replace.is_visible_in_tree()
	if not _sent and checking:
		_sent = true
		replacement.emit(_target)


func show_error(message: String) -> void:
	_sent = false
	if _impact.visible:
		_impact.hide()
		$Center.show()
		_replace.disabled = true
		_primary.grab_focus()
		message += "\nОткройте итог заново, чтобы проверить замену."
	_fill(%Message, message)
	if _overview.visible:
		if not _quick.is_empty():
			_quick = {}
			_overview.jump.hide()
		_overview.show_error(message)
		_arrange_actions(_attempt.won, _attempt.get("has_find", true))
		_primary.grab_focus()
	_scroll.scroll_vertical = 0


func _details_caption(offset: float) -> void:
	_details.text = "К итогу" if offset > 0 else "Подробности"


func _toggle_details() -> void:
	if not _sent and _details.is_visible_in_tree():
		_scroll.scroll_vertical = 0 if _scroll.scroll_vertical > 0 else int(_overview.size.y) + _body.get_theme_constant("separation")


# Право на запись приходит вместе с выдачей этой попытки. Вещи
# в сумке уже может не быть, и выбор героя здесь ничего не меняет.
static func _positive_id(number: Variant) -> bool:
	return number is String and number.is_valid_int() and number.left(1) not in ["0", "+", "-"]


func _journal_id() -> String:
	if _running or _attempt.get("won") != true or not journal_requested.has_connections():
		return ""
	var id: Variant = _attempt.get("journal_id")
	if not id is String or id.strip_edges().is_empty() or not %Item.visible:
		return ""
	# Один раздел может содержать несколько находок. Без точной ссылки
	# журнал выбрал бы первую строку вместо фактически выданной вещи.
	var link: Variant = _attempt.get("journal_link")
	if not link is Dictionary or Decisions.counter(link, "index") < 0:
		return ""
	if (id == "shift") != (link.get("tasks") == true):
		return ""
	for field in ["route_id", "difficulty", "grant_version"]:
		if Decisions.counter(link, field) < 0 or link[field] != _attempt.get(field):
			return ""
	for field in ["label", "color"]:
		if not link.get(field) is String or link[field].strip_edges().is_empty():
			return ""
	if _attempt.has("color") and _attempt.color != link.color:
		return ""
	for key in ["run_id", "attempt_id", "find_id"]:
		if not _positive_id(_attempt.get(key)):
			return ""
	return id


static func peer_link(row: Dictionary) -> Dictionary:
	if not row.has("peer_find") and row.has("salvage_find"):
		return {}
	var link: Variant = row.get("peer_find", row.get("bag_find"))
	if (not link is Dictionary or row.get("won") != true or not _positive_id(row.get("find_id"))
			or row.get("goal_selected") != true or row.get("goal_met") != false):
		return {}
	for field in ["run_id","attempt_id"]:
		if not _positive_id(row.get(field)) or not _positive_id(link.get(field)) or row[field] == link[field]:
			return {}
	if not _positive_id(link.get("find_id")) or link.find_id == row.get("find_id"):
		return {}
	return link


func clear_peer() -> void:
	_peer.hide()
	_shown_link = {}
	_shown_peer = false
	_peer.text = ""
	_peer.icon = null
	_peer.tooltip_text = ""
	_peer.accessibility_description = ""


func _show_peer(view: Dictionary, active: bool) -> void:
	clear_peer()
	if active or not peer_requested.has_connections():
		return
	var link := peer_link(view)
	if link.is_empty():
		return
	_shown_link = link.duplicate()
	_shown_peer = view.has("peer_find")
	if _shown_peer:
		_peer.text = "Другой отряд нашёл нужную вещь №%s → открыть его итог" % link.find_id
	else:
		_peer.icon = Marks.texture("focus")
		_peer.add_theme_constant_override("icon_max_width", 28)
		_peer.text = "В сумке есть подходящая вещь · проверить"
		var goal: Variant = view.get("goal_name")
		var description := "Находка №%s · Открыть итог другой попытки" % link.find_id
		if goal is String and not goal.is_empty():
			description = goal + " · " + description
		_peer.tooltip_text = description
		_peer.accessibility_description = description
	_peer.show()


func _open_peer() -> void:
	if _running or not _peer.is_visible_in_tree():
		return
	if _shown_link.is_empty() or peer_link(_attempt) != _shown_link or _attempt.has("peer_find") != _shown_peer:
		clear_peer()
		show_error("Откройте свежий итог и проверьте находку.")
		return
	_request(peer_requested)


func _open_journal() -> void:
	if _sent or not _journal.is_visible_in_tree():
		return
	var id := _journal_id()
	if not id.is_empty():
		_sent = true
		journal_requested.emit(id)


func resume_journal(id: String, run_id: String, attempt_id: String) -> void:
	if (_sent or not _journal.is_visible_in_tree() or id.is_empty() or id != _journal_id()
			or _attempt.run_id != run_id or _attempt.attempt_id != attempt_id):
		return
	_journal.grab_focus()
	# Вёрстка описания и строки выдачи завершается после present.
	await get_tree().process_frame
	if _journal.has_focus() and _journal.is_visible_in_tree():
		_scroll.ensure_control_visible(_journal)


func _open_chapter(pair: Vector2i) -> void:
	if _sent or _running or not _overview.is_visible_in_tree() or not chapter_requested.has_connections():
		return
	if not _overview.links.values().has(pair):
		return
	_sent = true
	chapter_requested.emit(pair)


# Экран кампании вызывает после возврата к тому же назначению и попытке.
func resume_chapter(pair: Vector2i) -> void:
	if _sent or not _overview.is_visible_in_tree():
		return
	_scroll.scroll_vertical = 0
	for button in _overview.links:
		if _overview.links[button] == pair:
			button.grab_focus()
			return
	_primary.grab_focus()


func _follow_result() -> void:
	if _sent or not _overview.jump.is_visible_in_tree():
		return
	if not _quick.is_empty():
		_adjust_hero(true)
		return
	if _resume.visible:
		_request(remaining_requested)
		return
	var i := _overview.participant
	if i >= 0 and i < _tabs.size() and _tabs[i].visible and _attempt.members[i].hero_id == _overview.participant_id:
		_pick_person(i)
		_tabs[i].grab_focus()
		_open_personal_room()


func _arrange_actions(won: bool, has_find: bool, active := false) -> void:
	_back.show()
	var task_issue: bool = _attempt.get("journal_id") == "shift"
	if task_issue:
		has_find = _attempt.get("has_find") == true and _positive_id(_attempt.get("find_id"))
	_gear.visible = not active and (not won or (%Item.visible and has_find))
	_gear.text = "К предмету" if won and has_find else "Снаряжение"
	_gear.tooltip_text = ""
	_retry.tooltip_text = ""
	if not find_origin.is_empty():
		_gear.tooltip_text = "Сравнить находку №%s с надетой вещью и вернуться к повтору." % find_origin.item_id
		_retry.tooltip_text = "Открыть карту с прежним строем без смены снаряжения."
	_primary = _gear if %Item.visible and has_find else _retry
	if _other_owner and has_find:
		_gear.text = "К владельцу"
	elif won and has_find and not _auto and not _gear_hero.is_empty() and not str(_attempt.get("find_id", "")).is_empty():
		_gear.text = "Сравнить · " + _gear_hero
		_gear.tooltip_text = "Сравнить находку №%s · герой %s" % [_attempt.find_id, _gear_hero]
	%Bag.text = "Находки"
	if not find_origin.is_empty():
		if _gear_hero.is_empty() or _gear_hero.length() > 7: _gear.text = "Сравнить"
		_gear.accessibility_description = _gear.tooltip_text
	elif not _auto:
		_gear.accessibility_description = ""
	if _auto:
		_gear.visible = true
		_gear.text = "Отчёт"
		%Bag.text = "Вернуть №" + _return_id
		_primary = _gear if _return_id.is_empty() else %Bag
	var actions: Array[Button] = []
	if _peer.visible:
		actions.append(_peer)
	if _overview.visible:
		for road in _overview.links:
			actions.append(road)
	if _overview.visible and _overview.jump.visible:
		if not _quick.is_empty():
			_primary = _overview.jump
		actions.append(_overview.jump)
	var first_detail := actions.size()
	for child in _episodes.get_children():
		if child is Button:
			actions.append(child)
	if _decline.visible:
		actions.append(_decline)
	if _workshop.visible:
		actions.append(_workshop)
	if _replace.visible:
		actions.append(_replace)
	if _resume.visible:
		actions.append(_resume)
	if income.visible and income.remaining.visible:
		actions.append(income.remaining)
	if income.visible and income.finds.visible:
		actions.append(income.finds)
	if income.visible and income.returns.visible:
		actions.append(income.returns)
	if active:
		_primary = _back
	if _keep.visible:
		actions.append(_keep)
	if _metal.visible:
		actions.append(_metal)
	actions.append(%Develop)
	if _journal.visible:
		actions.append(_journal)
	for tab in _tabs:
		if tab.visible:
			actions.append(tab)
	if _adjust.visible:
		actions.append(_adjust)
	if _compare.visible:
		actions.append(_compare)
	if _forecast.visible:
		actions.append(_forecast)
	if _path.visible:
		actions.append(_path)
	if _inspect.visible:
		actions.append(_inspect)
	for child in %Battle.get_children():
		if child is Recipient:
			actions.append(child.button)
	var first_footer := actions.size()
	actions.append(_back)
	if _details.visible:
		actions.append(_details)
	if not escort_origin.is_empty():
		_retry.text = "Выбрать охрану"
		_retry.tooltip_text = "Сравнить варианты для прежнего строя. Выбор и отправка отдельно."
	actions.append(_retry)
	if _gear.visible:
		actions.append(_gear)
	%Bag.visible = not _return_id.is_empty() if _auto else (%Item.visible and has_find and not _other_owner and income.recent.is_empty())
	if _training.visible:
		%Bag.hide()
		_primary = _training
		actions.append(_training)
	elif %Bag.visible:
		actions.append(%Bag)
	if not find_origin.is_empty() and _gear.visible and _primary in [_training, _retry]:
		_primary = _gear
	for i in actions.size():
		var button := actions[i]
		if i > first_footer:
			var role := "primary" if button == _primary else "secondary"
			if button.get_meta("guild_role", "") != role:
				Interface.button(button, role)
		button.theme_type_variation = &"Primary" if button == _primary else &""
		button.focus_previous = button.get_path_to(actions[i - 1])
		button.focus_next = button.get_path_to(actions[(i + 1) % actions.size()])
		button.focus_neighbor_left = button.focus_previous
		button.focus_neighbor_right = button.focus_next
		button.focus_neighbor_top = NodePath(".")
		button.focus_neighbor_bottom = NodePath(".")
		if i >= first_footer:
			if i == first_footer:
				button.focus_neighbor_left = button.get_path_to(actions[-1])
			button.focus_neighbor_right = button.get_path_to(actions[i + 1 if i + 1 < actions.size() else first_footer])
			button.focus_neighbor_top = button.get_path_to(actions[0])
			button.focus_neighbor_bottom = button.get_path_to(actions[first_detail])
		elif i < first_detail:
			button.focus_neighbor_bottom = button.get_path_to(_retry if button == _primary else _primary)
			if button == _overview.jump and not _overview.links.is_empty():
				button.focus_neighbor_top = button.get_path_to(actions[0])
			elif _overview.jump.visible and _overview.visible and button != _overview.jump:
				button.focus_neighbor_bottom = button.get_path_to(_overview.jump)


func _on_visibility() -> void:
	if _reveal != null:
		_reveal.kill()
		_reveal = null
	var active := is_visible_in_tree() and _primary != null and not _sent
	set_process_input(active)
	if not active:
		return
	_primary.grab_focus()
	modulate.a = 0.45
	_reveal = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_reveal.tween_property(self, "modulate:a", 1.0, REVEAL_SECONDS)


func _request(action: Signal) -> void:
	if _sent or not is_visible_in_tree() or _primary == null:
		return
	_sent = true
	action.emit()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if _impact.visible:
		if event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			_cancel_target()
		return
	if _volley.visible:
		if event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			_volley.leave()
		return
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_request(close_requested)
	elif event is InputEventKey and event.pressed and _scroll.visible:
		if event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN]:
			var page := maxi(1, int(_scroll.size.y) - 32)
			_scroll.scroll_vertical += page if event.keycode == KEY_PAGEDOWN else -page
			get_viewport().set_input_as_handled()
