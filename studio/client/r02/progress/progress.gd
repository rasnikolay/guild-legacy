extends Control

const UI := preload("res://studio/design/ui.gd")

const HeroPicker := preload("res://r02/hero_picker.gd")
var heroes := HeroPicker.new()

signal close_requested()
signal path_closed()
var _path := preload("res://r02/progress/path_panel.gd").new()
var _milestones := Button.new()
var _battle_button := UI.button("Боевой набор", "selected")
var _battle_set := preload("res://r02/progress/battle_set.gd").new()
var _battle_lesson := false
var _circle_button := UI.button("Круг гильдии", "normal")
var _circle := preload("guild_circle.gd").new()
var _circle_lesson := false
var _opening_circle := false
var _from_path := false
var _path_stale := false
signal choose_requested(key: String)

signal skill_requested(request: Dictionary)
signal travel(destination: String, goal: Dictionary)

const Skills := preload("res://r02/progress/skills.gd")

@onready var _buttons: Array[Button] = [%Option0, %Option1]
@onready var _effects: Array[Label] = [%Effect0, %Effect1]
@onready var _states: Array[Label] = [%State0, %State1]
@onready var _apply: Button = %Apply
@onready var _back: Button = %Back
@onready var _preview: Control = %Preview

var _options: Array[Dictionary] = []
var _selected := -1
var _pending := false
var _closing := false
var _back_text := "Назад"
var _transition: Tween
var _reveal := preload("res://studio/design/reveal.gd").new()
var _targets := preload("res://r02/progress/targets.gd").new()
var _search := Button.new()
var _prefer_focus := false
var _skills := Skills.new()
var _schools := preload("res://r02/progress/schools.gd").new()
var _school_origin := ""
var _school_hero := ""
var _full_book := false
var _lesson := preload("res://r02/progress/lesson.gd").new()
var _from_lesson := false
var _restore_drill := false
var _refresh_drill := {}
const Specialties := preload("res://r02/forge/specialties.gd")
const PairSteps := preload("res://r02/progress/pair_steps.gd")
var _pairs := Specialties.new()
var _from_sets := false
var _pair_return := {}
var _view := {}
var _account := {}
var _window: Window
var _saved_canvas: Vector2i
var _physical: Vector2i
var _refreshing := false
var _live_focus: Control
var _recheck := false


func _ready() -> void:
	_lesson.hide()
	add_child(_lesson)
	_lesson.requested.connect(skill_requested.emit)
	_lesson.closed.connect(_close)
	_lesson.details.connect(_open_details)
	_lesson.schools_requested.connect(_open_schools)
	_lesson.guild_requested.connect(_guild_entry)
	_lesson.battle_requested.connect(_open_battle)
	_lesson.circle_requested.connect(_open_circle)
	_lesson.tree.connect(_all_skills)
	_lesson.save_requested.connect(_skills.open_follow_up)
	heroes.mount($Page, Rect2(750, 22, 482, 50), "progress")
	heroes.requested.connect(_change_hero)
	$Page.add_child(_milestones)
	_milestones.text = "Рубежи"
	_milestones.pressed.connect(_open_path)
	_path.hide()
	add_child(_path)
	_path.heroes.requested.connect(skill_requested.emit)
	_path.refresh.connect(func(): skill_requested.emit({"op":"progress"}))
	_path.proceed.connect(_proceed)
	_path.closed.connect(_close_path)
	_targets.hide()
	add_child(_targets)
	_targets.travel.connect(_target_travel)
	_targets.closed.connect(_return_to_targets_button)
	$Page.add_child(_search)
	_search.text = "Цель набора"
	_search.pressed.connect(_open_targets)
	_skills.hide()
	add_child(_skills)
	_schools.hide()
	add_child(_schools)
	_schools.closed.connect(_close_schools)
	_schools.chosen.connect(_school_card)
	_schools.hero_requested.connect(_switch_school_hero)
	_pairs.hide()
	add_child(_pairs)
	_pairs.requested.connect(_pair_request)
	_pairs.closed.connect(_close_pairs)
	_pairs.search_requested.connect(_pair_search)
	_pairs.trial_requested.connect(func(trial):
		if _pairs.visible and not _pending and not _closing and not _path_stale and not _from_sets:
			travel.emit("pair_trial",trial))
	_pairs.alloy_requested.connect(_check_alloy)
	_pairs.sharpen_requested.connect(_pair_sharpen)
	_skills.pair_review.connect(_review_pair)
	_skills.pairs_requested.connect(open_pairs)
	_skills.closed.connect(_return_to_bonus)
	_skills.catalog_requested.connect(_open_catalog)
	_skills.drill_requested.connect(_open_drill)
	_skills.bonuses_requested.connect(_open_details)
	_skills.requested.connect(skill_requested.emit)
	_skills.travel.connect(travel.emit)
	%Skills.pressed.connect(_open_schools)
	for i in _buttons.size():
		_buttons[i].pressed.connect(_select.bind(i))
	$Page.add_child(_battle_button)
	_battle_button.pressed.connect(_open_battle)
	$Page.add_child(_circle_button)
	_circle_button.pressed.connect(_open_circle)
	$Page.mount(heroes, _search, _milestones, _battle_button, _circle_button)
	add_child(_circle)
	_circle.closed.connect(_return_from_circle)
	_circle.requested.connect(_submit_circle)
	_circle.visibility_changed.connect(_track_canvas)
	add_child(_battle_set)
	_battle_set.closed.connect(_return_from_battle)
	_battle_set.submitted.connect(_submit_battle)
	_battle_set.visibility_changed.connect(_track_canvas)
	%Cancel.pressed.connect(_discard)
	_apply.pressed.connect(_confirm)
	_back.pressed.connect(_close)
	visibility_changed.connect(_visibility_changed)
	resized.connect(_fit_sections)
	$Page.visibility_changed.connect(_track_canvas)
	_lesson.visibility_changed.connect(_track_canvas)
	_schools.visibility_changed.connect(_track_canvas)
	_skills.visibility_changed.connect(_track_canvas)
	for surface: Control in [$Page, _lesson, _skills, _schools, _battle_set, _circle]:
		surface.visibility_changed.connect(_enter_surface.bind(surface))
	tree_exiting.connect(_release_canvas)
	_track_canvas()
	_fit_sections()
	_set_view({})


