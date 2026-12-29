extends "res://verification/desktop_entry.gd"

var menu
var light


func _move(point: Vector2, delta: float, reduced := false) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = root.get_final_transform()*point
	motion.global_position = motion.position
	root.push_input(motion)
	light.advance(root,delta,reduced)


func _run() -> void:
	if not await _start(): return
	menu = game._settings
	light = game._hover
	var yard: Button = game.get_node("Home")._settings
	_move(yard.get_global_rect().get_center(),0.05)
	if not _check(yard.is_hovered() and light._moving.is_empty(),"у двора одна собственная подсветка"): return
	_click(yard)
	await process_frame
	var tab: Button = menu._controls
	var start := tab.get_global_rect()
	var base := tab.get_theme_stylebox("normal") as StyleBoxFlat
	var bright := tab.get_theme_stylebox("hover") as StyleBoxFlat
	_move(Vector2.ONE,0.2)
	_move(start.get_center(),0.075)
	var middle := tab.get_theme_stylebox("hover") as StyleBoxFlat
	if not _check(middle!=bright and middle.bg_color.is_equal_approx(base.bg_color.lerp(bright.bg_color,0.5))
			and tab.get_global_rect()==start,"половина перехода без сдвига"): return
	_move(Vector2.ONE,0.03)
	var leaving := tab.get_theme_stylebox("normal") as StyleBoxFlat
	if not _check(leaving.bg_color.a>base.bg_color.a and leaving.bg_color.a<middle.bg_color.a,
			"уход на середине без скачка"): return
	_move(start.get_center(),0.18)
	if not _check(tab.get_theme_stylebox("hover")==bright and tab.get_theme_stylebox("normal")==base,
			"после повторного входа возвращены оба стиля"): return
	_move(Vector2.ONE,0.04)
	_move(start.get_center(),0.01,true)
	if not _check(light._moving.is_empty() and tab.get_theme_stylebox("normal")==base,
			"сниженное движение завершает подсветку сразу"): return
	_move(Vector2.ONE,0.02)
	var custom := base.duplicate()
	tab.add_theme_stylebox_override("normal",custom)
	light.advance(root,0.25,false)
	if not _check(tab.get_theme_stylebox("normal")==custom and not errors.failed,
			"обновление страницы важнее завершения перехода"): return
	print("GL_HOVER_LIGHT_OK")
	quit(0)
