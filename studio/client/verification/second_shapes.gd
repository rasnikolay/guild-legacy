extends SceneTree

# godot --headless --path client --script res://verification/second_shapes.gd
# Для second_shapes.png убрать --headless и добавить -- /абсолютный/путь/gl-second_shapes-*
# с единственным файлом .gl-test. Передавать путь без символических ссылок.
const Actor := preload("res://actors/b/actor.tscn")
const Art := preload("res://r02/gear/art.gd")
const SIZE := Vector2i(1280, 720)
const PREFIX := "gl-second_shapes-"
const SLOTS := ["blade", "chest", "gloves", "boots"]
const TITLES := ["Оружие", "Нагрудник", "Перчатки", "Сапоги"]
const GROUPS := ["abcdefg", "hi", "jk", "lm"]
const FULL := {"blade": "c", "chest": "i", "gloves": "k", "boots": "m"}
const POSES := [
	["idle", 0.25, Vector2.RIGHT],
	["walk", 0.375, Vector2(-1, -1)],
	["strike", 0.125, Vector2(1, 1)],
	["fall", 1.0, Vector2.LEFT],
]
# Точки из viewBox kit.svg, независимо от таблиц модели.
const ANCHORS := {
	"wide": Vector2(16, 16), "a": Vector2(96, 16),
	"b": Vector2(16, 48), "c": Vector2(96, 48),
	"d": Vector2(16, 80), "e": Vector2(96, 80),
	"f": Vector2(16, 112), "g": Vector2(96, 112),
	"chest": Vector2(26, 144), "h": Vector2(78, 144), "i": Vector2(130, 144),
	"gloves": Vector2(12, 172), "j": Vector2(36, 172), "k": Vector2(60, 172),
	"boots": Vector2(84, 172), "l": Vector2(108, 172), "m": Vector2(132, 172),
}


class Errors extends Logger:
	var failed := false

	func _log_error(_function, _file, _line, _code, _rationale, _editor_notify,
			error_type, _script_backtraces) -> void:
		if error_type != ERROR_TYPE_WARNING:
			failed = true


# В headless наблюдаем за вызовами настоящего рисунка до растеризации.
class Trace:
	extends "res://actors/b/actor.gd"
	var parts: Array[Vector2] = []
	var strokes: Array = []
	var staff := 0
	var grip := Vector3.ZERO

	func _draw() -> void:
		parts = []
		strokes = []
		staff = 0
		grip = Vector3.ZERO
		super._draw()

	func _part(anchor: Vector2, rect: Rect2) -> void:
		parts.append(anchor)
		super._part(anchor, rect)

	func _staff(hand: Vector2, angle: float, reach: float, light: float) -> void:
		staff += 1
		super._staff(hand, angle, reach, light)

	func _palm(at: Vector2, angle: float, opened: bool) -> void:
		if not opened:
			grip = Vector3(at.x, at.y, angle)
		super._palm(at, angle, opened)

	func _stroke(a: Vector2, b: Vector2, start: float, end: float, pigment: Color) -> void:
		strokes.append([a, b, start, end, pigment])
		super._stroke(a, b, start, end, pigment)

	func snapshot() -> Array:
		return [transform, _action, _phase, _forward, _right, _wide, parts, staff, grip, strokes]


var _errors := Errors.new()
var _view := SubViewport.new()
var _failure := ""
var _finished := false


func _initialize() -> void:
	OS.add_logger(_errors)
	create_timer(15.0, true, false, true).timeout.connect(_finish.bind("Превышено время проверки"))
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(_errors)


func _finish(reason: String) -> void:
	if _finished:
		return
	_finished = true
	if not reason.is_empty() or _errors.failed:
		printerr("GL_SECOND_SHAPES_FAILED ", "Ошибка движка или скрипта" if reason.is_empty() else reason)
		quit(1)
		return
	print("GL_SECOND_SHAPES_OK")
	quit(0)


func _expect(condition: bool, message: String) -> void:
	if not condition and _failure.is_empty():
		_failure = message


func _run() -> void:
	_view.size = SIZE
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_view)
	var args := OS.get_cmdline_user_args()
	var folder := ""
	if not args.is_empty():
		folder = args[0].replace("\\", "/")
		if args.size() != 1 or DisplayServer.get_name() == "headless" or not _fresh(folder):
			_finish("Нужны графика и новая абсолютная папка gl-second_shapes-* только с .gl-test")
			return
	var node := Actor.instantiate()
	if node.get_script() != preload("res://actors/b/actor.gd"):
		node.free()
		_finish("Изменился скрипт второй модели")
		return
	node.set_script(Trace)
	var actor := node as Trace
	_view.add_child(actor)
	actor.position = Vector2(640, 360)
	for pose: Array in POSES:
		await _check_pose(actor, pose)
		if _errors.failed or not _failure.is_empty():
			_finish(_failure)
			return
	actor.free()
	if not folder.is_empty():
		var saved := await _sheet(folder)
		_expect(saved, "Не записан лист second_shapes.png")
	_finish(_failure)


