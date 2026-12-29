extends "res://verification/desktop_entry.gd"

# Игра работает в SubViewport. Сохраняем только его буфер.
func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(home.begins_with("/private/tmp/gl-") and home == OS.get_environment("CFFIXED_USER_HOME")
			and OS.get_user_data_dir().begins_with(home + "/") and AudioServer.get_driver_name() == "Dummy"
			and root.unfocusable and DisplayServer.get_name() != "headless", "режим снимков"): return
	var folder := "user://samples"
	var profile := "user://resource-strip-%s" % Time.get_ticks_usec()
	if not _check(not DirAccess.dir_exists_absolute(profile) and DirAccess.make_dir_recursive_absolute(profile) == OK
			and DirAccess.make_dir_recursive_absolute(folder) == OK, "новый каталог"): return
	var view := SubViewport.new()
	view.size_2d_override = Vector2i(1280,720)
	view.size_2d_override_stretch = true
	view.size = Vector2i(1280,720)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	game = load("res://studio/main.tscn").instantiate()
	game.studio_root = ProjectSettings.globalize_path(profile.path_join("r02-studio-v4"))
	game.muted = true
	view.add_child(game)
	if not await _page("home"): return
	for screen: Vector2i in preload("res://verification/resource_strip.gd").SCREENS:
		# Воспроизводим keep из project.godot с полями сверху и снизу.
		view.oversampling_override = maxf(1, screen.x / 1280.0)
		view.size = Vector2i(screen.x, roundi(screen.x * 720.0 / 1280.0))
		for factor: float in [1.0,1.25]:
			root.content_scale_factor = factor
			game.get_node("Home")._fit_canvas()
			for i in 6: await process_frame
			RenderingServer.force_draw(false)
			var frame := view.get_texture().get_image()
			if not _check(frame != null and frame.get_size() == view.size, "размер снимка"): return
			var picture := Image.create_empty(screen.x, screen.y, false, frame.get_format())
			picture.fill(Color.BLACK)
			picture.blit_rect(frame, Rect2i(Vector2i.ZERO, view.size), (screen - view.size)/2)
			var path := folder.path_join("yard-%d-%d.png" % [screen.x, roundi(100*factor)])
			if not _check(picture.save_png(path) == OK, "запись PNG"): return
	root.size_changed.disconnect(game._fit_campaign_list)
	game.queue_free()
	await process_frame
	print("RESOURCE_STRIP_VIEW_OK ", ProjectSettings.globalize_path(folder))
	quit(0)
