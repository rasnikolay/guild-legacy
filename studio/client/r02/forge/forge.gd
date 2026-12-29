extends Control

signal travel(source: Dictionary, item_id: String, mode: int)
signal skill_requested(request: Dictionary)
signal close_requested
signal pick_requested()
signal confirm_requested(token: String)

const UI := preload("res://studio/design/ui.gd")
const Finish := preload("res://r02/forge/fittings.gd")
const ItemUI := preload("res://r02/gear/item_ui.gd")
const Nav := preload("res://studio/navigation.gd")
const Art := preload("res://r02/gear/art.gd")
const GoalStrip := preload("res://r02/insignia/goal_strip.gd")
const Details := preload("res://r02/forge/details.gd")
const Interior := preload("res://r02/forge/interior.gd")
const Layout := preload("res://r02/forge/layout.gd")
const SHARPEN := "sharpen"
const SALVAGE := "salvage"
const STOCK_KEYS := ["gold", "metal", "alloy"]
const STOCK_NAMES := ["Золото", "Металл", "Сплав"]

enum State { BROWSE, REVIEW, WAITING, CLOSING, REFRESH }

@onready var _room: Interior = $Interior
@onready var _canvas: Control = $Item/Scroll/Body/Heading/Art
var _layout := Layout.new()
var _looking := false
var _reading := false
var _card := Button.new()
var _desk := Panel.new()
var _head := ColorRect.new()
var _tabs := Panel.new()
var _close_info := Button.new()
var _receipt := UI.label("", "note", UI.GOOD)
var _shield := ColorRect.new()
var _stock := Control.new()
var _amounts := PackedStringArray()
var _down: Button
var _device := -1
@onready var _sharpen: Button = $Sharpen
@onready var _salvage: Button = $Salvage
@onready var _back: Button = $Back
@onready var _review: Button = $Review
@onready var _confirm: Button = $Confirm
@onready var _message: Label = $Message
@onready var _stroke: ColorRect = $Message/Stroke
@onready var _delay: Timer = $Delay
@onready var _item: ScrollContainer = $Item/Scroll
@onready var _forecast: ScrollContainer = $Forecast/Scroll
var _details: Details

var _view: Dictionary
var _offer: Dictionary
var _mode := SHARPEN
var _blade_only := false
var _state := State.BROWSE
var _pending_token := ""
var _sent: Dictionary
var _reason := ""
var _effect: Tween
const Specialties := preload("res://r02/forge/specialties.gd")
var _specialties := Specialties.new()
var _configure := Button.new()
const WorkshopUI := preload("res://r02/forge/workshop.gd")
var _workshop := WorkshopUI.new()
var _alloy := Button.new()
var _choice := {}
var _training_key := ""
var _training_pending := ""
var _refresh_error := ""
var _live := {}


