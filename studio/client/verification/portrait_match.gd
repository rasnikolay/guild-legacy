extends "res://verification/tavern.gd"

# Тот же изолированный мост Rust, что у проверки таверны. Меняем порядок
# найма относительно списка гостей, чтобы номер строки не совпадал с ID.
const Portraits := preload("res://actors/portraits/portraits.gd")
const Party := preload("res://r02/map/party.gd")
const Picker := preload("res://r02/hero_picker.gd")
const Orders := preload("res://studio/lands/orders.gd")
const PLOT := 2
var viewport := SubViewport.new()
var _panel: Party
var _area := Control.new()
var _picker := Picker.new()
var _source := Button.new()


func _run() -> void:
	var home := OS.get_environment("HOME")
	var saves := OS.get_user_data_dir().path_join("portraits-%d" % Time.get_ticks_usec())
	if DisplayServer.get_name() != "headless" or AudioServer.get_driver_name() != "Dummy" \
			or not home.begins_with("/private/tmp/gl-") or OS.get_environment("CFFIXED_USER_HOME") != home \
			or not saves.begins_with(home + "/") or saves != saves.simplify_path() \
			or DirAccess.dir_exists_absolute(saves) or DirAccess.make_dir_absolute(saves) != OK:
		push_error("Нужен изолированный HOME и новый каталог.")
		quit(1)
		return
	create_timer(30).timeout.connect(func(): quit(1))
	var init := {"op":"init", "root":saves.path_join("r02-studio-v4")}
	bridge = ClassDB.instantiate(&"GuildStudio")
	viewport.size_2d_override_stretch = true
	viewport.size = Vector2i(1280,720)
	root.add_child(viewport)
	viewport.add_child(_area)
	_area.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_area.add_child(_source)
	_picker.mount(_area, Rect2(0,0,482,50), "progress")
	_create()
	if not await _sequence(init) or failed:
		quit(1)
		return
	print("GL_PORTRAIT_MATCH_OK")
	quit(0)


func _create() -> void:
	_panel = Party.new()
	viewport.add_child(_panel)
	_panel.hide()
	screen = Tavern.new()
	viewport.add_child(screen)
	screen.requested.connect(func(command): queue.append(command))


func _sequence(init: Dictionary) -> bool:
	var first := _request(init)
	if first.is_empty() or not await _views(): return false
	var recruits: Array = first.home.lands.recruits
	var a: String = recruits[1].id
	var b: String = recruits[0].id
	for id in [a, b]:
		if not _enter(): return false
		var panel := screen._roster
		for row in panel.choices.get_children():
			if row.get_meta("id") == id: row.pressed.emit()
		panel.hire.pressed.emit()
		screen._dialog.action.pressed.emit()
		var result := _request(queue.pop_front())
		if result.is_empty() or not screen.receive(result): return false
		_face(panel._portrait, id)
		screen.reset()
		if not await _views(): return false
	if not _guard(a) or not await _views(): return false
	if not _picker_guard(a): return false
	if not _guard(b) or not await _views(): return false
	# Повторно открываем только собственное сохранение. Меняем и экземпляры UI.
	screen.free()
	_panel.free()
	_create()
	bridge = ClassDB.instantiate(&"GuildStudio")
	var again := _request(init)
	if not _check(not again.is_empty() and again.home.lands.plots[PLOT].guard == b,
			"После замены и перезапуска должен остаться второй защитник"): return false
	if not await _views(): return false
	if not _enter(): return false
	var lands: Dictionary = screen._home.lands
	screen.reset()
	var recalled := _request({"op":"land","key":lands.key,"revision":lands.revision,
			"order":{"action":"recall","index":PLOT}})
	if recalled.is_empty() or not await _views(): return false
	var atlas := _request({"op":"map"})
	for route in atlas.view.routes:
		if route.get("key","").is_empty(): continue
		var started := _request({"op":"depart","key":route.key,"slots":[a,"","","",""]})
		if started.is_empty() or not await _views(): return false
		if not _check(not started.home.runs.is_empty(), "Проверка должна включать действующий поход"): return false
		for i in 5500:
			var frame: Dictionary = JSON.parse_string(bridge.pulse(4))
			if not frame.get("settle"): continue
			var ack := _request({"op":"settle"})
			if ack.is_empty(): return false
			if ack.home.runs.is_empty(): return await _views()
		break
	return _check(false, "Спутник должен вернуться из вылазки")


func _picker_guard(id: String) -> bool:
	if _request({"op":"home"}).is_empty(): return false
	var updated := _request({"op":"select_hero","id":id,"page":"home"})
	if updated.is_empty(): return false
	_picker.size = Vector2(482,50)
	_picker.present(updated.home)
	_face(_picker._portrait, id)
	var label := _picker.text
	_picker.size = Vector2(224,44)
	return _check(_picker.text == label and label.contains("караул") and not _picker._portrait.visible,
			"При нехватке места портрет должен уступить место статусу")


