extends Control

# В обычном запуске студия никогда не ищет и не открывает каталоги R01.
# Тест передаёт пустой изолированный корень до добавления узла в дерево.
var studio_root := ProjectSettings.globalize_path("user://r02-studio-v4")
# Внешние пробы сами задают размер viewport, кроме пробы восстановления.
var restore_window := false
var _return_chapters := false
var _return_world := ""
const Shortcuts := preload("res://studio/shortcuts.gd")
var _via_yard := {}
var _entry_view := ""
var _land_from_world := false
var _chapters_copy := false
var _land_copy := {}
var _founder_story := preload("res://studio/founder_story.gd").new()
var _preferences := preload("res://studio/window_preferences.gd").new()
var _settings := preload("res://studio/settings.gd").new()
var _hover := preload("res://studio/design/hover_light.gd").new()
const Lands := preload("res://studio/lands/lands.gd")
var _lands: Lands
const Construction := preload("res://studio/construction/construction.gd")
var _construction: Construction
var _construction_return := {}
const Tavern := preload("res://studio/tavern/tavern.gd")
var _tavern: Tavern
const FounderName := preload("res://studio/founder_name.gd")
var _rename: FounderName
var _settings_origin: Control
var muted := false
var page := "home"
var pending := ""
var last_error := ""
var snapshot: Dictionary
var _bridge: Object
var _ticket := ""
var _desired_run: Dictionary = {}
var _quit_after_save := false
var _exit_saved := false
const ForgePayment := preload("res://r02/forge/payment.gd")
var _forge_payment: ForgePayment
var _after_settle := {}
var _refreshing_page := ""
const Collections := preload("res://studio/collections/journal.gd")
var _collections: Collections
var _collection_source := {}
var _live_dirty := false
var _report_id := ""
var _journal_bookmark := {}
var _journal_report := {}
var _peer_report := {}
const Escort := preload("res://r02/receipt/escort.gd")
var _escort_trip := {}
var _from_reports := false
const Reports := preload("res://studio/reports.gd")
var _shift := {}
var _list_find := {}
var _return_list := false
var _before_break := {}
var _report_item := ""
var _retry_slots := []
var _remaining := {}
var _retry_pair := Vector2i(-1, -1)
var _chapter_trip := {}
var _lesson_id := ""
const HelpChoice := preload("res://r02/progress/personal.gd")
const HELP_CHANGED := "Состав или доступность изменились. Проверьте приём заново."
var _help_trip := {}
var _practice_origin := {}
var _guild_origin := {}
var _all_stage := ""
var _map_pair := Vector2i(-1, -1)
var _return_report := false
var _receipt_scroll := 0
var _forecast := {}
var _review_runs := {}
var _comparison := {}
const FindTrip := preload("res://r02/gear/find_trip.gd")
var _find_origin := {}
var _find_forge := {}
var _find_repeating := false
var _blade_trip := {}
var _personal_trip := {}
var _editing_set := -1
const PairTrial := preload("res://r02/gear/pair_trial.gd")
var _pair_trial := {}
var _leaving := ""
var _inspection := {}
var _after_inspection := {}
const SourceTrip := preload("res://r02/map/source_trip.gd")
var _source_trip := {}
var _workshop_trips := {}
var _workshop_report := {}
var _pair_study := {}
const PairSteps := preload("res://r02/progress/pair_steps.gd")
var _alloy_trip := {}
var _returning := {}
var _forge_from_bag := false
var _bag_from_gear := false
var _picking_item := false
var _trial_from_gear := false
var _gear_bag_context := {}
var _receipt_node := ""
var _receipt_check := {}
var _find_origins := {}
var _salvage_research := {}
var _study_message := ""
var _route_nodes := {}
var _skill_goal := {}
var _skill_return := ""
var _fade: Tween
var _covering := false
var _busy_since := 0
var _closing := false
var _screens: Dictionary
var _delayed_error := ""


func _enter_tree() -> void:
	preload("res://r02/insignia/interface.gd").apply(self)


func _ready() -> void:
	_screens = {
		"home":$Home, "progress":$Progress, "journal":$Journal, "receipt":$Receipt,
		"gear":$Gear, "forge":$Forge, "fight":$Fight, "trial":$Trial, "saves":$Saves,
		"map":$Map, "bag":$Bag, "chapters":$Chapters,
	}
	get_tree().auto_accept_quit = false
	get_tree().root.close_requested.connect(_quit)
	$Outdoors.home = true
	_setup_settings()
	_lands = Lands.new()
	add_child(_lands)
	_lands.requested.connect(_send)
	_lands.closed.connect(_lands_closed)
	_lands.world_plot_selected.connect($Chapters.world.remember_plot)
	$Chapters.world.plot_requested.connect(_world_land)
	_construction = Construction.new()
	add_child(_construction)
	_construction.room.site.set_sky($Outdoors.sky)
	_lands._map.set_sky($Outdoors.sky)
	_construction.requested.connect(_send)
	_construction.closed.connect(_construction_closed)
	_construction.land_requested.connect(_construction_land)
	$Home.construction_due.connect(_read_works)
	_tavern = Tavern.new()
	add_child(_tavern)
	_tavern.requested.connect(_send)
	_tavern.closed.connect(_tavern_closed)
	if "_ledger" in $Home and $Home._ledger.has_signal(&"land_requested"):
		$Home._ledger.land_requested.connect(_open_lands)
	$Home.reports.find_requested.connect(_open_list_find)
	$Home.reports.selected.connect(_read_report)
	$Home.reports.shift_requested.connect(_compare_reports)
	$Home.runs.observe.connect(_observe)
	$Home.runs.inspect_bonus.connect(_read_report)
	$Receipt.decline_requested.connect(_decline_bonus)
	$Home.runs.stop_repeat.connect(_stop_repeat)
	$Fight.runs.observe.connect(_observe)
	$Home.heroes.requested.connect(_send)
	$Home.requested.connect(_navigate)
	$Chapters.requested.connect(_send)
	$Chapters.collection_requested.connect(_open_collections)
	$Gear.collection_requested.connect(_open_collections)
	$Chapters.place_changed.connect(_chapter_place)
	$Home.chapter_requested.connect(_chapter_map)
	$Home.lesson_requested.connect(_lesson_requested)
	$Home._briefing.help_requested.connect(_help_requested)
	$Home._briefing.rename_founder.pressed.connect(_open_rename)
	$Home.weather_changed.connect($Outdoors.set_weather)
	$Home.place_changed.connect($Outdoors.set_place)
	$Outdoors.frame_yard($Home._panorama.view)
	$Home.mute_changed.connect(_sound)
	$Fight.mute_changed.connect(_sound)
	$Fight.paused_changed.connect($Ambience.set_paused)
	$Fight.step.connect($Ambience.step)
	$Saves.requested.connect(_send)
	$Journal.compare_requested.connect(_journal_compare)
	$Receipt.journal_requested.connect(_journal_from_report)
	$Receipt.peer_requested.connect(_peer_from_report)
	$Map.tempo_requested.connect(_send)
	$Map.party_requested.connect(_send)
	$Map._party.can_request = _can_request_party
	$Map.inspect_opening.connect(_inspect_opening)
	$Map.metal_requested.connect(_map_metal)
	$Map.blade_requested.connect(_visit_blade)
	$Fight.tempo_requested.connect(_save_run)
	$Map.depart_requested.connect(_by_key.bind("depart"))
	for screen in [$Bag,$Gear,$Forge,$Journal,$Progress,$Trial,$Fight,$Receipt,$Saves,$Map]:
		screen.close_requested.connect(_leave)
	$Bag.requested.connect(_send)
	$Forge.travel.connect(_visit_source)
	$Receipt.workshop_requested.connect(_return_to_item)
	$Forge.pick_requested.connect(_pick_for_forge)
	$Receipt.compare_requested.connect(_compare_hero)
	$Receipt.path_requested.connect(_path_hero)
	$Progress.path_closed.connect(_return_from_path)
	$Receipt.adjust_requested.connect(_adjust_hero)
	$Receipt.forecast_requested.connect(_forecast_hero)
	$Receipt.chapter_requested.connect(_chapter_map)
	$Receipt.report_requested.connect(_open_report)
	$Receipt.keep_requested.connect(_open_report)
	$Receipt.bag_requested.connect(_navigate.bind("bag"))
	$Gear.loadout_requested.connect(_send)
	$Gear.equip_requested.connect(_by_key.bind("equip"))
	$Gear.pin_requested.connect(_pin)
	$Gear.page_requested.connect(_stock_page)
	$Gear.forge_requested.connect(_gear_forge)
	$Gear.retry_requested.connect(_repeat_find)
	if $Gear.has_signal("unequip_requested"):
		$Gear.connect("unequip_requested",_by_key.bind("unequip"))
	if $Gear.has_signal("trial_requested"):
		$Gear.connect("trial_requested",_by_key.bind("trial"))
	$Forge.skill_requested.connect(_send)
	$Forge.confirm_requested.connect(_by_key.bind("confirm"))
	$Progress.skill_requested.connect(_send)
	$Progress.travel.connect(_skill_travel)
	$Receipt.replacement.connect(_replace_target)
	$Receipt.progress_requested.connect(_research_from_report)
	$Receipt.metal_requested.connect(_review_metal)
	$Progress.choose_requested.connect(_by_key.bind("choose"))
	$Receipt.gear_requested.connect(_navigate.bind("gear"))
	$Receipt.remaining_requested.connect(func():
		_remaining = $Receipt.remaining.duplicate(true)
		_send({"op":"map"})
	)
	$Receipt.retry_requested.connect(_retry_from_report)
	$Fight.finish_requested.connect(_finish)
	$Fight.failed.connect(_battle_failed)
	if not ClassDB.class_exists(&"GuildStudio"):
		_blocked("Для этой сборки нужна библиотека GuildStudio.")
		return
	_bridge = ClassDB.instantiate(&"GuildStudio")
	_send({"op":"init","root":studio_root})


func _chapter_place(chapter: int, watching: bool) -> void:
	if page != "chapters":
		return
	if chapter == 0:
		$Ambience.set_place("world")
		return
	$Ambience.set_place(("dungeon_%02d" if watching else "chapter_%02d") % chapter)


func _enter_from_home(place: String) -> bool:
	if page != "home" or not $Home.visible or pending not in ["", "settle"] or not _after_settle.is_empty() \
			or snapshot.get("storage_hold", false) or snapshot.get("away_pending", false) or _closing or _quit_after_save:
		return false
	$Home.hide()
	$Outdoors.hide()
	$Ambience.set_rain(0.0)
	$Ambience.set_place(place)
	return true


func _open_lands(index: int) -> void:
	if index < 0:
		$Home._request("world_lands")
		return
	if _enter_from_home("lands"):
		_lands.open(index)


func _world_land(index: int) -> void:
	if page != "chapters" or not $Chapters.world.is_visible_in_tree() or not $Chapters.world.showing_lands \
			or not pending.is_empty() or _closing or _quit_after_save or _collections != null: return
	# Команда управления землёй принадлежит двору. Переключение слоёв её не вызывает.
	_via_yard = {"plot":index}
	_send({"op":"home"})


func _lands_closed() -> void:
	if _land_from_world:
		_land_from_world = false
		_entry_view = "lands"
		_send({"op":"chapters"})
		return
	var origin := _construction_return
	_construction_return = {}
	if not origin.is_empty() and origin.campaign == snapshot.get("campaign_id"):
		$Ambience.set_place("home")
		_construction.open(origin.work)
		return
	_show_page("home", {"ok":true, "home":snapshot, "view":null})
	$Home._ledger.lands.grab_focus.call_deferred()


func _construction_land(plot: int, work: int) -> void:
	_construction_return = {"campaign":snapshot.campaign_id, "work":work}
	$Ambience.set_place("lands")
	_lands.open(plot, true)


func _construction_closed() -> void:
	_show_page("home", {"ok":true, "home":snapshot, "view":null})


func _read_works() -> void:
	if page != "home" or not $Home.visible or not pending.is_empty() or _closing or _quit_after_save \
			or _settings_origin != null or _rename != null or snapshot.get("storage_hold", false) \
			or snapshot.get("away_pending", false):
		return
	_refreshing_page = "home"
	_send({"op":"lands"})


func _tavern_closed() -> void:
	_show_page("home", {"ok":true, "home":snapshot, "view":null})
	$Home._buttons.tavern.grab_focus.call_deferred()


func _open_rename() -> void:
	var source: Button = $Home._briefing.rename_founder
	if _rename != null or page != "home" or not source.is_visible_in_tree() or _closing or _quit_after_save \
			or pending not in ["", "settle"] or not _after_settle.is_empty() \
			or snapshot.get("storage_hold", false) or snapshot.get("away_pending", false):
		return
	_rename = FounderName.new()
	_rename.requested.connect(_send)
	_rename.closed.connect(func(): _rename = null)
	_rename.start($Home, source, snapshot)


func _reset_home_views() -> void:
	_land_from_world = false
	_construction_return = {}
	if _construction != null:
		_construction.reset()
	if _rename != null:
		_rename.finish()
	if _lands != null:
		_lands.reset()
	if _tavern != null:
		_tavern.reset()


func _setup_settings() -> void:
	add_child(_preferences)
	var path := studio_root.get_base_dir().path_join("studio-settings.cfg")
	_preferences.setup(path, restore_window or get_tree().current_scene == self or studio_root == ProjectSettings.globalize_path("user://r02-studio-v4"))
	_settings.name = "Settings"
	add_child(_settings)
	_settings.hide()
	_settings.setup(_preferences.config, $Ambience, muted)
	_settings.changed.connect(_change_settings)
	for slider: HSlider in _settings._levels.values():
		slider.drag_ended.connect(_preferences.flush.unbind(1))
	_settings.fullscreen_requested.connect(_preferences.set_fullscreen)
	_preferences.saved.connect(_settings.saved)
	_settings.campaigns_requested.connect(_change_campaign)
	_settings.quit_requested.connect(_quit)
	_settings.closed.connect(_close_settings)
	$Home._settings.pressed.connect(_open_settings.bind($Home))
	$Saves._settings.pressed.connect(_open_settings.bind($Saves))
	$Saves.resized.connect(_fit_campaign_list)
	get_window().size_changed.connect(_fit_campaign_list)
	_fit_campaign_list()


func _fit_campaign_list() -> void:
	$Saves.fit_window()


func _change_campaign() -> void:
	var origin := _settings_origin
	_settings.leave()
	if origin == $Home:
		$Home._request("saves")


func _open_settings(origin: Control) -> void:
	if _settings_origin != null or not origin.is_visible_in_tree() or _closing or not pending.is_empty():
		return
	_settings_origin = origin
	origin.hide()
	_settings.open(_preferences.fullscreen())


# Настройка экрана действует на все кампании. Не меняем исходные снимки
# адаптера, в том числе когда обновляется уже открытое окно.
func _motion_view(data: Dictionary) -> Dictionary:
	if not _settings.reduced_motion or data.get("reduced_motion", false) == true:
		return data
	var view := data.duplicate()
	view.reduced_motion = true
	return view


func _change_settings() -> void:
	muted = _settings.muted
	$Home._mute.set_pressed_no_signal(muted)
	var reduced: bool = _settings.reduced_motion or snapshot.get("reduced_motion", false) == true
	$Fight.set_reduced_motion(reduced)
	$Chapters.set_parallax(_settings.parallax)
	if _settings_origin == $Home:
		$Home._entrances.reduced_motion = reduced
		$Outdoors.set_reduced_motion(reduced)
		$Outdoors.set_parallax(_settings.parallax)
	_preferences.schedule()


func _close_settings() -> void:
	if _settings_origin == null:
		return
	var origin := _settings_origin
	_settings_origin = null
	_settings.hide()
	_preferences.flush()
	origin.show()
	var button: Button = $Home._settings if origin == $Home else $Saves._settings
	button.grab_focus()


func _shortcut(event: InputEvent) -> bool:
	if not pending.is_empty() or _quit_after_save or _collections != null or not _after_settle.is_empty() \
			or not _refreshing_page.is_empty() or snapshot.get("storage_hold",false) \
			or not _help_trip.is_empty() or not _salvage_research.is_empty() or _editing_set >= 0 \
			or page not in ["home","chapters","progress","bag","gear"]:
		return false
	var op := Shortcuts.route(event,get_window())
	if op.is_empty() or not _screens[page].shortcut_available(): return false
	if page==op:
		if page=="chapters": $Chapters._world_open()
		if page=="progress": $Progress.open_hero()
		return true
	if op=="progress": _entry_view="hero"
	if page=="home":
		$Home._request(op)
		return true
	if op=="bag":
		_bag_from_gear=false
		$Bag.open_storage()
	if op=="chapters":
		if page=="bag":
			# В Rust вход в главы разрешён из двора, развития или снаряжения.
			_via_yard={"layer":"chapters"}
			_send({"op":"home"})
			return true
		_entry_view="chapters"
	_navigate(op)
	return true


func _input(event: InputEvent) -> void:
	# Во время чтения записи экран боя ещё не получает клавиши.
	if _settings_origin != null or _closing or not _leaving.is_empty() or snapshot.get("away_pending", false):
		return
	if event is InputEventKey and _shortcut(event):
		get_viewport().set_input_as_handled()
		return
	# При смене строк склад блокирует свои кнопки до ответа.
	if _refreshing_page == "bag" and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_leave()
		return
	if pending in ["begin","depart","preset_depart","observe"] or (page == "fight" and $Fight.between_rooms()):
		if $Fight.request_entry_speed(event):
			get_viewport().set_input_as_handled()


