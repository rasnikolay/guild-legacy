extends SceneTree

# Считываем исключительно фиктивное предложение из headless-прогона forge_room.gd.
# Внеэкранный SubViewport, без открытия кампании и записи команд.
func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var home := OS.get_environment("HOME")
	if DisplayServer.get_name() == "headless" or not root.unfocusable or not home.begins_with("/private/tmp/gl-") \
			or not OS.get_user_data_dir().begins_with(home + "/") or not FileAccess.file_exists("user://forge-room.dat"):
		push_error("Нужен изолированный снимок и окно без фокуса.")
		quit(1)
		return
	var file := FileAccess.open("user://forge-room.dat", FileAccess.READ)
	var data: Dictionary = file.get_var()
	file.close()
	file = FileAccess.open("user://forge-paid.dat", FileAccess.READ)
	if file == null:
		push_error("Нужен подтверждённый результат из той же проверки.")
		quit(1)
		return
	var paid: Dictionary = file.get_var()
	file.close()
	if paid.get("confirmed_token") != data.sharpen.token:
		push_error("Предложение и результат относятся к разным проверкам.")
		quit(1)
		return
	var viewport := SubViewport.new()
	viewport.handle_input_locally = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.size_2d_override_stretch = true
	root.add_child(viewport)
	var scene := preload("res://r02/forge/forge.tscn")
	for w in [1280, 740]:
		for scale: float in [1.0, 1.25]:
			viewport.size = Vector2i(w, 720)
			viewport.size_2d_override = Vector2i(Vector2(viewport.size) / scale)
			var forge = scene.instantiate()
			viewport.add_child(forge)
			forge.present(data)
			var key := "%d-%d" % [w, roundi(scale * 100)]
			if not await _save(viewport, key): return
			forge._card.pressed.emit()
			if not await _save(viewport, key + "-info"): return
			forge._close_info.pressed.emit()
			forge._review.pressed.emit()
			if not await _save(viewport, key + "-review"): return
			forge._confirm.pressed.emit()
			forge.present(paid)
			await create_timer(0.25).timeout
			if not await _save(viewport, key + "-paid"): return
			forge.free()
	print("GL_FORGE_VIEW_OK")
	quit(0)


func _save(viewport: SubViewport, key: String) -> bool:
	for i in 4: await process_frame
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	if image == null or image.get_size() != viewport.size or image.save_png("user://forge-" + key + ".png") != OK:
		push_error("Не удалось получить кадр " + key)
		quit(1)
		return false
	return true