func _ready() -> void:
	theme = UI.theme_for()
	$Title.add_theme_font_override("font", UI.face("page"))
	_head.color = Color("0d1d26f2")
	_head.draw.connect(_room.shade_header.bind(_head))
	_room.frame_changed.connect(_head.queue_redraw)
	_head.mouse_filter = MOUSE_FILTER_IGNORE
	_desk.add_theme_stylebox_override("panel", UI.box(Color("0b1c26"), Color.TRANSPARENT, 0))
	_tabs.add_theme_stylebox_override("panel", UI.box(Color("06141d"), Color("52656c")))
	for panel: Control in [_tabs, _desk, _head]:
		add_child(panel)
		move_child(panel, 2)
	add_child(_card)
	Finish.frame_card(_card)
	_card.draw.connect(func(): Finish.card(_card, _view))
	_card.pressed.connect(_read)
	add_child(_close_info)
	_close_info.text = "Закрыть"
	_close_info.pressed.connect(_read)
	var paper := Finish.curved(UI.box(Color("0b1c26fa"), UI.BRONZE))
	paper.set_content_margin_all(12)
	_item.add_theme_stylebox_override("panel", paper)
	$Item.add_child(_receipt)
	_receipt.name = "SharpenResult"
	_receipt.mouse_filter = MOUSE_FILTER_IGNORE
	_stroke.reparent(_receipt, false)
	_receipt.hide()
	_room.smith.pressed.connect(_visit.bind(SHARPEN))
	_room.bench.pressed.connect(_visit.bind(SALVAGE))
	_room.inspect.pressed.connect(_inspect)
	add_child(_stock)
	_stock.mouse_filter = MOUSE_FILTER_IGNORE
	_stock.draw.connect(_draw_stock)
	_details = Details.new($Title.get_theme_font(&"font"))
	_back.alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_alloy)
	_alloy.text = "Мастерская"
	_alloy.add_theme_constant_override("icon_max_width", 24)
	_alloy.add_theme_font_size_override("font_size", 17)
	_alloy.pressed.connect(func(): _workshop.present(_view, 0))
	_workshop.hide()
	add_child(_workshop)
	_workshop.requested.connect(skill_requested.emit)
	_workshop.closed.connect(_alloy.grab_focus)
	_workshop.travel.connect(func(source, id): travel.emit(source, id, _workshop._mode))
	add_child(_configure)
	_configure.pressed.connect(func(): _specialties.present(_view, true))
	_specialties.hide()
	add_child(_specialties)
	_specialties.requested.connect(skill_requested.emit)
	_specialties.closed.connect(_configure.grab_focus)
	_canvas.draw.connect(_draw_item)
	$Pick.pressed.connect(pick_requested.emit)
	_back.pressed.connect(_go_back)
	_review.pressed.connect(_open_review)
	_confirm.pressed.connect(_submit)
	_sharpen.pressed.connect(_select.bind(SHARPEN))
	_salvage.pressed.connect(_select.bind(SALVAGE))
	_delay.timeout.connect(_show_wait)
	visibility_changed.connect(_on_visibility_changed)
	_message.mouse_filter = Control.MOUSE_FILTER_PASS
	var confirmation := Finish.curved(UI.box(Color("122933"), UI.RULE))
	confirmation.content_margin_left = 12
	confirmation.content_margin_right = 12
	_message.add_theme_stylebox_override("normal", confirmation)
	_shield.color = Color("050e14f5")
	add_child(_shield)
	_shield.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_shield.hide()
	for sheet: Control in [_specialties, _workshop]:
		move_child(sheet, -1)
		sheet.visibility_changed.connect(_cover)
	_layout.attach(self)
	_render()
	_focus(_back)


func _process(_delta: float) -> void:
	var window := _layout.window
	if window != null and (_layout.physical != window.size or _layout.zoom != window.content_scale_factor):
		_layout.update()


func _cover() -> void:
	_down = null
	_shield.visible = _specialties.visible or _workshop.visible


func _read() -> void:
	if _state != State.BROWSE or _looking: return
	_reading = not _reading
	_buttons()
	_focus(_close_info if _reading else _card)


func _inspect() -> void:
	if _state != State.BROWSE: return
	_looking = not _looking
	_buttons()
	_focus(_room.inspect)


func _visit(mode: String) -> void:
	if _state != State.BROWSE or (_blade_only and mode != SHARPEN): return
	_looking = false
	if _mode != mode:
		_select(mode)
	else:
		_buttons()
		_focus(_sharpen if mode == SHARPEN else _salvage)


func current_mode() -> String:
	return _mode


func payment_origin(key: String) -> Dictionary:
	if _state != State.WAITING or key.is_empty() or key != _pending_token: return {}
	return {"key":key, "item":_view.id, "mode":_mode}


func can_refresh_live() -> bool:
	# У сравнения и тренировки собственные проверки и маршрут возврата.
	return (is_visible_in_tree() and not _blade_only and _state not in [State.CLOSING, State.REFRESH]
			and _training_pending.is_empty() and _training_key.is_empty() and _has_text(_view, "id"))


