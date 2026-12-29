extends "res://verification/parallax_entry.gd"

# Тот же изолированный учебный профиль, что у parallax_entry.gd.
# Только вход через ворота и возврат к уже доступному выбору.
const Page := preload("res://studio/chapters/page.gd")
var _chapters: Page
var _orders := 0


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(home.begins_with("/private/tmp/gl-") and OS.get_environment("CFFIXED_USER_HOME") == home
			and OS.get_user_data_dir().begins_with(home + "/") and AudioServer.get_driver_name() == "Dummy",
			"Нужно изолированное окружение"): return
	root.size = Vector2i(1710, 1040)
	if not await _start(): return
	_menu = game._settings
	_home = game.get_node("Home")
	_yard = game.get_node("Outdoors")
	_chapters = game.get_node("Chapters")
	_chapters.requested.connect(func(_command): _orders += 1)
	if not await _terrace_menu(): return
	if not await _round_trip(true, false): return
	if not await _edit(): return
	var description: String = _menu._parallax.tooltip_text
	if not _check(description == _menu._parallax.accessibility_description and description.contains("двор")
			and description.contains("террас") and description.contains("панорам"),
			"Подсказка и диктор должны называть все три вида"): return
	_click(_menu._parallax)
	_key(KEY_ESCAPE)
	root.content_scale_factor = 1.25
	await process_frame
	await process_frame
	if not await _round_trip(false, false): return
	if not await _edit(): return
	_click(_menu._parallax)
	_click(_menu._motion)
	_key(KEY_ESCAPE)
	root.size = Vector2i(1710, 1107)
	await process_frame
	await process_frame
	if not await _round_trip(true, true): return
	if not await _edit(): return
	_click(_menu._motion)
	_key(KEY_ESCAPE)
	root.content_scale_factor = 1.0
	await process_frame
	await process_frame
	if not await _round_trip(true, false): return
	if not _check(not errors.failed, "Возврат должен завершиться без ошибок"): return
	print("GL_SCENERY_PARALLAX_ENTRY_OK")
	quit(0)


func _terrace_menu() -> bool:
	_click(_home._place)
	_yard.advance(1.0)
	_move(root.get_visible_rect().size * 0.02)
	_yard.advance(1.0)
	if not _check(_yard._terrace.shift != Vector2.ZERO, "Общий флаг должен включать террасу"): return false
	if not await _edit(): return false
	_move(root.get_visible_rect().size * 0.98)
	_yard.advance(1.0)
	if not _check(_yard._terrace.shift == Vector2.ZERO and not _yard.is_processing_input(),
			"Меню должно сразу остановить слежение за мышью"): return false
	_key(KEY_ESCAPE)
	if not _check(_yard._terrace.shift == Vector2.ZERO, "Закрытие меню не должно возвращать сдвиг"): return false
	_key(KEY_ESCAPE)
	_yard.advance(1.0)
	return _check(_home._entrances.gate.is_visible_in_tree(), "После террасы должны быть доступны ворота")


func _enter_existing(n: int) -> bool:
	var world := _chapters.world
	if not _check(world.is_visible_in_tree() and not world.showing_lands and world.stage == n
			and _chapters._known(n) and not world.can_advance(_chapters.view, n),
			"Проверке нужен уже доступный выбор"): return false
	_click(world.get_node("Go"))
	return _check(_chapters.board.is_visible_in_tree() and _chapters.selected == n and _orders == 0
			and _chapters.field.layer.get_child(_chapters.field.target).has_focus(),
			"Вход должен вернуть фокус без запроса доступа")


func _round_trip(enabled: bool, reduced: bool) -> bool:
	_click(_home._entrances.gate)
	if not await _page("chapters"): return false
	if not _check(_yard.parallax_enabled == enabled and _chapters.parallax_enabled == enabled
			and _chapters.home.get("reduced_motion", false) == reduced,
			"Оба экрана должны получить выбор и учитывать паузу независимо от него"): return false
	var n := _chapters.world.stage
	var before := _chapters.cleared
	_orders = 0
	if not _enter_existing(n): return false
	var field := _chapters.field
	var motion := _chapters._parallax
	if _chapters._slide and _chapters._slide.is_running():
		_move(field.get_global_rect().position + field.size * 0.02)
		motion.advance(1.0)
		if not _check(motion.shift == Vector2.ZERO, "Вход не должен накапливать движение указателя"): return false
		while _chapters._slide.is_running(): await process_frame
	var mark: Button = field.layer.get_child(field.target)
	var anchor := mark.get_global_rect()
	_move(field.get_global_rect().position + field.size * 0.98)
	_chapters._process(0.1)
	if not _check((motion.shift != Vector2.ZERO) == (enabled and not reduced)
			and mark.get_global_rect() == anchor, "Настройка должна менять только движение фона"): return false
	if enabled and not reduced and field.map_hero:
		var band: Vector2 = field.land.material.get_shader_parameter(&"still_band")
		for actor: Node2D in field.pieces.get_children():
			var y := actor.position.y / field.size.y
			if not _check(y >= band.x and y <= band.y, "Стопы должны оставаться в неподвижной полосе"): return false
	_key(KEY_ESCAPE)
	_move(root.get_visible_rect().size * 0.02)
	motion.advance(1.0)
	if not _check(_chapters.world.visible and motion.shift == Vector2.ZERO,
			"На карте мира панорама должна оставаться неподвижной"): return false
	if not _enter_existing(n): return false
	motion.advance(1.0)
	if not _check(motion.shift == Vector2.ZERO and _chapters.cleared == before and _orders == 0,
			"Возврат должен сохранить выбор и начать с нейтрального кадра"): return false
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	return await _page("home")