# Биты соответствуют местам в SLOTS. Переключаем только флаги, не повторяя set_shapes.
func _flags(actor: Trace, mask: int) -> void:
	actor.set_blade(bool(mask & 1))
	actor.set_gear(bool(mask & 2), bool(mask & 4), bool(mask & 8))


func _check_parts(actor: Trace, pose: Array, grip: Vector3, mask: int, shapes: Dictionary) -> void:
	var label := "%s / %d / %s" % [pose[0], mask, shapes]
	var direction: Vector2 = pose[2]
	_expect(actor.position == Vector2(640, 360) and actor._action == pose[0]
			and actor._phase == pose[1] and actor._forward.is_equal_approx(direction.normalized())
			and actor.grip.is_equal_approx(grip), "Изменилась поза " + label)
	_expect(actor._wide == bool(mask & 1), "Изменилась ширина " + label)
	var original := not shapes.has("blade") and (mask & 1) == 0
	_expect(actor.staff == int(original), "Неверное базовое оружие " + label)
	var total := 0
	for slot: int in SLOTS.size():
		if (slot == 0 and original) or (slot > 0 and (mask & (1 << slot)) == 0):
			continue
		var key: String = shapes.get(SLOTS[slot], "wide" if slot == 0 else SLOTS[slot])
		var count := 2 if slot >= 2 else 1
		total += count
		_expect(actor.parts.count(ANCHORS[key]) == count, "Неверная деталь %s / %s" % [key, label])
	_expect(actor.parts.size() == total, "Лишняя деталь " + label)


func _check_pose(actor: Trace, pose: Array) -> void:
	actor.pose(pose[0], pose[1], pose[2])
	await process_frame
	var base := actor.snapshot()
	var grip := actor.grip
	_expect(not actor.strokes.is_empty() and grip.is_finite() and grip != Vector3.ZERO,
			"Нет рисунка " + pose[0])
	_check_parts(actor, pose, grip, 0, {})
	for slot: int in SLOTS.size():
		var bit := 1 << slot
		_flags(actor, bit)
		await process_frame
		_check_parts(actor, pose, grip, bit, {})
		_flags(actor, 0)
		await process_frame
		_expect(actor.snapshot() == base, "Не сброшен слот %s / %s" % [pose[0], SLOTS[slot]])

	# Метка оружия работает при узком клинке. Метки защиты без вещи не действуют.
	actor.set_shapes(FULL)
	await process_frame
	_check_parts(actor, pose, grip, 0, {"blade": "c"})
	_flags(actor, 14)
	await process_frame
	_check_parts(actor, pose, grip, 14, {"blade": "c"})
	for slot in SLOTS.size():
		for shape: String in GROUPS[slot]:
			var sample := {SLOTS[slot]: shape}
			actor.set_shapes(sample)
			await process_frame
			_check_parts(actor, pose, grip, 14, sample)

	_flags(actor, 15)
	actor.set_shapes(FULL)
	await process_frame
	_check_parts(actor, pose, grip, 15, FULL)
	var equipped := actor.snapshot()
	var strokes := actor.strokes
	for slot: int in SLOTS.size():
		var rest := FULL.duplicate()
		rest.erase(SLOTS[slot])
		var mask := 15 ^ (1 << slot)
		_flags(actor, mask)
		await process_frame
		_check_parts(actor, pose, grip, mask, rest)
		_flags(actor, 15)
		await process_frame
		_check_parts(actor, pose, grip, 15, rest)
		actor.set_shapes(FULL)
		await process_frame
		_expect(actor.snapshot() == equipped, "Не восстановлен слот " + SLOTS[slot])

	# На паузе вызывающая сцена не меняет фазу. Принудительно рисуем и после ожидания.
	_expect(not actor.is_processing() and not actor.is_physics_processing(), "У модели есть свой цикл")
	for frame in 3:
		actor.queue_redraw()
		await process_frame
		_expect(actor.snapshot() == equipped, "Движение на паузе " + pose[0])
	actor.pose("windup", 0.75, Vector2.UP)
	await process_frame
	_expect(actor.strokes != strokes, "Нет смены позы " + pose[0])
	actor.pose(pose[0], pose[1], pose[2])
	await process_frame
	_expect(actor.snapshot() == equipped, "Повтор позы отличается " + pose[0])

	actor.set_shapes({"blade": "?", "chest": "j", "gloves": "l", "boots": ""})
	await process_frame
	_check_parts(actor, pose, grip, 15, {})
	actor.set_shapes(FULL)
	await process_frame
	_check_parts(actor, pose, grip, 15, FULL)
	actor.set_shapes({})
	await process_frame
	_check_parts(actor, pose, grip, 15, {})
	_flags(actor, 0)
	await process_frame
	_expect(actor.snapshot() == base, "Не восстановлен исходный вид " + pose[0])


