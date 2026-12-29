extends SceneTree

# Внешний сценарий для PCK. Только свежая кампания в проверенной песочнице.
const PERSON := "Лея"
const BASE := Vector2i(1280, 720)
var _issues := PackedStringArray()
var _game
var _home
var _map
var _deadline: int
var _starts: Array[Dictionary] = []


func _initialize() -> void:
	root.unfocusable = true
	_deadline = Time.get_ticks_msec() + 45000
	_run.call_deferred()


func _check(ok: bool, clue: String) -> bool:
	if not ok:
		push_error(clue)
		quit(1)
	return ok


func _wait(page: String) -> bool:
	while Time.get_ticks_msec() < _deadline:
		await process_frame
		if _game.page == "blocked" or not _game.last_error.is_empty():
			break
		if not _game.pending.is_empty():
			OS.delay_msec(2)
		elif _game.page == page:
			for frame in 14:
				await process_frame
			return _check(_game.page == page and _game.pending.is_empty() and _game.last_error.is_empty(),
				"Переход не завершён: " + page)
	return _check(false, "Не открыт экран " + page)


func _click(button: Button) -> bool:
	if not _check(button.is_visible_in_tree() and not button.disabled, "Недоступно действие " + str(button.name)):
		return false
	var move := InputEventMouseMotion.new()
	move.position = button.get_global_rect().get_center()
	root.push_input(move, true)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = move.position
		event.pressed = pressed
		root.push_input(event, true)
	return true


