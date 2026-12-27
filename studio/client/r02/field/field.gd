extends Node2D

const Company := preload("res://r02/insignia/company.gd")
const Fighter := preload("res://r02/field/fighter.gd")
const BOUNDS := Rect2(0, 80, 1280, 540)
const Contact := preload("res://r02/field/contact.gd")
const RECOVERY := 14.0
const HERO_MARK := Vector2(508, 410)
const SLOTS := [Vector2(542, 316), Vector2(542, 482),
		Vector2(364, 244), Vector2(364, 399), Vector2(406, 554)]
const SOLO := Vector2(772, 386)
const PAIR := [Vector2(748, 308), Vector2(792, 462)]
# Slots stay fixed after a death. Rear attackers keep a separate lane.
const FORMATIONS := {
	3: [Vector2(728, 320), Vector2(728, 474), Vector2(894, 396)],
	4: [Vector2(728, 302), Vector2(728, 450), Vector2(894, 350), Vector2(894, 498)],
	5: [Vector2(728, 262), Vector2(728, 392), Vector2(728, 522),
			Vector2(894, 326), Vector2(894, 456)],
}
const STEP_TICKS := 20
const PASSAGE_TICKS := 12 * STEP_TICKS
const APPROACH_TICKS := 3 * STEP_TICKS

@onready var _near = $Frame/Near
@onready var _edge = $Frame/Edge
@onready var _stage: Node2D = $Frame/Stage
@onready var _previous = $Frame/Stage/PreviousDungeon
@onready var _previous_details = $Frame/Stage/PreviousDungeon/Details
@onready var _dungeon = $Frame/Stage/Dungeon
@onready var _details = $Frame/Stage/Dungeon/Details
@onready var _passage = $Frame/Stage/Dungeon/Passage
@onready var _backdrop = $Frame/Stage/Backdrop
@onready var _actors: Node2D = $Frame/Stage/Actors
@onready var _contacts: Node2D = $Frame/Stage/Contacts


class Motion:
	var id: int
	var aim: int
	var victims: Array[int] = []
	var start: int
	var due: int
	var attack: String
	var threat := ""
	var late := false
	var struck := false
	var destination := Vector2.INF

	func _init(event: Dictionary) -> void:
		id = int(event.action_id)
		aim = int(event.victim_id)
		for victim in event.get("victim_ids", [aim]):
			victims.append(int(victim))
		start = int(event.get("start_tick", event.tick))
		if event.attack == "counter":
			threat = str(event.get("threat", ""))
			late = event.get("phase") == "last_stand"
		due = int(event.get("contact_tick", event.tick))
		attack = event.attack


var _motions: Dictionary[int, Motion] = {}
var _roster: Dictionary[int, Fighter] = {}
var _hero: Fighter
var _members: Dictionary[int, Fighter] = {}
var _targets: Dictionary[int, Fighter] = {}
var _finished := false
var _room := 0
var _route_id := 0
var _reinforced := false
var _tick := 0
var _last_snapshot := -1
var _scenery_origin := 0
var _arrival: Dictionary = {}
var _departing: Array[Fighter] = []


func _route(view: Dictionary) -> int:
	var id := int(view.get("scene_id", view.get("route_id", 0)))
	return id if id in [1, 2, 3, 4, 5] else 0


func start(room: int, view: Dictionary, equipment: Dictionary) -> void:
	_clear_passage()
	_scenery_origin = 0
	_route_id = _route(view)
	_reinforced = int(view.get("difficulty", 0)) == 1
	_near.place(_route_id, _reinforced)
	_dungeon.visible = _route_id == 0
	_backdrop.visible = _route_id != 0
	_edge.visible = _route_id == 1
	for child in _actors.get_children():
		_actors.remove_child(child)
		child.queue_free()
	_members.clear()
	if view.has("heroes"):
		var identities: Array[String] = []
		for row: Dictionary in view.heroes:
			identities.append(str(row.hero_id))
		var colors := Company.palette(identities)
		for row: Dictionary in view.heroes:
			var member := Fighter.new()
			member.join_party(SLOTS[int(row.slot)], row, colors[str(row.hero_id)])
			member.equip(row.get("equipment", {}))
			_members[int(row.actor_id)] = member
			_actors.add_child(member)
	else:
		var founder := Fighter.new()
		founder.founder(HERO_MARK, equipment)
		_members[0] = founder
		_actors.add_child(founder)
	_hero = _members[0]
	_prepare_room(room, view.targets)
	present(view)


