extends Node2D

const Fighter := preload("res://r02/field/fighter.gd")
const BOUNDS := Rect2(0, 80, 1280, 540)
const WINDUP := 16.0
const RECOVERY := 14.0
const HERO_MARK := Vector2(508, 410)
const SOLO := Vector2(772, 386)
const PAIR := [Vector2(748, 308), Vector2(792, 462)]
const STEP_TICKS := 20
const PASSAGE_TICKS := 12 * STEP_TICKS
const APPROACH_TICKS := 3 * STEP_TICKS

@onready var _stage: Node2D = $Frame/Stage
@onready var _previous = $Frame/Stage/PreviousDungeon
@onready var _previous_details = $Frame/Stage/PreviousDungeon/Details
@onready var _dungeon = $Frame/Stage/Dungeon
@onready var _details = $Frame/Stage/Dungeon/Details
@onready var _passage = $Frame/Stage/Dungeon/Passage
@onready var _backdrop = $Frame/Stage/Backdrop
@onready var _actors: Node2D = $Frame/Stage/Actors
@onready var _impact = $Frame/Stage/Impact
@onready var _flash = $Frame/Stage/GuardFlash

var _hero: Fighter
var _targets: Dictionary[int, Fighter] = {}
var _finished := false
var _attacker: Fighter
var _victim: Fighter
var _strong := false
var _start := -1
var _contact := -1
var _room := 0
var _route_id := 0
var _tick := 0
var _scenery_origin := 0
var _arrival: Dictionary = {}
var _departing: Array[Fighter] = []


func _route(view: Dictionary) -> int:
	var id := int(view.get("route_id", 0))
	return id if id in [1, 2] else 0


func start(room: int, view: Dictionary, equipment: Dictionary) -> void:
	_clear_passage()
	_scenery_origin = 0
	_route_id = _route(view)
	_dungeon.visible = _route_id == 0
	_backdrop.visible = _route_id != 0
	for child in _actors.get_children():
		_actors.remove_child(child)
		child.queue_free()
	_hero = Fighter.new()
	_hero.founder(HERO_MARK, equipment)
	_actors.add_child(_hero)
	_prepare_room(room, view.targets)
	present(view)


func _prepare_room(room: int, targets: Array) -> void:
	_targets.clear()
	_attacker = null
	_victim = null
	_strong = false
	_start = -1
	_contact = -1
	_impact.hide()
	_flash.hide()
	_room = room
	if _route_id == 0:
		_details.set_room(room)
	else:
		_backdrop.set_room(_route_id, room)
	for i in targets.size():
		var target: Dictionary = targets[i]
		var at := _placement(i, targets.size())
		var fighter := Fighter.new()
		fighter.opponent(at, HERO_MARK, int(target.max_shield) > 0, targets.size() == 1)
		_targets[int(target.id)] = fighter
		_actors.add_child(fighter)


func cross_to(room: int, view: Dictionary, equipment: Dictionary) -> void:
	if _hero == null or room != _room + 1 or _route(view) != _route_id or not _arrival.is_empty():
		start(room, view, equipment)
		return
	# Stage is now local to the destination. Keep the original poses and marks
	# in the same y-sorted layer until they have left the viewport.
	if _route_id == 0:
		_previous_details.set_room(_room)
		_previous.show()
		_passage.show()
	for actor: Fighter in _targets.values():
		actor.position.x -= BOUNDS.size.x
		_departing.append(actor)
	_hero.equip(equipment)
	# Обе шкалы берут здоровье из подтверждённой следующей встречи.
	_hero.status(int(view.hero_hp), int(view.hero_max), 0, 0, false, 0)
	_arrival = view.duplicate(true)
	_finished = false
	_prepare_room(room, _arrival.targets)
	_target_status(_arrival.targets, int(_arrival.selected), 0)
	cross_at(0)


func cross_at(steps: int) -> void:
	if _arrival.is_empty():
		return
	var step := clampi(steps, 0, PASSAGE_TICKS)
	if step == PASSAGE_TICKS:
		var view := _arrival
		_scenery_origin += _tick + PASSAGE_TICKS
		_clear_passage()
		present(view)
		return

	var edge := mini(step, PASSAGE_TICKS - step)
	_scenery(_tick + step, smoothstep(0.0, 30.0, edge))
	_cross_room(step)
	var approach := step - (PASSAGE_TICKS - APPROACH_TICKS)
	for actor: Fighter in _targets.values():
		var entry := actor.home - actor.facing * 210.0
		if approach < 0:
			actor.position = entry
			actor.idle(approach)
		else:
			actor.position = entry.lerp(actor.home, float(approach) / APPROACH_TICKS)
			actor.walk(float(approach % STEP_TICKS) / STEP_TICKS, actor.facing)