func _still() -> bool:
	return _view.get("reduced_motion", false) == true or _account.get("reduced_motion", false) == true


func _enter_surface(surface: Control) -> void:
	if surface.is_visible_in_tree() and not _view.is_empty():
		_reveal.play(surface, _still())


func _track_canvas() -> void:
	var study := not _school_origin.is_empty() and not _full_book and is_visible_in_tree() and not _pairs.visible
	if not (study or _circle.is_visible_in_tree() or _battle_set.is_visible_in_tree() or $Page.is_visible_in_tree() or _lesson.is_visible_in_tree() or _schools.is_visible_in_tree()) or get_viewport() != get_window():
		_release_canvas()
		return
	if _window == null:
		_window = get_window()
		_saved_canvas = _window.content_scale_size
		set_process(true)
		# При Esc Godot ещё закрывает всплывающую подсказку книги.
		# Смена холста в этом же событии обновляла уже удалённое окно.
		for popup in _window.get_embedded_subwindows():
			if popup is PopupPanel:
				_physical = Vector2i.ZERO
				return
	_update_canvas()


func _release_canvas() -> void:
	set_process(false)
	if is_instance_valid(_window):
		var previous := _window
		_window = null
		previous.content_scale_size = _saved_canvas


func _process(_delta: float) -> void:
	# При расширении окна с полями Godot может не менять размер viewport.
	# В таком случае size_changed не приходит, хотя окно стало шире.
	if _window != null and _window.size != _physical:
		_update_canvas()


func _update_canvas() -> void:
	_physical = _window.size
	if _physical.y > 0:
		var width := clampi(roundi(720.0 * _physical.x / _physical.y), 740, 1280)
		if _window.content_scale_size != Vector2i(width, 720):
			_window.content_scale_size = Vector2i(width, 720)


func _fit_sections() -> void:
	if _lesson.is_visible_in_tree():
		_lesson.arrange()
	if _schools.is_visible_in_tree():
		_schools.arrange()
	for section in [_path, _targets, _skills]:
		section.pivot_offset = section.size / 2
		section.scale = Vector2.ONE * minf(1.0, minf(size.x / 1280, size.y / 720))
	if _skills.visible:
		_skills.arrange_study()


func present(view: Dictionary, account: Dictionary = {}, target := "", context := {}) -> void:
	if not is_node_ready():
		await ready
	if view.get("reduced_motion", false) == true or account.get("reduced_motion", false) == true:
		_reveal.stop()
	if (_opening_circle or _circle.visible) and view.get("circle") is Dictionary:
		_opening_circle = false
		if view.get("hero_id") == _view.get("hero_id") and view.circle.hero == view.hero_id \
				and account.get("campaign_id") == _account.get("campaign_id"):
			_view = view.duplicate()
			_view.erase("circle")
			_account = account
			_set_view(_view)
			$Page.hide()
			_lesson.hide()
			var data: Dictionary = view.circle.duplicate()
			data.hero_name = view.get("hero_name", "Герой")
			data.reduced_motion = _still()
			_circle.present(data)
			return
	_opening_circle = false
	if _circle.visible:
		_circle.leave()
	var after_battle: bool = _battle_set.visible and view.get("hero_id") == _view.get("hero_id") \
			and account.get("campaign_id") == _account.get("campaign_id")
	if _battle_set.visible:
		_battle_set.leave()
	var switched: bool = _schools.visible and not _school_hero.is_empty() and _school_hero == view.get("hero_id") \
			and _school_hero == account.get("hero_id") and account.get("campaign_id") == _account.get("campaign_id")
	if not _school_hero.is_empty():
		_schools.set_locked(false)
	_school_hero = ""
	var school_card := not _school_origin.is_empty() and _skills.visible and target == _skills.selected
	if school_card and not _skills._tree.visible and view.get("skill_offer") is Dictionary \
			and not _skills.matches_card(view, account):
		_skills.show_error("Герой или условия изменились. Обновите выбор.")
		return
	if not switched and (not school_card or view.get("hero_id") != _view.get("hero_id") or view.get("hero_id") != account.get("hero_id")):
		_school_origin = ""
	_schools.hide()
	# Подтверждение бонуса или смена героя обновляет открытую карточку и при входе по P.
	var reviewing: bool = ($Page.visible and _pending and target.is_empty()) or (after_battle and not _battle_lesson)
	var refresh := _refresh_drill
	_refresh_drill = {}
	if not refresh.is_empty():
		if refresh.hero == view.get("hero_id") and refresh.hero == account.get("hero_id"):
			target = refresh.id
		else:
			target = ""
			refresh = {}
	if _pairs.visible and (view.get("hero_id") != _view.get("hero_id") or view.get("hero_id") != account.get("hero_id")):
		_pairs.hide()
		_from_sets = false
		target = ""
		view = view.duplicate()
		view.erase("skill_offer")
		view.message = "Герой изменился. Откройте набор заново."
	var hall := _skills.visible and _skills._tree.visible
	if hall and (_view.get("hero_id") != view.get("hero_id") or account.get("hero_id") != view.get("hero_id")):
		hall = false
		_skills._reviewed = {}
		_skills._restore_controls()
		target = ""
		view = view.duplicate()
		view.erase("skill_offer")
		view.message = "Герой изменился. Проверьте условия заново."
	var direct := _skills._direct
	if context.has("guild_hero"):
		hall = context.guild_hero == view.get("hero_id") and context.guild_hero == account.get("hero_id")
		direct = context.get("direct_entry",false)
		_from_lesson = hall and direct
		if not hall:
			target = ""
	var training_entry := not hall and target == "training" and not _skills.visible
	_prefer_focus = target.is_empty() and not _pairs.visible
	if _prefer_focus:
		_skills.selected = "training"
	if view.get("hero_id") != _view.get("hero_id"):
		_restore_drill = false
	if view.get("hero_id") != _view.get("hero_id") or not _skills.visible:
		_from_path = false
	_path.hide()
	_path_stale = false
	if view.has("pair_steps"):
		view = view.duplicate()
		if not PairSteps.available(view,account):
			view.erase("pair_steps")
		elif (not view.pair_steps.choices.is_empty() and view.get("follow_up") is Dictionary
				and view.follow_up.get("research_id") == "pair_study" and view.follow_up.get("hero_id") == view.hero_id):
			view.follow_up = view.follow_up.duplicate()
			view.follow_up.reason = "Связки наборов · выберите вещь для проверки заточки со сплавом."
	_view = view
	_account = account
	_targets.hide()
	_skills.hide()
	$Page.show()
	_set_view(view)
	if switched:
		if _lesson.schools_enabled:
			$Page.hide()
			_schools.present(view, account, _schools.selected, _schools.detailed)
			return
		_school_origin = ""
	_pairs.trial_home = {} if _from_sets else account
	if context.has("trial_return"):
		var preset: int = context.trial_return.preset
		open_pairs(preset,true)
		_pairs._pick_set(preset)
		_pairs.restore_part("")
		return
	if context.has("alloy_return") and view.has("pair_steps"):
		var trip: Dictionary = context.alloy_return
		open_pairs(int(view.pair_steps.preset), not trip.from_sets)
		_pairs.restore_part(trip.id)
		return
	if _pairs.visible and Specialties.available(view):
		$Page.hide()
		_pairs.present(view, false, "К наборам" if _from_sets else "К умениям")
		return
	_pairs.hide()
	if not reviewing and _school_origin.is_empty() and (target.is_empty() or training_entry or view.has("founder_line")) and %Skills.visible and _lesson.present(view,account,training_entry):
		_stop_transition()
		$Page.hide()
		_from_lesson = false
		if after_battle and _lesson._battle.visible:
			_lesson._battle.grab_focus()
		return
	if _school_origin == "lesson":
		_lesson.hide()
	else:
		_lesson.clear()
	if after_battle and _battle_button.visible and not _battle_button.disabled:
		_battle_button.grab_focus()
		return
	if target == "personal" and _milestones.visible:
		_open_path()
	elif target == "targets" and _search.visible:
		_open_targets(context)
	elif not target.is_empty() and %Skills.visible:
		if target == "current":
			target = "training"
			if view.skills.training:
				target = str(view.skills.secondary)
				if target.is_empty():
					target = "sweep"
		_skills.selected = target
		_open_skills()
		if not refresh.is_empty() and _skills.selected == refresh.id and not view.get("skill_offer") is Dictionary:
			_open_drill()
		elif hall and _skills.selected == target and _skills._actions.get(target,{}).get("category") == "guild":
			if not (view.get("follow_up") is Dictionary and view.follow_up.get("research_id") == target
					and view.follow_up.get("hero_id") == view.hero_id and _skills._actions[target].selected):
				if context.has("group_index") and _skills._tracking and preload("res://r02/progress/research.gd").has_pair(_skills._focus,target):
					_skills._direct = direct
					_skills._show_card(target,int(context.group_index))
				else:
					_skills._open_tree(direct,view.get("message",""))
					if (context.get("check_price",false) and _skills._tree.is_visible_in_tree()
							and _skills._tree._current == target and _skills._tree._kind == "skill_preview"):
						_skills._tree._activate()