func _prepare_room(room: int, targets: Array) -> void:
	_targets.clear()
	_roster.clear()
	_roster.merge(_members)
	_motions.clear()
	_last_snapshot = -1
	for hit in _contacts.get_children():
		_contacts.remove_child(hit)
		hit.queue_free()
	_room = room
	if _route_id == 0:
		_details.set_room(room)
	else:
		_backdrop.set_room(_route_id, room)
	for i in targets.size():
		var target: Dictionary = targets[i]
		var at := _placement(i, targets.size())
		var fighter := Fighter.new()
		fighter.opponent(at, HERO_MARK, int(target.max_shield) > 0, targets.size() == 1,
				targets.size() >= 3, at.x > 850.0)
		fighter.set_region(_route_id, _reinforced)
		_targets[int(target.id)] = fighter
		_roster[int(target.id)] = fighter
		_actors.add_child(fighter)


func _same_party(view: Dictionary) -> bool:
	if not view.has("heroes"):
		return _hero.slot < 0
	if _members.size() != view.heroes.size():
		return false
	for row: Dictionary in view.heroes:
		var member: Fighter = _members.get(int(row.actor_id))
		if member == null or member.hero_id != str(row.hero_id) or member.slot != int(row.slot):
			return false
	return true


func _member_status(view: Dictionary, tick: int) -> void:
	if not view.has("heroes"):
		_hero.style(view, _members)
		_hero.status(int(view.hero_hp), int(view.hero_max), 0, 0, false, tick)
		return
	for row: Dictionary in view.heroes:
		var member := _members[int(row.actor_id)]
		member.style(row, _members)
		member.status(int(row.hp), int(row.max_hp), 0, 0, false, tick)


func cross_to(room: int, view: Dictionary, equipment: Dictionary) -> void:
	if (_hero == null or room != _room + 1 or _route(view) != _route_id
			or (int(view.get("difficulty", 0)) == 1) != _reinforced
			or not _arrival.is_empty() or not _same_party(view)):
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
	if view.has("heroes"):
		for row: Dictionary in view.heroes:
			_members[int(row.actor_id)].equip(row.get("equipment", {}))
	else:
		_hero.equip(equipment)
	_member_status(view, 0)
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
	_cross_room(step)
	_scenery(_tick + step, smoothstep(0.0, 30.0, edge))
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
	var shift := Vector2(width * (progress - 1.0), bend * (cos(angle) - 1.0) * 0.5)
	var tangent := Vector2(width, -PI * bend * sin(angle)).normalized()
	for member: Fighter in _members.values():
		member.position = member.home + shift
		if step == 0 or member.down:
			member.idle(_tick)
			continue
		var heading := member.facing.slerp(tangent, smoothstep(0.0, STEP_TICKS, step))
		if _targets.has(member.chosen):
			var arrival_heading := member.aim_at(_targets[member.chosen])
			heading = heading.slerp(arrival_heading, smoothstep(PASSAGE_TICKS - STEP_TICKS, PASSAGE_TICKS, step))
		var stride := 64.0 if member.slot >= 0 else 80.0
		member.walk(fposmod(width * progress / stride, 1.0), heading)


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
	var travel := _stage.position.x / BOUNDS.size.x
	var light := float(_room - 1) - smoothstep(0.1, 0.9, travel)
	if _near.visible:
		_near.seek(seconds, light, passage_opacity)
	if _route_id == 1:
		_edge.position.x = 8.0 * sin(TAU * travel)
		# Keep the rear rank clear of the lower ledge while the camera eases.
		_edge.modulate.a = 1.0 - (1.0 if _hero.slot >= 0 else 0.76) * passage_opacity
		_edge.set_time(seconds, light, 0.42 + 0.22 * sin(seconds * 0.8))
	for figure: Fighter in _actors.get_children():
		figure.illuminate(light, _route_id)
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
	return FORMATIONS[count][slot]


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
	# Redelivering the same snapshot on pause must not advance a drawn peak.
	if _last_snapshot == int(view.tick) and view.get("events", []).is_empty():
		return
	if _last_snapshot < 0:
		# Each entry starts a fresh room scope. Rebuild only pending poses,
		# never old contacts or rewards from an earlier observation.
		for event: Dictionary in view.get("windups", []):
			if event.get("kind") == "started":
				_action(event)
	_last_snapshot = int(view.tick)
	# The snapshot counts completed steps. Events index those steps from zero.
	_tick = maxi(0, int(view.tick) - 1)
	_finished = bool(view.finished)
	var selected := 0 if _finished else int(view.selected)
	_scenery(_tick)
	_member_status(view, _tick)
	_target_status(view.targets, selected, _tick)
	for event: Dictionary in view.get("events", []):
		if event.kind in ["started", "contact", "interrupted"]:
			_action(event)
	# Identify a real interception by its source, even if cancellation
	# precedes that source's contact in the same packet.
	for event: Dictionary in view.get("events", []):
		if event.kind == "interrupted" and event.get("reason") == "stagger" and event.has("by_action_id"):
			for hit: Contact in _contacts.get_children():
				if (hit.action_id == int(event.by_action_id)
						and hit.actor_id == int(event.get("by_actor_id", -1))
						and hit.victim_id == int(event.get("actor_id", -1))):
					hit.intercepted = true
					break
	_render(selected)


