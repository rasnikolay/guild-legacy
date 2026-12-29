extends SceneTree

const Company := preload("res://actors/company.gd")
# Запуск после импорта в изолированном клиенте с display/window/size/no_focus.
# Аргумент frames дополнительно сохраняет последовательность для ролика 60 к/с.
const SIZE := Vector2i(584, 224)
const SET := {"blade":"b", "chest":"h", "gloves":"j", "boots":"l"}
var view := SubViewport.new()
var team: Array[Node2D] = []
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, clue: String) -> void:
	if not ok:
		failed = true
		push_error(clue)


func _run() -> void:
	create_timer(90).timeout.connect(func(): quit(1))
	var home := OS.get_environment("HOME")
	if DisplayServer.get_name() == "headless" or not root.unfocusable \
			or not home.begins_with("/private/tmp/gl-") or not OS.get_user_data_dir().begins_with(home + "/"):
		push_error("Для снимков нужны изолированный HOME и окно без фокуса.")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute("user://company")
	view.size_2d_override_stretch = true
	view.size_2d_override = SIZE
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	await _line()
	print("COMPANY_ACTORS ", OS.get_user_data_dir().path_join("company"))
	quit(int(failed))


func _line() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color("42535a")
	backdrop.size = SIZE
	view.add_child(backdrop)
	for id in [1, 2, 3]:
		var actor := Company.make(id)
		actor.position = Vector2(85 + team.size() * 184, 135)
		actor.scale = Vector2.ONE * 1.5
		view.add_child(actor)
		team.append(actor)
	for zoom: int in [1, 2]:
		view.size = SIZE * zoom
		_equip({})
		await _save("line", zoom)
		if zoom == 1: await _appearance()
		_equip({"blade":"a"})
		await _save("blade", zoom)
		_equip(SET)
		await _save("gear", zoom)
		for sample in [["walk", 0.21], ["windup", 0.54], ["strike", 0.0], ["hit", 0.26], ["fall", 1.0]]:
			_pose(sample[0], sample[1])
			await _save(sample[0], zoom)
		_pose("idle", 0)
	if OS.get_cmdline_user_args().has("frames"):
		for tick in 141:
			if tick < 54: _pose("walk", fmod(tick * 3.3 / 60, 1.0))
			elif tick < 68: _pose("idle", (tick - 54) / 102.0)
			elif tick < 100: _pose("windup", (tick - 68) / 32.0)
			elif tick < 117: _pose("strike", (tick - 100) / 17.0)
			elif tick < 128: _pose("hit", (tick - 117) / 11.0)
			else: _pose("idle", (tick - 128) / 102.0)
			await _save("row%03d" % tick, 2)


func _companions() -> Array:
	await process_frame
	RenderingServer.force_draw(false)
	var frame := view.get_texture().get_image()
	var result := []
	for left in [203, 387]:
		result.append(frame.get_region(Rect2i(left, 0, 184, SIZE.y)).get_data())
	return result


func _appearance() -> void:
	var plain := await _companions()
	_check(plain[0] != plain[1], "Спутники должны отличаться без предметов")
	for slot in SET:
		_equip({slot: SET[slot]})
		var worn := await _companions()
		for i in 2:
			_check(plain[i] != worn[i], "Должна быть видна смена %s у %d" % [slot, i+2])
	_equip({})
	_check(plain == await _companions(), "Снятие предметов должно вернуть исходный вид")
	_equip(SET)
	_pose("windup", 1.0)
	var contact := await _companions()
	_pose("strike", 0.0)
	_check(contact == await _companions(), "В момент контакта поза должна совпасть")
	_pose("idle", 0)


func _equip(shapes: Dictionary) -> void:
	for actor in team:
		actor.set_blade(false)
		actor.set_gear(shapes.has("chest"), shapes.has("gloves"), shapes.has("boots"))
		actor.set_shapes(shapes)


func _pose(action: String, phase: float) -> void:
	for actor in team:
		actor.pose(action, phase, Vector2.RIGHT)


func _save(label: String, zoom: int) -> void:
	await process_frame
	RenderingServer.force_draw(false)
	var filename := "user://company/%s-%dx.png" % [label, zoom]
	_check(view.get_texture().get_image().save_png(filename) == OK, "Сохранение " + label)
