extends SceneTree

const PAGES := [
	["%Gear", "Content/Equipment", "Layout/Cancel", "equipment"],
	["%Campaigns", "Content/Saves", "%Back", "saves"],
	["%CreateCampaign", "Content/NewCampaign", "%Cancel", "new_campaign"],
]


class PreviewProfiles:
	extends RefCounted

	var pending := false

	func submit(request: Dictionary) -> bool:
		pending = request.op in ["init", "list"]
		return pending

	func poll() -> Dictionary:
		if not pending:
			return {}
		pending = false
		return {
			"ok": true, "guild": "Ива", "founder": "А", "gold": 10, "level": 1,
			"encounter": 0, "current_id": "1", "slots": [],
			"equipped": {"id": "a", "name": "Клинок А", "damage": 5, "wide": true},
			"storage": [{"id": "b", "name": "Клинок Б", "damage": 3, "delta": -2, "wide": false}],
		}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if ProjectSettings.get_setting("application/config/name") != "GLPackedUI" or args.size() != 1:
		quit(2)
		return
	var pack := args[0]
	if not pack.is_absolute_path() or pack.get_extension().to_lower() != "pck":
		quit(2)
		return
	if not ProjectSettings.load_resource_pack(pack):
		quit(2)
		return
	# Загружаем сцену только после подключения архива к пустому проекту.
	var scene := load("res://features/home/home.tscn") as PackedScene
	if scene == null:
		quit(2)
		return
	for size: Vector2i in [Vector2i(1280, 720), Vector2i(1440, 900)]:
		var viewport := SubViewport.new()
		viewport.size = size
		root.add_child(viewport)
		var home = scene.instantiate()
		home._profiles = PreviewProfiles.new()
		viewport.add_child(home)
		var failure := await _check(home, Rect2(Vector2.ZERO, Vector2(size)))
		viewport.free()
		if not failure.is_empty():
			print("GL_PACKED_UI_FAIL %dx%d %s" % [size.x, size.y, failure])
			quit(1)
			return
	print("GL_PACKED_UI_OK")
	quit()


func _check(home: Control, bounds: Rect2) -> String:
	await process_frame
	await process_frame
	var menu: Control = home.get_node("Content/Menu")
	for route in PAGES:
		var action: Button = home.get_node(route[0])
		if action.disabled or not action.is_visible_in_tree() or not menu.is_ancestor_of(action):
			return "menu"
		action.pressed.emit()
		await process_frame
		await process_frame
		var page: Control = home.get_node(route[1])
		if menu.visible or not page.is_visible_in_tree() or page.get_global_rect() != bounds:
			return route[3]
		if route[0] == "%Gear":
			var failure := _equipment_layout(page, bounds)
			if not failure.is_empty():
				return failure
		if not _buttons_fit(page, bounds):
			return "page_buttons"
		var back: Button = page.get_node(route[2])
		if back.disabled or not back.is_visible_in_tree():
			return "back"
		back.pressed.emit()
		if page.visible or not menu.visible:
			return "menu"
	if not _buttons_fit(menu, bounds):
		return "menu_buttons"
	return _sound_layout(home.get_node("%Mute"), bounds)


func _equipment_layout(page: Control, bounds: Rect2) -> String:
	var background: TextureRect = page.get_node("Background")
	if not background.visible or background.texture == null or background.get_global_rect() != bounds:
		return "background"
	var layout: Control = page.get_node("Layout")
	var rect := layout.get_global_rect()
	if rect.get_center() != bounds.get_center() or not bounds.encloses(rect):
		return "layout"
	var storage: Control = page.get_node("Layout/Storage")
	var items := storage.get_global_rect()
	if not storage.is_visible_in_tree() or not items.has_area() or not rect.encloses(items):
		return "storage"
	var cancel: Button = page.get_node("Layout/Cancel")
	var back := cancel.get_global_rect()
	if not rect.encloses(back) or back.position.y < items.end.y or back.position.x != items.position.x:
		return "cancel"
	return ""


func _sound_layout(mute: Button, bounds: Rect2) -> String:
	if not mute.is_visible_in_tree() or not bounds.grow(-16).encloses(mute.get_global_rect()):
		return "mute"
	var font := mute.get_theme_font("font")
	var font_size := mute.get_theme_font_size("font")
	var width := font.get_string_size(mute.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		var style := mute.get_theme_stylebox(state)
		# Справа от подписи расположены переключатель шириной 42 и отступ 16.
		if style.get_margin(SIDE_LEFT) < 16 or style.get_margin(SIDE_RIGHT) < 70:
			return "mute_padding"
		if width + style.get_minimum_size().x > mute.size.x:
			return "mute_label"
	return ""


func _buttons_fit(page: Control, bounds: Rect2) -> bool:
	var areas: Array[Rect2] = []
	for button: Button in page.find_children("*", "Button", true, false):
		if not button.is_visible_in_tree():
			continue
		var rect := button.get_global_rect()
		if not rect.has_area() or not bounds.encloses(rect):
			return false
		for other in areas:
			if rect.intersects(other):
				return false
		areas.append(rect)
	return not areas.is_empty()
