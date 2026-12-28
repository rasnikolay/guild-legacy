extends SceneTree

# Из studio после экспорта в разрешённое окно, только для доверенного пакета.
# python3 -B - "/absolute/path/Guild Legacy Studio.app" <<'PYTHON'
# from tools import check_preview as c
# godot, pack, lib, script, _ = c.inputs(c.Path(c.sys.argv[1]), "field_peak")
# with c.tempfile.TemporaryDirectory(prefix="gl-peak-") as tmp:
#     work = c.Path(tmp).resolve()
#     cwd, root = work / "run", work / "case"
#     root.mkdir()
#     (root / ".gl-test").touch()
#     native = cwd / "native/bin"
#     native.mkdir(parents=True)
#     c.shutil.copy2(lib, native / c.LIBRARY)
#     c.shutil.copyfile(script, work / "verify.gd")
#     print(c.run(godot, pack, cwd, root, "assets", "peak"))
# PYTHON
# Проверяем цикл draw до растеризации. Видимость штрихов на экране и
# отсутствие подписей, выведенных напрямую шрифтом, сверяются вручную.
const BEFORE := [18, 19, 16, 17, 18]
const AFTER := [2, 3, 0, 1, 2]
var _field
var _frames := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if (DisplayServer.get_name() != "headless" or args.size() != 2 or args[1] != "peak"
			or not args[0].is_absolute_path() or not FileAccess.file_exists(args[0].path_join(".gl-test"))):
		_fail("Нужен изолированный каталог проверки")
		return
	_run.call_deferred()


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)


func _snapshot(tick: int, paused := false) -> Dictionary:
	var targets := []
	for i in BEFORE.size():
		targets.append({"id":i+1, "max_hp":BEFORE[i], "hp":BEFORE[i] if tick == 15 else AFTER[i],
				"shield":0, "max_shield":0})
	return {"run":{"id":"1","cycle":1,"room":2,"scene_id":2,"route_id":2,
			"tick":tick,"speed":4,"paused":paused}, "tick":tick, "finished":false, "selected":1,
			"heroes":[{"actor_id":0,"hero_id":"1","slot":0,"selected":1,"hp":30,"max_hp":30,
					"equipment":{"shapes":{"blade":"d"}}}], "targets":targets, "events":[]}


func _drawn(key: int) -> void:
	_frames[key] = Engine.get_process_frames()


func _state() -> Array:
	var result := [_field._tick, _field._hero._model._action, _field._hero._model._phase]
	for hit in _field._contacts.get_children():
		var victim = _field._targets[hit.victim_id]
		result.append([hit.get_instance_id(), hit.position, hit._age, victim.position,
				victim._model._action, victim._model._phase, victim._cuts.duplicate()])
	return result


func _peak() -> bool:
	if (not _frames.has(0) or _frames.size() != 11 or _field._contacts.get_child_count() != 5
			or _field._hero._model._action != "strike" or _field._hero._model._phase != 0.0):
		return false
	for frame in _frames.values():
		if frame != _frames[0]:
			return false
	var seen := {}
	for hit in _field._contacts.get_children():
		var id: int = hit.victim_id
		if id < 1 or id > 5 or seen.has(id) or not hit.shown or hit._age != 0 or not hit.fan:
			return false
		if not _frames.has(id) or not _frames.has(-id):
			return false
		seen[id] = true
		var victim = _field._targets[id]
		var expected := "fall" if AFTER[id-1] == 0 else "hit"
		if (hit.action_id != 7 or hit.actor_id != 0 or hit.tick != 16
				or victim._model._action != expected or victim._model._phase != 0.0
				or victim._cuts.size() != 1 or not victim._model.is_visible_in_tree()
				or hit.position.distance_to(_field._mark(0, id)) > 0.01):
			return false
		var cut: Rect2 = victim._cuts[0]
		var unit := 58.0 / float(BEFORE[id-1])
		if (not is_equal_approx(cut.position.x, -29.0 + unit * AFTER[id-1])
				or not is_equal_approx(cut.size.x, unit * 16)):
			return false
	return _field.find_children("*", "Label", true, false).is_empty()