func _open_circle() -> void:
	if _pending or _refreshing or _closing or _path_stale or _wrong_hero():
		return
	_circle_lesson = _lesson.is_visible_in_tree()
	var source: Button = _lesson._circle if _circle_lesson else _circle_button
	if not source.is_visible_in_tree() or source.disabled:
		return
	_stop_transition()
	_opening_circle = true
	_pending = true
	skill_requested.emit({"op":"guild_circle"})


func _submit_circle(command: Dictionary) -> void:
	if not _circle.is_visible_in_tree() or _pending:
		return
	if _wrong_hero() or _path_stale or _closing:
		_circle.show_error("Откройте развитие заново.")
		return
	_pending = true
	skill_requested.emit(command)


func _return_from_circle() -> void:
	_circle.leave()
	_pending = false
	if _circle_lesson and _lesson.present(_view, _account):
		_lesson.arrange()
		_lesson._circle.grab_focus()
	else:
		$Page.show()
		_circle_button.grab_focus()


func _open_battle() -> void:
	if _battle_button.disabled or not _battle_button.visible or _refreshing or _battle_set.visible:
		return
	_battle_lesson = _lesson.is_visible_in_tree()
	if _battle_lesson:
		if not _lesson._battle.visible or _lesson._battle.disabled:
			return
	elif not $Page.is_visible_in_tree():
		return
	_stop_transition()
	var book: Dictionary = _view.battle_set.duplicate()
	book.reduced_motion = _still()
	_battle_set.present(book)
	$Page.hide()
	_lesson.hide()


func _return_from_battle() -> void:
	if _battle_lesson:
		_lesson.show()
		_lesson.arrange()
		_lesson._battle.grab_focus()
	else:
		$Page.show()
		_battle_button.grab_focus()


func _submit_battle(slots: Array) -> void:
	if not _battle_set.is_visible_in_tree() or _pending:
		return
	if _wrong_hero() or _path_stale or _closing:
		_battle_set.show_error("Состав изменился. Откройте развитие заново.")
		return
	_pending = true
	skill_requested.emit({"op":"battle_set", "key":_view.battle_set.key, "slots":slots})


func _guild_entry() -> void:
	if not _lesson._guild.is_visible_in_tree() or _lesson._guild.disabled:
		return
	var initial: String = _view.focus.id if _view.get("focus") is Dictionary else "training"
	_all_skills(initial)
	_skills._open_tree(true)


func _open_drill() -> void:
	if not _skills._drill_link.is_visible_in_tree() or _skills._drill_link.disabled or _skills._pending:
		return
	if _path_stale:
		_refresh_drill = {"hero":_view.hero_id,"id":_skills.selected}
		_skills._send({"op":"progress"})
		return
	if _lesson.present(_view, _account):
		_skills.hide()
		_lesson.open_drill(_skills.selected)


func open_hero() -> void:
	# С клавиши P к характеристикам приходят напрямую. Esc не должен вести через урок.
	if not shortcut_available() or $Page.visible:
		return
	_schools.hide()
	_open_details()
	_from_lesson = false