var _farm_poll_after := 0

# Клиент только запрашивает расчёт. Часы и порядок попыток проверяет
# Session, ускорение просмотра и частота кадров на выдачу не влияют.
func _farm_due() -> bool:
	if snapshot.get("farm_hold",false): return false
	var groups: Array=snapshot.get("farms",[])
	if groups.is_empty() or Time.get_ticks_msec()<_farm_poll_after: return false
	var now:=floori(Time.get_unix_time_from_system()*1000.0)
	var wait:=500
	for group in groups:
		wait=mini(wait,int(group.next_at_ms)-now)
	_farm_poll_after=Time.get_ticks_msec()+(250 if wait<=0 else wait)
	return wait<=0


func _physics_process(_delta: float) -> void:
	if _settings_origin != null or _closing or _quit_after_save or not pending.is_empty() or page in ["saves", "blocked"]:
		return
	if snapshot.get("storage_hold", false) or snapshot.get("away_pending", false):
		return
	if _farm_due():
		_send({"op":"settle"})
		return
	var background_only: bool = page == "fight" and $Fight.background_only()
	if snapshot.get("runs", []).is_empty():
		return
	if page == "fight" and not background_only and not $Fight.accepts_pulse():
		return
	var frame := JSON.new()
	var raw: String = _bridge.pulse(3 if background_only else 1)
	if frame.parse(raw) != OK or not frame.data is Dictionary or frame.data.has("error"):
		_blocked("Не удалось обновить походы.")
		return
	_live_dirty = true
	if frame.data.get("settle", false):
		_send({"op":"settle"})
	if page == "fight" and not background_only:
		$Fight.apply_live(frame.data)


func _open_collections(source: Button) -> void:
	if _collections != null or _closing or page not in ["gear","chapters"]: return
	if pending not in ["","settle"] or not _after_settle.is_empty(): return
	_collections = Collections.new()
	_collections.closed.connect(func(): _collections = null)
	_collections.source_requested.connect(_visit_collection_source)
	_collections.inspect(_screens[page],source)


func _visit_collection_source(stage: int, code: int) -> void:
	if _collections == null or _closing or pending not in ["","settle"] or not _after_settle.is_empty(): return
	_collection_source = {"stage":stage,"code":code}
	_collections.close()
	_send({"op":"chapters"})


func _has_copy_preview(answer: Dictionary) -> bool:
	return answer.get("page") == "saves" and answer.get("view") is Dictionary \
			and answer.view.get("preview") is Dictionary and answer.view.preview.get("key") is String \
			and not answer.view.preview.key.is_empty()


func _show_continuation(op: String, answer: Dictionary) -> void:
	_forge_payment = null
	_after_inspection = {}
	_inspection = {}
	_leaving = ""
	_after_settle = {}
	_delayed_error = ""
	_desired_run = {}
	_live_dirty = false
	# Подробности переноса уже указаны в описании из адаптера.
	if str(answer.view.preview.get("note","")).is_empty():
		answer.view.preview.note = "Исходная кампания сохранится. В копии выберите действие заново."
	if op == "land" and _lands.visible and _lands._pending == "assign" and not _quit_after_save:
		_land_copy = {"campaign":snapshot.campaign_id, "hero":snapshot.hero_id, "next":"cancel_copy"}
	_show_page("saves",answer)


func _settled(answer: Dictionary) -> void:
	if answer.get("ok") == false and answer.get("code") == "reserve_conflict" and _has_copy_preview(answer):
		_show_continuation("settle", answer)
		return
	if not answer.get("ok", false) or answer.get("page") != "run_ack" or not answer.get("home") is Dictionary:
		_blocked(answer.get("error", "Не удалось сохранить итог зала."))
		return
	if _collections != null: _collections.needs_read = true
	var waiting_shift: bool = page == "home" and not _shift.is_empty() and _after_settle.get("op") == "map"
	var stale_exchange: bool = page == "map" and _after_settle.get("op") == "confirm" \
		and snapshot.get("revision") != answer.home.get("revision") \
		and $Map.confirming_exchange(_after_settle.get("key",""))
	var before := snapshot
	if waiting_shift:
		_shift = Reports.refreshed_shift(snapshot,answer.home,_shift)
		$Home.reports._note_focus = _shift
	snapshot = answer.home
	if not _shift.is_empty() and not Reports.same_shift(snapshot,_shift):
		_shift = {}
	_live_dirty = not snapshot.get("runs", []).is_empty()
	if page == "home":
		if _rename != null:
			_rename.refresh_live(snapshot)
			if _after_settle.get("op") == "rename_founder" or _rename == null:
				_after_settle = {}
			if _rename != null:
				$Home.set_busy(false)
		if _construction != null and _construction.visible:
			if _construction.sync_after_run(snapshot) and _after_settle.get("op") == "land":
				_after_settle = {}
		elif _tavern != null and _tavern.visible:
			if _tavern.refresh_live(snapshot) and _after_settle.get("op") == "land":
				_after_settle = {}
		elif _lands != null and _lands.visible:
			if _lands.sync_after_run(snapshot) and _after_settle.get("op") == "land":
				# Прежний приказ нельзя отправлять от имени новой ревизии.
				_after_settle = {}
		elif _rename == null:
			_present_home(snapshot, false)
			$Home.refresh_live(_motion_view(snapshot), muted)
	elif page == "fight":
		$Fight.refresh_live(snapshot)
		if answer.get("view") is Dictionary and answer.view.has("tick") and $Fight.observing():
			$Fight.apply_live(answer.view)
			if answer.view.finished and not _desired_run.is_empty():
				$Fight.defer_tempo(_desired_run)
				_desired_run = {}
	elif page == "chapters" and answer.view is Dictionary:
		$Chapters.present(answer.view,_motion_view(snapshot),true)
		if _after_settle.get("op")=="chapter":
			_after_settle={}
			$Chapters.show_error("Поход завершился. Проверьте обновлённый состав и казну.")
	elif page == "map":
		var can_read: bool = _after_settle.is_empty() or (_after_settle.get("op") == "opening" and not _inspection.is_empty())
		$Map.refresh_live(snapshot,false,can_read and _leaving.is_empty() and not _quit_after_save and not _closing)
	elif page == "bag":
		$Bag.income_changed(snapshot)
	elif page == "gear":
		$Gear.income_changed(snapshot)
	elif page == "receipt":
		$Receipt.refresh_focus(snapshot.focus if snapshot.get("focus") is Dictionary else {})
	var guild_open: bool = page == "progress" and not $Progress.can_refresh_live() and $Progress.invalidate_path()
	var queued := _after_settle
	_after_settle = {}
	var payment := _forge_payment
	_forge_payment = null
	if payment != null and not queued.is_empty():
		var current: Dictionary = $Forge.payment_origin(queued.get("key","")) if page == "forge" else {}
		var exiting := _closing or _quit_after_save or not _leaving.is_empty()
		var decision := payment.on_settled(before, snapshot, queued, current, exiting,
			page == "forge" and _ordinary_forge() and $Forge.can_refresh_live())
		if decision == ForgePayment.Decision.REFRESH:
			_refresh_page_after_run()
			return
		if decision == ForgePayment.Decision.CANCEL:
			queued.clear()
			if not exiting and page == "forge":
				$Forge.show_error("Проверьте вещь и условия заново.")
				return
	if page == "progress" and not _help_trip.is_empty() and not _quit_after_save and not _closing:
		_help_back(HELP_CHANGED)
		return
	if page == "gear" and not _pair_trial.is_empty() and not _quit_after_save and not _closing:
		_pair_trial.stale = true
		$Gear._sets._pair_change.present({})
		$Gear._sets._confirm.disabled = true
		_send({"op":"progress"})
		return
	if page == "forge" and not _alloy_trip.is_empty() and not _quit_after_save and not _closing:
		_alloy_trip.stale = true
		_leaving = ""
		_send({"op":"progress"})
		return
	if guild_open and not queued.is_empty() and not _quit_after_save:
		# Ввод до выплаты не должен подтверждать старую цену.
		_salvage_research = {}
		_send({"op":"progress"})
		return
	if page == "bag" and _salvage_research.get("direct", false) and not _quit_after_save:
		if not _same_salvage_account(snapshot):
			# В том числе отбрасываем подтверждение, пришедшее во время выплаты.
			_study_message = "Казна изменилась. Разбор отменён."
			_send({"op":"progress"})
			return
	if _refresh_after_run(before, queued):
		return
	if waiting_shift and _shift.is_empty():
		$Home.set_busy(false)
		$Home.message("Итоги или цель изменились. Проверьте запись заново.",true)
		return
	if not _desired_run.is_empty() and not snapshot.runs.any(func(row: Dictionary): return row.id == _desired_run.id):
		_desired_run = {}
	if not _desired_run.is_empty():
		_save_run(_desired_run)
	elif not queued.is_empty():
		if queued.op == "opening" and not _inspection.is_empty() and (page != "map" or not $Map._places.visible or $Map._stale):
			_inspection = {}
			return
		if page == "map" and queued.op in ["opening","teams_preview"] and $Map._stale and $Map._party.teams.visible:
			$Map.show_error("Зал завершён. Проверьте оба отряда и цели заново.")
			return
		if stale_exchange:
			$Map.show_error("Обмен отменён. Вернитесь на карту и заново сравните вещи в отряде.")
			return
		if page == "map" and queued.op == "confirm" and $Map.confirming_teams():
			$Map.show_error("Зал завершён. Вернитесь к отряду и проверьте оба состава заново.")
			return
		if page == "map" and queued.op == "preset_depart":
			$Map.refresh_queued_plan()
			return
		if page == "map" and (queued.has("continuation_id") or (queued.op == "depart" and queued.get("repeat",false) and queued.has("revision") and queued.revision != snapshot.get("revision"))):
			$Map.show_error("Зал завершён. Откройте итог серии заново.")
			return
		if page == "map" and queued.op == "depart" and $Map.refresh_queued_departure():
			return
		_send(queued)
	elif _quit_after_save:
		_quit()
	elif not _leaving.is_empty():
		var destination := _leaving
		_leaving = ""
		_navigate(destination)


func _ordinary_forge() -> bool:
	return _alloy_trip.is_empty() and _blade_trip.is_empty() and _workshop_report.is_empty() and _skill_return.is_empty()


func _refresh_after_run(before: Dictionary, queued: Dictionary) -> bool:
	# При продолжении серии между залами состав занятых остаётся прежним.
	var returned: bool = before.get("runs", []).size() > snapshot.get("runs", []).size()
	match page:
		"gear":
			# Вместе с наградой на фарме в сумку могут прийти вещи.
			var farm_paid: bool = not snapshot.get("farms",[]).is_empty() and before.get("farms",[]) != snapshot.get("farms",[])
			if (not returned and not farm_paid) or not _skill_return.is_empty() or not _comparison.is_empty():
				return false
		"bag":
			if not _salvage_research.is_empty() or _return_list or _return_report or _picking_item:
				return false
		"progress":
			if not _help_trip.is_empty():
				return false
		"forge":
			if not _ordinary_forge():
				return false
		_:
			return false
	var changed: bool = before.get("gold") != snapshot.get("gold") or before.get("metal") != snapshot.get("metal")
	if not returned and not changed and queued.get("op") not in ["confirm","skill_preview","reforge_preview"]:
		return false
	var screen = _screens[page]
	if not screen.can_refresh_live():
		return false
	# Не применять старый ключ к новому составу. Переход или чтение,
	# заказанные игроком, сами вернут актуальный экран.
	if queued.get("op") in ["confirm","undo_fit","equip","unequip","pin","salvage_preview","surplus_preview","skill_preview","reforge_preview"]:
		queued.clear()
	if not queued.is_empty() or not _leaving.is_empty() or _quit_after_save or _closing:
		return false
	_refresh_page_after_run()
	return true


func _refresh_page_after_run() -> void:
	_screens[page].begin_refresh()
	_refreshing_page = page
	_send({"op":"cancel_reforge" if page == "forge" else page})