func begin_refresh() -> void:
	if not can_refresh_live():
		return
	_live = {"focus": get_viewport().gui_get_focus_owner(), "review": _state in [State.REVIEW, State.WAITING],
		"reading": _reading, "item": _item.scroll_vertical, "quote": _forecast.scroll_vertical}
	if _workshop.visible or _specialties.visible:
		var sheet = _workshop if _workshop.visible else _specialties
		var body: RichTextLabel = _workshop._body if _workshop.visible else _specialties._detail
		_live.sheet = sheet
		_live.scroll = body.get_v_scroll_bar()
		_live.offset = _live.scroll.value
		sheet._pending = true
		sheet._apply.disabled = true
		sheet.hide()
	# Даже если подтверждение уже встало в очередь за расчётом, его ключ
	# и жест не должны перейти на новую смету. Выход остаётся доступен.
	_state = State.REFRESH
	_pending_token = ""
	_delay.stop()
	_down = null
	_reading = false
	_offer = {}
	_choice = {}
	# До ответа оставляем только карточку и адрес возврата. При отказе
	# смена вкладки тоже не должна восстановить старую цену из _view.
	var item := {}
	for field in ["id", "item_id", "name", "details", "slot", "quality", "rank", "color", "property",
			"hero_id", "owner_id", "owner_label", "return_caption", "workshop_context"]:
		if _view.has(field):
			item[field] = _view[field]
	_view = item
	_amounts.clear()
	_stock.accessibility_description = ""
	_buttons()
	_status("Обновляем условия…", Details.MUTED)


func refresh_live(home: Dictionary, view: Dictionary) -> void:
	if _state != State.REFRESH or _live.is_empty() or not is_visible_in_tree():
		return
	var stock: Variant = view.get("workshop_stock")
	if (not _has_text(home, "campaign_id") or not _has_text(home, "revision") or not _has_text(home, "hero_id")
			or home.campaign_id != _view.get("workshop_context", {}).get("campaign_id")
			or home.hero_id != _view.get("hero_id") or view.get("hero_id") != home.hero_id
			or view.get("owner_id") != _view.get("owner_id")
			or view.get("id") != _view.id or view.get("item_id") != _view.id or view.get("rank") != _view.get("rank")
			or not stock is Dictionary or not stock.has_all(["gold", "metal"])
			or stock.gold != home.get("gold") or stock.metal != home.get("metal")
			or view.has("confirmed_token") or view.has("reforge_offer") or view.has("skill_offer")):
		show_error("Условия изменились. Откройте вещь заново.")
		return
	var saved := _live
	_live = {}
	var data := view.duplicate()
	data.mode = _mode
	data.workshop_context = {"campaign_id": home.campaign_id, "hero_id": home.hero_id, "revision": home.revision}
	for field in ["return_caption", "owner_label"]:
		if _view.has(field):
			data[field] = _view[field]
	present(data, saved.reading, _looking)
	_item.scroll_vertical = saved.item
	_forecast.scroll_vertical = saved.quote
	if saved.has("sheet"):
		if saved.sheet == _workshop and _alloy.visible:
			_workshop.present(_view, _workshop._mode)
		elif saved.sheet == _specialties and _configure.visible:
			_specialties.present(_view, false)
		saved.scroll.value = saved.offset
	if saved.review:
		_focus(_review if not _review.disabled else _back)
	elif is_instance_valid(saved.focus) and saved.focus.is_visible_in_tree() and saved.focus.focus_mode != FOCUS_NONE:
		if not (saved.focus is Button and saved.focus.disabled):
			saved.focus.grab_focus()