func _open_details() -> void:
	_school_origin = ""
	_restore_drill = _lesson._studying
	$Page.show()
	_lesson.clear()
	_from_lesson = true
	_focus_first()


func _all_skills(id: String) -> void:
	_restore_drill = _lesson._studying and _lesson._return_skill.is_empty()
	_lesson.clear()
	_from_lesson = true
	_prefer_focus = false
	_skills.selected = id
	_open_skills()


func _return_to_lesson() -> bool:
	if not _from_lesson or not _lesson.present(_view,_account):
		return false
	_from_lesson = false
	$Page.hide()
	if _path_stale:
		_lesson.invalidate()
	elif _restore_drill:
		_lesson.open_drill()
	_restore_drill = false
	return true


func _review_pair(preset: int, id: String) -> void:
	var index := preload("res://r02/progress/follow_up.gd").choice(_view.get("pairs", []), preset, id)
	if index < 0 or not Specialties.available(_view) or _account.get("hero_id") != _view.get("hero_id"):
		show_error("Условия изменились. Обновите выбор.")
		return
	_from_sets = false
	_skills.hide()
	_pairs.present(_view, true, "К умениям", preset)
	_pairs._pick(index)
	_pairs._submit()


func open_pairs(preset := -1, return_to_skills := false) -> void:
	_from_sets = preset >= 0 and not return_to_skills
	_pairs.trial_home = {} if _from_sets or _path_stale else _account
	if not Specialties.available(_view):
		_close_pairs()
		return
	$Page.hide()
	_skills.hide()
	var steps: Dictionary = _view.get("pair_steps",{})
	var offered: bool = not steps.is_empty() and (preset == steps.preset or (preset < 0 and not steps.choices.is_empty()))
	if offered:
		preset = int(steps.preset)
	_pairs.present(_view, true, "К наборам" if _from_sets else "К умениям", maxi(0, preset))
	if offered:
		_pairs._pick(PairSteps.index_of(_view.pairs[preset],steps))


func _close_pairs() -> void:
	if _from_sets:
		skill_requested.emit({"op":"gear"})
	else:
		_open_skills()
		_skills.pairs_button.grab_focus()


func _change_hero(request: Dictionary) -> void:
	if _pending or _closing:
		return
	_pending = true
	_refresh()
	skill_requested.emit(request)


func current_skill() -> String:
	if _path.visible:
		return "personal"
	return _skills.selected if _skills.visible else ""


func _open_path() -> void:
	_stop_transition()
	$Page.hide()
	_path.present(_view, _account)
	if _path_stale:
		invalidate_path()


func review_practice(id: String) -> void:
	if (_skills.is_visible_in_tree() and _skills.selected == id and not _path_stale
			and _skills._offer.is_empty() and not _skills._preview.disabled):
		_skills._review()


func resume_path(hero: String, id: String, expected: String) -> void:
	if not _path.visible or _view.hero_id != hero or _path._step.get("path_id") != id:
		show_error("Путь изменился. Обновите развитие героя.")
		return
	var path := preload("res://r02/progress/personal.gd").return_path(_view, id)
	var step: Dictionary = path.get("return_step", {})
	if expected.is_empty() or step.get("status") != "ready" or step.kind != "skill" or step.action_id != expected:
		return
	if _path._go.disabled or _path._step.kind != "skill" or _path._step.id != expected:
		return
	for action in _view.skills.actions:
		if action.id == expected and action.get("available", false) and not action.key.is_empty():
			_proceed(_path._step)
			return


func _close_path() -> void:
	_path.hide()
	$Page.show()
	_milestones.grab_focus()
	path_closed.emit()


func shortcut_available() -> bool:
	if not is_visible_in_tree() or _pending or _closing or _refreshing or _path_stale or _wrong_hero() \
			or _selected >= 0 or not get_window().get_embedded_subwindows().is_empty():
		return false
	var focused := get_viewport().gui_get_focus_owner()
	if focused is LineEdit or focused is TextEdit or _view.get("skill_offer") is Dictionary:
		return false
	if _lesson._pending or _lesson._stale or _lesson._studying or not _lesson._offer.is_empty():
		return false
	return $Page.is_visible_in_tree() or _lesson.is_visible_in_tree() or (_schools.is_visible_in_tree() and not _schools.detailed)


func can_refresh_live() -> bool:
	# У рубежей, дерева гильдии и связанных наборов собственный порядок отмены.
	if not is_visible_in_tree() or _closing or _refreshing or _from_path or _path_stale \
			or _pairs.visible or _path.visible or _targets.visible or not _lesson.schools_enabled:
		return false
	if _skills.visible:
		return not _skills._tree.visible and _skills._group_origin.is_empty() and _skills.selected not in Skills.REACTIONS
	return _schools.visible or _lesson.visible or $Page.visible


func begin_refresh() -> void:
	_refreshing = true
	_live_focus = get_viewport().gui_get_focus_owner()
	_recheck = (_skills.visible and (_skills._pending or not _skills._offer.is_empty())) \
		or (_lesson.visible and (_lesson._pending or not _lesson._offer.is_empty()))
	_view.erase("skill_offer")
	_lock_choice()


func _lock_choice() -> void:
	_pending = true
	_refresh()
	if _skills.visible:
		_skills.begin_refresh()
	elif _lesson.visible:
		_lesson._pending = true
		_lesson._offer = {}
		_lesson._render("Обновляем условия…")
	elif _schools.visible:
		_schools.set_locked(true)