func _process(delta: float) -> void:
	_hover.advance(get_viewport(), delta, _settings.reduced_motion or snapshot.get("reduced_motion",false)==true)
	if _closing or _settings_origin != null:
		return
	if _quit_after_save and pending.is_empty():
		_quit()
		return
	$Outdoors.advance(delta)
	if $Outdoors.visible:
		$Ambience.set_rain($Outdoors.rainfall())
	if pending.is_empty():
		# Сначала обработать возврат отряда и обновить вещи, затем перечитать опись.
		if _collections != null and _collections.needs_read:
			_collections.needs_read = false
			_send({"op":"collection_journal"})
		return
	if _covering and _fade.is_running():
		return
	if _busy_since > 0 and Time.get_ticks_msec()-_busy_since > 380 and page=="home" and pending not in ["settle", "catch_up"]:
		$Home.message("Открываем…" if pending != "init" else "Читаем сохранение…")
		_busy_since=0
	var raw: String = _bridge.poll()
	if raw.is_empty():
		return
	var parsed := JSON.new()
	var op := pending
	var via_yard := _via_yard if op=="home" else {}
	if op=="home": _via_yard={}
	var refreshing_page := _refreshing_page
	_refreshing_page = ""
	var land_copy := _land_copy
	_land_copy = {}
	pending = ""
	if _covering:
		_reveal()
	if parsed.parse(raw) != OK or not parsed.data is Dictionary:
		_blocked("Не удалось прочитать ответ игры.")
		return
	var answer: Dictionary = parsed.data
	_founder_story.receive(op,answer)
	if answer.get("page") == "blocked":
		_blocked(answer.get("error","Сохранение недоступно."))
		return
	var ok: bool = answer.get("ok",false)
	if not ok:
		_via_yard={}
		_entry_view=""
	if ok:
		last_error = ""
	else:
		_quit_after_save = false
		last_error=answer.get("error","Не удалось выполнить действие.")
	if answer.get("page") == "saves" and answer.get("view") is Dictionary and answer.view.get("requires_selection") == true:
		_leaving = ""
		_after_settle = {}
		_after_inspection = {}
		_inspection = {}
		_desired_run = {}
		_delayed_error = ""
		_live_dirty = false
		_show_page("saves",answer)
		return
	if not ok or op in ["init", "open", "create", "confirm_copy"]:
		_before_break = {}
	if not ok and answer.get("page") == "home" and answer.get("code") == "storage_full" and answer.get("home") is Dictionary and answer.home.get("storage_hold") == true and not answer.home.get("away_pending", false):
		# Адаптер перечитал сохранённую основу. Команды, ожидавшие расчёта, больше не действуют.
		_after_settle = {}
		_desired_run = {}
		_leaving = ""
		_live_dirty = false
		_delayed_error = ""
		_from_reports = false
		_picking_item = false
		_show_page("home", answer)
		return
	if op == "resume_storage" or answer.get("code") == "resume_recovered":
		var released: bool = answer.get("page") == "home" and answer.get("home") is Dictionary and answer.home.get("storage_hold") == false
		# Только адаптер может подтвердить точную запись и исходную границу перерыва.
		var recovered: bool = released and op == "resume_storage" and answer.get("ok") == false and answer.get("code") == "resume_recovered" and answer.home.get("away_pending") == true
		if recovered:
			_before_break = preload("res://studio/reports.gd").before_break(answer.home)
		elif not released or not ok or answer.get("code") == "resume_recovered":
			_blocked(answer.get("error", "Не удалось подтвердить возобновление походов."))
			return
	if op == "catch_up" and (not ok or answer.get("page") != "home" or not answer.get("home") is Dictionary):
		_blocked(answer.get("error", "Не удалось подтвердить расчёт перерыва."))
		return
	if not ok and op not in ["settle", "catch_up"] and answer.get("page") == "home" and answer.get("home", {}).get("away_pending", false) and not answer.home.get("storage_hold", false):
		# После восстановления профиля допустимы только catch_up и штатный выход.
		_after_settle = {}
		_desired_run = {}
		_leaving = ""
		_picking_item = false
		_delayed_error = last_error
		_show_page("home", answer)
		_live_dirty = true
		$Home.message("Восстанавливаем походы после ошибки записи…")
		_send({"op":"catch_up"})
		return
	if op == "chapters" and not ok: _collection_source = {}
	if op == "collection_journal" or (op == "opening" and not _inspection.is_empty()):
		var request := _inspection
		var queued := _after_inspection
		_inspection = {}
		_after_inspection = {}
		if not queued.is_empty():
			_send(queued)
		elif not _leaving.is_empty():
			var after_preview := _leaving
			_leaving = ""
			_navigate(after_preview)
		elif op == "collection_journal":
			if _collections != null: _collections.receive(answer)
		elif page == "map":
			$Map.inspected_opening(request,answer.view if ok and answer.get("page") == "opening" else {})
		return
	if op == "settle":
		_settled(answer)
		return
	if op in ["home", "saves"] and ok:
		_live_dirty = false
		_exit_saved = _quit_after_save
	if op == "home" and not ok and (page == "fight" or _live_dirty):
		# Не отправлять home повторно из обработчика ошибки боя.
		_blocked(last_error)
		return
	if op == "set_run_tempo":
		if not ok:
			_leaving = ""
			_battle_failed(last_error)
			return
		var run: Dictionary = answer.get("view", {}).get("run", {})
		if answer.get("page") != "tempo_ack" or run.get("id") != _desired_run.get("id"):
			_blocked("Не удалось подтвердить темп похода.")
			return
		if int(run.speed) != _desired_run.speed or run.paused != _desired_run.paused:
			_save_run(_desired_run)
			return
		_desired_run = {}
		$Fight.tempo_saved()
		if _quit_after_save:
			_quit()
			return
		if _leaving.is_empty():
			return
	# Предпросмотр из игры прерывает и отложенный переход, и продолжение команды.
	# Решение о совместимости принимает адаптер до записи в кампанию.
	if page != "saves" and op != "init" and _has_copy_preview(answer):
		_show_continuation(op, answer)
		return
	if answer.get("page") == "saves" and not ok and answer.has("view"):
		_leaving = ""
		_delayed_error = ""
		_show_page("saves",answer)
		return
	if _rename != null and _rename.receive(op, answer):
		if answer.get("home") is Dictionary:
			snapshot = answer.home
		$Home.set_busy(false)
		return
	if op in ["lands", "land"]:
		if answer.get("home") is Dictionary:
			snapshot = answer.home
		if refreshing_page == "home" and ok and answer.get("page") == "home":
			_present_home(snapshot, false)
			$Home.refresh_live(_motion_view(snapshot), muted)
			return
		if _construction != null and _construction.visible and _construction.receive(answer, _settings.reduced_motion):
			return
		if _tavern != null and _tavern.visible and _tavern.receive(answer):
			return
		if _lands.receive(answer):
			return
	# Явный выбор уже внутри снаряжения заменяет временный выбор из строя.
	if ok and op == "select_hero" and _return_chapters:
		$Chapters.party_origin.erase("previous")
	if not _leaving.is_empty():
		var after := _leaving
		_leaving=""
		if not ok:
			_delayed_error=last_error
			after="home"
		if after == "return_report":
			snapshot = answer.home
			if not _workshop_report.is_empty() and not _workshop_origin_available(snapshot):
				_show_page("home",answer)
				_delayed_error = ""
				$Home.message("Исходная попытка больше недоступна.",true)
				return
		_navigate(after)
		return
	if ok and page == refreshing_page and page != "home":
		if answer.get("page") == page and answer.get("view") is Dictionary and answer.get("home") is Dictionary:
			snapshot = answer.home
			if page in ["gear", "forge", "bag"]:
				_screens[page].refresh_live(_motion_view(snapshot), _motion_view(answer.view))
			else:
				_screens[page].refresh_live(snapshot, answer.view)
		else:
			_screens[page].show_error("Откройте экран заново.")
		return
	if not _help_trip.is_empty() and op in ["progress","skill_preview","confirm"] and _help_reply(op,answer):
		return
	if op == "report" and page == "receipt" and _receipt_check.has("run_id"):
		var check := _receipt_check
		_receipt_check = {}
		if ok and answer.get("page") == "receipt" and _issued_candidate(answer.view,answer.home) == check:
			_skill_travel("salvage",check)
			return
		if ok:
			_delayed_error = "Условия изменились. Проверьте свежий итог."
			if answer.get("page") == "receipt":
				if (answer.home.get("campaign_id") != check.campaign_id or answer.view.get("run_id") != check.run_id
						or answer.view.get("attempt_id") != check.attempt_id):
					_send({"op":"home"})
					return
				answer.view.erase("salvage_find")
	if op == "report" and page == "receipt" and not _peer_report.is_empty() and _peer_report.phase != "shown":
		if _receive_peer(answer):
			return
	if page == "bag" and $Bag.receive_reference(op, answer):
		return
	if not ok:
		if not _escort_trip.is_empty() and op in ["report","map"]:
			_escort_trip = {}
			if page == "map" and op == "report":
				_delayed_error = last_error
				_send({"op":"home"})
				return
		if not _pair_trial.is_empty() and not answer.has("home") and op in ["gear","loadout_preview","confirm"]:
			_pair_trial.stale = true
			_send({"op":"progress"})
			return
		_pair_trial = {}
		_shift = {}
		if not _alloy_trip.is_empty() and op in ["bag","forge","reforge_preview","cancel_reforge","confirm"] and not answer.has("home"):
			_alloy_trip.stale = true
			_send({"op":"progress"})
			return
		_alloy_trip = {}
		_pair_study = {}
		_practice_origin = {}
		_guild_origin = {}
		_lesson_id = ""
		_list_find = {}
		if not _find_origin.is_empty() and op in ["report", "map"]:
			_find_repeating = false
			_find_origin = {}
			_find_forge = {}
			if page == "gear" and not answer.has("home"):
				_delayed_error = last_error
				_send({"op":"home"})
				return
		if page == "map" and op == "confirm" and $Map.confirming_teams() and not answer.has("home"):
			# Проверяем обе отправки одним чтением. Повторять подтверждение нельзя.
			_delayed_error = last_error
			_send({"op":"home"})
			return
		if not _blade_trip.is_empty() and not answer.has("home"):
			if op in ["forge", "confirm"]:
				_blade_trip.error = last_error
				_send({"op":"map", "refresh":true})
				return
			if op == "map":
				_delayed_error = last_error
				_send({"op":"home"})
				return
			if op == "bag":
				_blade_trip = {}
		if page == "progress" and _salvage_research.get("direct",false) and op in ["bag","salvage_preview"] and not answer.has("home"):
			_study_message = last_error
			_send({"op":"progress"})
			return
		if page == "receipt":
			if op == "replace_target" and not answer.has("home") and not _report_id.is_empty():
				_skill_goal = {}
				_delayed_error = last_error
				_send({"op":"report", "run_id":_report_id})
				return
			_personal_trip = {}
			_receipt_check = {}
			if op in ["bag", "salvage_preview"] and _salvage_research.get("direct", false) and not answer.has("home"):
				_study_message = last_error
				_send({"op":"progress"})
				return
			_salvage_research = {}
		_receipt_node = ""
		if page == "progress":
			_salvage_research = {}
		if _editing_set < 0 and (page != "gear" or op == "select_hero"):
			_comparison = {}
		_returning = {}
		if op in ["map", "report"] and page in ["home", "receipt"]:
			_chapter_trip = {}
		if page == "receipt" and op == "map":
			_remaining = {}
			_forecast = {}
		if page == "map" and op == "report" and (not _forecast.is_empty() or _chapter_trip.has("run")):
			_chapter_trip = {}
			_forecast = {}
			_delayed_error = last_error
			_send({"op":"home"})
			return
		if page == "forge" and op == "map":
			_source_trip = {}
		_picking_item = false
		if answer.has("home"):
			_show_page("home",answer)
			$Home.message(last_error,true)
		elif page == "fight":
			_battle_failed(last_error)
		elif page == "progress" and op == "gear" and _editing_set >= 0:
			$Progress.open_pairs(_editing_set)
			$Progress.show_error(last_error)
		elif _screens[page].has_method(&"show_error"):
			_screens[page].show_error(last_error)
		else:
			_delayed_error=last_error
			_navigate("home")
		return
	var destination: String = answer["page"]
	# Каталог сбрасывает героя. Возвращаем только выбор, без повтора приказа.
	# Любой другой ответ (включая принятие копии) завершает этот маршрут.
	var focus_lands := false
	if page == "saves" and land_copy.get("next") == op and not _quit_after_save:
		if op == "cancel_copy" and destination == "saves":
			# В каталоге нет campaign_id. Сверяем его в первом ответе двора.
			land_copy.next = "home"
			_land_copy = land_copy
		elif destination == "home" and answer.home.get("campaign_id") == land_copy.campaign \
				and not answer.home.get("storage_hold", false) and not answer.home.get("away_pending", false):
			if op == "home" and answer.home.hero_id != land_copy.hero \
					and answer.home.heroes.any(func(hero): return hero.id == land_copy.hero):
				land_copy.next = "select_hero"
				_land_copy = land_copy
				_send({"op":"select_hero", "id":land_copy.hero, "page":"home"})
				return
			focus_lands = true
	if op == "report" and not _escort_trip.is_empty() and page in ["receipt","map"]:
		if (destination != "receipt" or answer.get("running",false)
				or answer.home.get("campaign_id") != _escort_trip.campaign_id
				or answer.view.get("run_id") != _escort_trip.run_id or not _same_attempt(_escort_trip,answer.view)
				or answer.view.get("assignment_id") != _escort_trip.run_id
				or answer.view.get("find_id") != _escort_trip.find_id
				or answer.view.get("protected_hero_id") != _escort_trip.protected_hero_id
				or answer.view.get("escort_failed") != _escort_trip.escort_failed
				or answer.view.get("grant_version") != _escort_trip.grant_version):
			_escort_trip = {}
			_delayed_error = "Исходная попытка больше недоступна. Проверьте итоги во дворе."
			_send({"op":"home"})
			return
		if page == "receipt":
			answer.view.receipt_home = answer.home
			var checked := _escort_at(answer.view,_escort_trip,answer.home)
			if (not answer.view.get("set_target") is Dictionary and not checked.is_empty()
					and checked == _escort_at($Receipt._attempt,_escort_trip,snapshot)):
				_escort_trip = checked
				_send({"op":"map"})
				return
			_escort_trip = {}
			_delayed_error = "Условия изменились. Проверьте новый итог."
	if page == "receipt" and destination == "map" and not _escort_trip.is_empty():
		if _escort_at($Receipt._attempt,_escort_trip,answer.home) != _escort_trip:
			_escort_trip = {}
			_delayed_error = "Сведения о вылазке изменились. Проверьте итоги во дворе."
			_send({"op":"home"})
			return
	if page == "map" and destination == "map" and op == "set_tempo" and _source_trip.get("checked",false) and _source_trip.has("pair_plan"):
		var fresh := SourceTrip.after_tempo(_source_trip.pair_plan,snapshot,answer.home,answer.view)
		_source_trip.checked = false
		var goal: Dictionary = $Map._goal.duplicate(true)
		var slots: Array = $Map._party.slots.duplicate()
		var route: Vector2i = $Map.selection()
		_show_page("map",answer)
		if (not fresh.is_empty() and $Map.selection() == route and slots == $Map._party.slots
				and goal == $Map._goal and (goal.is_empty() or $Map._goal_index($Map._routes[$Map._selected]) >= 0)):
			_source_trip.pair_plan = fresh
			_source_trip.checked = true
		else:
			$Map.show_error("Условия изменились. Проверьте подготовку заново в мастерской.")
		return
	if destination == "gear" and not _pair_trial.is_empty() and _receive_trial(op,answer):
		return
	if op == "replace_target" and page == "receipt" and destination == "progress":
		var origin: Dictionary = _skill_goal.get("context",{}).get("pair_origin",{})
		if not origin.is_empty() and _issued_link(origin,$Receipt._attempt,answer.home):
			answer.pair_link = {"source":origin.source_title if $Receipt._attempt.get("journal_id") == "supply" else ""}
	if page == "map" and op == "report" and not $Map._separate.is_empty():
		var series: Dictionary = $Map._separate.source
		if destination != "receipt" or answer.view.get("run_id") != series.assignment_id or answer.view.get("attempt_id") != series.attempt_id:
			_delayed_error = "Исходная попытка изменилась. Проверьте итоги во дворе."
			_send({"op":"home"})
			return
	if page == "map" and op == "report" and _forecast.has("origin"):
		if destination != "receipt" or answer.get("running",false) or not _contact_campaign(_forecast.origin,answer.home) or not _same_report(_forecast.origin,answer.get("view")):
			_forecast = {}
			_delayed_error = "Исходная попытка больше недоступна. Проверьте итоги во дворе."
			_send({"op":"home"})
			return
	if destination == "map" and page in ["receipt", "home"] and not _chapter_trip.is_empty():
		if not _has_chapter_route(answer.home, answer.view, _chapter_trip.pair):
			_delayed_error = "Цель изменилась. Выберите открытый путь заново."
			if _chapter_trip.has("run"):
				_chapter_trip.error = _delayed_error
				_delayed_error = ""
				_send({"op":"report", "run_id":_chapter_trip.run})
			else:
				_send({"op":"home"})
			return
		answer.view.selected = _chapter_trip.pair.x
		answer.view.selected_difficulty = _chapter_trip.pair.y
		answer.view.chapter = answer.home.briefing
		_map_pair = _chapter_trip.pair
	if page == "home" and op == "bag" and not _list_find.is_empty():
		var selected := _list_find
		_list_find = {}
		if destination == "bag":
			if not $Bag.open_list_find(selected, answer.home, answer.view):
				_delayed_error = "Находка №%s недоступна. Откройте свежий итог." % selected.item
				_send({"op":"home"})
				return
			_return_list = true
	if _return_chapters and op=="equip" and destination=="gear" and not $Chapters.gear_origin.is_empty():
		var change := receipt_change($Chapters.gear_origin, answer.view, snapshot, answer.home)
		if not change.is_empty():
			answer.view.receipt_change = change
	if not _find_origin.is_empty() and _receive_find(op, destination, answer):
		return
	if not _blade_trip.is_empty():
		if destination == "bag" and op == "bag":
			for row in answer.view.rows:
				if row.id == _blade_trip.item and row.owner_id == _blade_trip.hero and row.can_forge and row.rank == "+%d" % _blade_trip.level and not row.key.is_empty():
					_send({"op":"forge", "key":row.key})
					return
			_blade_trip.error = "Вещь №%s изменилась или занята. Проверьте набор заново." % _blade_trip.item
			_send({"op":"map", "refresh":true})
			return
		if destination == "forge":
			if answer.view.get("item_id") != _blade_trip.item or answer.view.get("owner_id") != _blade_trip.hero:
				_blade_trip.error = "Изменилась вещь №%s или её владелец." % _blade_trip.item
				_send({"op":"map", "refresh":true})
				return
			answer.view.from_comparison = true
	if page == "receipt" and destination == "progress" and not _receipt_check.is_empty():
		var expected := _receipt_check
		_receipt_check = {}
		if $Receipt.metal_candidate(answer.view) == expected:
			_skill_travel("salvage", expected)
			return
		_salvage_research = expected
		_study_message = "Условия изменились. Проверьте актуальную цель и источник."
	if page == "receipt" and destination == "progress" and op == "progress" and _receipt_node == "personal" and _personal_trip.is_empty() and _skill_goal.get("id") == "personal":
		_receipt_node = ""
		$Progress.path_choices()[_skill_goal.hero_id] = _skill_goal.get("path_id", "rally")
		_personal_trip = {"hero":_skill_goal.hero_id, "original":snapshot.hero_id, "run":_report_id}
		_receipt_scroll = $Receipt.get_node("%Scroll").scroll_vertical
	if page == "receipt" and destination == "progress" and op == "progress" and not _receipt_node.is_empty():
		for action in answer.view.skills.actions:
			if action.id == _receipt_node and action.get("available", false) and not action.key.is_empty():
				_send({"op":"skill_preview", "key":action.key})
				return
	if page == "bag" and _salvage_research.has("run_id"):
		var find := _salvage_research
		if op == "bag" and destination == "bag":
			_send({"op":"home"})
			return
		if op == "home" and destination == "home":
			if (not answer.home.get("away_pending",false) and _same_salvage_account(answer.home)
					and answer.home.get("reports",[]).any(func(row): return row.id == find.run_id and row.get("attempt_id") == find.attempt_id)):
				_send({"op":"report","run_id":find.run_id})
				return
			_delayed_error = "Итог изменился. Откройте его заново."
		if op == "report" and (destination != "receipt" or _issued_candidate(answer.view,answer.home) != find):
			_salvage_research = {}
			_delayed_error = "Находка или цель изменилась. Откройте свежий итог."
			_send({"op":"home"})
			return
	if destination == "bag" and not _salvage_research.is_empty():
		var direct: bool = _salvage_research.get("direct", false)
		if direct and op in ["bag","salvage_preview"] and not _same_salvage_account(answer.home):
			_study_message = "Герой или казна изменились. Проверьте источник заново."
			_send({"op":"progress"})
			return
		if (page == "progress" or (page == "receipt" and direct)) and op == "bag":
			for row in answer.view.rows:
				if row.id == _salvage_research.item_id and row.can_salvage and row.reason.is_empty():
					if direct and row.metal != _salvage_research.metal:
						break
					_send({"op":"salvage_preview", "ids":[row.id]})
					return
			_study_message = "Вещь больше не подходит для разбора. Источник обновлён."
			_send({"op":"progress"})
			return
		if direct and answer.view.get("offer") is Dictionary:
			var offer: Dictionary = answer.view.offer
			if (answer.view.code != "preview" or offer.get("ids") != [_salvage_research.item_id]
					or offer.get("metal") != _salvage_research.metal or offer.get("key","").is_empty()):
				_study_message = "Состав или цена изменились. Проверьте источник заново."
				_send({"op":"progress"})
				return
		if not answer.view.get("offer") is Dictionary:
			if answer.view.code in ["applied", "changed"]:
				_study_message = answer.view.message
			_send({"op":"progress"})
			return
	if not _personal_trip.is_empty() and page == "receipt" and destination == "progress" and op == "progress" and answer.view.hero_id != _personal_trip.hero:
		_send({"op":"select_hero", "id":_personal_trip.hero, "page":"progress"})
		return
	if not _personal_trip.is_empty() and page == "progress" and destination == "home" and op == "select_hero":
		snapshot = answer.home
		_report_id = _personal_trip.run
		_show_report()
		return
	if not _comparison.is_empty() and page == "receipt" and destination == "progress":
		_send({"op":"select_hero", "id":_comparison.hero, "page":"gear"})
		return
	if not _comparison.is_empty() and page == "gear" and destination == "home" and op == "select_hero":
		snapshot = answer.home
		_report_id = _comparison.run
		_show_report()
		return
	if page == "receipt" and op == "bag" and destination == "bag" and _returning.is_empty() and _salvage_research.is_empty():
		for row in answer.view.get("rows", []):
			if not _report_item.is_empty() and row.id == _report_item:
				answer.view.focus_id = _report_item
				break
	if _returning.has("workshop_find") and destination == "forge":
		var link: Dictionary = _returning.workshop_find
		if (not SourceTrip.same_find(link,answer.home) or answer.view.get("item_id") != link.item_id
				or answer.view.get("owner_id") != link.owner_id or answer.view.get("rank") != link.rank
				or answer.view.get("alloy_sharpen",{}).get("allowed") != true):
			_returning = {}
			_delayed_error = "Вещь или условия изменились. Проверьте находку заново."
			_leaving = "return_report"
			_send({"op":"home"})
			return
	if not _returning.is_empty() and destination == "bag" and op in ["bag", "select_hero"]:
		if _returning.has("workshop_find"):
			for row in answer.view.rows:
				if not answer.home.get("storage_hold",false) and SourceTrip.can_return(_returning,row,answer.home):
					_send({"op":"forge","key":row.key})
					return
			_returning = {}
			_delayed_error = "Условия изменились. Проверьте находку в свежем итоге."
			_leaving = "return_report"
			_send({"op":"home"})
			return
		if _returning.has("campaign") and answer.home.get("campaign_id") != _returning.campaign:
			_returning = {}
			_send({"op":"home"})
			return
		if answer.home.get("hero_id") != _returning.hero_id and not _returning.has("pair_plan") and not _returning.get("mining",false) and op != "select_hero" and not _returning.has("workshop") and not _returning.has("reforge_search"):
			_send({"op":"select_hero", "id":_returning.hero_id, "page":"bag"})
			return
		$Bag.restore_context(_returning.bag)
		for row in answer.view.rows:
			if SourceTrip.can_return(_returning,row,answer.home):
				_send({"op":"forge", "key":row.key})
				return
		answer.view.message = "Вещь недоступна для работы. Проверьте владельца и состав."
		answer.view.focus_id = _returning.item_id
		_returning = {}
	elif not _returning.is_empty() and destination != "forge":
		_returning = {}
	if page == "map" and op in ["opening", "teams_preview"]:
		$Map.receive_teams(op, answer.get("view", {}) if destination == op else {})
		return
	if op == "compare_cycles" and page == "map":
		$Map.receive_cycles(answer.get("view", {}) if destination == "compare_cycles" else {})
		return
	if op == "compare_sets" and page == "map":
		$Map.receive_comparison(answer.get("view", {}) if destination == "compare_sets" else {})
		return
	if op == "orders" and page == "map":
		$Map.receive_orders(answer.get("view", {}) if destination == "orders" else {})
		return
	if page == "map" and op in ["depart","confirm","preset_depart"] and destination in ["home","fight"]:
		_remember_find(answer.home,op == "depart")
	if page == "map" and op == "depart" and destination in ["home", "fight"] and _forecast.has("attempt"):
		for run in answer.home.get("runs", []):
			if not snapshot.get("runs", []).any(func(old): return old.id == run.id):
				for id in _review_runs.keys():
					if not answer.home.get("reports", []).any(func(row): return row.id == id) and not answer.home.runs.any(func(row): return row.id == id):
						_review_runs.erase(id)
				_review_runs[run.id] = _forecast.duplicate()
				break
	if page == "map" and op in ["depart", "preset_depart"] and destination in ["home", "fight"] and _skill_return == "map" and not _skill_goal.is_empty():
		for run in answer.home.get("runs", []):
			if snapshot.get("runs", []).any(func(old): return old.id == run.id):
				continue
			if _skill_goal.get("track_group",false) and (op != "depart" or $Map._tracked.key.is_empty() or
					not $Map._tracked.matches(Vector2i(int(run.get("route_id",-1)),int(run.get("difficulty",-1))),run.get("slots",[]))):
				continue
			if _skill_goal.get("id") != "personal" or _skill_goal.get("kind") != "train" or _skill_goal.hero_id in run.get("slots", []):
				_route_nodes[run.id] = _skill_goal.duplicate(true)
			break
	if page == "map" and op in ["depart", "preset_depart"] and destination in ["home", "fight"] and not _source_trip.is_empty():
		for run in answer.home.get("runs", []):
			if not snapshot.get("runs", []).any(func(old): return old.id == run.id):
				if _source_trip.has("pair_plan"):
					var plan: Dictionary = _source_trip.pair_plan
					if (op != "depart" or plan.revision != snapshot.get("revision") or plan.hero_id != snapshot.get("hero_id")
							or plan.campaign_id != snapshot.get("campaign_id") or not _source_trip.get("checked",false)):
						break
				var trip := SourceTrip.after_departure(_source_trip,run)
				if not trip.is_empty():
					_workshop_trips[run.id] = trip
				break
	if destination == "map" and op in ["preset_open", "preset_save", "preset_depart"]:
		answer.view.open_preset = true
		if op == "preset_depart":
			$Fight.clear_entry_speed()
	if not _alloy_trip.is_empty() and _pair_response(op,destination,answer):
		return
	if page == "progress" and destination == "bag" and _skill_return == "forge":
		var follow: bool = _skill_goal.has("follow") and answer.view.get("hero_id") == _skill_goal.get("hero_id")
		for row in answer.view.rows:
			if follow and row.owner_id == _skill_goal.hero_id and row.can_forge and not row.key.is_empty():
				_skill_goal.item_id = row.id
				_send({"op":"forge", "key":row.key})
				return
			if not _skill_goal.has("follow") and row.id == _skill_goal.item_id and row.can_forge:
				if _skill_goal.has("revision") and (answer.home.get("revision") != _skill_goal.revision
						or answer.home.get("hero_id") != _skill_goal.hero_id or row.get("rank") != "+0"
						or row.get("owner_id") not in ["",_skill_goal.hero_id] or row.key.is_empty()):
					break
				_send({"op":"forge", "key":row.key})
				return
		_delayed_error = "Вещь недоступна для заточки. Проверьте владельца и состав."
		if _skill_goal.has("follow"):
			_skill_goal.erase("follow")
			_delayed_error = "Для входа в кузницу проверьте героя и доступность его снаряжения."
		_send({"op":"progress"})
		return
	var catching: bool = destination == "home" and not answer.home.get("storage_hold", false) and answer.home.get("away_pending", false)
	if catching and op != "catch_up":
		_before_break = preload("res://studio/reports.gd").before_break(answer.home)
	elif op == "catch_up" and not catching and destination == "home":
		if not answer.home.get("storage_hold", false):
			$Home.reports.finish_break(_before_break, answer.home)
		_before_break = {}
	if op == "catch_up" and catching:
		snapshot = answer.home
	else:
		if op == "bag_gear" and page == "bag" and destination == "gear":
			_gear_bag_context = $Bag.forge_context()
		var back_to_chapters: bool=_chapters_copy and op=="confirm_copy" and destination=="home"
		_show_page(destination, answer, op in ["init", "open", "create", "confirm_copy"])
		if not via_yard.is_empty() and destination=="home" and not catching and not _quit_after_save and not _closing \
				and not snapshot.get("storage_hold",false):
			if via_yard.has("plot"):
				_open_lands(via_yard.plot)
				_land_from_world=_lands.visible
				if _land_from_world: _lands.return_to_world()
			else:
				_entry_view=via_yard.layer
				_send({"op":"chapters"})
			return
		if focus_lands:
			$Home.lands_entry().grab_focus.call_deferred()
		if back_to_chapters and not _quit_after_save:
			_send({"op":"chapters"})
			return
	if catching and not (_quit_after_save and op == "home"):
		_live_dirty = true
		if not _quit_after_save:
			var percent := clampi(int(snapshot.get("away_percent", 0)), 0, 100)
			$Home.message("Считаем походы за время перерыва · %d %%" % percent)
			_send({"op":"catch_up"})
			return
	if _quit_after_save:
		_quit()
		return
	if op == "stop_repeat" and destination == "home":
		$Home.message("Повтор и продолжение при закрытии выключены. Текущий поход завершится как обычно.")
	if not _delayed_error.is_empty() and destination=="home":
		$Home.message(_delayed_error,true)
		_delayed_error=""
	if op in ["equip","unequip","confirm"] and destination in ["gear","forge"]:
		$Ambience.equipped(op == "confirm" and destination == "forge"
				and not str(answer.view.get("confirmed_token", "")).is_empty())