func present(view: Dictionary, reading := false, looking := false) -> void:
	if not is_node_ready():
		await ready
	_blade_only = view.get("from_comparison", false) or view.get("from_find", false)
	var reviewing_training: bool = view.get("skill_offer") is Dictionary and view.skill_offer.get("id") == "training"
	if not _training_pending.is_empty() or reviewing_training:
		if (_training_pending.is_empty() or _blade_only or view.get("id") != _view.get("id")
				or view.get("hero_id") != _view.get("hero_id") or view.get("rank") != _view.get("rank")
				or view.get("owner_id") != _view.get("owner_id")):
			show_error("Условия изменились. Откройте вещь заново.")
			return
	var previous_mode := _mode
	var success: bool = _state == State.WAITING and not _pending_token.is_empty() and view.get("confirmed_token") == _pending_token
	if success and _mode == SHARPEN and _view.has("id") and view.get("id") != _view.id:
		show_error("Изменилась вещь. Проверьте снаряжение заново.")
		return
	# После _render в _offer уже будет другая цена и другая ступень.
	var completed_summary: String = _offer["summary"] if success and _mode == SHARPEN else ""
	var refresh_error := _refresh_error
	_reset()
	_reading = reading
	_looking = looking
	_view = view.duplicate(true)
	if not _text_fields(_view, ["name", "details", "quality", "color", "property", "message"]):
		_view = {}
		show_error("Не удалось прочитать сведения о вещи.")
		return
	_mode = SALVAGE if view.get("mode") == SALVAGE else SHARPEN
	if _specialties.visible or _workshop.visible:
		_mode = previous_mode
	_item.scroll_vertical = 0
	var message: String = _view.get("message", "")
	var sharpened := not completed_summary.is_empty() and _mode == SHARPEN
	if reviewing_training:
		if not _has_text(view.skill_offer, "key") or _mode != SHARPEN:
			show_error("Обновите условия тренировки.")
			return
		_training_key = view.skill_offer.key
		_state = State.REVIEW
	_render(refresh_error + " Проверьте обновлённую цену." if not refresh_error.is_empty() else "",
		message if sharpened else "", completed_summary)
	_focus(_back)
	if not refresh_error.is_empty():
		_status(refresh_error + " Проверьте обновлённую цену.", Details.WARNING)
	elif success and not message.is_empty():
		_status(completed_summary if sharpened else message, Details.GAIN)
		if _receipt.visible and not view.get("reduced_motion", false) and is_visible_in_tree():
			_highlight()
	elif not view.has("confirmed_token") and not message.is_empty():
		_status(message, Details.MUTED)


	if _specialties.visible:
		_specialties.present(_view, false)
	elif _workshop.visible:
		if _alloy.visible:
			_workshop.present(_view, _workshop._mode)
		else:
			_workshop.hide()


func resume_workshop(mode: int) -> void:
	if _alloy.visible:
		_workshop.present(_view, mode)


func show_error(text: String) -> void:
	_live = {}
	if _workshop.visible:
		_workshop.show_error(text)
		return
	if _specialties.visible:
		_specialties.show_error(text)
		return
	if not is_node_ready():
		await ready
	var error := text if not text.is_empty() else "Не удалось выполнить действие."
	if not _training_pending.is_empty():
		# При отказе запрашиваем только свежую карточку, без повтора оплаты.
		if _training_pending != "cancel_skill":
			_refresh_error = error
			_training_key = ""
			_request_training({"op":"cancel_skill"})
			return
		# Если обновление тоже отклонено, старые ключи больше не показываем.
		_view = {}
	_reset()
	_render(error)
	_status(error, Details.WARNING)
	_focus(_back)


func _reset() -> void:
	_reading = false
	_looking = false
	_down = null
	_delay.stop()
	_stop_effect()
	_state = State.BROWSE
	_pending_token = ""
	_training_pending = ""
	_refresh_error = ""
	_training_key = ""


func _select(mode: String) -> void:
	if _state != State.BROWSE or (_blade_only and mode != SHARPEN):
		return
	_mode = mode
	_render()
	_focus(_salvage if _mode == SALVAGE else _sharpen)


func _draw_item() -> void:
	if _view.has("slot") and int(_view.slot) in range(16):
		Art.new(_canvas).icon(_canvas.size * 0.5, int(_view.slot), _view, 21.0)