func _tap(key: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.pressed = pressed
		root.push_input(event, true)


func _click(actor: int) -> void:
	var move := InputEventMouseMotion.new()
	move.position = _field._members[actor].to_global(Vector2(0, -26))
	root.push_input(move, true)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = move.position
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event, true)


func _focus_case() -> bool:
	var left := Button.new()
	var right := Button.new()
	root.add_child(left)
	root.add_child(right)
	left.position = Vector2(30, 12)
	right.position = Vector2(100, 12)
	left.focus_neighbor_right = left.get_path_to(right)
	var team := _snapshot(15)
	team.heroes.append({"actor_id":101,"hero_id":"2","slot":2,"selected":2,
			"hp":30,"max_hp":30,"equipment":{}})
	_field.start(2, team, {})
	await process_frame
	_click(0)
	if _field._focus._actor != 0:
		return false
	_tap(KEY_RIGHT)
	if _field._focus._actor != 101:
		return false
	left.grab_focus()
	_tap(KEY_RIGHT)
	if not right.has_focus() or _field._focus._actor != -1:
		return false
	_click(101)
	if _field._focus._actor != 101:
		return false
	team.run.id = "2"
	_field.start(2, team, {})
	left.queue_free()
	right.queue_free()
	return _field._focus._actor == -1 and not _field._focus.has_focus()


func _run() -> void:
	var packed := load("res://r02/field/field.tscn") as PackedScene
	if packed == null:
		_fail("Нет сцены поля")
		return
	_field = packed.instantiate()
	root.add_child(_field)
	if not await _focus_case():
		_fail("Фокус поля, кнопок или смены отряда")
		return
	var start := _snapshot(15)
	start.windups = [{"kind":"started","attack":"power_strike","tick":0,"contact_tick":16,
			"actor_id":0,"action_id":7,"victim_id":1,"target_id":1,"victim_ids":[1,2,3,4,5]}]
	_field.start(2, start, {})
	await process_frame
	await process_frame
	if _field._hero._model._action != "windup" or _field._contacts.get_child_count() != 0:
		_fail("Вход в замах")
		return
	_click(0)
	if _field._focus._actor != 0:
		_fail("Фокус героя до контакта")
		return
	var packet := _snapshot(19)
	for id in [3, 5, 1, 4, 2]:
		packet.events.append({"kind":"contact","attack":"power_strike","tick":16,"contact_tick":16,
				"actor_id":0,"action_id":7,"victim_id":id,"target_id":id,"damage":16,"start_tick":0,
				"hp":AFTER[id-1],"shield_loss":0,"shield":0})
	_field.present(packet)
	_field._hero._model.draw.connect(_drawn.bind(0), CONNECT_ONE_SHOT)
	for hit in _field._contacts.get_children():
		hit.draw.connect(_drawn.bind(hit.victim_id), CONNECT_ONE_SHOT)
		_field._targets[hit.victim_id]._model.draw.connect(_drawn.bind(-hit.victim_id), CONNECT_ONE_SHOT)
	await process_frame
	await process_frame
	if not _peak():
		_fail("Раздельные реакции и пик должны попасть в один кадр")
		return
	var held := _state()
	_field.present(_snapshot(19, true))
	_click(0)
	await process_frame
	await process_frame
	if held != _state() or _field._focus._actor != -1:
		_fail("Пауза изменила пик")
		return
	_field.present(_snapshot(23))
	await process_frame
	await process_frame
	if _field._contacts.get_child_count() != 5 or _field._hero._model._phase <= 0.0:
		_fail("Нет продолжения после паузы")
		return
	for hit in _field._contacts.get_children():
		if hit._age != 6 or _field._targets[hit.victim_id]._model._phase <= 0.0:
			_fail("Сбился ход реакции")
			return
	_field.free()
	print("GL_RESOURCES_PEAK_OK")
	quit(0)