func _inspect_opening(request: Dictionary) -> void:
	if page != "map" or _closing:
		return
	if pending == "settle" and _after_settle.is_empty():
		_inspection = request
		_send(request)
		return
	if not pending.is_empty():
		# Осмотр не занимает очередь команды игрока.
		$Map.inspected_opening(request,{})
		return
	_inspection = request
	_send(request)


func _can_request_party() -> bool:
	return page == "map" and not _closing and (pending.is_empty()
		or (pending == "opening" and not _inspection.is_empty() and _after_inspection.is_empty())
		or (pending == "settle" and _after_settle.is_empty()))


func _send(request: Dictionary) -> void:
	if pending == "collection_journal" or (pending == "opening" and not _inspection.is_empty()):
		if _after_inspection.is_empty():
			_after_inspection = request.duplicate(true)
		return
	if pending == "settle" and _after_settle.is_empty():
		_after_settle = request.duplicate(true)
		_forge_payment = null
		if page == "forge" and request.get("op") == "confirm" and _ordinary_forge():
			var origin: Dictionary = $Forge.payment_origin(request.get("key",""))
			if not origin.is_empty(): _forge_payment = ForgePayment.new(snapshot, origin)
		if page == "home":
			$Home.set_busy(true)
		return
	if not pending.is_empty() or _closing:
		return
	if page == "progress" and _help_trip.get("phase") == "review":
		if request.op == "progress":
			_help_back("")
			return
		var check := HelpChoice.help_review(_help_trip,snapshot,$Progress._view)
		if (request.op != "confirm" or not $Progress._skills.is_visible_in_tree() or not $Progress._skills._pending
				or $Progress.current_skill() != _help_trip.id or check.get("key") != _help_trip.key
				or request.get("key") != _help_trip.key):
			_help_back(HELP_CHANGED)
			return
		_help_trip.phase = "confirm"
	if (page == "progress" and request.op in ["skill_preview","confirm"]
			and not $Progress._skills.accepts_request(request,snapshot)):
		$Progress.show_error("Условия изменились. Проверьте реакцию заново.")
		return
	if page == "bag" and request.op == "confirm" and _salvage_research.has("run_id"):
		var offer: Dictionary = $Bag._offer
		if (not _same_salvage_account(snapshot) or offer.get("ids") != [_salvage_research.item_id]
				or offer.get("metal") != _salvage_research.metal or request.get("key") != offer.get("key")):
			_study_message = "Условия изменились. Разбор отменён."
			request = {"op":"progress"}
	if page == "gear" and request.op == "confirm" and not _pair_trial.is_empty():
		var trial: Dictionary = _pair_trial.address
		var sets = $Gear._sets
		if (not sets._direct_pair or not sets._committing or request.get("key") != sets._offer.get("key")
				or snapshot.get("campaign_id") != trial.campaign_id or snapshot.get("revision") != trial.revision
				or snapshot.get("hero_id") != trial.hero_id or sets.hero_id != trial.hero_id
				or sets._index != trial.preset or sets._rows[trial.preset].get("item_ids") != trial.ids):
			_pair_trial.stale = true
			request = {"op":"progress"}
	if page == "forge" and not _alloy_trip.is_empty():
		# Другое действие кузницы продолжает собственный сценарий.
		if request.op not in ["progress","reforge_preview","cancel_reforge","confirm"] or (
				request.op != "progress" and (not $Forge._workshop.visible or $Forge._workshop._mode != 0)):
			_alloy_trip = {}
	if page == "map" and _source_trip.has("workshop"):
		request = SourceTrip.command(request,_source_trip,$Map._workshop,snapshot,$Map._routes)
		if request.is_empty():
			$Map.show_error("Условия изменились. Вернитесь в кузницу и сравните пути заново.")
			return
	var payload := JSON.stringify(request)
	if _bridge != null and page == "bag" and request.op == "surplus_preview" and request.get("scope_key") is String and request.get("ids") is Array:
		if payload.to_utf8_buffer().size() > $Bag.scope_max_bytes:
			$Bag.reject_oversize()
			return
	if _bridge==null or not _bridge.submit(payload):
		_blocked("Хранилище недоступно. Откройте студию заново.")
		return
	_founder_story.submitted(request,page)
	pending=request.op
	if pending in ["begin","depart","preset_depart","observe"]:
		$Fight.clear_entry_speed()
	_busy_since=Time.get_ticks_msec()
	if _refreshing_page.is_empty() and pending in ["chapters","chapter_gear","decline_bonus","preset_open","preset_depart","gear","path_gear","forge","saves","trial","progress","journal","receipt","home","map","depart","begin","observe","report","open","create","confirm_copy"]:
		_cover()
	if page=="home" and pending != "settle":
		$Home.set_busy(true)


func _open_list_find(source: Dictionary) -> void:
	if page != "home" or snapshot.get("storage_hold", false) or not _list_find.is_empty():
		return
	_list_find = source
	_bag_from_gear = false
	_return_report = false
	_send({"op":"bag"})


func _compare_reports(shift: Dictionary) -> void:
	if page != "home" or _closing or snapshot.get("storage_hold",false):
		return
	if pending not in ["","settle"] or not _after_settle.is_empty():
		$Home.message("Дождитесь обновления и проверьте запись заново.",true)
		return
	if not Reports.same_shift(snapshot,shift):
		$Home.message("Запись изменилась. Откройте итоги заново.",true)
		return
	_shift = shift
	_send({"op":"map"})


func _read_report(id: String) -> void:
	_receipt_scroll = 0
	_report_id = id
	_from_reports = true
	_show_report()


func _show_report() -> void:
	# Пока поход не закончен, сводка доступна в снимке двора без команды выдачи.
	for run in snapshot.get("runs", []):
		if run.id == _report_id and not run.get("bonus", false):
			_show_page("receipt", {"home":snapshot, "view":run, "running":true})
			return
	_send({"op":"report", "run_id":_report_id})


func _decline_bonus() -> void:
	for run in snapshot.get("runs", []):
		if run.id == _report_id and run.get("bonus", false) and run.get("can_decline", false):
			_send({"op":"decline_bonus", "run_id":_report_id})
			return
	_show_report()


func _stop_repeat(id: String) -> void:
	if page == "home":
		_send({"op":"stop_repeat", "run_id":id})


func _observe(id: String) -> void:
	if page == "fight":
		$Fight.stop()
	_send({"op":"observe", "run_id":id})


func _stock_page(slot: int, index: int) -> void:
	_send({"op":"stock_page","slot":slot,"index":index})


func _help_requested(link: Dictionary) -> void:
	if page != "home" or pending not in ["","settle"] or not _after_settle.is_empty() or _closing:
		return
	var address := preload("res://studio/briefing.gd").help_origin(snapshot)
	if address.is_empty() or link.get("id") not in address.action_ids or link != address.merged({"id":link.id}):
		$Home.message(HELP_CHANGED,true)
		return
	_help_trip = {"address":address,"id":link.id,"phase":"read"}
	_send({"op":"progress"})


func _help_back(message: String) -> void:
	_help_trip.phase = "back"
	_help_trip.message = message
	_send({"op":"home"})


func _help_reply(op: String, answer: Dictionary) -> bool:
	var trip := _help_trip
	var home: Dictionary = answer.home if answer.get("home") is Dictionary else {}
	var view: Dictionary = answer.view if answer.get("view") is Dictionary else {}
	if not answer.get("ok",false) or answer.get("page") != "progress":
		trip.message = last_error if not last_error.is_empty() else HELP_CHANGED
		if answer.get("page") == "home" and not home.is_empty():
			return false
		_help_back(trip.message)
		return true
	if op == "confirm" and trip.phase == "confirm":
		var applied := HelpChoice.help_applied(trip,home,view)
		if applied:
			trip.address = preload("res://studio/briefing.gd").help_origin(home, true)
		_help_back("Приём выбран для героя №%s." % trip.address.hero_id if applied else "Сверьте выбор в обновлённой карточке.")
		return true
	var check := HelpChoice.help_review(trip,home,view)
	if not check.is_empty():
		if op == "progress" and trip.phase == "read":
			trip.state = check.state
			trip.phase = "preview"
			_send({"op":"skill_preview","key":check.key})
			return true
		if op == "skill_preview" and trip.phase == "preview":
			trip.phase = "review"
			trip.key = check.key
			return false
	_help_back(HELP_CHANGED)
	return true


func _restore_help() -> void:
	var trip := _help_trip
	_help_trip = {}
	if snapshot.get("storage_hold",false):
		return
	if snapshot.get("campaign_id") != trip.address.campaign_id or snapshot.get("hero_id") != trip.address.hero_id:
		$Home.message("Кампания или герой изменились. Проверьте выбор заново.",true)
		return
	$Home._show_briefing()
	var same: bool = preload("res://studio/briefing.gd").help_origin(snapshot, true) == trip.address
	$Home._briefing.restore_help(trip.id,trip.get("message","") if same else HELP_CHANGED)


