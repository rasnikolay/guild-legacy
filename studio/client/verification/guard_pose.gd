extends "res://verification/party_pause.gd"

# Reuse the synthetic party snapshot only. No input, profile, audio or clock.
func _run() -> void:
	var yard := preload("res://studio/outdoors.tscn").instantiate()
	root.add_child(yard)
	yard.set_zoom(1.0)
	var residents := yard.get_node("Residents")
	var row := {"hero_id":"2", "free":true, "brace_capacity":1.0}
	var home := {"hero_id":"2", "yard":{"heroes":[{"hero_id":"1", "free":true}, row]}}
	for capacity in [1, 2, 0, 1, 2]:
		if capacity == 0:
			row.erase("brace_capacity")
		else:
			row.brace_capacity = float(capacity)
		yard.present_home(home, capacity == 1)
		await RenderingServer.frame_post_draw
		if residents._chosen != 1 or residents._brace_capacity[1] != capacity:
			_fail("Кольцо должно показывать только текущую ёмкость выбранного героя")
			return
	home.hero_id = "1"
	yard.present_home(home)
	await RenderingServer.frame_post_draw
	if residents._chosen != 0 or residents._brace_capacity[0] != 0:
		_fail("Другой герой не должен получать засечки соседа")
		return
	row.free = false
	home.hero_id = "2"
	yard.present_home(home)
	await RenderingServer.frame_post_draw
	if residents._chosen != -1 or residents._brace_capacity[1] != 0:
		_fail("У занятого героя не должно оставаться кольца")
		return
	yard.free()
	print("GL_GUARD_RING_OK")
	quit(0)