func refresh_live(home: Dictionary, view: Dictionary) -> void:
	if not _refreshing or not is_visible_in_tree() or _closing:
		return
	var focused := get_viewport().gui_get_focus_owner()
	if focused == null:
		focused = _live_focus
	var target: String = _schools.selected if _schools.visible else (_skills.selected if _skills.visible else "")
	if not _same_choice(home, view, target):
		show_error("Герой или действие изменились. Откройте развитие заново.")
		return
	_refreshing = false
	_live_focus = null
	_schools.set_locked(false)
	var draft: String = _options[_selected].effect if _selected >= 0 else ""
	var scroll: float = _schools._detail.get_v_scroll_bar().value
	_account = home
	_view = view.duplicate()
	_view.erase("skill_offer")
	if _recheck:
		_view.message = "Условия обновлены. Проверьте выбор заново."
	heroes.present(home)
	_set_view(_view)
	# Черновик героя может быть и под открытой школой. Ключ приходит новый.
	if not draft.is_empty():
		for i in _options.size():
			if _options[i].effect == draft and not _buttons[i].disabled:
				_selected = i
				_refresh()
				break
	if _schools.visible:
		_schools.present(_view, home, target, _schools.detailed)
		_schools.set_locked(false, _selected >= 0)
		_schools._detail.get_v_scroll_bar().value = scroll
	elif _skills.visible:
		_skills.refresh_live(home, _view)
		if _recheck and not _skills._preview.disabled and (not is_instance_valid(focused) or focused == _skills._commit):
			focused = _skills._preview
	elif _lesson.visible:
		_lesson.present(_view,home)
	if is_instance_valid(focused) and focused.is_visible_in_tree() and not (focused is BaseButton and focused.disabled):
		focused.grab_focus()


func _same_choice(home: Dictionary, view: Dictionary, target: String) -> bool:
	var id: String = _view.get("hero_id","")
	if id.is_empty() or home.get("campaign_id") != _account.get("campaign_id") \
			or home.get("hero_id") != id or view.get("hero_id") != id \
			or not home.get("heroes") is Array or not home.heroes.any(func(h): return h.id == id) \
			or not view.get("skills") is Dictionary or not view.skills.get("actions") is Array:
		return false
	if _schools.visible and (not view.skills.get("schools") is Array or not view.skills.schools.any(
			func(group): return group.study == target or target in group.items)):
		return false
	return target.is_empty() or view.skills.actions.any(func(a): return a.id == target and not Skills.category_for(view,a).is_empty())


func invalidate_path() -> bool:
	if _circle.visible:
		_return_from_circle()
	if _battle_set.visible:
		_battle_set.leave()
		_pending = false
		_return_from_battle()
	if _schools.visible:
		_close_schools()
	_school_origin = ""
	_lesson.invalidate()
	_path_stale = true
	_selected = -1
	_message("Состав изменился. Откройте развитие заново.", UI.WARN)
	_refresh()
	if $Page.is_visible_in_tree():
		_back.grab_focus()
	_pairs.trial_home = {}
	if _pairs.visible and _pairs._sets[_pairs._preset].get("can_try",false):
		_pairs._render("Состав изменился. Откройте связку заново.")
		_pairs._back.grab_focus()
	_view.erase("follow_up")
	if _view.erase("pair_steps") and _pairs.visible and not _pairs._ids.is_empty():
		_pairs._render("Казна или состав изменились. Откройте связку заново.")
		_pairs._back.grab_focus()
	_skills._anchor = ""
	_skills._drill_link.tooltip_text = "Сначала обновим условия для этого героя"
	var hall := _skills.visible and (_skills._tree.visible or not _skills._group_origin.is_empty() or not _skills._offer.is_empty()
		or _skills.selected in ["defense","reaction_defense","reaction_none"])
	if hall:
		_view.erase("skill_offer")
		_skills.show_error("Казна или состав изменились. Обновите условия.")
	_skills._follow.hide()
	if _pairs.visible and not _pairs._linked.is_empty():
		_pairs._linked = {}
		_pairs._apply.disabled = true
		_pairs._detail.text = "Казна или состав изменились. Откройте связку заново."
		_pairs._back.grab_focus()
	if _path.visible:
		_path.invalidate("Завершён зал. Обновите расчёт, чтобы учесть изменения.")
	return hall or _pairs.visible


func path_choices() -> Dictionary:
	return _path.choices


func _proceed(step: Dictionary) -> void:
	if step.kind == "skill":
		_path.hide()
		_from_path = true
		_prefer_focus = false
		_skills.selected = step.id
		_open_skills()
		return
	var goal := {"id":"personal", "selected":true, "title":step.title + " · " + _view.hero_name,
		"path_id":step.path_id, "path_gear":_view.get("path_gear_enabled", false),
		"hero_id":_view.hero_id, "kind":step.kind, "item_id":step.item_id, "context":{"preset":step.get("preset", 0)}}
	if step.kind == "find":
		var source: Dictionary = step.source if step.get("source") is Dictionary else {}
		goal.source_route = source.get("route_id", 0)
		goal.source_difficulty = source.get("difficulty", 0)
	if step.kind in ["find", "train"]:
		travel.emit("map", goal)
	elif step.kind == "salvage":
		travel.emit("salvage", goal)
	elif step.kind in ["sharpen", "specialize"]:
		travel.emit("forge", goal)
	else:
		travel.emit("gear", goal)


func _pair_request(request: Dictionary) -> void:
	if _path_stale and request.op != "progress":
		_pairs.show_error("Состав изменился. Проверьте набор заново.")
		return
	skill_requested.emit(request)


func _check_alloy(id: String) -> void:
	if not _pairs.visible or _closing or _pending or _path_stale or id not in _pairs._ids:
		return
	if not PairSteps.available(_view,_account) or PairSteps.choice(_view.pair_steps,id).is_empty():
		invalidate_path()
		return
	travel.emit("pair_step",{"id":id,"steps":_view.pair_steps.duplicate(true),"from_sets":_from_sets,
		"gold":_account.gold,"metal":_account.metal})


func _pair_sharpen(item_id: String) -> void:
	if not _pairs.visible or _closing or _pending or _pairs._linked.is_empty():
		return
	var origin := _pairs._linked.duplicate()
	if _path_stale or origin.hero != _account.get("hero_id") or origin.hero != _view.get("hero_id"):
		_pairs.show_error("Состав изменился. Проверьте набор заново.")
		return
	origin.erase("issued")
	travel.emit("forge",{"id":"targets","title":"Заточка","item_id":item_id,"hero_id":origin.hero,
		"revision":_account.revision,"selected":true,"context":{"pair_origin":origin,
			"preset":origin.preset,"slot":origin.slot}})