func _lesson_requested(id: String) -> void:
	if page != "home" or pending not in ["", "settle"] or snapshot.get("storage_hold", false):
		return
	_lesson_id = id
	_navigate("progress")


func _chapter_map(pair: Vector2i) -> void:
	if page not in ["home", "receipt"] or pending not in ["", "settle"] or snapshot.get("storage_hold", false):
		return
	_chapter_trip = {"pair":pair}
	if page == "receipt":
		var row: Dictionary = $Receipt._attempt
		if _report_id.is_empty() or row.get("run_id") != _report_id or str(row.get("attempt_id", "")).is_empty():
			_chapter_trip = {}
			$Receipt.show_error("Откройте свежий итог похода.")
			return
		_chapter_trip.run = _report_id
		_chapter_trip.attempt = row.attempt_id
		_send({"op":"map", "chapter":true})
	else:
		_all_stage = ""
		_navigate("map")


static func _has_chapter_route(home: Dictionary, view: Dictionary, pair: Vector2i) -> bool:
	if not home.get("briefing") is Dictionary or view.get("retry") is Dictionary or view.has("retry_slots"):
		return false
	var routes: Array = view.get("routes", [])
	for i in preload("res://r02/map/chapter.gd").paths(home.briefing, routes):
		if preload("res://r02/map/navigator.gd").pair(routes[i]) == pair:
			return true
	return false


func _map_metal(address: Dictionary) -> void:
	if (page != "map" or _closing or pending not in ["","opening","settle"] or not _after_settle.is_empty()
			or not _after_inspection.is_empty() or not _guild_origin.is_empty()):
		return
	_guild_origin = address
	$Map._places.clear()
	$Map._pending = true
	$Map._refresh()
	_send({"op":"progress"})


func _navigate(op: String) -> void:
	if op == "world_lands":
		if page!="home" or not $Home.visible or pending not in ["","settle"] or not _after_settle.is_empty() \
				or _closing or _quit_after_save or snapshot.get("storage_hold",false) or snapshot.get("away_pending",false):
			return
		_entry_view="lands"
		op="chapters"
	if op == "construction":
		if _enter_from_home("home"):
			_construction.open($Home._entrances.site.index)
		return
	if op == "tavern":
		if _enter_from_home("tavern"):
			_tavern.open(snapshot)
		return
	if op == "chapters" and _return_chapters and $Chapters.party_origin.has("previous"):
		var previous: String = $Chapters.party_origin.get("previous","")
		if not previous.is_empty() and previous != snapshot.hero_id and snapshot.heroes.any(func(h): return h.id == previous):
			# Через двор очищаются находки главы. Восстанавливаем выбор без показа промежуточного экрана.
			_leaving = "chapters"
			_send({"op":"select_hero","id":previous,"page":"gear"})
			return
	if op == "guild_goal":
		if page != "home" or pending not in ["","settle"] or not _after_settle.is_empty() or _closing:
			return
		_guild_origin = preload("res://studio/guild_goal.gd").capture(snapshot)
		if _guild_origin.is_empty():
			return
		op = "progress"
	elif op == "practice":
		if (page != "home" or not snapshot.get("practice") is Dictionary
				or pending not in ["","settle"] or not _after_settle.is_empty() or _closing):
			return
		_practice_origin = {"revision":snapshot.get("revision",""),"practice":snapshot.practice.duplicate(true)}
		op = "progress"
	if op == "return_report":
		_show_report()
		return
	if op=="begin" and (snapshot.has("runs") or int(snapshot.get("room", 0)) == 0):
		op="map"
	if op=="bag" and page in ["home", "receipt"]:
		_bag_from_gear = false
		if page == "home":
			$Bag.open_storage()
		elif not $Receipt.income.recent.is_empty():
			$Bag.open_recent($Receipt.income.recent)
		else:
			$Bag.begin(true, false)
	if op == "gear" and page == "receipt":
		_find_origin = $Receipt.find_origin.duplicate(true)
		_receipt_scroll = $Receipt.get_node("%Scroll").scroll_vertical
		$Bag.begin(false, false)
	if op=="trial":
		_trial_from_gear=false
	_send({"op":op})


func _gear_forge(key: String) -> void:
	if not _find_origin.is_empty():
		_find_forge = $Gear.forge_target().duplicate(true)
	_send($Gear.item_request(key,"forge"))


func _repeat_find() -> void:
	if page == "gear" and _return_chapters and not $Chapters.gear_origin.is_empty():
		$Chapters.return_to_stage()
		_leave()
		return
	if page != "gear" or _find_origin.is_empty() or _find_repeating:
		return
	_find_repeating = true
	_send({"op":"report", "run_id":_find_origin.run_id})


static func receipt_change(trip: Dictionary, view: Dictionary, before: Dictionary, after: Dictionary) -> Dictionary:
	if trip.is_empty() or not FindTrip.gear_problem(trip, view).is_empty():
		return {}
	var items := FindTrip.comparison(view, trip)
	if not items.has(trip.item_id) or items[trip.item_id].owner_id != trip.hero_id:
		return {}
	var change := {"hero_id":trip.hero_id, "item_id":trip.item_id}
	for side in ["before", "after"]:
		var data := before if side == "before" else after
		if data.get("hero_id") != trip.hero_id or not data.has_all(["gold", "metal"]):
			return {}
		var matches: Array = data.get("heroes", []).filter(func(row): return row.get("id") == trip.hero_id)
		if matches.size() != 1 or matches[0].get("attack") == null:
			return {}
		change["attack_" + side] = matches[0].attack
		change["gold_" + side] = data.gold
		change["metal_" + side] = data.metal
	return change


func _receive_find(op: String, destination: String, answer: Dictionary) -> bool:
	if destination == "gear":
		_find_forge = {}
		_find_repeating = false
		if answer.home.get("hero_id") != _find_origin.hero_id:
			_find_origin = {}
		elif op == "equip" and answer.get("ok") == true:
			var change := receipt_change(_find_origin, answer.view, snapshot, answer.home)
			if not change.is_empty():
				answer.view.receipt_change = change
				_from_reports = false
				$Home.reset_focus()
		return false
	if destination == "forge" and not _find_forge.is_empty():
		if answer.view.get("item_id") != _find_forge.id or answer.view.get("owner_id") != _find_forge.owner_id or answer.view.get("hero_id") != _find_origin.hero_id:
			_find_forge = {}
			_delayed_error = "Вещь или владелец изменились. Проверьте снаряжение."
			_send({"op":"gear"})
			return true
		answer.view.from_find = true
		return false
	if op == "report" and destination == "receipt":
		var repeat_now := _find_repeating
		_find_repeating = false
		if answer.get("running", false) or FindTrip.capture(answer.view, answer.home.get("hero_id", "")) != _find_origin:
			_find_origin = {}
			_delayed_error = "Исходная попытка, герой или находка изменились. Откройте итоги заново."
			_send({"op":"home"})
			return true
		_show_page("receipt", answer)
		if repeat_now:
			_find_repeating = true
			_send({"op":"map"})
		else:
			_find_origin = {}
			$Receipt.get_node("%Scroll").set_deferred("scroll_vertical", _receipt_scroll)
			if $Receipt._gear.is_visible_in_tree():
				$Receipt._gear.grab_focus()
		return true
	if op == "map" and destination == "map" and _find_repeating:
		_find_repeating = false
		var valid: bool = FindTrip.matches_route(_find_origin, answer.view.get("retry")) and answer.home.get("hero_id") == _find_origin.hero_id
		_find_origin = {}
		if not valid:
			_delayed_error = "Не удалось восстановить маршрут и все пять мест. Поход не отправлен."
			_send({"op":"home"})
			return true
	return false


func _visit_blade(context: Dictionary) -> void:
	if page != "map" or not _blade_trip.is_empty():
		return
	if not pending.is_empty():
		$Map.show_error("Идёт расчёт. Откройте сравнение повторно.")
		return
	_blade_trip = context
	_send({"op":"bag"})
	_cover()


static func _contact_campaign(origin: Dictionary, home: Dictionary) -> bool:
	return (not origin.has("cover_contact") or (origin.get("campaign_id") is String
		and not origin.campaign_id.is_empty() and origin.campaign_id == home.get("campaign_id")))


static func _same_attempt(origin: Dictionary, row: Variant) -> bool:
	if not row is Dictionary or origin.get("slots", []).size() != 5:
		return false
	for field in ["attempt_id","route_id","difficulty","slots"]:
		if not origin.has(field) or row.get(field) != origin[field]:
			return false
	return true


static func _same_report(origin: Dictionary, row: Variant) -> bool:
	return _same_attempt(origin, row) and row.get("run_id") == origin.run_id and not row.get("bonus", false) and (
		row.get("members", []).any(func(member): return member.get("hero_id") == origin.hero_id))


func _adjust_hero(id: String, attempt: String) -> void:
	if page != "receipt" or pending not in ["","settle"] or not _forecast.is_empty():
		return
	var row: Dictionary = $Receipt._attempt
	var origin: Dictionary = $Receipt.adjust_origin.duplicate(true)
	if not row.get("can_adjust",false) or id.is_empty() or attempt.is_empty() or row.get("attempt_id") != attempt or _retry_slots.count(id) != 1:
		$Receipt.show_error("Откройте свежий итог и проверьте участника.")
		return
	if origin.is_empty():
		origin = {"run_id":_report_id,"attempt_id":attempt,"hero_id":id,"route_id":_retry_pair.x,
			"difficulty":_retry_pair.y,"slots":_retry_slots.duplicate(),"quick":false}
	if _report_id.is_empty() or origin.get("run_id") != _report_id or origin.get("hero_id") != id or not _contact_campaign(origin,snapshot) or not _same_report(origin,row):
		$Receipt.show_error("Запись изменилась. Откройте итог заново.")
		return
	_receipt_scroll = $Receipt.get_node("%Scroll").scroll_vertical
	_forecast = {"hero":id, "attempt":attempt, "origin":origin}
	_send({"op":"map"})


func _forecast_hero(id: String, room: int) -> void:
	_receipt_scroll = $Receipt.get_node("%Scroll").scroll_vertical
	_forecast = {"hero":id, "room":room, "source_attempt":$Receipt._attempt.get("attempt_id","")}
	_send({"op":"map"})


func _path_hero(id: String, path_id: String) -> void:
	$Progress.path_choices()[id] = path_id
	_personal_trip = {"hero":id, "original":snapshot.hero_id, "run":_report_id, "remaining":$Receipt.income.remaining.has_focus(),
		"path_id":path_id, "action":$Receipt.expected_action(id, path_id)}
	_receipt_scroll = $Receipt.get_node("%Scroll").scroll_vertical
	_send({"op":"progress"})


func _return_from_path() -> void:
	if not _personal_trip.is_empty():
		_send({"op":"select_hero", "id":_personal_trip.original, "page":"home"})


func _compare_hero(id: String) -> void:
	_comparison = {"hero":id, "original":snapshot.hero_id, "run":_report_id}
	_receipt_scroll = $Receipt.get_node("%Scroll").scroll_vertical
	_send({"op":"progress"})


func _open_report(id: String, quality := "") -> void:
	_bag_from_gear = false
	if $Receipt.income.recent.is_empty():
		$Bag.begin(false, false)
	else:
		$Bag.open_recent($Receipt.income.recent)
	$Bag.request_report(id, quality)
	_send({"op":"bag"})


# Только ответ на ручную запись. В серии цель могла быть найдена в другом походе.
func _issued_link(origin: Dictionary, result: Dictionary, home: Dictionary) -> bool:
	var target: Variant = result.get("set_target")
	if (not target is Dictionary or not target.get("actual") is Dictionary
			or target.actual.get("current_find") != true or result.get("won") != true
			or result.get("has_find") != true or result.get("find_id") != origin.linked_id
			or target.get("id") != origin.linked_id or target.get("previous_id") != ""
			or target.get("hero_id") != origin.hero or target.get("preset") != origin.preset
			or target.get("slot") != origin.slot or target.get("set_name") != origin.name
			or result.get("run_id") != _report_id or _report_id.is_empty()
			or result.get("attempt_id") != origin.attempt or origin.attempt.is_empty()
			or home.get("hero_id") != origin.hero):
		return false
	for report in home.get("reports",[]):
		if (report.id == _report_id and report.get("attempt_id") == origin.attempt
				and report.get("won") == true and report.get("find_id") == origin.linked_id):
			return true
	return false


func _replace_target(item: Dictionary) -> void:
	var context := item.duplicate()
	var source: Dictionary = _route_nodes.get(_report_id,{}).get("context",{})
	var origin: Dictionary = source.get("pair_origin",{})
	if (not origin.is_empty() and not item.get("id","").is_empty()
			and origin.hero == item.hero_id and origin.preset == item.preset and origin.slot == item.slot
			and source.route_id == item.route_id and source.difficulty == item.difficulty
			and source.previous_id == "" and item.previous_id == "" and origin.name == item.set_name):
		context.pair_origin = origin.duplicate()
		context.pair_origin.linked_id = item.id
		context.pair_origin.attempt = $Receipt._attempt.get("attempt_id","")
		context.pair_origin.source_title = source.get("title","") if source.get("version") == $Receipt._attempt.get("grant_version") else ""
	_skill_goal = {"id":"targets", "context":context, "title":"Цель набора", "selected":true}
	_send({"op":"replace_target", "key":item.key})


# При общей отправке у каждой группы свой номер попытки. Сначала
# сопоставляем обе строки с подтверждёнными местами, независимо от порядка.
func _team_research(home: Dictionary, started: Array) -> Dictionary:
	if not $Map.confirming_teams() or $Map._stale or started.size() != 2:
		return {}
	var board = $Map._party.teams
	var before: Dictionary = $Map._party._snapshot
	var focus: Dictionary = $Map._map_focus
	if (board._stale or board.preview_only or not board.goals_enabled or board._teams.size() != 2
			or not before.get("campaign_id") is String or before.campaign_id.is_empty()
			or not before.get("revision") is String or before.revision.is_empty()
			or before.campaign_id != snapshot.get("campaign_id") or before.revision != snapshot.get("revision")
			or home.get("campaign_id") != before.campaign_id or not home.get("focus") is Dictionary
			or not focus.get("id") is String or focus.id.is_empty() or not focus.get("cost") is Dictionary
			or not focus.cost.has_all(["gold","metal"]) or focus != board.focus
			or home.focus.get("id") != focus.id or home.focus.get("cost") != focus.cost):
		return {}
	if board._road.visible and (board._road.selected != board._second_road or board._road.selected < 0
			or board._road.selected >= board._roads.size()):
		return {}
	var result := {}
	var remaining := started.duplicate()
	for i in 2:
		var slots: Array = board._teams[i].slots
		var route: Dictionary = board._path(i)
		var matches := remaining.filter(func(row): return row.get("slots") == slots)
		if slots.size() != 5 or matches.size() != 1 or not route.has_all(["id","difficulty"]):
			return {}
		var run: Dictionary = matches[0]
		remaining.erase(run)
		if (not run.get("id") is String or run.id.is_empty() or result.has(run.id)
				or run.get("attempt_id") != run.id or run.get("assignment_id") != run.id
				or run.get("route_id") != route.id or run.get("difficulty") != route.difficulty
				or run.get("goal_selected") != (board._selected[i] > 0)):
			return {}
		result[run.id] = {"id":focus.id,"cost":focus.cost.duplicate()}
	return result


func _remember_find(home: Dictionary, single: bool) -> void:
	for id in _find_origins.keys():
		if not (home.get("runs",[]) + home.get("reports",[])).any(func(row): return row.id == id):
			_find_origins.erase(id)
	var started := []
	for run in home.get("runs",[]):
		if not snapshot.get("runs",[]).any(func(old): return old.id == run.id):
			started.append(run)
	var goals := {} if single else _team_research(home,started)
	for run in started:
		_find_origins[run.id] = {"campaign":snapshot.get("campaign_id"), "attempt":run.get("attempt_id"),
			"focus":$Map._intent.get("research",{}).duplicate(true) if single else goals.get(run.id,{})}


func _issued_candidate(view: Dictionary, home: Dictionary) -> Dictionary:
	if not view.get("salvage_find") is Dictionary or view.get("goal_selected") != true:
		return {}
	var goal: Dictionary = $Receipt.metal_candidate(view)
	if not goal.has("run_id") or goal.run_id != _report_id:
		return {}
	for field in ["campaign_id","revision"]:
		if not home.get(field) is String or home[field].is_empty():
			return {}
		goal[field] = home[field]
	# После перезапуска доступна только текущая цель из проверенного итога.
	var origin: Dictionary = _find_origins.get(goal.run_id,{})
	if not origin.is_empty() and (origin.campaign != goal.campaign_id or origin.attempt != goal.attempt_id
			or origin.focus != {"id":goal.id,"cost":goal.cost}):
		return {}
	return goal


func _review_metal() -> void:
	_receipt_check = $Receipt.metal_goal.duplicate(true)
	if _receipt_check.has("run_id"):
		_receipt_check = _issued_candidate($Receipt._attempt,snapshot)
		if _receipt_check.is_empty():
			$Receipt.show_error("Откройте свежий итог для проверки находки.")
			return
		_receipt_scroll = $Receipt.get_node("%Scroll").scroll_vertical
		_send({"op":"report","run_id":_receipt_check.run_id})
	elif not _receipt_check.is_empty():
		_send({"op":"progress"})