func _cross_room(step: int) -> void:
	# R01 camera curve. Only the camera eases, so the stride stays constant.
	var progress := float(step) / PASSAGE_TICKS
	var follow := progress * smoothstep(0.0, 0.2, progress)
	var width := BOUNDS.size.x
	_stage.position.x = width * (1.0 - follow) * (1.0 - smoothstep(0.8, 1.0, progress))
	var angle := TAU * progress
	var bend := 20.0
	_hero.position = HERO_MARK + Vector2(width * (progress - 1.0), bend * (cos(angle) - 1.0) * 0.5)
	if step == 0:
		_hero.idle(_tick)
		return
	var heading := Vector2(width, -PI * bend * sin(angle)).normalized()
	var turn := smoothstep(0.0, STEP_TICKS, step)
	heading = _hero.facing.slerp(heading, turn)
	var target: Fighter = _targets[int(_arrival.selected)]
	heading = heading.slerp(-target.facing, smoothstep(PASSAGE_TICKS - STEP_TICKS, PASSAGE_TICKS, step))
	_hero.walk(float(step % STEP_TICKS) / STEP_TICKS, heading)


func _clear_passage() -> void:
	_arrival = {}
	_stage.position.x = 0.0
	_previous.hide()
	_passage.hide()
	_passage.modulate.a = 0.0
	for actor in _departing:
		_actors.remove_child(actor)
		actor.queue_free()
	_departing.clear()


func _scenery(tick: int, passage_opacity := 0.0) -> void:
	var seconds := (_scenery_origin + tick) / 60.0
	if _route_id != 0:
		_backdrop.set_time(seconds, not _arrival.is_empty(), passage_opacity)
		return
	_dungeon.set_time(seconds)
	_details.set_time(seconds)
	if not _arrival.is_empty():
		_passage.modulate.a = passage_opacity
		_previous.set_time(seconds)
		_previous_details.set_time(seconds)
		_passage.set_time(seconds)


func _placement(slot: int, count: int) -> Vector2:
	if count == 1:
		return SOLO
	if count == 2:
		return PAIR[slot]
	var depth := float(slot) / (count - 1)
	return Vector2(730 + 176 * (slot % 2), lerpf(280, 480, depth))


func target_at(point: Vector2) -> int:
	if _finished or not BOUNDS.has_point(point):
		return 0
	var stage_point := _actors.to_local(to_global(point))
	var result := 0
	var front := -INF
	for id: int in _targets:
		var fighter: Fighter = _targets[id]
		if fighter.position.y >= front and fighter.contains_point(stage_point):
			result = id
			front = fighter.position.y
	return result


func present(view: Dictionary) -> void:
	if not _arrival.is_empty():
		# pulse(0) меняет только выбор и приказ. Сохраняем позы и положение камеры.
		if int(view.tick) == 0 and not view.finished:
			_arrival = view.duplicate(true)
			_target_status(_arrival.targets, int(_arrival.selected), 0)
		return
	# The snapshot counts completed steps. Events index those steps from zero.
	_tick = maxi(0, int(view.tick) - 1)
	_finished = bool(view.finished)
	var selected := 0 if _finished else int(view.selected)
	_scenery(_tick)
	_hero.status(int(view.hero_hp), int(view.hero_max), 0, 0, false, _tick)
	_target_status(view.targets, selected, _tick)
	for event: Dictionary in view.get("events", []):
		if event.kind == "started" or event.kind == "contact":
			_action(event)
	_render(_tick, selected)


func _target_status(targets: Array, selected: int, tick: int) -> void:
	for target: Dictionary in targets:
		var id := int(target.id)
		_targets[id].status(int(target.hp), int(target.max_hp), int(target.shield),
				int(target.max_shield), id == selected, tick)


func _action(event: Dictionary) -> void:
	var enemy: Fighter = _targets[int(event.target_id)]
	var counter: bool = event.attack == "counter"
	_attacker = enemy if counter else _hero
	_victim = _hero if counter else enemy
	_hero.facing = -enemy.facing
	_strong = event.attack == "power_strike"
	if event.kind == "started":
		_start = int(event.tick)
		return

	_contact = int(event.tick)
	if _victim.down:
		_victim.fall_tick = _contact
	var damage := int(event.get("damage", 0))
	var loss := int(event.get("shield_loss", 0))
	_impact.visible = damage > 0 or loss == 0
	if _impact.visible:
		_impact.position = _victim.impact_point()
		_impact.play(event.attack, damage, _attacker.facing)
	_flash.visible = loss > 0
	if _flash.visible:
		_flash.position = _victim.impact_point()
		_flash.play(loss, int(event.get("shield", 0)) == 0)


func _render(tick: int, selected: int) -> void:
	var age := tick - _contact
	if _contact >= 0:
		if _impact.visible:
			_impact.seek(age)
		if _flash.visible:
			_flash.seek(age)
	var preparing := _start > _contact
	var striking := _contact >= 0 and age < RECOVERY
	if not preparing and not striking and _targets.has(selected):
		_hero.facing = -_targets[selected].facing
	for actor: Fighter in _actors.get_children():
		if actor == _attacker and (preparing or striking):
			var phase := (tick - _start) / WINDUP if preparing else age / RECOVERY
			actor.advance(_victim.impact_point() - actor.reach(), phase, preparing, _strong)
		elif actor == _victim and striking and not actor.down:
			actor.react(age / RECOVERY, _strong)
		else:
			actor.idle(tick)