func _fresh(path: String) -> bool:
	if not path.is_absolute_path() or "://" in path or path.begins_with("//") or path != path.simplify_path():
		return false
	if OS.get_name() != "Windows" and not path.begins_with("/"):
		return false
	if not path.get_file().begins_with(PREFIX) or path.get_file() == PREFIX:
		return false
	var part := path
	while part != part.get_base_dir():
		var parent := DirAccess.open(part.get_base_dir())
		if parent == null or parent.is_link(part):
			return false
		part = part.get_base_dir()
	var folder := DirAccess.open(path)
	if folder == null:
		return false
	folder.include_hidden = true
	if folder.list_dir_begin() != OK:
		return false
	var marker := path.path_join(".gl-test")
	return folder.get_next() == ".gl-test" and not folder.current_is_dir() \
			and not folder.is_link(marker) and FileAccess.file_exists(marker) and folder.get_next().is_empty()


func _cell(index: int) -> Vector2i:
	return Vector2i(28 + 176 * (index % 7), 66 if index < 7 else 383)


func _draw_sheet(canvas: Control, samples: Array) -> void:
	var art := Art.new(canvas)
	canvas.draw_rect(Rect2(Vector2.ZERO, Vector2(SIZE)), Art.INK)
	art.caption(28, 42, "Снаряжение второй модели", 28)
	art.caption(1252, 40, "Значок   /   На поле   /   Крупный план", 18, Art.SOFT, HORIZONTAL_ALIGNMENT_RIGHT)
	for i in samples.size():
		var origin := Vector2(_cell(i))
		var slot: int = samples[i].slot
		var shape: String = samples[i].shape
		canvas.draw_rect(Rect2(origin, Vector2(168, 304)), Color("#172833"))
		canvas.draw_rect(Rect2(origin, Vector2(168, 2)), Art.BRASS)
		art.caption(origin.x + 12, origin.y + 26, "Основа" if shape.is_empty() else TITLES[slot], 17)
		art.caption(origin.x + 154, origin.y + 26, shape, 19, Art.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
		if not shape.is_empty():
			art.icon(origin + Vector2(39, 81), slot, {"shape": shape}, 31)
		canvas.draw_line(origin + Vector2(12, 135), origin + Vector2(156, 135), Art.SLATE)


func _sheet(folder: String) -> bool:
	var canvas := Control.new()
	canvas.size = Vector2(SIZE)
	_view.add_child(canvas)
	var samples := []
	for slot in SLOTS.size():
		for shape: String in GROUPS[slot]:
			samples.append({"slot": slot, "shape": shape})
	samples.append({"slot": 0, "shape": ""})
	canvas.draw.connect(_draw_sheet.bind(canvas, samples))
	for i in samples.size():
		for enlarged in [false, true]:
			var actor = Actor.instantiate()
			canvas.add_child(actor)
			actor.position = Vector2(_cell(i)) + (Vector2(75, 276) if enlarged else Vector2(113, 115))
			actor.scale = Vector2.ONE * (1.7 if enlarged else 1.0)
			actor.pose("idle", 0.25, Vector2.RIGHT)
			actor.set_blade(false)
			actor.set_gear(true, true, true)
			actor.set_shapes({SLOTS[samples[i].slot]: samples[i].shape})
	await process_frame
	await RenderingServer.frame_post_draw
	var image := _view.get_texture().get_image()
	if image == null or image.get_size() != SIZE:
		return false
	# Сравниваем только модели на одном листе, без подписей, значков и эталона с другой машины.
	var seen := []
	for i in samples.size():
		var crop := Rect2i(_cell(i) + Vector2i(0, 138), Vector2i(168, 166))
		var pixels := image.get_region(crop).get_data()
		if pixels in seen:
			_expect(false, "Совпадают модели в ячейках %d и %d" % [seen.find(pixels) + 1, i + 1])
			return false
		seen.append(pixels)
	return not _errors.failed and _fresh(folder) and image.save_png(folder.path_join("second_shapes.png")) == OK
