extends SceneTree

# godot --headless --path client --script res://verification/shapes.gd
# Для shapes.png убрать --headless и добавить -- /абсолютный/путь/gl-shapes-* с .gl-test.
const Art := preload("res://r02/gear/art.gd")
const Gear := preload("res://r02/gear/gear.tscn")
const Fighter := preload("res://r02/field/fighter.gd")
const Hero := preload("res://actors/a/actor.tscn")
const SIZE := Vector2i(1280, 720)
const SLOTS := ["blade", "chest", "gloves", "boots"]
const GROUPS := ["abcdefg", "hi", "jk", "lm"]
const TITLES := ["Оружие", "Нагрудник", "Перчатки", "Сапоги"]
# Независимые от таблиц в скриптах точки привязки в viewBox trim.svg.
const ANCHORS := {
	"a": Vector2(16, 16), "b": Vector2(80, 16), "c": Vector2(16, 48),
	"d": Vector2(80, 48), "e": Vector2(16, 80), "f": Vector2(80, 80),
	"g": Vector2(16, 112), "h": Vector2(80, 112), "i": Vector2(112, 112),
	"j": Vector2(16, 144), "k": Vector2(48, 144),
	"l": Vector2(80, 144), "m": Vector2(112, 144),
}


class Errors extends Logger:
	var failed := false

	func _log_error(_function, _file, _line, _code, _rationale, _editor_notify,
			error_type, _script_backtraces) -> void:
		if error_type != ERROR_TYPE_WARNING:
			failed = true


# В headless сравниваем многоугольники настоящего icon до растеризации.
class IconTrace:
	extends "res://r02/gear/art.gd"
	var plates: Array = []
	var selected := ""

	func _init(canvas: Control) -> void:
		super(canvas)

	func sample(slot: int, item: Dictionary, radius: float) -> Array:
		plates = []
		selected = ""
		icon(Vector2(50, 50), slot, item, radius)
		return plates

	func _shape(shape: String, color: Color) -> void:
		selected = shape
		super._shape(shape, color)

	func _plate(tone: Color, vertices: Array) -> void:
		if not _shade:
			plates.append(vertices)
		super._plate(tone, vertices)


class HeroTrace:
	extends "res://r02/field/knight/actor.gd"
	var drawn: Array[Vector2] = []
	var sword: Array = []

	func _draw() -> void:
		drawn.clear()
		sword.clear()
		super._draw()

	func _shaped_blade(shine: float) -> void:
		sword.append(["blade", _blade_trim])
		super._shaped_blade(shine)

	func _shaped_hilt() -> void:
		sword.append(["hilt", _blade_trim])
		super._shaped_hilt()

	func _original_sword(shine: float) -> void:
		sword.append(["original", _blade_trim, _wide])
		super._original_sword(shine)

	func _trim(anchor: Vector2, rect: Rect2 = Rect2(-14, -14, 28, 28)) -> void:
		# У части рукоятей есть накладка. Она не определяет силуэт оружия.
		if anchor != _blade_trim:
			drawn.append(anchor)
		super._trim(anchor, rect)


var _errors := Errors.new()
var _view := SubViewport.new()
var _failure := ""
var _icons_checked := false


func _initialize() -> void:
	OS.add_logger(_errors)
	create_timer(15.0, true, false, true).timeout.connect(_timeout)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(_errors)


func _timeout() -> void:
	printerr("GL_SHAPES_FAILED Превышено время проверки")
	quit(1)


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
		if args.size() != 1 or DisplayServer.get_name() == "headless" or not _valid_folder(folder):
			printerr("GL_SHAPES_FAILED Нужны графика и абсолютная папка gl-shapes-* с .gl-test")
			quit(1)
			return
		folder = folder.simplify_path()

	var canvas := Control.new()
	canvas.size = Vector2(SIZE)
	canvas.draw.connect(_check_icons.bind(canvas), CONNECT_ONE_SHOT)
	_view.add_child(canvas)
	await process_frame
	await process_frame
	_expect(_icons_checked, "Не завершена отрисовка значков")
	canvas.free()
	if _failure.is_empty() and not _errors.failed:
		var completed := await _check_changes()
		_expect(completed, "Не завершена смена вещей")
	if not folder.is_empty() and _failure.is_empty() and not _errors.failed:
		var saved := await _sheet(folder)
		_expect(saved, "Не записан лист shapes.png")
	if _errors.failed or not _failure.is_empty():
		printerr("GL_SHAPES_FAILED ", "Ошибка движка или скрипта" if _failure.is_empty() else _failure)
		quit(1)
		return
	print("GL_SHAPES_OK")
	quit(0)