func _stock_values() -> void:
	_amounts.clear()
	_stock.accessibility_description = ""
	if not _view.get("workshop_enabled", false) or _view.get("item_id") != _view.get("id"):
		return
	var values := PackedStringArray()
	var labels := PackedStringArray()
	var art := Art.new(_stock)
	for key in STOCK_KEYS:
		var amount := GoalStrip._credited(_view if key == "alloy" else _view.get("workshop_stock"), key)
		# Длинные суммы целиком доступны в прокручиваемом прогнозе.
		if amount.is_empty() or art.width(amount, 20) > 68: return
		labels.append(STOCK_NAMES[values.size()] + " " + amount)
		values.append(amount)
	_amounts = values
	_stock.accessibility_description = ", ".join(labels)
	_stock.queue_redraw()


func _draw_stock() -> void:
	Finish.stock(_stock, _amounts)


func _render(error := "", result := "", summary := "") -> void:
	_stock_values()
	_card.queue_redraw()
	_card.tooltip_text = "Подробнее · " + ItemUI.title(_view)
	_card.accessibility_name = _card.tooltip_text
	_receipt.text = result
	_canvas.queue_redraw()
	_offer = _view[_mode] if _view.get(_mode) is Dictionary else {}
	if not _valid_offer():
		_offer = {}
	_reason = _unavailable_reason()
	var option := ""
	var missing_metal: bool = _offer.get("shortages", []) == [false, true]
	if (_mode == SHARPEN and not _blade_only and error.is_empty() and _offer.has("resources")
			and (_reason.is_empty() or missing_metal)):
		option = WorkshopUI.alternative(_view)
	_choice = {}
	var choice: Variant = _offer.get("training")
	if (_mode == SHARPEN and not _blade_only and error.is_empty() and _reason.is_empty()
			and choice is Dictionary
			and _has_text(choice, "summary") and _has_text(choice, "effect") and _has_text(choice, "key")
			and _valid_rows(choice.get("resources"), 4) and choice.resources.size() == 2):
		_choice = choice
	var item_offer: Dictionary = _offer.duplicate() if _mode == SHARPEN and _training_key.is_empty() else {}
	if _choice.is_empty() or _state != State.BROWSE:
		item_offer.erase("training")
	_details.show_item($Item/Scroll/Body, _view, item_offer, result, option, summary)
	if not _training_key.is_empty():
		if _choice.is_empty():
			show_error("Обновите условия тренировки.")
			return
		_details.show_training($Forecast/Scroll/Inset/Body, _choice, _view.id)
		_forecast.scroll_vertical = 0
		_buttons()
		_status(_choice.summary, Details.GOLD)
		return
	var forecast: Dictionary = _offer
	var compare := (_mode == SHARPEN and not _blade_only and error.is_empty()
			and missing_metal and option.is_empty() and _can_compare_alloy())
	_alloy.text = "Где сплав?" if compare else "Мастерская"
	if compare:
		forecast = _offer.duplicate()
		forecast.note = "Можно разобрать свободную вещь или сохранить её и получить сплав за полную победу с заказом."
	elif not option.is_empty() and missing_metal:
		forecast = _offer.duplicate()
		forecast.note = "Откройте мастерскую для заточки со сплавом."
	# Для надетой вещи её владелец и текущий удар уже указаны в карточке и сравнении.
	if not str(_view.get("owner_id","")).is_empty() and forecast.has("worn"):
		forecast = forecast.duplicate()
		forecast.erase("worn")
	_details.show_forecast($Forecast/Scroll/Inset/Body, forecast, _mode == SALVAGE,
			_reason, error, not result.is_empty())
	_forecast.scroll_vertical = 0
	_buttons()
	if compare:
		_status("«Где сплав?» откроет сравнение без отправки.", Details.WARNING)
	elif _reason.is_empty():
		_status(_offer["summary"], Details.MUTED)
	else:
		_status("Не хватает металла. Откройте мастерскую для заточки со сплавом." if not option.is_empty() else _reason, Details.WARNING)


func _can_compare_alloy() -> bool:
	if not _view.get("workshop_enabled", false) or not _view.get("workshop_trip") is Dictionary:
		return false
	var trip: Dictionary = _view.workshop_trip
	if (not trip.has_all(["item_id", "owner_id", "rank"])
			or trip.item_id != _view.get("id") or trip.item_id != _view.get("item_id")
			or trip.get("owner_id") != _view.get("owner_id") or trip.get("rank") != _view.get("rank")
			or not trip.get("routes") is Array or trip.routes.size() != 2):
		return false
	var ordered: Variant = trip.routes[1]
	return ordered is Dictionary and ordered.get("order") == "mining" and ordered.get("alloy_cost") == 1


