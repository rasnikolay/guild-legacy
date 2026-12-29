extends Control

signal battle_requested(profiles, state: Dictionary)
signal equipment_changed

const MIN_ZOOM := 0.8
const MAX_ZOOM := 2.0
const ZOOM_STEP := 0.1
const PAGE_TRANSITION_SECONDS := 0.18

## Задаётся до add_child(), чтобы проверка могла открыть отдельный каталог.
var profile_root: String = ProjectSettings.globalize_path("user://r01-preview")

var _profiles
var _state: Dictionary = {}
var _pending := ""
var _equip_error := ""
var _copy_error := ""
var _resume_gear := false
var _seconds := 0.0
var _zoom := 1.0
var _zoom_target := 1.0
var _export_id := ""
var _file_focus: Control
var _page_time_left := 0.0

@onready var _content: Control = $Content
@onready var _page_veil := ColorRect.new()
@onready var _menu: Control = $Content/Menu
@onready var _courtyard = $Content/Menu/Courtyard
@onready var _hero = $Content/Menu/Hero
@onready var _hero_base_scale: Vector2 = _hero.scale
@onready var _zoom_reset: Button = %ZoomReset
@onready var _equipment = $Content/Equipment
@onready var _saves = $Content/Saves
@onready var _new_campaign = $Content/NewCampaign
@onready var _battle: Button = %Battle
@onready var _gear: Button = %Gear
@onready var _campaigns: Button = %Campaigns
@onready var _create: Button = %CreateCampaign
@onready var _notice: Label = %Notice
@onready var _file: FileDialog = $File
@onready var _receipt: AcceptDialog = $Receipt


func _ready() -> void:
	_page_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page_veil.color = Color("101a22", 0.4)
	_page_veil.hide()
	add_child(_page_veil)
	_page_veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_menu.gui_input.connect(_on_menu_input)
	%ZoomOut.pressed.connect(func(): _request_zoom(_zoom_target - ZOOM_STEP))
	_zoom_reset.pressed.connect(_request_zoom.bind(1.0))
	%ZoomIn.pressed.connect(func(): _request_zoom(_zoom_target + ZOOM_STEP))
	_battle.pressed.connect(_primary_action)
	_gear.pressed.connect(_show_equipment)
	_campaigns.pressed.connect(_show_saves)
	_create.pressed.connect(_show_new_campaign)
	_new_campaign.create_requested.connect(_create_campaign)
	_new_campaign.close_requested.connect(_return_to_menu.bind(_create))
	_equipment.equip_requested.connect(func(id: String): _submit({"op": "equip", "id": id}))
	_equipment.close_requested.connect(_return_to_menu.bind(_gear))
	_saves.open_requested.connect(func(id: String): _submit({"op": "open", "id": id}))
	_saves.backup_requested.connect(func(id: String): _submit({"op": "preview_backup", "id": id}))
	_saves.export_requested.connect(_choose_file)
	_saves.import_requested.connect(_choose_file.bind(""))
	_saves.confirm_copy_requested.connect(_submit.bind({"op": "confirm"}))
	_saves.cancel_preview_requested.connect(_submit.bind({"op": "cancel"}))
	_saves.close_requested.connect(_return_to_menu.bind(_campaigns))
	_file.file_selected.connect(_file_selected)
	_file.canceled.connect(_restore_file_focus, CONNECT_DEFERRED)
	_receipt.canceled.connect(_restore_file_focus, CONNECT_DEFERRED)
	_receipt.confirmed.connect(_restore_file_focus, CONNECT_DEFERRED)
	visibility_changed.connect(_sync_visibility)
	_initialize()
	_sync_visibility()


func _initialize() -> void:
	_notice.text = "Открываем гильдию…"
	if _profiles == null and ClassDB.class_exists(&"GuildProfiles"):
		_profiles = ClassDB.instantiate(&"GuildProfiles")
	if _profiles == null:
		_show_error("Модуль сохранений недоступен. Проверьте установку игры.")
		return
	_submit({"op": "init", "root": profile_root})


func _sync_visibility() -> void:
	if not is_visible_in_tree():
		_page_veil.hide()
		process_mode = Node.PROCESS_MODE_DISABLED
		_file.hide()
		_receipt.hide()
		return
	process_mode = Node.PROCESS_MODE_INHERIT
	if _menu.visible and _pending.is_empty():
		_focus_action()


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	if _page_veil.visible:
		_page_time_left = maxf(0.0, _page_time_left - delta)
		_page_veil.modulate.a = smoothstep(0.0, PAGE_TRANSITION_SECONDS, _page_time_left)
		if _page_time_left == 0.0:
			_page_veil.hide()
	if _menu.visible:
		_update_zoom(delta)
		_seconds += delta
		_courtyard.set_time(_seconds)
		_hero.pose("idle", fmod(_seconds / 3.2, 1.0), Vector2(-1, 0.3))
	if not _pending.is_empty():
		var result: Dictionary = _profiles.poll()
		if not result.is_empty():
			_finish(result)