func _target_status(targets: Array, selected: int, tick: int) -> void:
	for target: Dictionary in targets:
		var id := int(target.id)
		_targets[id].last_stand = target.get("phase") == "last_stand"
		_targets[id].status(int(target.hp), int(target.max_hp), int(target.shield),
				int(target.max_shield), id == selected, tick)


func _action(event: Dictionary) -> void:
	# Ignore incomplete visual events without dropping the remaining packet.
	if event.kind == "started" and typeof(event.get("contact_tick")) not in [TYPE_INT, TYPE_FLOAT]:
		return
	for key in ["actor_id", "victim_id", "action_id"]:
		if typeof(event.get(key)) not in [TYPE_INT, TYPE_FLOAT]:
			return
	var actor := int(event.actor_id)
	if not _roster.has(actor) or not _roster.has(int(event.victim_id)):
		return
	if _members.has(actor) == _members.has(int(event.victim_id)):
		return
	var motion: Motion = _motions.get(actor)
	match event.kind:
		"started":
			_motions[actor] = Motion.new(event)
		"interrupted":
			if motion != null and motion.id == int(event.action_id):
				_motions.erase(actor)
		"contact":
			if motion == null or motion.id != int(event.action_id):
				# A view can start at the moment of impact.
				motion = Motion.new(event)
				_motions[actor] = motion
			for prior: Contact in _contacts.get_children():
				if (prior.actor_id == actor and prior.action_id == motion.id
						and prior.victim_id == int(event.victim_id)):
					return
			motion.struck = true
			var hit := Contact.new()
			hit.configure(event, motion.aim, _roster[actor].assault)
			hit.slot = _roster[actor].slot
			hit.massive = _roster[actor].is_heavy()
			_contacts.add_child(hit)
			var victim := _roster[hit.victim_id]
			if victim.down and int(event.get("hp", 0)) == 0 and victim.fall_tick < 0:
				victim.fall_tick = hit.tick


