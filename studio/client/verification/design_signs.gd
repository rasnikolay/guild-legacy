extends SceneTree

const Home := preload("res://studio/home.gd")
const Layout := preload("res://verification/desktop_layout.gd")
const Interface := preload("res://r02/insignia/interface.gd")
const UI := preload("res://studio/design/ui.gd")
const Board := preload("res://studio/design/signboard.gd")
const MARKS := {"bag":2, "gear":1, "tavern":0, "chapters":3}
const SIZES := [Vector2i(740,720), Vector2i(1280,720), Vector2i(1710,1040)]
var home := Home.new()
var doors := home._entrances
var sent := []
var failed := false
var errors := preload("res://verification/desktop_entry.gd").Errors.new()


func _initialize() -> void:
	OS.add_logger(errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(errors)


func _expect(ok: bool, clue: String) -> void:
	if not ok and not failed:
		failed = true
		push_error("%s × %s · вывески · %s" % [root.size, root.content_scale_factor, clue])


func _run() -> void:
	Interface.apply(home)
	root.add_child(home)
	home.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	home.requested.connect(func(op): sent.append(op))
	var early := Layout.VIEW.duplicate()
	early.forge = false
	var active := Layout.VIEW.duplicate()
	active.runs = [{"id":"1","slots":["1","","","",""],"scene_id":0,"title":"Путь",
		"room":1,"speed":2,"paused":false,"repeat":true,"cycle":1}]
	for dims: Vector2i in SIZES:
		root.size = dims
		await process_frame
		for scale: float in [1.0,1.25]:
			root.content_scale_factor = scale
			await process_frame
			for view in [Layout.VIEW, early, active]:
				home.present(view, true)
				await process_frame
				_expect(doors.smith.text == ("Кузница" if view.forge else "Снаряжение"),
					"Сохраните обе подписи входа в снаряжение")
				for op: String in MARKS:
					var b = doors.actions[op]
					_expect(b == home._buttons[op] and b in doors.buildings and b.find_children("*","Button",true,false).is_empty(),
						"У входа должна остаться одна кнопка Sign · " + op)
					_style(b, op)
					_caption(b, op)
				_camera()
			home.present(Layout.VIEW, true)
			_keyboard()
	if not failed and not errors.failed:
		print("DESIGN_SIGNS_OK 6 × 3 × 13 · 4 входа")
	quit(1 if failed or errors.failed else 0)


func _style(b: Button, op: String) -> void:
	var board: Board = b.board
	_expect(board != null and board.source == Rect2(48 * MARKS[op], 0, 48, 48),
		"signboard.gd · знак из yard.html · " + op)
	_expect(b.get_theme_font("font") == UI.face("title") and b.get_theme_font_size("font_size")
			== roundi(16 * doors.interface_scale()), "signboard.gd · засечки и размер от 16 · " + op)
	var ring := b.get_theme_stylebox("focus") as StyleBoxFlat
	_expect(b.focus_mode == Control.FOCUS_ALL and ring and not ring.draw_center
			and ring.border_color == UI.FOCUS and ring.border_width_left * root.get_final_transform().get_scale().y >= 1.99,
		"signboard.gd · восстановите светлую рамку UI.ring() · " + op)
	var normal := b.get_theme_stylebox("normal") as StyleBoxFlat
	_expect(normal.border_width_left == roundi(doors.interface_scale()) and normal.border_color == UI.BRONZE
			and normal.corner_radius_top_left == 4, "signboard.gd · тонкая бронзовая кромка")
	for state: String in UI.STATES:
		var box := b.get_theme_stylebox(state) as StyleBoxFlat
		var key := "font_color" if state == "normal" else "font_" + state + "_color"
		var fg := b.get_theme_color(key)
		var mark := UI.MUTED if state == "disabled" else Board.GOLD
		var light := minf(fg.srgb_to_linear().get_luminance(), mark.srgb_to_linear().get_luminance())
		var dark := box.bg_color.srgb_to_linear().get_luminance()
		_expect(box.bg_color.a == 1 and (light + 0.05) / (dark + 0.05) >= 4.5,
			"signboard.gd · непрозрачный фон и контраст от 4.5 · " + state)


func _caption(b: Button, op: String) -> void:
	var board: Board = b.board
	var points := b.get_theme_font_size("font_size")
	var size := b.get_theme_font("font").get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, points)
	var normal := b.get_theme_stylebox("normal")
	var offset := normal.get_offset() + (b.size - normal.get_minimum_size() - size) / 2
	var label := Rect2(offset, size)
	var pixel := root.get_final_transform().get_scale().y
	_expect(points * pixel >= 15.9 and board.icon.size.x * pixel >= 16,
		"signboard.gd · знак и текст должны читаться в узком окне · " + op)
	_expect(board.plate.encloses(board.icon) and board.plate.encloses(label)
			and not board.icon.intersects(label.grow(1)),
		"signboard.gd · проверьте поля и перенос знака над строкой · " + op)
	_expect(b.text == b.accessibility_name and not b.accessibility_description.is_empty() and b.tooltip_text.is_empty(),
		"entrances.gd · подробности для озвучивания без повторной подсказки · " + op)


func _camera() -> void:
	var canvas := root.get_final_transform()
	var window := Rect2(Vector2.ZERO, root.size)
	for tenth in range(8,21):
		home._zoom_to(tenth / 10.0)
		home._process(1.0)
		var occupied: Array[Rect2] = []
		for b: Button in doors.buildings:
			var rect := canvas * b.get_global_rect()
			_expect(window.encloses(canvas * b.get_global_rect().grow(4)) and rect.size.y >= 47.99,
				"entrances.gd · рамка и высота цели при %d%%" % (tenth * 10))
			for previous in occupied:
				_expect(not rect.intersects(previous), "Вывески не должны заслонять друг друга")
			occupied.append(rect)
	home._center(1.0)
	home._process(1.0)


func _keyboard() -> void:
	for op: String in MARKS:
		var b: Button = doors.actions[op]
		sent.clear()
		b.grab_focus()
		for down in [true, false]:
			var key := InputEventKey.new()
			key.keycode = KEY_ENTER
			key.pressed = down
			root.push_input(key, true)
		_expect(b.has_focus() and sent == [op], "Enter должен послать одну команду · " + op)