func _can_zoom() -> bool:
	return (
		_menu.is_visible_in_tree() and _pending.is_empty()
		and not _file.visible and not _receipt.visible
	)


func _on_menu_input(event: InputEvent) -> void:
	if event is InputEventMagnifyGesture:
		_request_zoom(_zoom_target * event.factor)
	elif event is InputEventMouseButton and event.pressed:
		var step: float = ZOOM_STEP * (event.factor if event.factor > 0.0 else 1.0)
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				_request_zoom(_zoom_target + step)
			MOUSE_BUTTON_WHEEL_DOWN:
				_request_zoom(_zoom_target - step)
			_:
				return
	else:
		return
	_menu.accept_event()


func _request_zoom(value: float) -> void:
	if _can_zoom():
		_zoom_target = clampf(value, MIN_ZOOM, MAX_ZOOM)


func _update_zoom(delta: float) -> void:
	if _zoom == _zoom_target or not _can_zoom():
		return
	_zoom = lerpf(_zoom, _zoom_target, 1.0 - exp(-18.0 * delta))
	if absf(_zoom_target - _zoom) < 0.0001:
		_zoom = _zoom_target
	# Начало координат героя уже под ногами. Удерживаем там ту же точку двора.
	_courtyard.position = _hero.position * (1.0 - _zoom)
	_courtyard.scale = Vector2.ONE * _zoom
	_hero.scale = _hero_base_scale * _zoom
	_zoom_reset.text = "%d%%" % roundi(_zoom * 100.0)


func _submit(request: Dictionary) -> void:
	if not _pending.is_empty():
		return
	if not _profiles.submit(request):
		_show_error((_copy_error + " Хранилище занято. Повторите попытку.").strip_edges())
		_copy_error = ""
		return
	_pending = request.op
	# Сцены остаются на экране, но не принимают мышь, Enter и Escape до ответа.
	_content.process_mode = Node.PROCESS_MODE_DISABLED
	$Working.show()


func _finish(result: Dictionary) -> void:
	var op := _pending
	_pending = ""
	$Working.hide()
	_content.process_mode = Node.PROCESS_MODE_INHERIT
	if not result.ok:
		if op in ["create", "confirm"] and result.get("copy_created", false):
			# Вставка уже прошла. Обновить список один раз, не повторяя запись.
			_copy_error = result.error
			_new_campaign.hide()
			_show_saves()
			return
		if op == "list" and not _copy_error.is_empty():
			_show_error("%s %s" % [_copy_error, result.error])
			_copy_error = ""
			return
		if op == "equip":
			# После конфликта адаптер мог сменить ключи оружия или снять выбор кампании.
			_equip_error = result.error
			_submit({"op": "list"})
			return
		if op == "list" and _equipment.visible:
			# Пока состояние не удалось перечитать, не пускаем в бой со старым клинком.
			_update_menu(false)
			_show_catalog_error("%s %s" % [_equip_error, result.error])
			return
		_show_error(result.error)
		return
	if result.has("preview"):
		_saves.show_preview(result.preview)
		return

	var previous_id: String = _state.get("current_id", "")
	_state = result
	_update_menu(not _state.equipped.is_empty())
	match op:
		"init":
			_notice.text = ""
			_focus_action()
		"create":
			_return_to_menu(_battle)
		"equip":
			_equipment.present(_state.equipped, _state.storage)
			equipment_changed.emit()
		"list":
			_present_list(previous_id)
		"open", "confirm":
			_saves.present(_state.slots, _state.current_id)
			_return_to_menu(_battle)
		"export":
			_receipt.popup_centered()


func _present_list(previous_id: String) -> void:
	if _menu.visible:
		_finish_resume()
	elif _saves.visible:
		_saves.present(_state.slots, _state.current_id)
		if not _copy_error.is_empty():
			_saves.show_error(_copy_error)
			_copy_error = ""
	elif _state.equipped.is_empty() or _state.current_id != previous_id:
		_show_catalog_error(_equip_error)
	else:
		_equipment.present(_state.equipped, _state.storage)
		_equipment.show_error(_equip_error)
	_equip_error = ""


func _show_catalog_error(message: String) -> void:
	_equipment.hide()
	_saves.show()
	_saves.present(_state.slots, _state.current_id)
	_saves.show_error(message)
	_reveal_page()


