extends "res://verification/party_pause.gd"

# Synchronous after draw, before the next snapshot. Pixels of this viewport only.
signal guard_region(label: String, pixels: Rect2i)


func _pixels(item: Node2D, local: Rect2) -> Rect2i:
	var canvas := item.get_global_transform_with_canvas()
	var box := root.get_final_transform() * canvas * local
	var start := Vector2i(box.position.floor())
	return Rect2i(start, Vector2i(box.end.ceil()) - start).grow(2)


func _ring_box(residents) -> Rect2i:
	# Near arc and diamond, including both strokes even at zero capacity.
	var figure: Node2D = residents._figures[residents._chosen]
	return _pixels(figure, Rect2(-25, -2, 50, 15))


# Reuse the synthetic party snapshot only. No input, profile, audio or clock.
func _run() -> void:
	var yard := preload("res://studio/outdoors.tscn").instantiate()
	root.add_child(yard)
	yard.set_zoom(1.0)
	var residents := yard.get_node("Residents")
	var row := {"hero_id":"2", "free":true, "brace_capacity":1.0}
	var home := {"hero_id":"2", "yard":{"heroes":[{"hero_id":"1", "free":true}, row]}}
	var first_box := Rect2i()
	var capacities := [1, 2, 0, 1, 2]
	for step in capacities.size():
		var capacity: int = capacities[step]
		if capacity == 0:
			row.erase("brace_capacity")
		else:
			row.brace_capacity = float(capacity)
		yard.present_home(home, capacity == 1)
		await RenderingServer.frame_post_draw
		if residents._chosen != 1 or residents._brace_capacity[1] != capacity:
			_fail("Кольцо должно показывать только текущую ёмкость выбранного героя")
			return
		var box := _ring_box(residents)
		if step == 0:
			first_box = box
		if box != first_box or not Rect2i(Vector2i.ZERO, root.size).encloses(box):
			_fail("При смене ёмкости дуга должна оставаться на месте внутри кадра")
			return
		if step < 3:
			guard_region.emit("ring%d" % capacity, box)
	home.hero_id = "1"
	yard.present_home(home)
	await RenderingServer.frame_post_draw
	if residents._chosen != 0 or residents._brace_capacity[0] != 0:
		_fail("Другой герой не должен получать засечки соседа")
		return
	var next_box := _ring_box(residents)
	if first_box.intersects(next_box) or not Rect2i(Vector2i.ZERO, root.size).encloses(next_box):
		_fail("После смены героя вырезка должна перейти к другой опоре")
		return
	guard_region.emit("previous", first_box)
	guard_region.emit("selected", next_box)
	row.free = false
	home.hero_id = "2"
	yard.present_home(home)
	await RenderingServer.frame_post_draw
	if residents._chosen != -1 or residents._brace_capacity[1] != 0:
		_fail("У занятого героя не должно оставаться кольца")
		return
	yard.free()
	print("GL_GUARD_RING_OK")
	await _interception()


func _arm_region(arm, phase: String) -> bool:
	# The plate follows the off hand, mirrored inside Knight._draw().
	var wrist: Vector2 = arm._fist.move_toward(arm._torso + Vector2(6, 1), 5.0 * arm._brace_response)
	wrist.x *= arm._sign_x
	var box := _pixels(arm, Rect2(wrist - Vector2(16, 16), Vector2(32, 32)))
	if not Rect2i(Vector2i.ZERO, root.size).encloses(box):
		_fail("Кромка защиты должна оставаться внутри кадра")
		return false
	guard_region.emit(phase, box)
	return true


func _interception() -> void:
	var field: Field = preload("res://r02/field/field.tscn").instantiate()
	root.add_child(field)
	var frame := _frame(["2","1"], 19)
	var owner: Dictionary = frame.heroes[0]
	owner.build.secondary = "brace_hit"
	owner.build.branch = "defense"
	owner.reaction = "defense"
	owner.brace_remaining = 1
	field.start(2, frame, GEAR)
	await RenderingServer.frame_post_draw
	var arm = field._members[0]._model
	if arm._brace_response != 0.0 or arm._ready_blocks != 1:
		_fail("Готовность не должна вызывать упор руки")
		return
	if not _arm_region(arm, "ready"):
		return
	var hit := {"kind":"contact", "attack":"counter", "threat":"flank",
			"actor_id":1, "victim_id":101, "action_id":11, "tick":20, "start_tick":0,
			"contact_tick":20, "damage":0, "hp":28, "raw_damage":2, "blocked":2,
			"reaction":"defense", "brace_actor_id":0.0, "brace_action_id":7.0, "brace_blocked":1.0}
	var other := {"kind":"contact", "attack":"counter", "threat":"flank",
			"actor_id":2, "victim_id":101, "action_id":14, "tick":20, "start_tick":0,
			"contact_tick":20, "damage":2, "hp":26, "raw_damage":2, "blocked":0}
	frame.heroes[1].hp = 26
	owner.brace_remaining = 0
	owner.reaction_spent = true
	frame.events = [hit, other, hit.duplicate()]
	frame.tick = 23
	frame.run.tick = frame.tick
	field.present(frame)
	await RenderingServer.frame_post_draw
	var contacts := field._contacts.get_children()
	if (contacts.size() != 2 or contacts[0].guardian != 0 or contacts[1].guardian != -1
			or arm._ready_blocks != 0 or arm._brace_response != 1.0
			or field._members[101]._model._brace_response != 0.0):
		_fail("Последний заряд должен дать один упор только у автора")
		return
	if not _arm_region(arm, "peak"):
		return
	var frames := Field.Impacts.FRAMES
	for i in range(1, frames + 1):
		frame.tick += 4
		frame.run.tick = frame.tick
		if i == 2:
			# Pause after the first decay, so a replay cannot hide at peak.
			frame.run.paused = true
			field.present(frame)
			await RenderingServer.frame_post_draw
			if not is_equal_approx(arm._brace_response, (frames - 1) / float(frames)):
				_fail("Пауза должна сохранять непиковую позу")
				return
			if not _arm_region(arm, "held"):
				return
			frame.run.paused = false
		field.present(frame)
		await RenderingServer.frame_post_draw
		if i == frames and not _arm_region(arm, "rest"):
			return
		field.present(frame)
		if not is_equal_approx(arm._brace_response, (frames - i) / float(frames)):
			_fail("Повтор пакета не должен перезапускать или ускорять возврат руки")
			return
	field.free()
	print("GL_GUARD_POSE_OK")
	quit(0)
