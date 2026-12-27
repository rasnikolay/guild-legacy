extends SceneTree

# godot --headless --path client --script res://verification/actors.gd
const SCENES := {
	"a": "res://actors/a/actor.tscn",
	"b": "res://actors/b/actor.tscn",
	"c": "res://actors/c/actor.tscn",
	"place_a": "res://places/a/location.tscn",
	"place_b": "res://places/b/location.tscn",
	"light": "res://sky/light/rays.tscn",
	"rain": "res://sky/rain/weather.tscn",
	"stage": "res://volume/stage.tscn",
}
const ACTORS := ["a", "b", "c"]
const LAYERS := ["place_a", "place_b", "light", "rain"]
const ACTIONS := ["idle", "walk", "windup", "strike", "hit", "fall"]
const DIRECTIONS := [Vector2.ZERO, Vector2.RIGHT, Vector2(-1, -1), Vector2(1, 1),
		Vector2.UP, Vector2.LEFT]
const LAST_TICK := 48

# Ошибка внутри вызываемого метода с void не прерывает вызывающий скрипт.
class Errors extends Logger:
	var failed := false

	func _log_error(_function, _file, _line, _code, _rationale, _editor_notify,
			error_type, _script_backtraces) -> void:
		if error_type != ERROR_TYPE_WARNING:
			failed = true


# У процедурных рисунков нет дочерних узлов суставов. Записываем аргументы
# настоящего _draw до растеризации. Каждый кадр получает новый массив точек.
class TraceA:
	extends "res://actors/a/actor.gd"
	var points: Array = []

	func _draw() -> void:
		points = []
		super._draw()

	func _stroke(a: Vector2, b: Vector2, start: float, end: float, pigment: Color) -> void:
		points.append(a)
		points.append(b)
		super._stroke(a, b, start, end, pigment)

	func _detail(texture: Texture2D, at: Vector2, size: Vector2, angle: float = 0.0) -> void:
		points.append(at)
		super._detail(texture, at, size, angle)


class TraceB:
	extends "res://actors/b/actor.gd"
	var points: Array = []

	func _draw() -> void:
		points = []
		super._draw()

	func _stroke(a: Vector2, b: Vector2, start: float, end: float, pigment: Color) -> void:
		points.append(a)
		points.append(b)
		super._stroke(a, b, start, end, pigment)


class TraceC:
	extends "res://actors/c/actor.gd"
	var points: Array = []

	func _draw() -> void:
		points = []
		super._draw()

	func _detail(texture: Texture2D, at: Vector2, size: Vector2, angle: float = 0.0) -> void:
		points.append(at)
		super._detail(texture, at, size, angle)


class TraceRain:
	extends "res://sky/rain/weather.gd"
	var points: Array = []

	func _draw() -> void:
		points = []
		super._draw()

	func _draw_splash(at: Vector2, age: float, tint: Color) -> void:
		points.append(at)
		points.append(age)
		super._draw_splash(at, age, tint)


const TRACES := {"a": TraceA, "b": TraceB, "c": TraceC, "rain": TraceRain}
var _errors := Errors.new()
var _failure := ""
var _views: Array[SubViewport] = []
var _finished := false


func _initialize() -> void:
	OS.add_logger(_errors)
	create_timer(15.0, true, false, true).timeout.connect(_timeout)
	_run.call_deferred()


func _timeout() -> void:
	if _finished:
		return
	_finished = true
	# При аварийном выходе узлы остаются у дерева до его остановки.
	# Нельзя удалять их из-под ожидающих process_frame проверок.
	OS.remove_logger(_errors)
	printerr("GL_STUDIO_ACTORS_FAILED timeout")
	quit(1)


func _finish() -> void:
	if _finished:
		return
	_finished = true
	for view in _views:
		view.queue_free()
	await process_frame
	OS.remove_logger(_errors)
	if _failure.is_empty() and not _errors.failed:
		print("GL_STUDIO_ACTORS_OK")
		quit(0)
	else:
		var reason := "ошибка движка или скрипта" if _failure.is_empty() else _failure
		printerr("GL_STUDIO_ACTORS_FAILED ", reason)
		quit(1)


func _expect(condition: bool, message: String) -> void:
	if not condition and _failure.is_empty():
		_failure = message