func _enter() -> bool:
	var yard := _request({"op":"home"})
	if yard.is_empty(): return false
	screen.open(yard.home)
	var fresh := _request(queue.pop_front())
	return not fresh.is_empty() and screen.receive(fresh) and not screen._home.is_empty()


func _guard(id: String, copied := false) -> bool:
	if not _enter(): return false
	var lands: Dictionary = screen._home.lands
	screen.reset()
	var answer := _request({"op":"land","key":lands.key,"revision":lands.revision,
			"order":{"action":"assign","index":PLOT,"id":id}})
	if answer.is_empty(): return false
	if answer.page == "saves" and not copied:
		if _request({"op":"confirm_copy","key":answer.view.preview.key}).is_empty(): return false
		return _guard(id, true)
	return _check(answer.home.lands.plots[PLOT].guard == id, "Участок должен получить выбранного защитника")


func _face(icon: TextureRect, id: String) -> void:
	_check(icon.texture == Portraits.get_portrait(int(id)) and icon.texture != null and icon.is_visible_in_tree(),
			"Видимый портрет должен совпадать с ID")
	_check(icon.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS,
			"Уменьшение должно использовать mipmaps")
	_check(icon.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Портрет не должен перехватывать щелчок")


func _click(icon: TextureRect) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = icon.get_global_rect().get_center()
	viewport.push_input(motion, true)
	for pressed in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		click.position = motion.position
		viewport.push_input(click, true)


func _choice(row: Button, person: Dictionary) -> void:
	var icon: TextureRect = row.find_children("*","TextureRect",true,false).front()
	_face(icon, person.id)
	_check(row.title.text == person.name and icon.size.x == 40 and row.size.y >= 40 \
			and row.get_global_rect().encloses(icon.get_global_rect()) \
			and not icon.get_global_rect().intersects(row.title.get_global_rect()),
			"Строка должна сохранить имя, место портрета и активную область")
	if not row.disabled:
		_click(icon)
		_check(row.has_focus(), "Щелчок по портрету должен передать фокус строке")


func _views() -> bool:
	if not _enter(): return false
	var data: Dictionary = screen._home.lands
	var panel := screen._roster
	for width in [740, 1280]:
		for zoom in [1.0, 1.25]:
			viewport.size = Vector2i(width,720)
			viewport.size_2d_override = Vector2i(Vector2(viewport.size) / zoom)
			for guest in [true,false]:
				var people: Array = data.recruits if guest else data.candidates
				if people.is_empty(): continue
				screen._section(guest)
				await _frames()
				for i in people.size():
					var row: Button = panel.choices.get_child(i)
					_choice(row, people[i])
					_face(panel._portrait, people[i].id)
					var story: String = people[i].get("bio", "")
					if OS.get_cmdline_user_args().has("bio"):
						_check(not story.is_empty(), "От нового адаптера должна прийти история")
					_check(panel._name.text.ends_with(people[i].name) and panel._bio.text == story \
							and panel._bio.visible == (not story.is_empty()),
							"При смене занятия имя и история должны соответствовать портрету")
					_check(panel._portrait.size == Vector2.ONE * (80 if width == 1280 and zoom == 1.0 else 58),
							"Размер выбранного портрета должен следовать композиции зала")
			var orders := Orders.new()
			orders.roster(_area, _source, data, data.plots[PLOT])
			await _frames()
			var everyone: Array = data.candidates + data.recruits
			for i in everyone.size(): _choice(orders._choices[i], everyone[i])
			orders.close()
	screen.reset()
	var atlas := _request({"op":"map"})
	if atlas.is_empty(): return false
	atlas.view.party_home = atlas.home
	# Карта использует фиксированный холст 1280×720.
	viewport.size_2d_override = Vector2i(1280,720)
	_panel.configure(atlas.view, -1, false)
	_panel.open()
	await _frames()
	var people: Array = atlas.view.company.heroes + atlas.view.company.recruits
	for i in people.size():
		var tab := _panel._tabs[i]
		var card := _panel._cards[i]
		_face(card._picture, people[i].id)
		_check(tab.size == Vector2(392,160) and card._picture.get_rect() == Rect2(8,10,160,140) \
				and not card._picture.get_rect().intersects(card._name.get_rect()) and card._name.text.ends_with(people[i].name),
				"Карточка отряда должна сохранить подпись и область выбора")
		_click(card._picture)
		_check(tab.has_focus() and _panel._chosen == people[i].id, "Выбор должен соответствовать видимому герою")
	_panel.hide()
	_picker.present(atlas.home)
	_picker.size = Vector2(482,50)
	_face(_picker._portrait, atlas.home.hero_id)
	var previous := _picker.text
	_picker.size = Vector2(130,44)
	_check(not _picker._portrait.visible and previous == _picker.text, "Короткая подпись должна сохранить текст без портрета")
	return not failed
