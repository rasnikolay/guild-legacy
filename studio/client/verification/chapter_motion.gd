extends SceneTree

const Field := preload("res://studio/chapters/field.gd")
const SIZES := [Vector2(386,499),Vector2(816,487),Vector2(386,355)]
var arena := Field.new()
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, clue: String) -> void:
	if ok or failed: return
	failed=true
	push_error("GL_CHAPTER_MOTION: "+clue)


func _run() -> void:
	root.add_child(arena)
	for dims in SIZES:
		arena.size=dims
		for slot in 5:
			arena.play(_duel(slot),{"art":1})
			arena.paused=true
			_approach()
			_plates()
			_contact()
			_seek()
		await process_frame
	arena.queue_free()
	await process_frame
	if not failed: print("GL_CHAPTER_MOTION_OK")
	quit(int(failed))


# Два встречных выпада с общей точкой контакта на 16-м такте.
func _duel(slot: int) -> Dictionary:
	return {
		"stage":1,"ticks":40,
		"heroes":[{"hero_id":"1","actor_id":0,"slot":slot,"hp":30,"max_hp":30,"equipment":{}}],
		"targets":[{"id":1,"hp":15,"max_hp":15,"shield":0}],
		"events":[
			{"kind":"started","tick":0,"actor_id":0,"victim_id":1,"contact_tick":16,"action_id":101,"attack":"hit"},
			{"kind":"started","tick":0,"actor_id":1,"victim_id":0,"contact_tick":16,"action_id":102,"attack":"hit"},
			{"kind":"contact","tick":16,"actor_id":1,"victim_id":0,"hp":28},
			{"kind":"contact","tick":16,"actor_id":0,"victim_id":1,"hp":3}
		]
	}


func _seek_to(tick: float) -> void:
	arena.frame=tick
	arena._simulate()


func _approach() -> void:
	var ratio := arena.land.stretch()
	var unit := minf(ratio.x,ratio.y)
	var start: float=arena.actors[1].anchor.x-arena.actors[0].anchor.x
	for half_tick in range(75):
		_seek_to(half_tick*0.5)
		var distance: float=arena.actors[1].unit.position.x-arena.actors[0].unit.position.x
		_check(distance>100*unit,"бойцы не должны проходить друг сквозь друга")
		if half_tick==32:
			_check(distance<135*unit,"к моменту удара должно остаться расстояние досягаемости")
		if half_tick==74:
			_check(is_equal_approx(distance,start),"после выпада оба бойца должны вернуться на свои позиции")


func _plates() -> void:
	var area := Rect2(Vector2.ZERO,arena.size)
	var font := arena.get_theme_font("font","Button")
	for id in arena.actors:
		var a: Dictionary=arena.actors[id]
		var bar := arena._bar(a).grow(2)
		_check(area.encloses(bar) and bar.position.y>a.anchor.y,"полоса должна быть под ногами внутри арены")
		var number := arena._health(font,id,a.hp,0)
		_check(area.encloses(number.box) and not number.box.intersects(bar),"число должно помещаться под полосой")


func _contact() -> void:
	_seek_to(15.99)
	_check(arena.actors[0].hp==30 and arena.actors[1].hp==15,"до контакта здоровье не меняется")
	_seek_to(16)
	_check(arena.actors[0].hp==28 and arena.actors[1].hp==3,"оба удара видны в такт контакта")


func _seek() -> void:
	_seek_to(13)
	var left: Vector2=arena.actors[0].unit.position
	var right: Vector2=arena.actors[1].unit.position
	_seek_to(27)
	_seek_to(13)
	_check(left==arena.actors[0].unit.position and right==arena.actors[1].unit.position,
			"при перемотке положение восстанавливается точно")
