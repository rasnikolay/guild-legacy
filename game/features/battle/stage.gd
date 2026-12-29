extends Node2D

# The indices are presentation slots. Zero belongs to the hero.
const STAND := [Vector2(533, 410), Vector2(734, 300), Vector2(762, 452)]
const ENTRY := [Vector2(204, 452), Vector2(925, 253), Vector2(1020, 508)]
const ROOM_WIDTH := 1280.0
const ENTRY_CYCLES := 3
const PASSAGE_CYCLES := 12
const GOLD := Color("f6ce83")
const WINDUP := 16.0
const RECOVERY := 14.0

@onready var actors := [$Actors/Hero, $Actors/First, $Actors/Second]
var _crossing := false
var _selected := 1
var _fallen := {}
var _start := -1
var _contact := -1
var _attacker := 0
var _victim := 1


func reset(wide: bool, enemies: int, crossing: bool = false) -> void:
	_crossing = crossing
	position = Vector2.ZERO
	actors[2].visible = enemies > 1
	actors[1].scale = Vector2.ONE * (2.65 if enemies == 1 else 1.82)
	actors[0].set_blade(wide)
	_start = -1
	_contact = -1
	_attacker = 0
	_victim = 1
	_fallen.clear()
	$Impact.seek(24)
	enter(0.0)


func enter(progress: float) -> void:
	var approach := progress
	if _crossing:
		_cross_room(progress)
		# The new opponents approach only over the usual final second.
		approach = 1.0 - (1.0 - progress) * PASSAGE_CYCLES / ENTRY_CYCLES
	for i in range(1 if _crossing else 0, actors.size()):
		var heading: Vector2 = STAND[i] - ENTRY[i]
		if approach < 0.0:
			actors[i].position = ENTRY[i]
			actors[i].pose("idle", fposmod(approach, 1.0), heading)
		else:
			actors[i].position = ENTRY[i].lerp(STAND[i], approach)
			actors[i].pose("walk", fmod(approach * ENTRY_CYCLES, 1.0), heading)
	queue_redraw()


func _cross_room(progress: float) -> void:
	# Stage is local to the destination. Ease only the camera, not the stride.
	var follow := progress * smoothstep(0.0, 0.2, progress)
	position.x = ROOM_WIDTH * (1.0 - follow) * (1.0 - smoothstep(0.8, 1.0, progress))
	var bend := 20.0
	var angle := TAU * progress
	var offset := Vector2(ROOM_WIDTH * (progress - 1.0), bend * (cos(angle) - 1.0) * 0.5)
	var heading := Vector2(ROOM_WIDTH, -PI * bend * sin(angle))
	actors[0].position = STAND[0] + offset
	actors[0].pose("walk", fmod(progress * PASSAGE_CYCLES, 1.0), heading)


func select(id: int) -> void:
	_selected = id
	queue_redraw()


func target_at(point: Vector2) -> int:
	for i in [1, 2]:
		if actors[i].visible and not _fallen.has(i) and point.distance_to(actors[i].position) < 52.0:
			return i
	return 0


func windup(event: Dictionary) -> void:
	_start = event.tick
	_attacker = event.target_id if event.attack == "counter" else 0
	_victim = 0 if _attacker else event.target_id


func contact(event: Dictionary) -> void:
	_contact = event.tick
	if event.hp == 0:
		_fallen[_victim] = _contact
	var facing: Vector2 = STAND[_victim] - STAND[_attacker]
	$Impact.position = STAND[_victim] + Vector2.UP * (42 if _victim == 0 else 10)
	$Impact.play(event.attack, event.damage, facing)


func show_tick(tick: int) -> void:
	if _contact >= 0:
		$Impact.seek(tick - _contact)
	for i in actors.size():
		var actor = actors[i]
		var opponent: int = 0 if i else (_victim if _attacker == 0 else _attacker)
		var heading: Vector2 = STAND[opponent] - STAND[i]
		actor.position = STAND[i]
		if _fallen.has(i):
			actor.pose("fall", (tick - _fallen[i]) / 22.0, heading)
		elif i == _attacker and _start >= 0:
			_advance(actor, heading, tick)
		elif i == _victim and _contact >= _start and _contact >= 0 and tick - _contact < RECOVERY:
			actor.pose("hit", (tick - _contact) / RECOVERY, heading)
		else:
			actor.pose("idle", fmod(tick / 72.0 + 0.3 * i, 1.0), heading)
	queue_redraw()


func _advance(actor: Node2D, heading: Vector2, tick: int) -> void:
	# A pose may stretch to meet the event. Only the Rust contact starts the hit.
	var attacking := _contact < _start
	var phase := (tick - _start) / WINDUP if attacking else (tick - _contact) / RECOVERY
	var lunge := smoothstep(0.18, 1.0, phase) if attacking else 1.0 - smoothstep(0.08, 1.0, phase)
	var reach := 107.0 if _attacker == 0 else 55.0
	var destination: Vector2 = STAND[_victim] - heading.normalized() * reach
	if _attacker != 0:
		destination.y -= 24.0
	actor.position = STAND[_attacker].lerp(destination, lunge)
	actor.pose("windup" if attacking else "strike", phase, heading)


func _draw() -> void:
	if _selected == 0 or _fallen.has(_selected):
		return
	draw_set_transform(actors[_selected].position, 0, Vector2(1, 0.68))
	draw_circle(Vector2.ZERO, 51, Color(0.97, 0.61, 0.15, 0.12))
	for i in 4:
		var angle := i * TAU / 4
		draw_arc(Vector2.ZERO, 50, angle + 0.13, angle + PI / 2 - 0.13, 30, GOLD, 2, true)
		var ray := Vector2.from_angle(angle)
		draw_line(ray * 44, ray * 56, GOLD, 3, true)
	draw_set_transform(Vector2.ZERO)