func _pair_search(preset: int, id: String, slot: int) -> void:
	if not _pairs.visible or not _search.visible or _closing or _pending:
		return
	if _path_stale or _view.hero_id != _account.get("hero_id"):
		_pairs.show_error("Состав изменился. Проверьте набор заново.")
		return
	_pairs.hide()
	_open_targets({"preset":preset,"slot":slot,"pair_origin":{
		"hero":_view.hero_id,"preset":preset,"id":id,"slot":slot,"name":_view.pairs[preset].name,
		"from_sets":_from_sets,"from_lesson":_from_lesson}})


func _target_travel(destination: String, goal: Dictionary) -> void:
	if not _pair_return.is_empty():
		if _path_stale or _pair_return.hero != _account.get("hero_id") or goal.context.get("hero_id") != _pair_return.hero:
			_targets.show_error("Условия изменились. Вернитесь к наборам.")
			return
		if goal.context.preset == _pair_return.preset and goal.context.slot == _pair_return.slot:
			goal.context = goal.context.duplicate()
			goal.context.pair_origin = _pair_return
	travel.emit(destination,goal)


func _open_targets(context := {}) -> void:
	if _pending or _closing:
		return
	_stop_transition()
	$Page.hide()
	_pair_return = context.get("pair_origin",{})
	if not _pair_return.is_empty() and (_pair_return.hero != _account.get("hero_id") or _pair_return.hero != _view.get("hero_id")):
		_pair_return = {}
		$Page.show()
		_message("Герой изменился. Выберите набор заново.", UI.WARN)
		_search.grab_focus()
		return
	if _pair_return.has("linked_id"):
		_return_to_targets_button()
		return
	_targets.present(_view, _account, context)
	_targets._back.text = "К связкам   Esc" if not _pair_return.is_empty() else "К развитию   Esc"


func _open_schools() -> void:
	if _pending or _closing or _schools.visible or not %Skills.visible:
		return
	if _lesson.visible:
		if not _lesson._schools.visible or _lesson._schools.disabled:
			return
	elif not $Page.visible:
		return
	if not _lesson.schools_enabled:
		_open_skills()
		return
	if _path_stale:
		return
	_school_origin = "lesson" if _lesson.visible else "hero"
	_stop_transition()
	_schools.present(_view, _account)
	_schools.set_locked(false, _selected >= 0)
	_lesson.hide()
	$Page.hide()


func _switch_school_hero(id: String) -> void:
	if not _schools.visible or _pending or _closing or _path_stale or _selected >= 0 or id == _view.hero_id:
		return
	_school_hero = id
	_schools.set_locked(true, false, true)
	_change_hero({"op":"select_hero", "id":id, "page":"progress"})


func _school_card(id: String) -> void:
	if not _schools.visible or not _schools.detailed or _path_stale or _pending or _closing or id != _schools.selected:
		return
	_full_book = false
	_schools.hide()
	_prefer_focus = false
	_skills.selected = id
	_open_skills()
	if _skills.selected == id and not _skills._preview.disabled:
		_skills._preview.grab_focus()


func _close_schools() -> void:
	var lesson := _school_origin == "lesson"
	_school_origin = ""
	# Без нового ответа книги достаточно вернуть прежнюю примерку.
	if lesson and (is_same(_lesson._view, _view) or _lesson.present(_view, _account)):
		_lesson.show()
		_lesson.arrange()
		_lesson._schools.grab_focus()
	else:
		$Page.show()
		%Skills.grab_focus()
	_schools.hide()
	if _refreshing:
		_live_focus = get_viewport().gui_get_focus_owner()
		_lock_choice()


func _open_catalog() -> void:
	if not _skills.visible or _skills._pending or not _skills._offer.is_empty() or _path_stale:
		return
	_full_book = true
	_track_canvas()
	_open_skills()


func _open_skills() -> void:
	if _pending or _closing or not %Skills.visible:
		return
	_stop_transition()
	$Page.hide()
	if _view.get("focus_enabled", false) and _skills.selected == "training" and _view.get("focus") is Dictionary and not _view.get("skill_offer") is Dictionary and _prefer_focus:
		_skills.selected = _view.focus.id
	_prefer_focus = false
	var schools := _returns_to_schools()
	var destination := "К школам" if schools else ("К рубежам" if _from_path and _milestones.visible else "К развитию")
	_skills.present(_view, _account, _skills.selected, destination, schools and not _full_book)
	_fit_sections()


func _return_to_targets_button() -> void:
	var origin := _pair_return
	_pair_return = {}
	if (not origin.is_empty() and Specialties.available(_view) and origin.hero == _view.hero_id
			and origin.hero == _account.get("hero_id") and _view.pairs[origin.preset].preset == origin.preset):
		var choices: Array = _view.pairs[origin.preset].choices
		for i in choices.size():
			if choices[i].id == origin.id:
				if origin.has("linked_id") and not Specialties.linked(_view.pairs[origin.preset],choices[i],origin):
					_message("Состав набора изменился. Проверьте его заново.", UI.WARN)
					break
				_from_sets = origin.from_sets
				_from_lesson = origin.get("from_lesson",false)
				_pairs.present(_view,true,"К наборам" if _from_sets else "К умениям",origin.preset)
				_pairs._pick(i,origin if origin.has("issued") else {})
				if _path_stale:
					_pairs.show_error("Обновляем состав и условия.")
				elif origin.has("issued") and not _pairs._apply.disabled:
					_pairs._apply.grab_focus()
				else:
					_pairs._choices[i].grab_focus()
				return
	$Page.show()
	_search.grab_focus()


func _returns_to_schools() -> bool:
	return not _school_origin.is_empty() and _lesson.schools_enabled and not _path_stale


func _return_to_bonus() -> void:
	if _returns_to_schools():
		_schools.present(_view, _account, _skills.selected, true)
		_schools.set_locked(false, _selected >= 0)
		return
	_school_origin = ""
	if _from_path and _milestones.visible:
		_from_path = false
		_open_path()
		return
	if _return_to_lesson():
		if _skills._direct and _lesson._guild.visible and not _lesson._guild.disabled:
			_lesson._guild.grab_focus()
		return
	$Page.show()
	%Skills.grab_focus()