func _tap(key: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.pressed = pressed
		root.push_input(event, true)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var home := OS.get_environment("HOME")
	if not _check(args.size() == 2 and args[1] == "check"
			and home.begins_with("/private/tmp/gl-20261228-ui/briefing_entry-") and home.ends_with("/sandbox")
			and home == home.simplify_path() and home == OS.get_environment("CFFIXED_USER_HOME")
			and args[0] == home.path_join("gl-studio-briefing_entry"), "Нужна изолированная проверка"):
		return
	var work := DirAccess.open(home)
	var campaign := DirAccess.open(args[0])
	if not _check(work != null and campaign != null and not work.is_link(args[0]), "Недоступен тестовый каталог"):
		return
	campaign.include_hidden = true
	if not _check(campaign.get_directories().is_empty() and campaign.get_files() == PackedStringArray([".gl-test"])
			and not campaign.is_link(args[0].path_join(".gl-test")), "В каталоге нужна только метка проверки"):
		return
	var flag := FileAccess.open(args[0].path_join(".gl-test"), FileAccess.READ)
	if not _check(flag != null and flag.get_length() == 0, "Метка должна быть пустой"): return
	flag.close()
	var scene := load("res://studio/main.tscn") as PackedScene
	if not _check(scene != null, "Не загружена обычная сцена"): return
	_game = scene.instantiate()
	_game.studio_root = args[0].path_join("r02-studio-v4")
	_game.muted = true
	root.add_child(_game)
	if not await _wait("home"): return
	if not _check(_game.snapshot.wins == "0", "Нужна новая кампания"): return
	_home = _game.get_node("Home")
	_map = _game.get_node("Map")
	_map.party_requested.connect(func(request: Dictionary):
		if request.op == "depart":
			_starts.append(request.duplicate(true)))
	_map.depart_requested.connect(func(key: String): _starts.append({"key":key}))
	if not await _create(): return
	if not await _visit(): return
	if not await _join(): return
	if not _check(_issues.is_empty(), "\n".join(_issues)): return
	print("GL_BRIEFING_ENTRY_CHECK_OK")
	quit(0)


func _create() -> bool:
	var menu = _game.get_node("Saves")
	if not _click(_home._buttons.saves) or not await _wait("saves"): return false
	if not _click(menu._new): return false
	await process_frame
	if not _check(menu._guild.has_focus(), "Фокус имени гильдии"): return false
	menu._guild.text = "Тихая застава"
	_tap(KEY_TAB)
	if not _check(menu._founder.has_focus(), "Фокус имени героя"): return false
	menu._founder.text = PERSON
	_tap(KEY_TAB)
	if not _check(menu._create.has_focus(), "Фокус создания"): return false
	if not await _layout("form", [menu._guild, menu._founder, menu._create, menu._back]): return false
	_tap(KEY_ENTER)
	if not await _wait("home"): return false
	var s: Dictionary = _game.snapshot
	return _check(s.guild == "Тихая застава" and s.revision == "1" and s.founder == PERSON
		and s.briefing.founder_id == s.founder_id and _home._buttons.begin.has_focus()
		and not s.briefing.title.is_empty() and _home._goal.text.contains(s.briefing.title)
		and s.briefing.stage == "vaults", "Первый двор и поручение") and _person(0)


func _person(index: int) -> bool:
	var picker = _home.heroes
	var row: Dictionary = picker.current
	var s: Dictionary = _game.snapshot
	var guild_role := "Основатель" if index == 0 else "Участник гильдии"
	return _check(row.name == PERSON and picker.text.contains(PERSON)
		and picker.selected == index and picker.get_item_metadata(index) == row.id
		and s.hero_id == row.id and (s.founder_id == row.id) == (index == 0)
		and s.briefing.founder_id == s.founder_id and row.role.guild_role == guild_role
		and not row.role.title.is_empty() and row.role.title != guild_role
		and not row.role.effect.is_empty() and _home._equipment.text == row.role.title
		and _home._membership.text == guild_role, "Личность и боевая роль №%d" % index)


func _visit() -> bool:
	var chapter: Dictionary = _game.snapshot.briefing
	var details = _home._briefing
	var items := [_home._about, _home._lands, _home._stocks, _home._menu, _home._settings, _home._place, _home._weather]
	if _home._info.is_visible_in_tree(): items.append(_home._info)
	for button: Button in _home._buttons.values():
		if button.is_visible_in_tree():
			items.append(button)
	if not await _layout("home", items): return false
	if not _click(_home._menu): return false
	var sheet := [_home.heroes, _home._membership, _home._equipment, _home._goal, _home._summary, _home._details, _home._close]
	if not await _layout("sheet", sheet): return false
	_tap(KEY_ESCAPE)
	_home._buttons.saves.grab_focus()
	_tap(KEY_RIGHT)
	if not _check(_home._about.has_focus(), "Стрелки к карточке героя"): return false
	_tap(KEY_ENTER)
	await process_frame
	if not _check(details.visible and details.back.has_focus(), "Фокус карточки"): return false
	_tap(KEY_ESCAPE)
	await process_frame
	if not _check(not details.visible and _home._about.has_focus(), "Возврат из карточки"): return false
	_tap(KEY_ENTER)
	await process_frame
	var text: String = details.body.get_parsed_text()
	if not _check(details.heading.text.contains(PERSON) and text.contains(chapter.title)
		and text.contains(chapter.role.effect) and text.contains(chapter.role.title)
		and details.route.visible and not details.other.visible, "Содержание карточки"): return false
	if not await _layout("briefing", [details.back, details.heading, details.body, details.route]): return false
	_tap(KEY_TAB)
	if not _check(details.body.has_focus(), "Фокус описания"): return false
	_tap(KEY_TAB)
	if not _check(details.route.has_focus(), "Фокус перехода к поручению"): return false
	_tap(KEY_ENTER)
	if not await _wait("map"): return false
	if not _check(chapter.next_route_id != null and int(chapter.next_route_id) == 0
		and int(chapter.difficulty) == 0 and _map.selection() == Vector2i.ZERO
		and _map._cards[_map._selected].has_focus(), "Точный маршрут и фокус"): return false
	if not await _layout("map", [_map._back, _map._cards[_map._selected], _map._depart,
		_map.get_node("%Company")]): return false
	_tap(KEY_ESCAPE)
	if not await _wait("home"): return false
	return _check(_home._about.has_focus() and _game.snapshot.revision == "1"
		and _starts.is_empty() and _game.snapshot.runs.is_empty(), "Возврат без отправки")


func _join() -> bool:
	if not _click(_home._buttons.begin) or not await _wait("map"): return false
	var party = _map._party
	if not _click(_map.get_node("%Company")) or not _click(party._tabs[1]): return false
	if not _click(party._join) or not await _wait("map"): return false
	if not _check(_map._company.heroes.size() == 2, "Приём второго героя"): return false
	if party.visible:
		_tap(KEY_ESCAPE)
		await process_frame
	_tap(KEY_ESCAPE)
	if not await _wait("home"): return false
	var picker = _home.heroes
	if not _check(_home._buttons.begin.has_focus() and picker.item_count == 2
		and picker.get_item_metadata(0) != picker.get_item_metadata(1), "Возврат к походу"): return false
	if not _click(_home._menu): return false
	for index in [1, 0]:
		# Сигнал списка без отдельного системного окна.
		picker.item_selected.emit(index)
		if not await _wait("home") or not _person(index): return false
	return _check(_starts.is_empty() and _game.snapshot.runs.is_empty()
		and _game.snapshot.wins == "0", "Выбор героя не начинает поход")


func _measure(ok: bool, clue: String) -> bool:
	if not ok:
		_issues.append(clue)
		print("GL_LAYOUT ", clue)
	return ok


func _caption(control: Control, context: String) -> bool:
	if not (control is Label or control is Button or control is RichTextLabel or control is LineEdit):
		return true
	var rich := control is RichTextLabel
	var text: String = control.get_parsed_text() if rich else control.text
	var face := control.get_theme_font("normal_font" if rich else "font")
	var points := control.get_theme_font_size("normal_font_size" if rich else "font_size")
	for i in text.length():
		var code := text.unicode_at(i)
		if code >= 0x400 and code <= 0x4ff and not face.has_char(code):
			return _measure(false, context + " нет глифа " + text[i])
	if rich:
		return _measure(control.get_content_width() <= control.size.x + 1, context + " ширина текста")
	var room := control.size
	if control is Button or control is LineEdit:
		room -= control.get_theme_stylebox("normal").get_minimum_size()
	if control is Label and control.autowrap_mode != TextServer.AUTOWRAP_OFF:
		return _measure(control.get_line_count() <= control.get_visible_line_count(), context + " скрытые строки %s %d из %d" % [control.position,control.get_visible_line_count(),control.get_line_count()])
	var extent := face.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, points)
	return _measure(extent.x <= room.x + 1 and extent.y <= room.y + 1,
		"%s надпись %s вне %s" % [context, extent, room])