func _load_set(traced: bool) -> Dictionary:
	var view := SubViewport.new()
	view.size = Vector2i(1280, 720)
	view.own_world_3d = true
	root.add_child(view)
	_views.append(view)
	var scenes := {}
	for key: String in SCENES:
		var packed := load(SCENES[key]) as PackedScene
		if packed == null or not packed.can_instantiate():
			_expect(false, key + ": загрузка")
			return {}
		var node := packed.instantiate()
		if node == null:
			_expect(false, key + ": создание экземпляра")
			return {}
		var method := "pose" if key in ACTORS else "set_environment"
		if key == "stage":
			method = "set_time"
		var valid_type := (node is Node3D) if key == "stage" else (node is Node2D)
		if not valid_type or not node.has_method(method):
			node.free()
			_expect(false, key + ": корень или API")
			return {}
		# Только первый экземпляр в памяти. Второй работает с исходным скриптом.
		if traced and key in TRACES:
			if node.get_script() != TRACES[key].get_base_script():
				node.free()
				_expect(false, key + ": изменился базовый скрипт")
				return {}
			node.set_script(TRACES[key])
		if key in ACTORS:
			(node as Node2D).position = Vector2(400 + ACTORS.find(key) * 200, 455)
		view.add_child(node)
		scenes[key] = node
	return scenes


func _apply(scenes: Dictionary, tick: int, day := 0.9, wet := 0.7, wind := 0.75) -> void:
	# Один такт = 0,1 с. Меняется шаг выборки, время движка не масштабируется.
	var seconds := tick / 10.0
	var index := mini(floori(tick / 8.0), ACTIONS.size() - 1)
	var phase := (tick - 8 * index) / 8.0
	var direction: Vector2 = DIRECTIONS[index]
	var aim := Vector2.RIGHT if direction.is_zero_approx() else direction.normalized()
	for key: String in ACTORS:
		var actor = scenes[key]
		var anchor: Vector2 = actor.position
		actor.pose(ACTIONS[index], phase, direction)
		_expect(actor.position == anchor, key + ": смещение опоры")
		_expect(actor._action == ACTIONS[index] and actor._phase == phase
				and actor._forward.is_equal_approx(aim), key + ": поза и направление")
	for key: String in LAYERS:
		scenes[key].set_environment(seconds, day, wet, wind)
	scenes.stage.set_time(seconds)


func _collect_3d(node: Node, values: Array) -> void:
	if node is Node3D:
		values.append(node.transform)
		values.append(node.visible)
	for child in node.get_children():
		_collect_3d(child, values)


func _snapshot(scenes: Dictionary) -> Dictionary:
	var state := {}
	for key: String in ACTORS:
		var actor = scenes[key]
		state[key] = [actor.transform, actor._action, actor._phase, actor._forward, actor._right]
		if "points" in actor:
			_expect(not actor.points.is_empty(), key + ": нет точек позы")
			state[key].append_array(actor.points)
	state.a.append_array([scenes.a._wide, scenes.a._chest, scenes.a._gloves, scenes.a._boots])
	state.c.append(scenes.c._guard)

	state.place_a = []
	for sprite: Sprite2D in scenes.place_a.get_children():
		state.place_a.append_array([sprite.transform, sprite.modulate])
	state.place_b = []
	for sprite: Sprite2D in scenes.place_b.get_children():
		state.place_b.append(sprite.material.get_shader_parameter(&"conditions"))
	var light: Polygon2D = scenes.light.get_node("Light")
	state.light = [light.visible]
	if light.visible:
		for uniform in [&"sun", &"sway", &"flow"]:
			state.light.append(light.material.get_shader_parameter(uniform))
	var rain = scenes.rain
	state.rain = [rain._seconds, rain._daylight, rain._rain, rain._wind]
	if "points" in rain:
		state.rain.append_array(rain.points)
	state.stage = []
	_collect_3d(scenes.stage, state.stage)
	for key: String in state:
		for value in state[key]:
			match typeof(value):
				TYPE_FLOAT:
					_expect(is_finite(value), key + ": число")
				TYPE_VECTOR2, TYPE_VECTOR4, TYPE_TRANSFORM2D, TYPE_TRANSFORM3D:
					_expect(value.is_finite(), key + ": координаты")
				TYPE_COLOR:
					_expect(Vector4(value.r, value.g, value.b, value.a).is_finite(), key + ": цвет")
				TYPE_BOOL, TYPE_STRING:
					pass
				_:
					_expect(false, key + ": нет данных кадра")
	return state


