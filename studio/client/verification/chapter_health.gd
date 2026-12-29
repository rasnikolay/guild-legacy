extends SceneTree

const Field := preload("res://studio/chapters/field.gd")
var field := Field.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1280,720)
	root.add_child(field)
	field.size = Vector2(800,520)
	field.set_process(false)
	var heroes := []
	for id in [101,102]:
		heroes.append({"hero_id":str(id),"actor_id":id,"equipment":{},"hp":20,"max_hp":20,"shield":4})
	var events := [
		{"tick":1,"kind":"contact","actor_id":1,"victim_id":101,"hp":10,"shield":2,"shield_loss":2},
		{"tick":2,"kind":"heal","actor_id":102,"victim_id":101,"hp":15},
		{"tick":2,"kind":"heal","actor_id":101,"victim_id":102,"hp":20},
		{"tick":3,"kind":"contact","actor_id":1,"victim_id":101,"hp":13},
		{"tick":4,"kind":"contact","actor_id":1,"victim_id":102,"hp":9},
		{"tick":4,"kind":"heal","actor_id":101,"victim_id":102,"hp":11},
	]
	var record := {"heroes":heroes,"ticks":12,"events":events,"stage":1,
		"targets":[{"id":1,"shield":0,"hp":20,"max_hp":20}]}
	field.play(JSON.parse_string(JSON.stringify(record)), {"art":1})
	field.speed = 4
	field._process(1.0/120)
	var a: Dictionary = field.actors[101]
	var b: Dictionary = field.actors[102]
	if a.hp != 15 or a.hit != "+5" or a.shield != 2 or b.flash > 0 or b.pose != "idle":
		push_error("Не совпало промежуточное состояние")
		quit(1)
		return
	if not field._paths.has(1) or field._paths.has(2):
		quit(1)
		return
	field.paused = true
	field._process(1)
	if a.hp != 15:
		quit(1)
		return
	field.paused = false
	field._process(1.0/120)
	if a.hp != 13 or a.hit != "-2" or b.hp != 11 or b.hit != "+2":
		quit(1)
		return
	field.frame = 1
	field.fit_replay()
	if a.hit != "-12" or a.hp != 10 or b.hp != 20:
		quit(1)
		return
	print("GL_CHAPTER_HEALTH_OK")
	quit(0)