static func _study_origin(goal: Dictionary, home: Dictionary) -> Dictionary:
	var context: Dictionary = goal.get("context",{})
	if not context.get("guild_hero") is String or context.guild_hero.is_empty() or context.guild_hero != home.get("hero_id"):
		return {}
	if not goal.has_all(["id","title"]) or goal.id.is_empty():
		return {}
	return {"id":goal.id,"title":goal.title}


func _research_from_report() -> void:
	if $Receipt._study_origin.has("preparation"):
		var trip: Dictionary = _workshop_trips.get(_report_id,{})
		if (not SourceTrip.pair_result(trip,snapshot,$Receipt._attempt)
				or $Receipt._study_origin.preparation != snapshot.get("revision")):
			$Receipt.show_error("Откройте свежий итог и проверьте набор.")
			return
		_pair_study = trip.duplicate(true)
		_pair_study.review_revision = snapshot.revision
		_send({"op":"progress"})
		return
	var saved: Dictionary = _route_nodes.get(_report_id,{})
	var origin := _study_origin(saved,snapshot)
	_receipt_node = origin.get("id",$Receipt.research_id)
	if _receipt_node.is_empty() and not saved.is_empty() and not saved.get("context",{}).has("guild_hero"):
		_receipt_node = saved.id
	_send({"op":"progress"})


func _same_salvage_account(home: Dictionary) -> bool:
	if _salvage_research.has("run_id") and (home.get("campaign_id") != _salvage_research.campaign_id
			or home.get("revision") != _salvage_research.revision):
		return false
	var have: Dictionary = _salvage_research.have
	var owner: Variant = _salvage_research.get("context",{}).get("guild_hero")
	if not home.has_all(["gold","metal"]):
		return false
	if owner == null:
		return int(home.gold) == int(have.gold) and int(home.metal) == int(have.metal)
	return owner == home.get("hero_id") and home.gold == have.gold and home.metal == have.metal


func _pair_response(op: String, destination: String, answer: Dictionary) -> bool:
	if destination == "bag" and op == "bag" and page == "progress":
		var key := PairSteps.bag_key(_alloy_trip,answer.home,answer.view)
		if not key.is_empty():
			_send({"op":"forge","key":key})
			return true
	elif destination == "forge":
		if op == "confirm":
			var updated := PairSteps.paid(_alloy_trip,answer.home,answer.view,$Forge._workshop._offer)
			if not updated.is_empty():
				_alloy_trip = updated
				_send({"op":"progress"})
				return true
		elif PairSteps.matches_price(_alloy_trip,answer.home,answer.view):
			return false
	else:
		return false
	_alloy_trip.stale = true
	_send({"op":"progress"})
	return true


func _receive_trial(op: String, answer: Dictionary) -> bool:
	var address: Dictionary = _pair_trial.address
	if page == "progress" and op == "gear":
		var key := PairTrial.apply_key(address,answer.home,answer.view)
		if not key.is_empty():
			_send({"op":"loadout_preview","key":key})
			return true
	elif page == "progress" and op == "loadout_preview" and PairTrial.verified(address,answer.home,answer.view):
		return false
	elif page == "gear" and op == "confirm" and $Gear._sets._committing:
		var applied := address.duplicate()
		applied.revision = str(int(address.revision) + 1)
		applied.before = address.pair
		if (PairTrial.matches(applied,answer.home,answer.view)
				and answer.view.loadouts[address.preset].get("matches_current") == true):
			_pair_trial = {"address":applied,"confirmed":true}
			_send({"op":"progress"})
			return true
	_pair_trial.stale = true
	_send({"op":"progress"})
	return true


func _skill_travel(destination: String, goal: Dictionary) -> void:
	if destination == "pair_trial":
		if (page == "progress" and pending.is_empty() and _editing_set < 0
				and PairTrial.capture(snapshot,$Progress._view,goal.preset) == goal):
			_pair_trial = {"address":goal}
			$Progress._pairs._pending = true
			$Progress._pairs._render()
			_send({"op":"gear"})
		return
	if destination == "pair_step":
		if page == "progress" and pending.is_empty() and PairSteps.same(goal,snapshot):
			_alloy_trip = goal
			$Progress._pairs._pending = true
			$Progress._pairs._render()
			_send({"op":"bag"})
		return
	if pending == "settle" and goal.get("context",{}).has("pair_origin"):
		$Progress.show_error("Дождитесь итога зала и проверьте набор заново.")
		return
	if pending == "settle" and goal.get("context",{}).has("guild_hero"):
		_send({"op":"progress"})
		return
	if destination == "salvage":
		_study_message = ""
		_salvage_research = goal
		_bag_from_gear = false
		_return_report = false
		$Bag.begin(false, false)
		_send({"op":"bag"})
		return
	_skill_goal = goal
	_skill_return = destination
	if destination == "set_target":
		_skill_return = "map"
		_send({"op":"set_target", "key":goal.key, "stop":goal.stop})
	elif destination == "gear" and goal.get("kind") == "equip" and goal.get("path_gear", false):
		_send({"op":"path_gear", "id":goal.path_id})
	elif destination == "forge":
		_bag_from_gear = false
		$Bag.begin(false, false)
		_send({"op":"bag"})
	elif destination == "map":
		# Вход на карту разрешён из двора. Промежуточный экран не показываем.
		_leaving = "map"
		_send({"op":"home"})
	else:
		_navigate(destination)


func _goal_text() -> String:
	if _skill_goal.is_empty():
		return ""
	var title: String = _skill_goal.title
	if _skill_goal.selected or _skill_goal.gold == 0:
		return title
	var gold := maxi(0, int(_skill_goal.gold) - int(snapshot.gold))
	var metal := maxi(0, int(_skill_goal.metal) - int(snapshot.metal))
	if gold == 0 and metal == 0:
		return title + " · средств хватает"
	return "%s · не хватает золота %d, металла %d" % [title, gold, metal]


func _visit_source(source: Dictionary, item_id: String, mode: int) -> void:
	_source_trip = {"route":source.route_id, "difficulty":source.difficulty,
		"hero_id":snapshot.hero_id, "item_id":item_id, "mode":mode, "tab":$Forge.current_mode(),
		"bag":$Bag.forge_context() if _forge_from_bag else {}, "from_bag":_forge_from_bag,
		"from_gear":_bag_from_gear}
	if snapshot.get("campaign_id") is String:
		_source_trip.campaign = snapshot.campaign_id
	if source.get("pair_plan") is Dictionary:
		_source_trip.pair_plan = source.pair_plan.duplicate(true)
	elif mode == 1 and source.get("order") == "mining":
		_source_trip.mining = source.get("can_order") == true
	elif source.get("reforge_search") is Dictionary:
		_source_trip.reforge_search = source.reforge_search.duplicate(true)
	elif source.get("workshop") is Dictionary:
		_source_trip.workshop = source.workshop.duplicate(true)
	_send({"op":"map"})


func _workshop_origin_available(home: Dictionary) -> bool:
	return (home.get("campaign_id") == _workshop_report.campaign_id and _report_id == _workshop_report.run_id
		and home.get("reports",[]).any(func(row): return (row.get("id") == _report_id
			and row.get("attempt_id") == _workshop_report.attempt_id)))


func _return_to_item() -> void:
	_returning = _source_trip if page == "map" else _workshop_trips.get(_report_id, {})
	if page == "receipt" and _returning.is_empty():
		var link: Dictionary = $Receipt.workshop_find
		if (link.is_empty() or link.run_id != _report_id or link != SourceTrip.from_report($Receipt._attempt,snapshot)
				or pending not in ["","settle"] or not _after_settle.is_empty() or _closing):
			$Receipt.show_error("Откройте свежий итог и проверьте находку.")
			return
		_workshop_report = link.duplicate(true)
		_receipt_scroll = $Receipt.get_node("%Scroll").scroll_vertical
		_returning = {"workshop_find":link,"item_id":link.item_id,"hero_id":link.hero_id,"mode":0,
			"from_bag":false,"from_gear":false,"tab":"sharpen"}
	if not _returning.is_empty():
		_send({"op":"bag"})


func _pick_for_forge() -> void:
	if not pending.is_empty() and pending != "settle":
		return
	_picking_item = true
	if _forge_from_bag:
		$Bag.pick_for_forge()
	else:
		_bag_from_gear = true
		$Bag.begin(false, true)
		$Bag.pick_for_forge($Gear.selected_item_id())
	_send({"op":"bag"})


func _by_key(key: String, op: String) -> void:
	if op=="trial":
		_trial_from_gear=true
	if page == "gear" and op in ["equip","trial"]:
		_send($Gear.item_request(key,op))
	else:
		_send({"op":op,"key":key})


func _pin(key: String, value: bool) -> void:
	_send({"op":"pin","key":key,"pinned":value})


func _save_run(run: Dictionary) -> void:
	# Пока поток владеет сеансом, запоминаем только последнее желаемое состояние.
	_desired_run = run
	if pending.is_empty():
		_send({"op":"set_run_tempo", "key":_ticket, "speed":run.speed, "paused":run.paused})


func _finish() -> void:
	_receipt_scroll = 0
	_report_id = $Fight._run_id
	_from_reports = false
	_send({"op":"finish","key":_ticket})


# Сверяем прежнее назначение с обновлённым списком. Только новый report
# может подтвердить полный итог для перехода к заказам.
static func _escort_at(view: Dictionary, origin: Dictionary, home: Dictionary) -> Dictionary:
	if origin.is_empty() or home.get("campaign_id") != origin.campaign_id:
		return {}
	var expected := origin.duplicate()
	expected.revision = home.get("revision")
	var copy := view.duplicate()
	copy.receipt_home = home
	return expected if Escort.origin(copy,home) == expected else {}


func _retry_from_report() -> void:
	if $Receipt.escort_origin.is_empty():
		_navigate("map")
		return
	if (page != "receipt" or pending not in ["","settle"] or not _after_settle.is_empty()
			or _closing or $Receipt.escort_origin.run_id != _report_id
			or _escort_at($Receipt._attempt,$Receipt.escort_origin,snapshot).is_empty()):
		$Receipt.show_error("Откройте свежий итог для сравнения заказов.")
		return
	_escort_trip = $Receipt.escort_origin.duplicate(true)
	_receipt_scroll = $Receipt.get_node("%Scroll").scroll_vertical
	_send({"op":"report","run_id":_report_id})


func _peer_from_report() -> void:
	var row: Dictionary = $Receipt._attempt
	var link: Dictionary = $Receipt.peer_link(row)
	var campaign: Variant = snapshot.get("campaign_id")
	if (page != "receipt" or pending not in ["","settle"] or not _after_settle.is_empty() or _closing
			or not _peer_report.is_empty() or link.is_empty() or row.get("run_id") != _report_id
			or not campaign is String or campaign.is_empty()):
		$Receipt.show_error("Откройте свежий итог и проверьте находку.")
		return
	_peer_report = {"phase":"check","campaign":campaign,"run_id":_report_id,
		"attempt_id":row.attempt_id,"link":link.duplicate(true),"peer":row.has("peer_find")}
	_send({"op":"report","run_id":_report_id})


# Проверка исходного отчёта не должна помечать второй прочитанным.
# До ответа на второй запрос оставляем первый на экране.
func _receive_peer(answer: Dictionary) -> bool:
	var trip := _peer_report
	var home: Dictionary = answer.home if answer.get("home") is Dictionary else {}
	var row: Dictionary = answer.view if answer.get("view") is Dictionary else {}
	var valid: bool = (answer.get("ok") == true and answer.get("page") == "receipt"
		and home.get("campaign_id") == trip.campaign and not answer.get("running",false))
	if trip.phase == "open":
		if (valid and home.get("revision") == trip.revision and row.get("run_id") == trip.link.run_id
				and row.get("attempt_id") == trip.link.attempt_id and row.get("find_id") == trip.link.find_id
				and row.get("won") == true and row.get("has_find") == true):
			_peer_report.phase = "shown"
			return false
		if home.get("campaign_id",trip.campaign) == trip.campaign:
			_peer_report.phase = "restore"
			_send({"op":"report","run_id":trip.run_id})
			return true
	elif valid and row.get("run_id") == trip.run_id and row.get("attempt_id") == trip.attempt_id:
		if (trip.phase == "check" and $Receipt.peer_link(row) == trip.link and row.has("peer_find") == trip.peer
				and home.get("revision") is String and not home.revision.is_empty()):
			_peer_report.phase = "open"
			_peer_report.revision = home.revision
			_send({"op":"report","run_id":trip.link.run_id})
			return true
		if trip.phase != "return":
			row.erase("peer_find")
			row.erase("bag_find")
			_delayed_error = "Не удалось подтвердить находку. Проверьте свежий итог."
		return false
	_peer_report = {}
	if trip.phase == "check" and not answer.get("ok",false) and home.is_empty():
		$Receipt.clear_peer()
		$Receipt.show_error("Не удалось проверить находку. Откройте итог заново.")
	else:
		_delayed_error = "Исходная попытка больше недоступна. Проверьте итоги во дворе."
		_send({"op":"home"})
	return true


func _journal_from_report(id: String) -> void:
	var row: Dictionary = $Receipt._attempt
	if page != "receipt" or pending not in ["","settle"] or _closing:
		return
	if not row.get("journal_link") is Dictionary or id.is_empty() or row.get("journal_id") != id or row.get("run_id") != _report_id or _report_id.is_empty() or not row.get("attempt_id") is String:
		$Receipt.show_error("Откройте свежий итог для этой записи.")
		return
	_journal_report = {"id":id,"run_id":_report_id,"attempt_id":row.attempt_id,"issued":row.journal_link.duplicate(true)}
	_journal_bookmark = {"id":id,"issued":_journal_report.issued}
	_send({"op":"journal"})


func _journal_compare(id: String, link: Dictionary) -> void:
	if page != "journal" or pending not in ["","settle"] or not _after_settle.is_empty() or _closing:
		return
	_journal_bookmark = {"id":id,"link":link.duplicate(true)}
	_send({"op":"map"})


func _leave() -> void:
	if page == "receipt" and _peer_report.get("phase") == "shown":
		_peer_report.phase = "return"
		_send({"op":"report","run_id":_peer_report.run_id})
		return
	if page == "saves" and $Saves.requires_selection:
		return
	if page == "journal" and not _journal_report.is_empty():
		if snapshot.get("reports",[]).any(func(row): return row.get("id") == _journal_report.run_id and row.get("attempt_id") == _journal_report.attempt_id):
			_send({"op":"report","run_id":_journal_report.run_id})
		else:
			_delayed_error = "Исходная попытка больше недоступна. Проверьте итоги во дворе."
			_send({"op":"home"})
		return
	if page == "map" and not _escort_trip.is_empty():
		if snapshot.get("campaign_id") == _escort_trip.campaign_id:
			_send({"op":"report","run_id":_escort_trip.run_id})
		else:
			_escort_trip = {}
			_send({"op":"home"})
		return
	if page == "map" and not $Map._separate.is_empty():
		var series: Dictionary = $Map._separate.source
		if snapshot.get("reports",[]).any(func(row): return row.get("id") == series.assignment_id and row.get("attempt_id") == series.attempt_id):
			_send({"op":"report","run_id":series.assignment_id})
		else:
			_delayed_error = "Исходная попытка больше недоступна. Проверьте итоги во дворе."
			_send({"op":"home"})
		return
	if page == "map" and _journal_bookmark.has("link"):
		_send({"op":"journal"})
		return
	if page == "gear" and not _gear_bag_context.is_empty():
		if _refreshing_page == "gear":
			_leaving = "bag"
		else:
			_send({"op":"bag"})
		return
	if page == "gear" and not _find_origin.is_empty():
		# В отличие от повтора, просмотр итога разрешён и при занятости.
		_leaving = "return_report"
		_report_id = _find_origin.run_id
		_send({"op":"home"})
		return
	if page == "forge" and not _workshop_report.is_empty():
		_leaving = "return_report"
		_send({"op":"home"})
		return
	if page == "forge" and not _blade_trip.is_empty():
		_send({"op":"map", "refresh":true})
		return
	if page == "bag" and not _salvage_research.is_empty():
		_send({"op":"progress"})
		return
	if page == "gear" and not _comparison.is_empty():
		_send({"op":"select_hero", "id":_comparison.original, "page":"home"})
		return
	if page == "map" and _chapter_trip.has("run"):
		_send({"op":"report", "run_id":_chapter_trip.run})
		return
	if page == "map" and _forecast.has("origin"):
		_send({"op":"report","run_id":_forecast.origin.run_id})
		return
	if page == "map" and not _forecast.is_empty():
		_leaving = "return_report"
		_send({"op":"home"})
		return
	if page == "map" and not _source_trip.is_empty():
		_return_to_item()
		return
	var destination := "gear" if page=="forge" or page=="trial" and _trial_from_gear else "home"
	if page == "bag" and _return_report and not _bag_from_gear:
		_return_report = false
		_leaving = "return_report"
		_send({"op":"home"})
		return
	if page == "bag" and not _bag_from_gear and not _return_list:
		$Bag.remember_storage()
	if page == _skill_return or (page == "forge" and not _alloy_trip.is_empty()):
		destination = "progress"
	elif page == "forge" and _forge_from_bag and not _bag_from_gear:
		destination = "bag"
	elif page == "bag" and _bag_from_gear:
		destination = "gear"
	if destination=="home" and _return_chapters and page in ["gear","progress"]:
		destination="chapters"
	elif destination=="home" and page=="bag" and not _return_world.is_empty():
		_via_yard={"layer":_return_world}
	if not pending.is_empty():
		_leaving=destination
	else:
		_navigate(destination)