func _text_fields(data: Dictionary, keys: Array) -> bool:
	for key in keys:
		if not data.get(key, "") is String:
			return false
	return true


func _valid_offer() -> bool:
	var fields := ["token", "reason", "limit", "context", "note", "consequence", "summary", "confirm", "heading"]
	if _offer.has("shortages"):
		var flags: Variant = _offer.shortages
		if not flags is Array or flags.size() != 2 or not flags[0] is bool or not flags[1] is bool:
			return false
	return (_text_fields(_offer, fields)
		and _valid_rows(_offer.get("stats", []), 3)
		and _valid_rows(_offer.get("resources", []), 4))


func _valid_rows(rows: Variant, columns: int) -> bool:
	if not rows is Array:
		return false
	for row in rows:
		if not row is Array or row.size() != columns:
			return false
		for cell in row:
			if not cell is String or cell.strip_edges().is_empty():
				return false
	return true


func _unavailable_reason() -> String:
	if _view.is_empty():
		return "Выберите вещь в снаряжении."
	if not str(_view.get("reason", "")).is_empty():
		return _view.reason
	if not _offer.get("allowed") is bool or not _offer["allowed"]:
		return _offer["reason"] if _has_text(_offer, "reason") else "Действие недоступно."
	for key in ["name", "details"]:
		if not _has_text(_view, key):
			return "Не хватает сведений о вещи."
	for key in ["token", "summary", "confirm", "consequence"]:
		if not _has_text(_offer, key):
			return "Не хватает сведений для подтверждения."
	var token: String = _offer["token"]
	var other: Variant = _view.get(SHARPEN if _mode == SALVAGE else SALVAGE)
	if _sent.has(token) or (other is Dictionary and other.get("token") == token):
		return "Обновите данные перед подтверждением."
	if _offer.get("resources", []).is_empty():
		return "Нет сведений о ресурсах."
	if _mode == SHARPEN and (_offer.get("stats", []).is_empty() or not _has_text(_offer, "limit")):
		return "Нет прогноза заточки."
	return ""


func _has_text(data: Dictionary, key: String) -> bool:
	return data.get(key) is String and not data[key].strip_edges().is_empty()


func _buttons() -> void:
	var browsing := _state == State.BROWSE
	_room.update(_mode == SHARPEN, browsing and not _reading, _blade_only, _looking)
	_item.visible = _reading
	_close_info.visible = _reading
	_receipt.visible = not _looking and not _receipt.text.is_empty()
	_card.disabled = not browsing
	$Pick.text = "Сменить"
	$Pick.tooltip_text = "Сменить вещь"
	for node: Control in [$Item, $Forecast, $BottomLine, _desk, _tabs, _card, _sharpen, _salvage, $Pick]:
		node.visible = not _looking
	if not _live.is_empty():
		$Forecast.hide()
	var alternative: Label = $Item/Scroll/Body.get_node_or_null("AlloyOption") as Label
	if alternative != null:
		alternative.visible = browsing
	var reviewing := _state == State.REVIEW
	var waiting := _state == State.WAITING
	_sharpen.set_pressed_no_signal(_mode == SHARPEN)
	_salvage.set_pressed_no_signal(_mode == SALVAGE)
	for tab: Button in [_sharpen, _salvage]:
		tab.disabled = not browsing
		tab.add_theme_color_override(&"font_disabled_color",
			Details.GOLD if tab.button_pressed else Color("#899a9e"))
	var paired := Specialties.available(_view)
	_configure.visible = paired or (_view.get("specialties_enabled", false) and _view.get("specializations", []).size() == 2)
	_configure.disabled = not browsing
	_alloy.visible = _view.get("workshop_enabled", false) and _view.has_all(["item_id","sources","alloy_sharpen","reforge"])
	_alloy.disabled = not browsing
	_configure.text = "Наборы" if paired else "Специализация"
	_configure.tooltip_text = "Наборы" if paired else "Специализация наборов"
	_configure.add_theme_font_size_override("font_size", 17)
	$Pick.disabled = not browsing or _blade_only
	_salvage.disabled = not browsing or _blade_only
	if _blade_only or _looking or not browsing:
		_configure.hide()
		_alloy.hide()
	$Pick.visible = browsing and not _looking and not _blade_only
	var back_caption: String = "Отмена" if reviewing else _view.get("return_caption","Назад")
	if _looking: back_caption = "Показать панель"
	if _reading: back_caption = "К заказу"
	_back.text = "←  " + back_caption
	_back.tooltip_text = back_caption + " · Esc"
	_back.disabled = _state == State.CLOSING
	_message.visible = reviewing or waiting
	_review.visible = browsing and not _looking
	_review.text = "Проверить разбор" if _mode == SALVAGE else "Проверить заточку"
	_review.disabled = not browsing or not _reason.is_empty()
	_review.tooltip_text = _reason
	_confirm.visible = _reason.is_empty() and (reviewing or waiting)
	_confirm.disabled = not reviewing or not _reason.is_empty()
	_confirm.text = "Ожидание…" if waiting else _offer.get("confirm", "")
	if not _training_key.is_empty() and reviewing:
		_confirm.text = "Оплатить тренировку"
	_confirm.tooltip_text = _confirm.text
	_layout.arrange()
	_link_buttons()