func _item(shape: String, number: int) -> Dictionary:
	# Обе копии должны иметь один профиль и разные ID, неразличимые в float.
	# У LegacyBlade широкий профиль задаёт чётный ID, у прочих клинков — синее качество.
	var suffix := number
	if shape in ["b", "c"]:
		suffix = 100 + 2 * number + int(shape == "b")
	return {"id": "340282366920938463463374607431768211%03d" % suffix,
			"key": "key-%d" % number, "name": "Образец", "shape": shape,
			"wide": shape in ["c", "e"], "can_equip": true}


func _check_icons(canvas: Control) -> void:
	var art := IconTrace.new(canvas)
	for radius: float in [28.0, 31.0, 41.0]:
		var seen := []
		for slot in SLOTS.size():
			var base := _item("", 1)
			base.erase("shape")
			var original := art.sample(slot, base, radius)
			_expect(not original.is_empty(), "Нет базового рисунка " + SLOTS[slot])
			for shape: String in ANCHORS.keys() + ["", "?"]:
				var label := "%s / %s / %d" % [SLOTS[slot], shape, radius]
				var item := _item(shape, 1)
				if shape.is_empty() or shape not in GROUPS[slot]:
					item.wide = false
					_expect(art.sample(slot, item, radius) == original and art.selected.is_empty(),
							"Изменён базовый рисунок " + label)
					continue
				var plates := art.sample(slot, item, radius)
				_expect(art.selected == shape and not plates.is_empty() and plates != original
						and plates not in seen, "Не различается форма " + label)
				seen.append(plates)
				_expect(art.sample(slot, _item(shape, 2), radius) == plates,
						"Рисунок зависит от ID " + label)
		_expect(seen.size() == 13, "Не все формы отрисованы")
	_icons_checked = true


func _check_model(model: HeroTrace, expected: Dictionary) -> void:
	if expected.has("blade"):
		var anchor: Vector2 = ANCHORS[expected.blade]
		_expect(model.sword == [["blade", anchor], ["hilt", anchor]],
				"Ожидались одно лезвие и одна рукоять формы " + expected.blade)
	else:
		_expect(model.sword == [["original", Vector2.ZERO, model._wide]],
				"Без известной формы должно быть отрисовано одно исходное оружие целиком")
	var total := 0
	for slot: String in expected:
		if slot == "blade":
			continue
		var count := 2 if slot in ["gloves", "boots"] else 1
		total += count
		_expect(model.drawn.count(ANCHORS[expected[slot]]) == count,
				"На модели неверная деталь %s / %s" % [slot, expected[slot]])
	_expect(model.drawn.size() == total, "На модели осталась лишняя деталь")
	_expect(model._action == "idle" and model._phase == 0.25 and model._forward == Vector2.RIGHT,
			"Смена вещи изменила позу")


func _check_changes() -> bool:
	var gear = Gear.instantiate()
	var fighter := Fighter.new()
	_view.add_child(gear)
	_view.add_child(fighter)
	var equipment := {"wide": false, "chest": true, "gloves": true, "boots": true, "shapes": {}}
	fighter.founder(Vector2(600, 400), equipment)
	var model = fighter._model
	if model.get_script() != preload("res://r02/field/knight/actor.gd"):
		return false
	model.set_script(HeroTrace)
	model.pose("idle", 0.25, Vector2.RIGHT)
	var requests := []
	gear.equip_requested.connect(func(key: String): requests.append(key))
	var slots := []
	for i in SLOTS.size():
		slots.append({"worn": _item("", i), "items": []})
	var expected := {}
	var number := 10
	for slot in SLOTS.size():
		for shape: String in GROUPS[slot]:
			var twin := _item(shape, number)
			var target := _item(shape, number + 1)
			number += 2
			slots = slots.duplicate(true)
			slots[slot].items = [twin, target]
			gear.present({"slots": slots, "focus_id": target.id, "reduced_motion": true})
			await process_frame
			_expect(gear._rows[1]._marked and gear._board._chosen == target
					and gear._board._slot == slot, "Неверная карточка " + shape)
			requests.clear()
			gear._equip.pressed.emit()
			_expect(requests == [target.key], "Неверный ключ замены " + shape)

			# Новый снимок экрана после ответа. Модель получает метки именно надетых вещей.
			slots = slots.duplicate(true)
			slots[slot].items = [twin, slots[slot].worn]
			slots[slot].worn = target
			gear.present({"slots": slots, "reduced_motion": true})
			_expect(not gear._board._stock and gear._board._chosen == target
					and gear._slots[slot]._item == target, "После замены выбран другой ID " + shape)
			equipment.wide = gear._slots[0]._item.wide
			for i in SLOTS.size():
				equipment.shapes[SLOTS[i]] = gear._slots[i]._item.shape
			fighter.equip(equipment)
			expected[SLOTS[slot]] = shape
			await process_frame
			_check_model(model, expected)
			_expect(model._wide == equipment.wide, "Изменился профиль клинка " + shape)
			if not _failure.is_empty() or _errors.failed:
				return false

	model.set_shapes({"blade": "?", "chest": "i", "gloves": "m", "boots": "h"})
	await process_frame
	_check_model(model, {"chest": "i"})
	_expect(model._chest and model._gloves and model._boots and model._wide == equipment.wide,
			"Неизвестная метка изменила базовое снаряжение")
	model.set_shapes({"blade": "i", "chest": "j", "gloves": "", "boots": "?"})
	await process_frame
	_check_model(model, {})
	model.set_blade(true)
	model.set_shapes({"blade": "c", "boots": "l"})
	await process_frame
	_check_model(model, {"blade": "c", "boots": "l"})
	model.set_gear(true, true, false)
	await process_frame
	_check_model(model, {"blade": "c"})
	model.set_shapes({"blade": "", "boots": "m"})
	model.set_gear(true, true, true)
	await process_frame
	_check_model(model, {})
	_expect(model._wide, "Пустая метка сбросила широкий профиль")
	model.set_blade(equipment.wide)
	model.set_shapes(expected)
	await process_frame
	_check_model(model, expected)
	model.set_shapes({})
	await process_frame
	_check_model(model, {})
	gear.free()
	fighter.free()
	return true