func _present_home(data: Dictionary, reset: bool) -> void:
	if $Outdoors.has_method(&"present_home"):
		$Outdoors.set_parallax(_settings.parallax)
		$Outdoors.present_home(_motion_view(data), reset)
	else:
		$Outdoors.set_gear(data.get("equipment", {}))


func _show_page(next: String, answer: Dictionary, reset := false) -> void:
	if _collections != null: _collections.close()
	var collection_target := _collection_source
	_collection_source = {}
	_reset_home_views()
	var former := page
	if next=="chapters" and _entry_view.is_empty() and collection_target.is_empty():
		_entry_view=_return_world
	var map_first := next=="chapters" and (not _entry_view.is_empty() or not collection_target.is_empty()
		or (former!="chapters" and not _return_chapters))
	var map_lands := _entry_view=="lands"
	var hero_entry := _entry_view=="hero" and next=="progress" and not reset
	_entry_view=""
	if reset:
		_via_yard={}
		$Chapters.reset_profile()
	_chapters_copy = next=="saves" and former=="chapters"
	_return_chapters = not reset and (former=="chapters" or _return_chapters) and next in ["gear","progress","forge","trial","bag"]
	if not _return_chapters:
		_return_world=""
	elif former=="chapters" and $Chapters.world.visible:
		_return_world="lands" if $Chapters.world.showing_lands else "chapters"
	if not _return_chapters and next!="chapters":
		$Chapters.party_origin={}
	var escort_return := not reset and former == "map" and next == "receipt" and not _escort_trip.is_empty()
	if reset or next != "map":
		_escort_trip = {}
	if reset or next not in ["home","progress"]:
		_help_trip = {}
	if reset or next not in ["gear","progress"]:
		_pair_trial = {}
	var restore_shift: bool = (not reset and former == "map" and next == "home"
		and not _shift.is_empty() and Reports.same_shift(answer.home,_shift))
	if reset or former != "home" or next != "map":
		_shift = {}
	if reset or next not in ["progress","forge"]:
		_alloy_trip = {}
	var returning_report := _journal_report
	var preparation := _pair_study if former == "receipt" and next == "progress" and not reset else {}
	_pair_study = {}
	if reset or next not in ["map","forge","receipt"] or (not _workshop_report.is_empty()
			and answer.home.get("campaign_id") != _workshop_report.campaign_id):
		_workshop_report = {}
	var peer_return := false
	if (reset or next not in ["receipt","gear","bag","journal"]
			or (next == "receipt" and answer.home.get("campaign_id") != _peer_report.get("campaign"))):
		_peer_report = {}
	elif next == "receipt" and not _peer_report.is_empty():
		if (_peer_report.phase == "shown" and answer.view.get("run_id") == _peer_report.link.run_id
				and answer.view.get("attempt_id") == _peer_report.link.attempt_id):
			answer.view = answer.view.duplicate()
			answer.view.erase("peer_find")
			answer.view.erase("bag_find")
		else:
			peer_return = (_peer_report.phase == "return" and $Receipt.peer_link(answer.view) == _peer_report.link
				and answer.view.has("peer_find") == _peer_report.peer)
			_peer_report = {}
	var practice := _practice_origin if former == "home" and next == "progress" and not reset else {}
	var guild := _guild_origin if former in ["home","map"] and next == "progress" and not reset else {}
	_guild_origin = {}
	_practice_origin = {}
	if reset or next not in ["journal","map"]:
		_journal_bookmark = {}
		_journal_report = {}
	if reset or former != "home" or next != "progress":
		_lesson_id = ""
	if reset or next not in ["map", "receipt"]:
		_chapter_trip = {}
	var remaining := _remaining
	_remaining = {}
	if reset or next not in ["gear","bag","forge","trial","progress"]:
		_gear_bag_context = {}
	if reset or next not in ["receipt", "gear", "forge"]:
		_find_origin = {}
		_find_forge = {}
		_find_repeating = false
	if former == "gear" and next == "progress":
		if not _pair_trial.is_empty():
			$Gear.discard_sets()
		else:
			_editing_set = $Gear.editing_preset()
	if reset or (_editing_set >= 0 and next not in ["gear", "progress"] and _alloy_trip.is_empty()):
		_editing_set = -1
		$Gear.discard_sets()
	if reset or next not in ["receipt", "progress", "gear", "forge", "map", "bag", "fight"]:
		_personal_trip = {}
	if reset or next not in ["map", "forge"]:
		if not _blade_trip.is_empty():
			$Map.discard()
			_blade_trip = {}
	if reset or (next not in ["receipt", "map"] and _blade_trip.is_empty()):
		_forecast = {}
	if reset or next not in ["bag", "gear", "forge", "home"]:
		_list_find = {}
		_return_list = false
	if reset:
		$Progress.hide()
		_salvage_research = {}
		_study_message = ""
		$Home.reports.reset()
		$Home.reset_focus()
		_comparison = {}
		$Bag.clear_storage()
		$Progress.path_choices().clear()
		_route_nodes.clear()
		_find_origins.clear()
		_review_runs.clear()
		_source_trip = {}
		_workshop_trips.clear()
		_returning = {}
		_bag_from_gear = false
		_forge_from_bag = false
		_picking_item = false
		_trial_from_gear = false
		_all_stage = ""
		_map_pair = Vector2i(-1, -1)
		_return_report = false
		_receipt_scroll = 0
		_report_id = ""
		_report_item = ""
		_retry_slots.clear()
		_retry_pair = Vector2i(-1, -1)
		_from_reports = false
		_live_dirty = false
		_after_settle = {}
		_desired_run = {}
		_skill_goal = {}
		_skill_return = ""
	var back_to_find: bool = former == "bag" and next == "receipt" and _salvage_research.has("run_id")
	if next not in ["bag", "progress"]:
		_salvage_research = {}
	if next != "progress":
		_receipt_node = ""
		_receipt_check = {}
	if next not in ["gear", "receipt"] and _editing_set < 0:
		_comparison = {}
	page=next
	if next != "home":
		$Home.reports.hide()
	if former == "receipt" and next == "bag" and _salvage_research.is_empty():
		_bag_from_gear = false
		_return_report = not _report_id.is_empty() and snapshot.has("reports")
		_receipt_scroll = $Receipt.get_node("%Scroll").scroll_vertical
	if next == "home":
		_return_report = false
	if former == "map" and next == "forge" and not _blade_trip.is_empty():
		$Map.suspend_blade()
	elif former == "map" and next != "map":
		if not reset and not restore_shift and next != "journal" and _forecast.is_empty() and not _chapter_trip.has("run") and answer.get("ok", false):
			_map_pair = $Map.selection()
			if next == "home" and snapshot.get("briefing") is Dictionary:
				_all_stage = "" if $Map._chapter.visible else snapshot.briefing.stage
		$Map.discard()
		_source_trip = {}
	if next == "forge" and former != "forge":
		_forge_from_bag = former == "bag"
		if _forge_from_bag and $Bag.picking_for_forge():
			answer.view.mode = $Forge.current_mode()
	if next == "forge" and not _returning.is_empty():
		_forge_from_bag = _returning.from_bag
		_bag_from_gear = _returning.from_gear
		answer.view.mode = _returning.tab
		_return_report = false
	if next == "bag" and former == "forge" and not str(answer.view.get("focus_id", "")).is_empty():
		_bag_from_gear = false
		$Bag.begin(false, false)
	if next == "bag" and former == "forge":
		if not _picking_item:
			$Bag.return_from_forge()
		_picking_item = false
	if former=="fight" and next!="fight":
		$Fight.stop()
		_ticket=""
	if next == "saves" or (next == "home" and former == "progress"):
		_skill_goal = {}
	if next != _skill_return and next != "progress" and _blade_trip.is_empty():
		_skill_return = ""
	snapshot=answer.home
	if next in ["home", "gear", "progress", "bag"]:
		_screens[next].heroes.present(snapshot)
	if next == "bag" and _return_list:
		$Bag.check_list_source(answer.view, snapshot)
	if next == "bag" and snapshot.get("storage_hold", false):
		$Bag.heroes.present({})
		answer.view.erase("rules")
		answer.view.erase("hero_id")
		answer.view.pin_enabled = false
		answer.view.storage_hold = true
		for row in answer.view.rows:
			row.can_forge = false
	if next == "home":
		_present_home(snapshot, reset)
	$Outdoors.visible=next=="home"
	$Ambience.set_rain($Outdoors.rainfall() if next == "home" else 0.0)
	for tag in _screens:
		if tag!=next:
			_screens[tag].hide()
	if former=="journal" and next!="journal":
		# При смене кампании не держим прежнее содержание даже на скрытой странице.
		$Journal.present([])
	_screens[next].show()
	# Главу и просмотр боя определяет сама страница после выбора этапа.
	if page != "chapters" and not _return_chapters:
		$Ambience.set_place("dungeon_01" if page == "fight" else "home")
	$Ambience.set_paused(false)
	match page:
		"chapters":
			if not collection_target.is_empty():
				$Chapters.gear_origin = {}
				$Chapters.party_origin = {}
			$Chapters.set_parallax(_settings.parallax)
			$Chapters.present(answer.view,_motion_view(snapshot),false,map_first,map_lands)
			if not collection_target.is_empty(): $Chapters.collection_source(collection_target.stage,collection_target.code)
		"home":
			if answer.has("yard_line"):
				$Home.present(_motion_view(snapshot),muted,true,answer.yard_line)
			else:
				$Home.present(_motion_view(snapshot),muted)
			if not _help_trip.is_empty():
				_restore_help()
			if (restore_shift or (_return_list and former == "bag")) and not snapshot.get("storage_hold", false):
				$Home.reports.open()
			_list_find = {}
			_return_list = false
			if _from_reports and former == "receipt" and not snapshot.get("storage_hold", false) and $Home.reports.should_reopen():
				$Home.reports.open()
			_from_reports = false
		"progress":
			var target := ""
			var study_context: Dictionary = _skill_goal.get("context",{})
			if answer.has("pair_link"):
				study_context = study_context.duplicate(true)
				study_context.pair_origin.issued = answer.pair_link
			if study_context.has("guild_hero") and former != _skill_return and not (former == "receipt" and _receipt_node == _skill_goal.get("id")):
				study_context = {}
			if not _pair_trial.is_empty():
				var trial: Dictionary = _pair_trial.address
				study_context = {}
				if (not _pair_trial.get("stale",false)
						and PairTrial.capture(snapshot,answer.view,trial.preset,_pair_trial.get("confirmed",false)) == trial):
					study_context.trial_return = trial
				else:
					$Progress._pairs.hide()
					_delayed_error = "Условия изменились. Сверьте героя и набор заново."
				_pair_trial = {}
			elif not _alloy_trip.is_empty():
				study_context = {}
				if (PairSteps.same(_alloy_trip,snapshot) and answer.view.get("pair_steps") == _alloy_trip.steps
						and PairSteps.available(answer.view,snapshot)):
					study_context.alloy_return = _alloy_trip
				else:
					$Progress._pairs.hide()
					answer.view.erase("pair_steps")
					_delayed_error = "Условия изменились. Проверьте набор и цену заново."
				_alloy_trip = {}
			elif not preparation.is_empty():
				study_context = {}
				if SourceTrip.pair_action(preparation,snapshot,answer.view):
					target = preparation.pair_plan.study.id
					study_context = {"guild_hero":snapshot.hero_id,"direct_entry":true}
				else:
					_delayed_error = "Набор, герой или цена изменились. Проверьте условия заново."
			elif not guild.is_empty():
				if (preload("res://studio/guild_goal.gd").fresh(guild,snapshot,answer.view)
						and (former != "map" or answer.view.focus.get("source") == guild.salvage)):
					target = guild.id
					study_context = {"guild_hero":guild.hero,"direct_entry":true,"check_price":guild.available}
				else:
					_delayed_error = "Герой, цель или цена изменились. Проверьте развитие заново."
			elif not practice.is_empty():
				target = preload("res://studio/practice.gd").destination(practice,snapshot,answer.view)
				if target.is_empty():
					_delayed_error = "Условия изменились. Проверьте героя и цену заново."
				elif target == "personal":
					$Progress.path_choices()[snapshot.hero_id] = practice.practice.return_step.id
			elif former == "home" and _help_trip.get("phase") == "review":
				target = _help_trip.id
				study_context = {}
			elif former == "home" and not _lesson_id.is_empty():
				if preload("res://studio/briefing.gd").fresh_lesson(_lesson_id, snapshot, answer.view):
					target = _lesson_id
				else:
					_delayed_error = "Урок изменился. Проверьте текущие условия развития."
				_lesson_id = ""
			elif former == "receipt" and not _personal_trip.is_empty():
				target = "personal"
			elif not _receipt_node.is_empty():
				target = _receipt_node
				_receipt_node = ""
			elif not _salvage_research.is_empty():
				if _salvage_research.has("run_id") and (snapshot.get("campaign_id") != _salvage_research.campaign_id
						or not answer.view.get("focus") is Dictionary or answer.view.focus.id != _salvage_research.id
						or answer.view.focus.cost != _salvage_research.cost):
					_study_message = "Цель изменилась. Проверьте текущие условия."
				else:
					target = _salvage_research.id
				study_context = _salvage_research.get("context",{})
				answer.view.message = _study_message
				_study_message = ""
				_salvage_research = {}
			elif former == "progress" and _skill_return == "forge":
				target = _skill_goal.get("id", "targets")
			elif former == "progress":
				target = $Progress.current_skill()
			elif former == "receipt" or former == _skill_return:
				target = _skill_goal.get("id", "current")
			if _editing_set < 0:
				_skill_return = ""
			$Progress.present(_motion_view(answer.view), snapshot, target, study_context)
			if hero_entry and target.is_empty(): $Progress.open_hero()
			if guild.has("salvage") and target == guild.id:
				var tree = $Progress._skills._tree
				if tree.is_visible_in_tree() and tree._current == target and tree._kind == "salvage":
					tree._activate()
			if not practice.is_empty() and target not in ["","personal"]:
				$Progress.review_practice(target)
			if former == "receipt" and target == "personal" and _personal_trip.has("path_id"):
				$Progress.resume_path(_personal_trip.hero, _personal_trip.path_id, _personal_trip.action)
			if former == "gear" and _editing_set >= 0:
				$Progress.open_pairs(_editing_set)
			if not _delayed_error.is_empty():
				$Progress.show_error(_delayed_error)
				_delayed_error = ""
		"receipt":
			if not answer.get("running", false):
				_report_id = answer.view.get("run_id", _report_id)
			_skill_goal = _route_nodes.get(_report_id, {})
			var interval: String = $Home.reports.break_text(_report_id, snapshot, answer.view)
			# Строка может принадлежать snapshot.runs. Поля экрана, включая
			# ссылку на snapshot, нужны только представлению открытого отчёта.
			answer.view = answer.view.duplicate()
			if not interval.is_empty():
				answer.view.break_text = interval
			$Home.reports.mark(_report_id, snapshot)
			_report_item = answer.view.get("find_id", "") if answer.view.get("has_find", false) else ""
			_retry_slots.clear()
			if not answer.get("running", false):
				for report in snapshot.get("reports", []):
					if report.id == answer.view.get("run_id") and report.get("slots", []).size() == 5:
						_retry_slots = report.slots.duplicate()
						break
			_retry_pair = Vector2i(int(answer.view.get("route_id", -1)), int(answer.view.get("difficulty", 0)))
			for run in snapshot.get("runs", []):
				if run.id == _report_id and run.get("bonus", false):
					answer.view.bonus = true
					answer.view.can_decline = run.get("can_decline", false)
					answer.view.paused = run.paused
					break
			answer.view.can_adjust = _retry_pair.x >= 0 and not answer.get("running", false) and not answer.view.get("bonus", false) and (
				answer.view.has("attempt_id") and answer.view.get("slots") is Array and answer.view.slots.size() == 5
				and answer.view.get("battle") is Dictionary and not answer.view.get("members", []).is_empty())
			if answer.view.can_adjust:
				_retry_slots = answer.view.slots.duplicate()
			if _retry_slots.size() != 5 or _retry_pair.x < 0:
				answer.view.compare_enabled = false
			var review: Dictionary = _review_runs.get(_report_id, {})
			if review.has("origin") and review.attempt == answer.view.get("retry_attempt_id") and answer.view.get("comparable") == true and (
				_same_attempt(review.origin,answer.view.get("previous")) and review.hero in _retry_slots):
				answer.view.review_hero = review.hero
			var paths: Dictionary = $Progress.path_choices().duplicate()
			if answer.view.get("until_personal") is Dictionary:
				var stop: Dictionary = answer.view.until_personal
				if not paths.has(stop.hero_id):
					paths[stop.hero_id] = stop.id
			if _skill_goal.get("id") == "personal" and former != "progress":
				paths[_skill_goal.hero_id] = _skill_goal.get("path_id", "rally")
			$Receipt.path_choices = paths
			answer.view.receipt_home = snapshot
			answer.view.manual_report = _from_reports and not answer.get("running",false)
			var origin := _study_origin(_skill_goal,snapshot)
			var trip: Dictionary = _workshop_trips.get(_report_id,{})
			if not answer.get("running",false) and SourceTrip.pair_result(trip,snapshot,answer.view):
				answer.view.study_origin = {"id":trip.pair_plan.study.id,"title":"Связки · набор №%d" % (int(trip.pair_plan.preset)+1),
					"preparation":snapshot.revision}
			elif not origin.is_empty() and answer.view.get("run_id") == _report_id and not answer.get("running",false):
				answer.view.study_origin = origin
			if answer.view.has("salvage_find") and _issued_candidate(answer.view,snapshot).is_empty():
				answer.view.erase("salvage_find")
			$Receipt.present(answer.view, _goal_text(), snapshot.get("hero_id", ""), answer.get("running", false),
				not trip.is_empty() and not trip.has("pair_plan"))
			if not _workshop_report.is_empty():
				if (_workshop_origin_available(snapshot) and answer.view.get("attempt_id") == _workshop_report.attempt_id
						and answer.view.get("find_id") == _workshop_report.item_id):
					$Receipt.get_node("%Scroll").set_deferred("scroll_vertical", _receipt_scroll)
					if $Receipt._workshop.is_visible_in_tree():
						$Receipt._workshop.grab_focus()
				else:
					$Receipt.show_error("Исходная попытка или вещь изменилась.")
				_workshop_report = {}
			if escort_return:
				$Receipt._retry.grab_focus()
				$Receipt.get_node("%Scroll").set_deferred("scroll_vertical",_receipt_scroll)
			if back_to_find and $Receipt._metal.is_visible_in_tree():
				$Receipt._metal.grab_focus()
				$Receipt.get_node("%Scroll").set_deferred("scroll_vertical",_receipt_scroll)
			if peer_return and $Receipt._peer.is_visible_in_tree():
				$Receipt._peer.grab_focus()
				$Receipt.get_node("%Scroll").ensure_control_visible($Receipt._peer)
			if (former == "journal" and not reset and not returning_report.is_empty()
					and answer.view.get("journal_link") is Dictionary
					and $Journal.same_source(returning_report.issued,answer.view.journal_link)):
				$Receipt.resume_journal(returning_report.id,returning_report.run_id,returning_report.attempt_id)
			if former == "receipt" and not _delayed_error.is_empty():
				$Receipt.show_error(_delayed_error)
				_delayed_error = ""
			if former == "progress" and not _personal_trip.is_empty():
				if _personal_trip.get("remaining", false) and $Receipt.income.remaining.is_visible_in_tree():
					$Receipt.income.remaining.grab_focus()
				else:
					$Receipt.resume_comparison(_personal_trip.hero, false, true)
				$Receipt.get_node("%Scroll").set_deferred("scroll_vertical", _receipt_scroll)
			_personal_trip = {}
			if former == "map" and not _forecast.is_empty():
				$Receipt.resume_comparison(_forecast.hero, true, false, _forecast.has("attempt"), _forecast.get("origin",{}))
				if _forecast.has("error"):
					$Receipt.show_error(_forecast.error)
				else:
					$Receipt.get_node("%Scroll").set_deferred("scroll_vertical", _receipt_scroll)
				_forecast = {}
			if former == "gear" and not _comparison.is_empty():
				$Receipt.resume_comparison(_comparison.hero)
				_comparison = {}
				$Receipt.get_node("%Scroll").set_deferred("scroll_vertical", _receipt_scroll)
			if _chapter_trip.has("run"):
				var source := _chapter_trip
				_chapter_trip = {}
				if answer.view.get("run_id") == source.run and answer.view.get("attempt_id") == source.attempt:
					$Receipt.resume_chapter(source.pair)
					if source.has("error"):
						$Receipt.show_error(source.error)
				else:
					$Receipt.show_error("Показан свежий итог. Исходная попытка больше недоступна.")
			if former == "bag":
				$Receipt.get_node("%Scroll").set_deferred("scroll_vertical", _receipt_scroll)
		"forge":
			# Сопоставляем цену до и после проверки без разбора непрозрачного ключа.
			answer.view.workshop_context = {"campaign_id":snapshot.get("campaign_id"),
				"hero_id":snapshot.get("hero_id"),"revision":snapshot.get("revision")}
			# Та же очередность, что у переходов из кузницы в _leave.
			answer.view.return_caption = "К снаряжению"
			if not _workshop_report.is_empty():
				answer.view.return_caption = "К итогу"
			elif not _blade_trip.is_empty():
				answer.view.return_caption = "К карте"
			elif _skill_return == "forge" or not _alloy_trip.is_empty():
				answer.view.return_caption = "К развитию"
			elif _forge_from_bag and not _bag_from_gear:
				answer.view.return_caption = "В сумку"
			for owner in snapshot.get("heroes", []):
				if owner.id == answer.view.get("owner_id"):
					var same := 0
					for hero in snapshot.heroes:
						if hero.name == owner.name: same += 1
					answer.view.owner_label = owner.name + (" №" + owner.id if same > 1 else "")
					break
			$Forge.present(_motion_view(answer.view))
			if former == "progress" and not _alloy_trip.is_empty():
				$Forge.resume_workshop(0)
			elif former == "progress" and _skill_return == "forge" and _skill_goal.get("kind") == "specialize":
				var preset := int(_skill_goal.context.preset)
				var id: String = _skill_goal.get("path_id", "")
				if _skill_goal.has("follow") and (answer.view.get("hero_id") != _skill_goal.hero_id or answer.view.get("item_id") != _skill_goal.item_id or answer.view.get("owner_id") != _skill_goal.hero_id or preload("res://r02/progress/follow_up.gd").choice(answer.view.get("specializations", []), preset, id) < 0):
					$Forge.show_error("Состав набора или доступный выбор изменился. Проверьте настройки вручную.")
				else:
					$Forge.open_mode(preset, id)
				_skill_goal.erase("follow")
			if not _returning.is_empty():
				if _returning.has("reforge_search") and (snapshot.get("campaign_id") != _returning.reforge_search.campaign_id
						or answer.view.get("item_id") != _returning.item_id):
					$Forge.show_error("Выбранная вещь изменилась. Проверьте её заново.")
				elif not _returning.get("regular",false):
					$Forge.resume_workshop(_returning.mode)
				_returning = {}
		"map":
			var comparing := SourceTrip.current(_source_trip,answer.view.get("workshop"),snapshot,answer.view.get("routes",[]))
			if not comparing:
				answer.view.erase("workshop")
			var searching := former == "forge" and _source_trip.has("reforge_search")
			var preparing := former == "forge" and _source_trip.has("pair_plan")
			if preparing:
				var plan: Dictionary = _source_trip.pair_plan
				_source_trip.checked = SourceTrip.pair_routes(plan,snapshot,answer.view)
				if _source_trip.checked:
					answer.view.selected = plan.routes[0].route_id
					answer.view.selected_difficulty = plan.routes[0].difficulty
					answer.view.message = "Сравните работы для связки. Цель и отправка выбираются отдельно."
				else:
					answer.view.message = "Условия изменились. Сверьте набор и цены в мастерской."
			elif searching:
				for route in answer.view.routes:
					if SourceTrip.search_index(_source_trip,answer.view.get("reforge_search"),snapshot,route) >= 0:
						answer.view.selected = _source_trip.route
						answer.view.selected_difficulty = _source_trip.difficulty
						break
			elif _source_trip.has("workshop") and not comparing:
				answer.view.message = "Условия изменились. Вернитесь в кузницу и сравните пути заново."
			elif former == "forge" and not _source_trip.is_empty() and _blade_trip.is_empty():
				answer.view.selected = _source_trip.route
				answer.view.selected_difficulty = _source_trip.difficulty
				if answer.view.get("orders_enabled", false) and _source_trip.get("mining",true):
					answer.view.message = "Выберите заказ гильдии для сплава. Без заказа — обычная вылазка."
			if former == "home" and _map_pair.x >= 0:
				answer.view.selected = _map_pair.x
				answer.view.selected_difficulty = _map_pair.y
			if former == "receipt" and _chapter_trip.is_empty() and _retry_pair.x >= 0:
				answer.view.selected = _retry_pair.x
				answer.view.selected_difficulty = _retry_pair.y
				if not _retry_slots.is_empty():
					answer.view.retry_slots = _retry_slots.duplicate()
					_skill_goal = {}
			_retry_slots.clear()
			if former == "progress" and _skill_return == "map" and _skill_goal.get("source_route") != null:
				if snapshot.has("runs") or not answer.view.routes.any(func(route: Dictionary): return route.active):
					answer.view.selected = _skill_goal.source_route
					answer.view.selected_difficulty = _skill_goal.source_difficulty
			if _skill_return == "map" and _skill_goal.get("id") == "personal" and _skill_goal.get("kind") == "train":
				answer.view.training_hero = _skill_goal.hero_id
			if _skill_return == "map" and _skill_goal.get("id") == "personal":
				answer.view.personal_choice = {"hero_id":_skill_goal.hero_id, "id":_skill_goal.get("path_id", "")}
			var goal := _goal_text()
			if answer.view.get("focus") is Dictionary:
				var research: Dictionary = answer.view.focus
				var study: String = research.title + " · " + preload("res://r02/progress/research.gd").caption(research)
				if not _study_origin(_skill_goal,snapshot).is_empty() and _skill_goal.id != research.id:
					goal += " · Закреплено отдельно · " + str(research.title)
				elif _skill_goal.get("id") == "personal":
					goal += " · " + study
				else:
					goal = study
			if not goal.is_empty():
				answer.view.message = ("Цель · " + goal + "  " + str(answer.view.get("message", ""))).strip_edges()
			if snapshot.has("runs"):
				answer.view.runs = snapshot.runs
			answer.view.party_home = snapshot
			if not _blade_trip.is_empty():
				var context := _blade_trip
				_blade_trip = {}
				$Map.resume_blade(answer.view, context)
				return
			if former == "home" and snapshot.get("briefing") is Dictionary and _all_stage != snapshot.briefing.stage:
				answer.view.chapter = snapshot.briefing
			if former == "receipt" and _forecast.has("origin"):
				var source: Dictionary = _forecast.origin
				if not _contact_campaign(source,snapshot):
					_forecast = {}
					_delayed_error = "Кампания изменилась. Выберите итог заново."
					_send({"op":"home"})
					return
				if not _same_attempt(source,answer.view.get("retry")) or not snapshot.get("reports",[]).any(
						func(row): return row.get("id") == source.run_id and row.get("attempt_id") == source.attempt_id and row.get("slots") == source.slots):
					_forecast.error = "Исходная попытка или расстановка изменились. Проверьте итог."
					_leave()
					return
				if snapshot.get("runs",[]).any(func(run): return source.hero_id in run.get("slots",[])):
					_forecast.error = "Герой №%s уже в походе." % source.hero_id
					_leave()
					return
			$Map.present(answer.view)
			if former == "receipt" and not _escort_trip.is_empty():
				if not _same_attempt(_escort_trip,answer.view.get("retry")) or not $Map.inspect_escort(_escort_trip,answer.view.retry):
					$Map.show_error("Нет свежего выбора для прежнего строя. Проверьте путь и участников.")
					$Map._back.grab_focus()
				return
			if not _shift.is_empty():
				if not $Map.inspect_shift(_shift):
					_shift = {}
					$Map.show_error("Условия изменились. Проверьте итоги и доступность путей заново.")
					$Map._back.grab_focus()
				return
			if preparing and _source_trip.checked:
				$Map._expand_paths()
				if $Map._places.visible:
					$Map._places.toggle_tasks()
				return
			if searching:
				if not $Map.inspect_search(_source_trip,answer.view.get("reforge_search"),snapshot):
					$Map.show_error("Поиск изменился. Вернитесь в кузницу и проверьте вещь заново.")
				return
			if former == "journal" and _journal_bookmark.has("link"):
				if not $Map.inspect_source(_journal_bookmark.link):
					$Map.show_error("Источник изменился. Вернитесь в справочник и проверьте запись.")
				return
			if comparing and former == "forge":
				$Map._expand_paths()
			if former == "receipt" and not remaining.is_empty():
				$Map.open_remaining(remaining, answer.view.get("retry"))
				return
			if former == "progress" and _skill_return == "map" and _skill_goal.has("distribution"):
				$Map.prepare_group(_skill_goal, answer.view.get("focus"))
				_skill_goal.erase("distribution")
				_skill_goal.erase("group")
			if former == "receipt" and not _forecast.is_empty():
				if not _forecast.has("attempt"):
					$Map.compare(_forecast.hero, _forecast.room, true, _retry_pair, _forecast.get("source_attempt",""))
				elif not $Map.adjust_party(_forecast.hero, _retry_pair, _forecast.origin.get("quick",false) or _forecast.origin.has("cover_contact")):
					_forecast.error = "Не удалось восстановить строй. Проверьте доступность героя №%s." % _forecast.hero
					_leave()
		"gear":
			var origin: Dictionary = $Chapters.gear_origin if _return_chapters else _find_origin
			$Gear.present(_motion_view(answer.view), origin)
			if not _pair_trial.is_empty():
				$Gear.open_skill_sets(_pair_trial.address.preset)
				$Gear._sets.present_trial(answer.view)
				return
			if not _delayed_error.is_empty():
				$Gear.show_error(_delayed_error)
				_delayed_error = ""
			if _editing_set >= 0:
				_editing_set = -1
			elif former == "receipt" and not _comparison.is_empty():
				$Gear.open_skill_sets(0, true)
			elif _skill_return == "gear" and former == "progress" and _skill_goal.get("kind") != "equip":
				if _skill_goal.has("follow") and _skill_goal.kind == "save":
					var save: Dictionary = _skill_goal.follow.save
					_skill_goal.erase("follow")
					$Gear.review_save(answer.view, _skill_goal.hero_id, save)
				else:
					$Gear.open_skill_sets(int(_skill_goal.get("context", {}).get("preset", 0)))
		"fight":
			_ticket=answer.key
			$Fight.set_reduced_motion(_settings.reduced_motion or snapshot.get("reduced_motion", false) == true)
			$Fight.balance = {"gold": snapshot.gold, "metal": snapshot.metal}
			$Fight.live = snapshot.has("runs")
			var room := int(answer.view.get("run", {}).get("room", snapshot.room))
			$Fight.start(_bridge,room,answer.view,snapshot.equipment,muted)
			$Fight.refresh_live(snapshot)
		"bag":
			if former == "gear" and not _gear_bag_context.is_empty():
				$Bag.restore_context(_gear_bag_context)
				_gear_bag_context = {}
			$Bag.present(answer.view, _motion_view(snapshot))
		"trial":
			$Trial.present(_motion_view(answer.view))
		"journal":
			$Journal.present(answer.view,_journal_bookmark)
		_:
			_screens[next].present(answer.view)