func _link_buttons() -> void:
	Nav.link([[_back, _alloy, _configure], [_room.bench, _room.smith, _sharpen, _salvage],
		[_room.inspect], [_card, $Pick, _close_info], [_review, _confirm]])


func _request_training(request: Dictionary) -> void:
	_training_pending = request.op
	_state = State.WAITING
	_buttons()
	_focus(_back)
	skill_requested.emit(request)


func _open_review() -> void:
	_reading = false
	if _state != State.BROWSE or not _reason.is_empty():
		return
	_state = State.REVIEW
	_forecast.scroll_vertical = 0
	if _view.has("confirmed_token") or not _choice.is_empty():
		_render()
	else:
		_buttons()
	if _mode == SHARPEN:
		var note: String = _offer.consequence
		var protection := Art.set_protection(_view, true)
		if not protection.is_empty():
			note += "\n" + protection
		_status(note, Details.GOLD)
		if not protection.is_empty():
			_message.tooltip_text = Details.set_impact(_view, true)
	else:
		_status(_offer["summary"], Details.GOLD)
	_focus(_back)


func _submit() -> void:
	if _state != State.REVIEW or not _unavailable_reason().is_empty():
		return
	if not _training_key.is_empty():
		_request_training({"op":"confirm", "key":_training_key})
		return
	_pending_token = _offer["token"]
	_sent[_pending_token] = true
	_state = State.WAITING
	_buttons()
	_delay.start()
	_focus(_back)
	confirm_requested.emit(_pending_token)


func _show_wait() -> void:
	if _state == State.WAITING:
		_status("Сохраняем изменения…", Details.MUTED)


func _go_back() -> void:
	if _reading:
		_read()
		return
	if _looking and _state != State.REFRESH:
		_inspect()
		return
	if not _training_pending.is_empty() or _state == State.CLOSING or (_blade_only and _state == State.WAITING):
		return
	if _state == State.REVIEW:
		if not _training_key.is_empty():
			_request_training({"op":"cancel_skill"})
			return
		_state = State.BROWSE
		if _choice.is_empty():
			_buttons()
			_status(_offer["summary"], Details.MUTED)
		else:
			_render()
		_focus(_review)
		return
	_state = State.CLOSING
	_delay.stop()
	_stop_effect()
	_buttons()
	close_requested.emit()


func _on_visibility_changed() -> void:
	_down = null
	if not is_visible_in_tree():
		_live = {}
		_specialties.hide()
		_workshop.hide()
	_stop_effect()
	if is_visible_in_tree():
		_focus(_back)
	elif _state == State.REVIEW:
		_training_key = ""
		_state = State.BROWSE
		_buttons()