func _set_view(view: Dictionary) -> void:
	_stop_transition()
	_pending = false
	_closing = false
	_selected = -1
	_fill(%HeroLevel, "Уровень %s" % view.get("hero_level", "—"))
	_fill(%HeroName, str(view.get("hero_name", "Основатель")))
	_fill(%Experience, "Опыт  %s" % view.get("experience", "—"))
	_fill(%GuildLevel, "Гильдия   ·   Уровень %s" % view.get("guild_level", "—"))
	_fill(%GuildName, str(view.get("guild_name", "Гильдия")))
	_fill(%Fame, "Слава  %s" % view.get("fame", "—"))
	var lines := PackedStringArray()
	var unlocks: Variant = view.get("unlocks", [])
	if unlocks is Array or unlocks is PackedStringArray:
		for entry in unlocks:
			if entry is String and not entry.strip_edges().is_empty():
				lines.append(entry)
	if view.get("circle_enabled", false) and lines.is_empty():
		lines.append("Круг гильдии")
	%OpenTitle.text = "Открыто" if not lines.is_empty() else "Пока нет открытых возможностей"
	_fill(%Unlocks, "\n".join(lines))
	_fill(%Hint, str(view.get("hint", "")))
	var current := str(view.get("current", ""))
	_fill(%Current, "Без бонуса" if current.is_empty() else current)
	_search.visible = view.get("targets_enabled", false) and not view.get("loadouts", []).is_empty()
	%Skills.visible = view.has("skills") and _account.has("gold") and _account.has("metal")
	_lesson.schools_enabled = %Skills.visible and _schools.configure(view, _account)
	%Skills.text = "Школы" if _lesson.schools_enabled else "Умения"
	_circle_button.visible = view.get("circle_enabled",false)
	_circle_button.tooltip_text = "Усиления для гильдии · Очков %d" % int(view.get("circle_points",0))
	_battle_button.visible = view.get("battle_set") is Dictionary and view.battle_set.get("hero") == view.get("hero_id")
	_milestones.visible = view.get("path") is Dictionary and view.path.hero_id == view.get("hero_id")
	_read_options(view.get("options", []))
	%Inactive.visible = _options.is_empty()
	_preview.visible = not _options.is_empty()
	_apply.visible = not _options.is_empty()
	%Cancel.visible = _apply.visible
	_back_text = "Позже" if current.is_empty() and not _options.is_empty() else "Назад"
	_message("Герой изменился. Откройте развитие заново." if _wrong_hero() else "", UI.WARN)
	_refresh()
	$Page.present(view, _account)
	_focus_first()


func show_error(text: String) -> void:
	_opening_circle = false
	if _circle.visible:
		_pending = false
		_circle.show_error(text)
		return
	if _battle_set.visible:
		_pending = false
		_battle_set.show_error(text)
		return
	if not _school_hero.is_empty():
		_school_hero = ""
		_schools.set_locked(false)
		_pending = false
		_close_schools()
	_refresh_drill = {}
	if _refreshing:
		_refreshing = false
		_live_focus = null
		_pending = false
		_schools.set_locked(false)
		if _schools.visible:
			_close_schools()
		_path_stale = true
		_selected = -1
	if _lesson.visible:
		_view.erase("skill_offer")
		_lesson.show_error(text)
		return
	if _path.visible:
		_path.invalidate(text)
		return
	if _pairs.visible:
		_pairs.show_error(text)
		return
	if _targets.visible:
		_targets.show_error(text)
		return
	if _skills.visible:
		_view.erase("skill_offer")
		_skills.show_error(text)
		return
	if not is_node_ready():
		await ready
	_stop_transition()
	_pending = false
	_closing = false
	_message(text if not text.is_empty() else "Не удалось подтвердить выбор.", UI.WARN)
	_refresh()
	_focus_first()


func _read_options(entries: Variant) -> void:
	_options.clear()
	if not entries is Array:
		return
	for entry in entries:
		if _options.size() == _buttons.size():
			break
		if not entry is Dictionary:
			continue
		var key: Variant = entry.get("key")
		var effect: Variant = entry.get("effect")
		if not key is String or key.is_empty() or not effect is String or effect.is_empty():
			continue
		var active: Variant = entry.get("active", false)
		var enabled: Variant = entry.get("enabled", false)
		_options.append({
			"key": key,
			"effect": effect,
			"active": active is bool and active,
			"enabled": enabled is bool and enabled,
		})


func _refresh() -> void:
	var active_index := -1
	var blocked := _pending or _closing or _path_stale or _wrong_hero()
	for i in _buttons.size():
		var button := _buttons[i]
		button.visible = i < _options.size()
		button.set_pressed_no_signal(i == _selected)
		if not button.visible:
			button.disabled = true
			button.tooltip_text = ""
			_effects[i].text = ""
			_states[i].text = ""
			continue
		var option := _options[i]
		button.disabled = blocked or option.active or not option.enabled
		button.mouse_default_cursor_shape = CURSOR_ARROW if button.disabled else CURSOR_POINTING_HAND
		_effects[i].text = option.effect
		button.tooltip_text = option.effect
		if option.active:
			active_index = i
			_states[i].text = "Действует"
		elif i == _selected:
			_states[i].text = "Выбрано"
		elif button.disabled:
			_states[i].text = "Недоступно"
		else:
			_states[i].text = "Сравнить"
		button.accessibility_name = option.effect + ". " + _states[i].text
		button.modulate = Color(0.7, 0.76, 0.8) if button.disabled and not option.active else Color.WHITE
	_fill(%Next, _options[_selected].effect if _selected >= 0 else "—")
	$Page.comparison(_selected, not _view.get("current", "").is_empty(), active_index)
	%Cancel.disabled = blocked or _selected < 0
	_apply.disabled = blocked or _selected < 0 or _buttons[_selected].disabled
	_apply.mouse_default_cursor_shape = CURSOR_ARROW if _apply.disabled else CURSOR_POINTING_HAND
	_back.text = "Закрыть" if _pending else _back_text
	_back.disabled = _closing
	_milestones.disabled = _pending or _closing
	_circle_button.disabled = blocked or _selected >= 0 or _view.get("skill_offer") is Dictionary
	_battle_button.disabled = _pending or _closing or _path_stale or _wrong_hero() or _view.get("skill_offer") is Dictionary
	heroes.disabled = _pending or _closing
	_search.disabled = _pending or _closing
	%Skills.disabled = _pending or _closing or (_lesson.schools_enabled and _path_stale)
	_link_focus()