func _valid_folder(path: String) -> bool:
	if not path.is_absolute_path() or "://" in path or path.begins_with("//") or ".." in path.split("/"):
		return false
	if OS.get_name() != "Windows" and not path.begins_with("/"):
		return false
	path = path.simplify_path()
	if not path.get_file().begins_with("gl-shapes-") or path.get_file() == "gl-shapes-":
		return false
	var folder := DirAccess.open(path)
	if folder == null or folder.is_link(path):
		return false
	var marker := path.path_join(".gl-test")
	var target := path.path_join("shapes.png")
	return folder.file_exists(marker) and not folder.is_link(marker) \
			and not folder.is_link(target) and not folder.dir_exists(target)


func _cell(index: int) -> Vector2i:
	return Vector2i(28 + 176 * (index % 7), 66 if index < 7 else 383)


func _draw_sheet(canvas: Control, samples: Array) -> void:
	var art := Art.new(canvas)
	canvas.draw_rect(Rect2(Vector2.ZERO, Vector2(SIZE)), Art.INK)
	art.caption(28, 42, "Снаряжение", 28, Art.PAPER)
	art.caption(1252, 40, "Склад   /   Карточка   /   На герое", 18, Art.SOFT, HORIZONTAL_ALIGNMENT_RIGHT)
	for i in samples.size():
		var origin := Vector2(_cell(i))
		var slot: int = samples[i].slot
		var item: Dictionary = samples[i].item
		canvas.draw_rect(Rect2(origin, Vector2(168, 304)), Color("#172833"))
		canvas.draw_rect(Rect2(origin, Vector2(168, 2)), Art.BRASS)
		var title: String = TITLES[slot] if not item.shape.is_empty() else "Основа"
		art.caption(origin.x + 12, origin.y + 26, title, 17)
		art.caption(origin.x + 154, origin.y + 26, item.shape, 19, Art.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
		art.icon(origin + Vector2(39, 79), slot, item, 31)
		art.icon(origin + Vector2(119, 79), slot, item, 41)
		canvas.draw_line(origin + Vector2(12, 131), origin + Vector2(156, 131), Art.SLATE)


func _sheet(folder: String) -> bool:
	var canvas := Control.new()
	canvas.size = Vector2(SIZE)
	_view.add_child(canvas)
	var samples := []
	for slot in SLOTS.size():
		for shape: String in GROUPS[slot]:
			samples.append({"slot": slot, "item": _item(shape, samples.size())})
	samples.append({"slot": 0, "item": _item("", 13)})
	canvas.draw.connect(_draw_sheet.bind(canvas, samples))
	for i in samples.size():
		var actor = Hero.instantiate()
		canvas.add_child(actor)
		actor.position = Vector2(_cell(i)) + Vector2(55, 272)
		actor.scale = Vector2.ONE * 1.8
		actor.pose("idle", 0.25, Vector2(1, 0.25))
		actor.set_blade(samples[i].item.wide)
		actor.set_gear(true, true, true)
		actor.set_shapes({SLOTS[samples[i].slot]: samples[i].item.shape})
	await process_frame
	await RenderingServer.frame_post_draw
	var image := _view.get_texture().get_image()
	if image == null or image.get_size() != SIZE:
		return false
	# Сравниваем только рисунки на одинаковом фоне, без надписей и рамок.
	for crop: Rect2i in [Rect2i(6, 46, 66, 66), Rect2i(76, 36, 86, 86), Rect2i(0, 134, 168, 170)]:
		var seen := []
		for i in samples.size():
			var pixels := image.get_region(Rect2i(_cell(i) + crop.position, crop.size)).get_data()
			_expect(pixels not in seen, "Совпадают рисунки в ячейке %d, область %s" % [i + 1, crop])
			seen.append(pixels)
	return _valid_folder(folder) and image.save_png(folder.path_join("shapes.png")) == OK