func _focus(button: Button) -> void:
	if button.is_visible_in_tree() and not button.disabled:
		button.grab_focus()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if _workshop.visible:
		if event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			_workshop.leave()
		return
	if _specialties.visible:
		if event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			_specialties.leave()
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null and not is_ancestor_of(focus):
		return
	if event is InputEventMagnifyGesture:
		_down = null
	if event.is_pressed():
		_stop_effect()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_pointer(event)
		return
	if not event is InputEventKey:
		return
	if event.pressed: _down = null
	if event.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN] and event.pressed:
		_link_buttons()
		if Nav.move(focus, event.keycode):
			get_viewport().set_input_as_handled()
		return
	if event.pressed and _room.zoom_key(event.keycode):
		get_viewport().set_input_as_handled()
		return
	if not _looking and event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN] and event.pressed:
		if event.shift_pressed and not _reading: _read()
		var pane := _item if event.shift_pressed else _forecast
		pane.scroll_vertical += int(pane.size.y - 20) * (1 if event.keycode == KEY_PAGEDOWN else -1)
		get_viewport().set_input_as_handled()
		return
	if event.keycode not in [KEY_ENTER, KEY_KP_ENTER, KEY_ESCAPE, KEY_TAB, KEY_SPACE]:
		return
	get_viewport().set_input_as_handled()
	if not event.pressed or event.echo or _state == State.CLOSING:
		return
	if event.keycode == KEY_ESCAPE:
		_go_back()
		return
	var buttons := _available()
	if event.keycode == KEY_TAB:
		var index := buttons.find(focus)
		_focus(buttons[posmod(index + (-1 if event.shift_pressed else 1), buttons.size())])
	elif focus is Button and focus in buttons and not focus.disabled:
		focus.pressed.emit()


func _available() -> Array[Button]:
	var buttons: Array[Button] = []
	for b: Button in [_back, _sharpen, _salvage, _review, _card, $Pick, _alloy, _configure, _close_info,
			_room.bench, _room.smith, _room.inspect, _confirm]:
		if b.is_visible_in_tree() and not b.disabled:
			buttons.append(b)
	return buttons


func _at(point: Vector2) -> Button:
	for button in _available():
		if button.get_global_rect().has_point(point):
			return button
		if button is Interior.Spot and button.object.has_point(point - button.global_position):
			return button
	return null


func _pointer(event: InputEventMouseButton) -> void:
	# Проверяем обе координаты даже при отпускании без промежуточного движения.
	if event.pressed:
		_down = null if event.canceled or event.double_click else _at(event.position)
		_device = event.device
		if _down != null or event.double_click:
			get_viewport().set_input_as_handled()
		return
	if _down == null: return
	get_viewport().set_input_as_handled()
	var button := _down
	_down = null
	if not event.canceled and event.device == _device and button == _at(event.position):
		_focus(button)
		button.pressed.emit()


func _status(value: String, tint: Color) -> void:
	_stop_effect()
	_message.visible = _state in [State.REVIEW, State.WAITING, State.REFRESH]
	_message.text = value
	_message.tooltip_text = value
	_message.add_theme_color_override(&"font_color", tint)
	if _message.visible: _layout.arrange()


func _highlight() -> void:
	_stroke.scale.x = 0.0
	_stroke.modulate.a = 1.0
	_stroke.show()
	_effect = create_tween()
	_effect.tween_property(_stroke, "scale:x", 1.0, 0.12)
	_effect.tween_property(_stroke, "modulate:a", 0.0, 0.08)
	_effect.tween_callback(_stroke.hide)


func _stop_effect() -> void:
	if _effect != null:
		_effect.kill()
		_effect = null
	_stroke.hide()


func open_mode(preset: int, mode_id := "") -> void:
	if _configure.visible and not _configure.disabled and _view.get("specialties_enabled", false):
		_specialties.present(_view, true, "", preset)
		_specialties.highlight_mode(mode_id)