func _show_error(message: String) -> void:
	if _new_campaign.visible:
		_new_campaign.show_error(message)
	elif _equipment.visible:
		_equipment.show_error(message)
	elif _saves.visible:
		_saves.show_error(message)
	elif _state.is_empty():
		_notice.text = message
		_battle.text = "Повторить"
		_battle.disabled = false
		_focus_action()
	else:
		# Не удалось перечитать профиль после боя. Сохраняем обе причины.
		_update_menu(false)
		_notice.text += " " + message
		_finish_resume()


func _line(value: String) -> String:
	return value.replace("\n", " ").replace("\r", " ").replace("\t", " ")


func _update_menu(active: bool) -> void:
	_campaigns.disabled = false
	_create.disabled = false
	_battle.text = "Продолжить" if active and _state.encounter > 0 else "В подземелье"
	_battle.disabled = not active
	_gear.disabled = not active
	_hero.visible = active
	%Founder.visible = active
	%Level.visible = active
	%Weapon.visible = active
	if not active:
		%Guild.text = "Выберите кампанию в сохранениях"
		%Guild.tooltip_text = ""
		return
	_hero.set_blade(_state.equipped.wide)
	%Guild.text = "Гильдия «%s»" % _line(_state.guild)
	%Guild.tooltip_text = %Guild.text
	%Founder.text = "Основатель  ·  %s" % _line(_state.founder)
	%Founder.tooltip_text = %Founder.text
	%Level.text = "Уровень %d     ·     Золото %s" % [_state.level, _state.gold]
	%Weapon.text = "%s     ·     Урон %d" % [_state.equipped.name, _state.equipped.damage]


func _focus_action() -> void:
	if is_visible_in_tree():
		var action := _campaigns if _battle.disabled else _battle
		action.grab_focus()


func _primary_action() -> void:
	if _state.is_empty():
		_initialize()
	else:
		_depart()


func _depart() -> void:
	if not _menu.is_visible_in_tree() or _battle.disabled or not _pending.is_empty():
		return
	_notice.text = ""
	battle_requested.emit(_profiles, _state)


func resume_after_battle(state: Dictionary, show_equipment: bool, error: String) -> void:
	# Во время боя запросами и получением ответов владеет bootstrap.
	if state.has("equipped"):
		_state = state
	_update_menu(not _state.equipped.is_empty())
	_resume_gear = show_equipment
	_notice.text = error
	show()
	if error.is_empty():
		_finish_resume()
	else:
		_submit({"op": "list"})


func _finish_resume() -> void:
	if _resume_gear and not _gear.disabled:
		var error := _notice.text
		_show_equipment()
		if not error.is_empty():
			_equipment.show_error(error)
	else:
		_focus_action()
		_reveal_page()
	_resume_gear = false


func _reveal_page() -> void:
	# Видимость и фокус уже переключены. Быстрый возврат перезапускает только затухание.
	_page_time_left = PAGE_TRANSITION_SECONDS
	_page_veil.modulate.a = 1.0
	_page_veil.show()


func _show_new_campaign() -> void:
	_notice.text = ""
	_menu.hide()
	_new_campaign.present()
	_reveal_page()


func _create_campaign(founder: String, guild: String) -> void:
	_submit({"op": "create", "founder": founder, "guild": guild})


func _show_equipment() -> void:
	_notice.text = ""
	_menu.hide()
	_equipment.show()
	_equipment.present(_state.equipped, _state.storage)
	_reveal_page()


func _show_saves() -> void:
	_notice.text = ""
	_menu.hide()
	_saves.show()
	_saves.present(_state.slots, _state.current_id)
	_reveal_page()
	_submit({"op": "list"})


func _return_to_menu(button: Button) -> void:
	_new_campaign.hide()
	_equipment.hide()
	_saves.hide()
	_menu.show()
	button.grab_focus()
	_reveal_page()


func _choose_file(id: String) -> void:
	_file_focus = get_viewport().gui_get_focus_owner()
	_export_id = id
	var saving := not id.is_empty()
	_file.file_mode = FileDialog.FILE_MODE_SAVE_FILE if saving else FileDialog.FILE_MODE_OPEN_FILE
	_file.title = "Экспорт в новый файл" if saving else "Импорт сохранения"
	_file.current_file = "guild.glsave" if saving else ""
	_file.popup_centered_clamped(Vector2i(850, 540))


func _file_selected(path: String) -> void:
	if _file.file_mode == FileDialog.FILE_MODE_OPEN_FILE:
		_submit({"op": "preview", "path": path})
	else:
		if path.get_extension().to_lower() != "glsave":
			path += ".glsave"
		# Окончательно запрещает замену сам адаптер в момент записи.
		_submit({"op": "export", "id": _export_id, "path": path})
	_export_id = ""


func _restore_file_focus() -> void:
	_export_id = ""
	if is_instance_valid(_file_focus) and _file_focus.is_visible_in_tree():
		_file_focus.grab_focus()
