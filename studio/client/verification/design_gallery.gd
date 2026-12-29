extends SceneTree

const Gallery := preload("res://studio/design/gallery.gd")
const Contract := preload("res://verification/design_contract.gd")
const UI := preload("res://studio/design/ui.gd")
const SIZES := [Vector2i(740,720),Vector2i(1280,720),Vector2i(1710,1040),Vector2i(725,620)]
const NAMES := ["elements","form","compare","catalog","cost","confirm"]
var view := SubViewport.new()
var failed := false
var sample := ""

func _initialize() -> void:
	_run.call_deferred()

func _expect(condition: bool, clue: String) -> void:
	if not condition:
		failed = true
		push_error(sample + " · " + clue)

func _run() -> void:
	create_timer(45).timeout.connect(func(): quit(1))
	var capture := OS.get_cmdline_user_args().has("capture")
	if capture:
		var home := OS.get_environment("HOME")
		if DisplayServer.get_name() == "headless" or not home.begins_with("/private/tmp/gl-") \
				or not OS.get_user_data_dir().begins_with(home + "/") or not root.unfocusable:
			push_error("Для снимков нужны изолированный HOME и окно без фокуса.")
			quit(1)
			return
		DirAccess.make_dir_recursive_absolute("user://samples")
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.handle_input_locally = true
	view.size_2d_override_stretch = true
	root.add_child(view)
	for screen: Vector2i in SIZES:
		for zoom: float in [1.0,1.25]:
			if screen.x == 725 and zoom > 1: continue
			view.size = screen
			view.oversampling_override = zoom
			view.size_2d_override = Vector2i(Vector2(screen)/zoom)
			var gallery := Gallery.new()
			view.add_child(gallery)
			await _settle()
			for i in NAMES.size():
				sample = "%dx%d-%d-%s" % [screen.x,screen.y,roundi(zoom * 100),NAMES[i]]
				if i == 0:
					_check_controls(gallery.page)
					if capture: await _save()
					continue
				var dialog := gallery.show_case(i-1)
				if i == 1:
					var field := dialog.body.get_child(1) as LineEdit
					field.text = "Арина Север"
					field.text_changed.emit(field.text)
					field.deselect()
					field.caret_column = field.text.length()
				await _settle()
				var bounds := dialog.sheet.get_global_rect()
				_expect(Rect2(Vector2.ZERO,gallery.size).encloses(bounds), "Окно должно помещаться в рабочую область · dialog.gd")
				_expect(bounds.size.x <= dialog._limit, "Ширина окна · UI.FORM/CHOICE/LIST")
				_expect(dialog.scroll.get_h_scroll_bar().max_value <= bounds.size.x+1,
					"Содержимое не должно выходить по ширине · dialog.gd")
				_expect(dialog.is_ancestor_of(view.gui_get_focus_owner()), "Начальный фокус должен быть в окне")
				if dialog.cancel:
					var style := Contract.inspect_button(dialog.cancel,"primary" if i >= 4 else "normal")
					style.append_array(Contract.inspect_button(dialog.action,"danger" if i >= 4 else "primary"))
					_expect(style.is_empty()," · ".join(style))
					_expect(dialog.cancel.size.y == dialog.action.size.y and absf(dialog.cancel.size.x-dialog.action.size.x) <= 1,
						"Пара действий должна делить ширину поровну · dialog.actions")
				if i >= 4:
					_expect(dialog.cancel.has_focus(), "Опасная операция должна начинаться с отмены")
				_check_controls(dialog)
				if capture: await _save()
				dialog.close()
				await process_frame
				_expect(gallery.entries[i-1].has_focus(), "Выход должен вернуть фокус")
			sample = "%dx%d-%d-room" % [screen.x,screen.y,roundi(zoom * 100)]
			var room := gallery.show_room(gallery.entries[0])
			await _settle()
			var issues := Gallery.Room.check(room.size,room.header.get_rect(),
				room.panorama.get_rect(),room.service.get_rect())
			_expect(issues.is_empty(), " · ".join(issues))
			_check_controls(room)
			var order := room.details.get_child(-1) as Button
			_expect(room.service.get_global_rect().encloses(order.get_global_rect()),
				"Интерьер · главное действие должно быть видно без прокрутки")
			if capture: await _save()
			gallery.free()
	if not failed: print("DESIGN_GALLERY_OK 7 × 7")
	quit(1 if failed else 0)

func _settle() -> void:
	for frame in 6: await process_frame

func _check_controls(area: Control) -> void:
	for node in area.find_children("*","Control",true,false):
		if not node.is_visible_in_tree() or not (node is Label or node is Button): continue
		var minimum: Vector2 = node.get_combined_minimum_size()
		var rect: Rect2 = node.get_global_rect()
		_expect(rect.size.x >= minimum.x and rect.size.y >= minimum.y, "%s · минимальный размер" % node.name)
		if node is Button:
			_expect(rect.size.y >= UI.HIT, "%s · цель от UI.HIT" % node.name)
		var parent := node.get_parent()
		while parent != area:
			if parent is ScrollContainer:
				var clip: Rect2 = parent.get_global_rect()
				_expect(rect.position.x >= clip.position.x - 1 and rect.end.x <= clip.end.x + 1,
					"%s · проверьте ширину строки в %s" % [node.name,parent.name])
			parent = parent.get_parent()

func _save() -> void:
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	_expect(image.get_size() == view.size, "Размер снимка должен совпадать с окном")
	_expect(image.save_png("user://samples/" + sample + ".png") == OK, "Ошибка записи снимка")