func _render(selected: int) -> void:
	var incoming: Dictionary[int, Contact] = {}
	var pending: Dictionary[int, int] = {}
	for hit: Contact in _contacts.get_children():
		if hit.shown and _tick - hit.tick >= Contact.END:
			_contacts.remove_child(hit)
			hit.queue_free()
			continue
		if not hit.shown:
			pending[hit.actor_id] = hit.action_id
		# Keep a damaging hit visible if a second simultaneous blow was fully stopped.
		var other: Contact = incoming.get(hit.victim_id)
		if other == null or other.tick != hit.tick or not hit.stopped:
			incoming[hit.victim_id] = hit

	for id: int in _motions.keys():
		var motion := _motions[id]
		var peak: bool = pending.get(id, -1) == motion.id
		if not peak and (_roster[id].down or (motion.struck and _tick - motion.due >= RECOVERY)):
			_motions.erase(id)
	var warned: Dictionary[int, bool] = {}
	for move: Motion in _motions.values():
		if not move.struck:
			for victim in move.victims:
				warned[victim] = true
	for id: int in _members:
		var member := _members[id]
		var aim := member.chosen if member.slot >= 0 else selected
		if _motions.has(id):
			aim = _motions[id].aim
		if _targets.has(aim):
			member.facing = member.aim_at(_targets[aim])

	for id: int in _roster:
		_roster[id].warn(warned.has(id))
		var actor := _roster[id]
		var hit: Contact = incoming.get(id)
		var age := RECOVERY if hit == null else (float(_tick - hit.tick) if hit.shown else 0.0)
		# A fighter can hit and be hit on the same step. Keep the attack
		# silhouette and use a short colour response instead of replacing it.
		var impact := Color(1.45, 0.78, 0.62)
		if hit != null and hit.stopped:
			impact = Color(0.78, 1.24, 1.48)
		actor.modulate = Color.WHITE.lerp(impact, 1.0 - smoothstep(0.0, 6.0, age))
		if _motions.has(id):
			var motion := _motions[id]
			var peak: bool = pending.get(id, -1) == motion.id
			var phase := (_tick - motion.start) / float(maxi(1, motion.due - motion.start))
			if motion.struck:
				phase = 0.0 if peak else (_tick - motion.due) / RECOVERY
			if motion.destination == Vector2.INF:
				motion.destination = _destination(id, motion.aim)
			if not motion.threat.is_empty():
				var victim := _roster[motion.aim]
				actor.signal_intent(motion.threat, phase, victim.emblem if victim.slot >= 0 else -1,
						motion.late, not motion.struck)
			actor.advance(motion.destination, phase, not motion.struck, motion.attack)
		elif actor.down:
			actor.idle(actor.fall_tick if age == 0.0 else _tick)
		elif age < RECOVERY:
			actor.react(age / RECOVERY, hit.heavy, hit.stopped, hit.secondary)
		else:
			actor.idle(_tick)

	for hit: Contact in _contacts.get_children():
		var source := _roster[hit.actor_id]
		var victim := _roster[hit.victim_id]
		var mark := _mark(hit.actor_id, hit.victim_id) + (victim.position - victim.home)
		var axis := mark - source.position
		if not hit.shown and hit.school != null:
			hit.school.capture(mark, _members)
		hit.place(source.position + source.reach(), mark, axis, _tick)


func _mark(actor: int, victim: int) -> Vector2:
	var point := _roster[victim].impact_point()
	if _hero.slot >= 0:
		# Distinct points on a shared target, including two heroes using
		# the same skill and five enemies aiming at the front fighter.
		var source := _roster[actor]
		var spread := clampf((source.home.y - 399.0) / 155.0, -1.0, 1.0)
		point.y += spread * (19.0 if _members.has(victim) else 12.0)
		if source.slot >= 2:
			point.x -= 9.0
	elif victim == 0 and _targets.size() >= 3:
		var offset := (_roster[actor].home.y - 392.0) / 130.0
		point += Vector2(-9.0 * absf(offset), offset * 31.0)
	elif victim == 0 and _targets.size() > 1:
		# Separate hits on the upper and lower parts of the cuirass.
		point.y += -13.0 if _roster[actor].home.y < HERO_MARK.y else 13.0
	return point


func _destination(id: int, aim: int) -> Vector2:
	var actor := _roster[id]
	var target := _roster[aim]
	var destination := _mark(id, aim) - actor.reach()
	if _hero.slot >= 0:
		if _members.has(id):
			return actor.home + Vector2(20.0 if actor.slot >= 2 else 36.0, 0.0)
		return actor.home + Vector2(-36.0, 0.0)
	if _targets.size() >= 3:
		# Keep every bar in its own row. The sweep or the counter trail
		# bridges the remaining distance without moving through a neighbour.
		if id == 0:
			return Vector2(minf(destination.x, 560.0), clampf(destination.y, 350.0, 448.0))
		return actor.home + Vector2(-38.0, 0.0)
	if _motions.has(aim):
		# Fix the lane at takeoff. Losing the other windup must not
		# teleport a fighter midway through recovery.
		var middle := (actor.home.x + target.home.x) * 0.5
		if id == 0:
			destination.x = minf(destination.x, middle - 42.0)
		else:
			destination.x = maxf(destination.x, middle + 42.0)
			destination.y = lerpf(actor.home.y, destination.y, 0.45)
	return destination