func _link_focus() -> void:
	var order: Array[Button] = []
	for button in [_buttons[0], _buttons[1], _apply, %Cancel, %Skills, _search, _milestones, heroes, _battle_button, _circle_button, _back]:
		if button.visible and not button.disabled:
			order.append(button)
	if order.is_empty():
		%Help.text = ""
		return
	if order.size() == 1:
		%Help.text = "Esc   " + _back.text
	else:
		%Help.text = "Tab   Переход       Enter   Действие       Esc   Назад"
	for i in order.size():
		var button := order[i]
		button.focus_previous = button.get_path_to(order[i - 1])
		button.focus_next = button.get_path_to(order[(i + 1) % order.size()])
		button.focus_neighbor_left = button.focus_previous
		button.focus_neighbor_right = button.focus_next
		button.focus_neighbor_top = button.focus_previous
		button.focus_neighbor_bottom = button.focus_next


func _focus_first() -> void:
	if not is_visible_in_tree() or _closing:
		return
	if _lesson.visible:
		_lesson.focus_first()
		return
	if not $Page.is_visible_in_tree():
		return
	if not _apply.disabled:
		_apply.grab_focus()
		return
	for button in _buttons:
		if button.visible and not button.disabled:
			button.grab_focus()
			return
	_back.grab_focus()


func _select(index: int) -> void:
	if _pending or _closing or index >= _options.size() or _buttons[index].disabled:
		return
	_stop_transition()
	_selected = index
	_message("")
	_refresh()
	_apply.grab_focus()
	if _still(): return
	_preview.modulate.a = 0.48
	_transition = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_transition.tween_property(_preview, "modulate:a", 1.0, 0.14)


func _discard() -> void:
	if _pending or _closing or _selected < 0:
		return
	var index := _selected
	_stop_transition()
	_selected = -1
	_message("")
	_refresh()
	if $Page.is_visible_in_tree():
		_buttons[index].grab_focus()


func _wrong_hero() -> bool:
	return _account.has("hero_id") and _account.hero_id != _view.get("hero_id")


func _confirm() -> void:
	if _pending or _closing or _path_stale or _wrong_hero() or _selected < 0 or _apply.disabled:
		return
	var key: String = _options[_selected].key
	_stop_transition()
	_pending = true
	_message("Ждём подтверждения…", UI.GOLD)
	_refresh()
	_back.grab_focus()
	choose_requested.emit(key)


func _close() -> void:
	if _closing:
		return
	if _return_to_lesson():
		_discard()
		if _lesson._other.visible and not _lesson._other.disabled and not _lesson._studying:
			_lesson._other.grab_focus()
		return
	_closing = true
	_stop_transition()
	_refresh()
	close_requested.emit()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventKey:
		return
	if _circle.visible:
		if event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			_circle.cancel()
		return
	if _battle_set.visible:
		if event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			_battle_set.cancel()
		return
	if _refreshing and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_pending = false
		if _skills.visible:
			_skills._pending = false
			_skills.leave()
		elif _schools.visible:
			_schools.leave()
			if _schools.visible:
				_pending = true
			return
		elif _lesson.visible:
			_lesson._pending = false
			_lesson.leave()
		else:
			_close()
		_live_focus = get_viewport().gui_get_focus_owner()
		_recheck = false
		if not _closing:
			_lock_choice()
		return
	if _schools.visible:
		if event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			if _school_hero.is_empty():
				_schools.leave()
		return
	if _lesson.visible:
		if not _lesson.heroes.has_menu_input(event) and event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			_lesson.leave()
		return
	if _path.visible:
		if _path.selector.get_popup().visible:
			return
		if not _path.heroes.has_menu_input(event) and event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			_close_path()
		return
	if _pairs.visible:
		if event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			_pairs.leave()
		return
	if _targets.visible:
		if _targets.menu_open():
			return
		if event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			_targets.leave()
		return
	if _skills.visible:
		if _skills.heroes.has_menu_input(event):
			return
		if event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			_skills.leave()
		return
	if heroes.has_menu_input(event):
		return
	if event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if event.pressed and not event.echo:
			if _selected >= 0 and not _pending:
				_discard()
			else:
				_close()
		return
	if event.keycode != KEY_ENTER and event.keycode != KEY_KP_ENTER:
		return
	var owner_control := get_viewport().gui_get_focus_owner()
	if owner_control == null or not is_ancestor_of(owner_control):
		return
	get_viewport().set_input_as_handled()
	if not event.pressed or event.echo or _pending or _closing:
		return
	if owner_control == _back:
		_close()
	elif owner_control == _circle_button:
		_open_circle()
	elif owner_control == _battle_button:
		_open_battle()
	elif owner_control == _milestones:
		_open_path()
	elif owner_control == _search:
		_open_targets()
	elif owner_control == %Skills:
		_open_schools()
	elif owner_control == %Cancel:
		_discard()
	elif owner_control == _apply:
		_confirm()
	elif owner_control in _buttons:
		_select(_buttons.find(owner_control))


func _visibility_changed() -> void:
	if is_visible_in_tree():
		_focus_first()
	else:
		_refreshing = false
		_live_focus = null
		_school_hero = ""
		_schools.set_locked(false)
		_battle_set.leave()
		_circle.leave()
		_opening_circle = false
		_lesson.clear()
		_schools.hide()
		_school_origin = ""
		_skills._restore_controls()
		_skills._reviewed = {}
		_refresh_drill = {}
		_skills.hide()
		_from_lesson = false
		_restore_drill = false
		_pairs.hide()
		_pair_return = {}
		_path.hide()
		_from_path = false
		_stop_transition()


func _stop_transition() -> void:
	if _transition != null:
		_transition.kill()
		_transition = null
	_preview.modulate = Color.WHITE


func _message(text: String, color: Color = UI.MUTED) -> void:
	_fill(%Message, text)
	%Message.add_theme_color_override("font_color", color)


func _fill(label: Label, text: String) -> void:
	label.text = text
	label.tooltip_text = text
	label.mouse_filter = MOUSE_FILTER_PASS