func _cover() -> void:
	if is_instance_valid(_fade):
		_fade.kill()
	if _settings.reduced_motion or snapshot.get("reduced_motion",false) == true:
		_covering = false
		$Shade.hide()
		return
	if not $Shade.visible:
		$Shade.modulate.a=0.0
	$Shade.show()
	_covering=true
	_fade=create_tween()
	_fade.tween_property($Shade,"modulate:a",1.0,0.085*(1.0-$Shade.modulate.a)).set_trans(Tween.TRANS_SINE)


func _reveal() -> void:
	_covering=false
	if is_instance_valid(_fade):
		_fade.kill()
	_fade=create_tween()
	_fade.tween_property($Shade,"modulate:a",0.0,0.14).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_fade.tween_callback($Shade.hide)


func _sound(value: bool) -> void:
	_settings.set_muted(value)
	muted = _settings.muted
	$Home._mute.set_pressed_no_signal(muted)


func _battle_failed(text: String) -> void:
	_quit_after_save = false
	$Fight.stop()
	last_error=text
	_delayed_error=text
	_navigate("home")


func _blocked(text: String) -> void:
	_forge_payment = null
	if _collections != null: _collections.close()
	_land_copy = {}
	_reset_home_views()
	$Ambience.set_place("home")
	_quit_after_save = false
	if _covering:
		_reveal()
	last_error=text
	pending=""
	_leaving=""
	_desired_run = {}
	_after_settle = {}
	$Fight.stop()
	for screen in _screens.values():
		screen.visible=screen==$Home
	$Map.discard()
	_present_home({}, true)
	$Outdoors.show()
	$Home.set_busy(true)
	$Home.message(text,true)
	page="blocked"


func _quit() -> void:
	_land_copy = {}
	if _closing:
		return
	if _settings_origin != null:
		_settings.leave()
	if page == "fight" and pending.is_empty():
		$Fight.finish_if_settling()
		if page == "blocked":
			return
		if pending.is_empty():
			# Расчёт остановлен, но мост остаётся жив до подтверждения шага.
			_quit_after_save = true
			_leaving = ""
			$Fight.stop()
			_send({"op":"home"})
			return
	if not pending.is_empty():
		_quit_after_save = true
		_leaving = ""
		return
	if not _exit_saved and page not in ["saves", "blocked"] and not snapshot.get("storage_hold", false) and (_live_dirty or not snapshot.get("runs", []).is_empty()):
		_quit_after_save = true
		_leaving = ""
		_send({"op":"home"})
		return
	_closing=true
	_reset_home_views()
	_preferences.flush()
	$Fight.stop()
	_sound(true)
	_bridge=null
	await get_tree().create_timer(0.13).timeout
	get_tree().quit()