func _layout(stage: String, controls: Array) -> bool:
	var focus := root.gui_get_focus_owner()
	for pixels: Vector2i in [BASE, Vector2i(1920, 1080)]:
		root.size = pixels
		for i in 4:
			await process_frame
		var context := "%s %s " % [stage, pixels]
		if not _check(root.size == pixels and root.gui_get_focus_owner() == focus
				and focus != null and focus.is_visible_in_tree(), context + "размер или фокус"): return false
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			var frame := root.get_texture().get_image()
			var path := OS.get_environment("HOME").path_join("%s-%d.png" % [stage, pixels.x])
			if not _check(frame != null and frame.get_size() == pixels and frame.save_png(path) == OK,
					context + "кадр окна игры"): return false
		var bounds := Rect2(Vector2.ZERO, Vector2(BASE))
		var seen := {}
		for control: Control in controls:
			var rect := control.get_global_rect()
			var clue := context + str(control.get_path())
			_measure(control.is_visible_in_tree() and rect.has_area() and bounds.encloses(rect),
					clue + " вне рабочей области")
			for other: Control in seen:
				_measure(not rect.intersects(seen[other]), clue + " пересекает " + str(other.get_path()))
			seen[control] = rect
			_caption(control, clue)
	root.size = BASE
	await process_frame
	return true