func _same(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if typeof(a[i]) != typeof(b[i]):
			return false
		match typeof(a[i]):
			TYPE_FLOAT:
				if not is_equal_approx(a[i], b[i]):
					return false
			TYPE_VECTOR2, TYPE_VECTOR4, TYPE_TRANSFORM2D, TYPE_TRANSFORM3D, TYPE_COLOR:
				if not a[i].is_equal_approx(b[i]):
					return false
			_:
				if a[i] != b[i]:
					return false
	return true


func _compare(actual: Dictionary, expected: Dictionary, reason: String) -> void:
	for key: String in SCENES:
		_expect(_same(actual[key], expected[key]), key + ": " + reason)


func _appearance(scenes: Dictionary, control: Dictionary, parked: Dictionary) -> void:
	var initial := _snapshot(scenes)
	var base: Array = scenes.a.points
	var guarded: Array = scenes.c.points
	for gear in [[true, false, false], [false, true, false], [false, false, true]]:
		scenes.a.set_gear(gear[0], gear[1], gear[2])
		await process_frame
		_snapshot(scenes)
		_expect([scenes.a._chest, scenes.a._gloves, scenes.a._boots] == gear
				and not _same(base, scenes.a.points), "a: смена одежды")
		_compare(_snapshot(control), parked, "изоляция одежды")
	scenes.a.set_gear(false, false, false)
	await process_frame
	_compare(_snapshot(scenes), initial, "возврат одежды")
	scenes.a.set_blade(true)
	scenes.c.set_guard(false)
	scenes.stage.get_node("A").set_blade(true)
	await process_frame
	var changed := _snapshot(scenes)
	_expect(scenes.a._wide and not _same(base, scenes.a.points), "a: профиль")
	_expect(not scenes.c._guard and not _same(guarded, scenes.c.points), "c: режим")
	_expect(not _same(initial.stage, changed.stage), "stage: профиль")
	_compare(_snapshot(control), parked, "изоляция переключений")
	scenes.a.set_blade(false)
	scenes.c.set_guard(true)
	scenes.stage.get_node("A").set_blade(false)
	await process_frame
	_compare(_snapshot(scenes), initial, "возврат после переключений")


func _playback(active: Dictionary) -> Dictionary:
	var reference := {}
	var walk := {}
	var splashes: Array = []
	for tick in range(LAST_TICK + 1):
		_apply(active, tick)
		await process_frame
		var current := _snapshot(active)
		if tick % 4 == 0:
			reference[tick] = current
		if tick == 8:
			for key: String in ACTORS:
				walk[key] = active[key].points
		if tick == 12:
			for key: String in ACTORS:
				_expect(not _same(walk[key], active[key].points), key + ": нет движения")
			for key: String in ["place_a", "place_b", "light", "stage"]:
				_expect(not _same(reference[8][key], current[key]), key + ": нет движения")
		if not active.rain.points.is_empty():
			splashes.append(active.rain.points)
		if _errors.failed or not _failure.is_empty():
			return {}
	_expect(_same(reference[0].stage, reference[LAST_TICK].stage), "stage: возврат через 4,8 с")
	_expect(splashes.size() > 1 and not _same(splashes.front(), splashes.back()), "rain: движение")
	for tick in range(0, LAST_TICK + 1, 4):
		_apply(active, tick)
		await process_frame
		_compare(_snapshot(active), reference[tick], "×4, такт %d" % tick)
	return reference[28]


func _weather(active: Dictionary) -> void:
	_apply(active, 28, 1.0, 0.0, 0.0)
	await process_frame
	var dry := _snapshot(active)
	_expect(active.light.get_node("Light").visible and active.rain.points.is_empty()
			and active.rain._rain == 0.0, "Сухой день")
	_apply(active, 28, 1.0, 1.0, 1.0)
	await process_frame
	var wet := _snapshot(active)
	for key: String in ["place_a", "place_b"]:
		_expect(not _same(dry[key], wet[key]), key + ": погода")
	_expect(not active.light.get_node("Light").visible and active.rain._rain == 1.0, "Дождь")
	_apply(active, 28, 1.0, 0.0, 0.0)
	await process_frame
	_compare(_snapshot(active), dry, "возврат погоды")
	_apply(active, 28, 0.0, 0.0, 0.0)
	await process_frame
	_expect(not active.light.get_node("Light").visible, "Свет ночью")


func _run() -> void:
	var active := _load_set(true)
	var control := _load_set(false)
	if active.is_empty() or control.is_empty():
		_finish()
		return
	await process_frame
	_apply(control, 19, 0.5, 0.35, 0.25)
	await process_frame
	var parked := _snapshot(control)
	var reference := await _playback(active)
	if reference.is_empty() or _errors.failed or not _failure.is_empty():
		_finish()
		return
	_compare(_snapshot(control), parked, "изоляция экземпляров")
	_apply(active, 28)
	await process_frame
	_compare(_snapshot(active), reference, "перемотка")
	for frame in 3:
		await process_frame
		_compare(_snapshot(active), reference, "пауза")
	await _appearance(active, control, parked)
	await _weather(active)
	_compare(_snapshot(control), parked, "изоляция погоды")
	_finish()
