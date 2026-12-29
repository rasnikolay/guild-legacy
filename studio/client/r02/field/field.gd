extends Node2D

const Company := preload("res://r02/insignia/company.gd")
const Fighter := preload("res://r02/field/fighter.gd")
const Intent := preload("res://r02/field/intent.gd")
const HeroFocus := preload("res://r02/field/hero_focus.gd")
const BOUNDS := Rect2(0, 80, 1280, 540)
const Mend := preload("res://r02/field/mend.gd")
const Tracks := preload("res://r02/field/tracks.gd")
const Impacts := preload("res://r02/field/impacts.gd")
const Contact := preload("res://r02/field/contact.gd")
const RECOVERY := 14.0
const HERO_MARK := Vector2(508, 410)
const SLOTS := [Vector2(542, 316), Vector2(542, 482),
		Vector2(364, 244), Vector2(364, 399), Vector2(406, 554)]
# Separate five simultaneous hit cores on one silhouette. The first
# two entries are the front ranks, the other three the rear ranks.
const FACETS := [Vector2(9, -8), Vector2(9, 8), Vector2(-5, -13),
		Vector2(-13, 0), Vector2(-5, 13)]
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
@onready var _hall = $Frame/Stage/Hall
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
	var ranked := false
	var fan := false
	var reply_id := 0
	var reserve := false
	var redirected := -1
	var destination := Vector2.INF
	var last_pose := Vector2.INF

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
		reserve = event.get("slot") == "reserve" and attack in ["sweep", "brace_hit"]
		if attack == "sweep" and event.get("reaction") == "assault" and victims.size() == 2:
			redirected = victims[1]


var _motions: Dictionary[int, Motion] = {}
var _tracks := {}
var _interruptions: Dictionary[int, Contact.Interruption] = {}
var _focus := HeroFocus.new()
var _roster: Dictionary[int, Fighter] = {}
var _hero: Fighter
var _members: Dictionary[int, Fighter] = {}
var _targets: Dictionary[int, Fighter] = {}
var _finished := false
var _run_id := ""
var _attempt_id := ""
var _cycle := 0
var _scoped := false
var _room := 0
var _route_id := 0
var _path_id := 0
var _reinforced := false
var _tick := 0
var _last_snapshot := -1
var _scenery_origin := 0
var _arrival: Dictionary = {}
var _departing: Array[Fighter] = []


func _ready() -> void:
	_focus.bind(_stage, _actors, _contacts, _members, _targets)
	# The parent's draw list sits below every sorted child, including bars.
	_actors.draw.connect(_cast_figures)
	_contacts.draw.connect(_paint_interruptions)


func _paint_interruptions() -> void:
	for id in _interruptions:
		var source := _targets[id]
		var pin := source.position + Vector2(source._radius + 4, -0.74 * source._radius)
		_interruptions[id].paint(_contacts, pin)


func _cast_figures() -> void:
	if not _tracks.is_empty():
		var visible_tracks: Array[Dictionary] = []
		for row in _tracks.values():
			if _focus._actor < 0 or row.victim_id == _focus._actor:
				visible_tracks.append(row)
		if not visible_tracks.is_empty():
			Tracks.paint(_actors, _route_id, visible_tracks)
	for figure: Fighter in _actors.get_children():
		# Offstage opponents remain in the scene until the passage ends.
		var screen_x := figure.position.x + _stage.position.x
		if screen_x >= -240.0 and screen_x <= BOUNDS.size.x + 240.0:
			figure.cast_on(_actors)
	for id in _motions:
		var move := _motions[id]
		if move.struck or move.threat.is_empty() or not _targets.has(id) or not _members.has(move.aim):
			continue
		if _focus._actor >= 0 and move.aim != _focus._actor:
			continue
		var source := _targets[id]
		var target := _members[move.aim]
		if not source.down and not target.down and move.start <= _tick + 1 and _tick < move.due:
			Intent.point_to(_actors, source.position, target.position, source._radius, move.threat,
					float(_tick - move.start) / (move.due - move.start))
	var reserved: Array[Vector2] = []
	for hit: Contact in _contacts.get_children():
		if hit.second_patient >= 0:
			var other := _members[hit.second_patient]
			Mend.link(_actors, _members[hit.actor_id].position, hit.provider,
					hit.position, hit.rear_patient, other.position, other.slot >= 2,
					(_tick - hit.tick) / float(Contact.END) if hit.shown else 0.0)
		if hit.guard_emblem >= 0:
			hit.space_guard(_members, reserved)
		if not _focus.muted(hit):
			hit.paint_below(_actors)


func _route(view: Dictionary) -> int:
	var run: Dictionary = view.get("run", {})
	var id := int(view.get("scene_id", run.get("scene_id", view.get("route_id", 0))))
	return id if id in [1, 2, 3, 4, 5, 6, 7, 8, 9] else 0


func stop() -> void:
	_focus.reset()
	# Nodes are removed immediately. queue_free alone leaves the previous
	# actors and their draw commands in the tree until the end of the frame.
	$Frame.hide()
	_clear_passage()
	_clear_contacts()
	for child in _actors.get_children():
		_actors.remove_child(child)
		child.queue_free()
	_hero = null
	_members.clear()
	_targets.clear()
	_roster.clear()
	_motions.clear()
	_last_snapshot = -1
	_tick = 0
	_room = 0
	_run_id = ""
	_attempt_id = ""
	_cycle = 0
	_scoped = false
	_path_id = 0
	_route_id = 0
	_reinforced = false
	_scenery_origin = 0
	_finished = false
	_dungeon.hide()
	_backdrop.hide()
	_backdrop.release_painting()
	_edge.hide()
	_near.hide()


func _clear_contacts() -> void:
	_tracks.clear()
	_interruptions.clear()
	_contacts.queue_redraw()
	_actors.queue_redraw()
	for hit in _contacts.get_children():
		_contacts.remove_child(hit)
		hit.queue_free()


func _matches(view: Dictionary, room: int) -> bool:
	# Legacy single-arena pulses have no run object. A keyed live run must
	# never accept an unkeyed pulse, even for an identical formation.
	var run: Dictionary = view.get("run", {})
	if _scoped or not run.is_empty():
		if run.get("id", "") != _run_id or int(run.get("cycle", 0)) != _cycle or str(run.get("attempt_id", "")) != _attempt_id:
			return false
		if _scoped and not run.has_all(["id", "cycle", "room"]):
			return false
	var difficulty := 1 if _reinforced else 0
	return (int(view.get("room", room)) == room and int(run.get("room", room)) == room
			and int(view.get("route_id", _path_id)) == _path_id
			and int(run.get("route_id", _path_id)) == _path_id
			and int(run.get("scene_id", _route_id)) == _route_id and _route(view) == _route_id
			and int(run.get("difficulty", difficulty)) == difficulty
			and int(view.get("difficulty", difficulty)) == difficulty)


func start(room: int, view: Dictionary, equipment: Dictionary) -> void:
	stop()
	var run: Dictionary = view.get("run", {})
	_run_id = str(run.get("id", ""))
	_attempt_id = str(run.get("attempt_id", ""))
	_cycle = int(run.get("cycle", 0))
	_scoped = run.has("cycle")
	_route_id = _route(view)
	_path_id = int(view.get("route_id", run.get("route_id", _route_id)))
	_reinforced = int(view.get("difficulty", run.get("difficulty", 0))) == 1
	if not _matches(view, room):
		return
	_near.place(_route_id, _reinforced, view)
	_hall.visible = _route_id == 0 and room == 1
	_hall.position.x = 0
	_dungeon.visible = _route_id == 0 and room != 1
	_backdrop.visible = _route_id != 0
	_edge.visible = _route_id == 1
	if view.has("heroes"):
		var identities: Array[String] = []
		var lower_rear := false
		for row: Dictionary in view.heroes:
			identities.append(str(row.hero_id))
			lower_rear = lower_rear or int(row.slot) == 4
		var colors := Company.palette(identities)
		for row: Dictionary in view.heroes:
			var member := Fighter.new()
			var solo: bool = _route_id == 0 and view.heroes.size() == 1 and int(row.slot) in [0,1]
			member.join_party(SLOTS[int(row.slot)], row, colors[str(row.hero_id)], solo)
			# The rear blade and front seal almost touch at rest. Keep the
			# gap through the swing, recovery and loss of a party member.
			member.clear_rear_blade = lower_rear and member.slot == 1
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
	$Frame.show()
	present(view)


func _prepare_room(room: int, targets: Array) -> void:
	_focus.reset()
	_targets.clear()
	_roster.clear()
	_roster.merge(_members)
	_motions.clear()
	_last_snapshot = -1
	_clear_contacts()
	_room = room
	if _route_id == 0:
		_details.set_room(room)
	else:
		_backdrop.set_room(_route_id, room)
	for i in targets.size():
		var target: Dictionary = targets[i]
		var at := _placement(i, targets.size())
		var fighter := Fighter.new()
		# Keep the same body before, during and after a removable guard,
		# including observation restored after it has already broken.
		var leader := (_route_id == 2 and _path_id == 2 and _reinforced
				and room == 3 and targets.size() == 5 and int(target.id) == 1)
		fighter.opponent(at, HERO_MARK, leader or int(target.max_shield) > 0, targets.size() == 1,
				targets.size() >= 3, at.x > 850.0)
		fighter.set_region(_route_id, _reinforced)
		fighter.follow_recipient = room == 1 and _path_id == _route_id and _route_id in [8, 9] and not _reinforced
		if leader:
			fighter.mark_leader()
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


func _show_order(view: Dictionary) -> void:
	var order := ""
	var secured := false
	var ward: Fighter = null
	if not _reinforced and _path_id == _route_id:
		match view.get("order"):
			"escort":
				var actor: Variant = view.get("protected_actor_id")
				if (_route_id == 7 and (actor is int or actor is float)
						and actor == int(actor) and _members.has(int(actor))):
					var candidate := _members[int(actor)]
					var identity := candidate.hero_id
					if candidate.slot < 0 and view.get("build") is Dictionary:
						identity = str(view.build.get("hero_id", ""))
					if (not identity.is_empty() and identity == view.get("protected_hero_id")
							and view.get("escort_failed") is bool):
						ward = candidate
						order = "escort_failed" if view.escort_failed else "escort"
			"mining", "blueprint":
				if _route_id == 4:
					order = view.order
					secured = order == "blueprint" and view.get("bonus") == true and int(view.get("room", 0)) == 4
	for id: int in _members:
		_members[id].escort = order if _members[id] == ward else ""
	_near.show_order(order, secured)


func _member_status(view: Dictionary, tick: int) -> void:
	_show_order(view)
	if not view.has("heroes"):
		_hero.style(view, _members)
		_hero.status(int(view.hero_hp), int(view.hero_max), 0, 0, false, tick)
		return
	for row: Dictionary in view.heroes:
		var member := _members[int(row.actor_id)]
		member.style(row, _members)
		member.status(int(row.hp), int(row.max_hp), 0, 0, false, tick)


func cross_to(room: int, view: Dictionary, equipment: Dictionary) -> void:
	if (_hero == null or room != _room + 1 or not _matches(view, room)
			or int(view.tick) < 0 or int(view.tick) > 3 or view.finished
			or not _arrival.is_empty() or not _same_party(view)):
		start(room, view, equipment)
		return
	# Stage is now local to the destination. Keep the original poses and marks
	# in the same y-sorted layer until they have left the viewport.
	if _route_id == 0:
		_previous_details.set_room(_room)
		if _hall.visible:
			_hall.position.x = -BOUNDS.size.x
		else:
			_previous.show()
		_dungeon.show()
		_passage.show()
	for actor: Fighter in _targets.values():
		actor.clear_impact()
		actor.position.x -= BOUNDS.size.x
		_departing.append(actor)
	if view.has("heroes"):
		for row: Dictionary in view.heroes:
			_members[int(row.actor_id)].equip(row.get("equipment", {}))
	else:
		_hero.equip(equipment)
	# A continuous camera crossing bypasses start(), including entry into
	# a separate stage whose header may no longer carry the original goal.
	_near.place(_route_id, _reinforced, view)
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
	_hall.hide()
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
	var light := minf(2.0, float(_room - 1) - smoothstep(0.1, 0.9, travel))
	if _near.visible:
		_near.seek(seconds, light, passage_opacity)
	_actors.queue_redraw()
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
	if _hall.visible:
		_hall.seek(seconds)
	if _dungeon.visible:
		_dungeon.set_time(seconds)
		_details.set_time(seconds)
	if not _arrival.is_empty():
		_passage.modulate.a = passage_opacity
		if _previous.visible:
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
	if _hero == null or not _matches(view, _room) or not _same_party(view):
		return
	if not _arrival.is_empty():
		# pulse(0) меняет только выбор и приказ. Сохраняем позы и положение камеры.
		if int(view.tick) == int(_arrival.tick) and not view.finished:
			_arrival = view.duplicate(true)
			_target_status(_arrival.targets, int(_arrival.selected), 0)
		return
	# Re-delivery, pause and older frames cannot advance a peak or restart a hit.
	var next_tick := int(view.tick)
	if next_tick <= _last_snapshot:
		return
	var run: Dictionary = view.get("run", {})
	var previous := _last_snapshot
	if previous >= 0 and not view.finished:
		if run.get("paused", false) or int(run.get("tick", next_tick)) != next_tick:
			return
	if previous < 0 and not view.finished:
		# Only announced windups survive entry. Step N has not run yet in
		# snapshot N, so a contact due exactly at N is still pending.
		for event: Dictionary in view.get("windups", []):
			if (event.get("kind") == "started" and int(event.tick) <= next_tick
					and int(event.contact_tick) >= next_tick):
				_action(event)
	_last_snapshot = next_tick
	# The snapshot counts completed steps. Events index those steps from zero.
	_tick = maxi(0, int(view.tick) - 1)
	_finished = bool(view.finished)
	var selected := 0 if _finished else int(view.selected)
	_scenery(_tick)
	var events: Array = view.get("events", []) if previous >= 0 else []
	var impacts := Impacts.collect(events, previous, next_tick, _members, _targets)
	Contact.match_guards(impacts, view, _members)
	var tempo := Contact.tempo_event(events, previous, view, _members)
	_member_status(view, _tick)
	_target_status(view.targets, selected, _tick)
	for i in events.size():
		var event: Dictionary = events[i]
		if int(event.get("tick", -1)) < previous or int(event.tick) >= next_tick:
			continue
		if event.kind == "shield_raised":
			var owner_id := int(event.get("actor_id", -1))
			if (_targets.has(owner_id) and owner_id == int(event.get("target_id", -1))
					and int(event.get("shield", 0)) > 0):
				_targets[owner_id].raise_guard(int(event.tick), _tick)
		elif event.kind == "contact":
			if impacts.has(i):
				_action(impacts[i])
		elif event.kind in ["started", "interrupted", "heal"]:
			_action(event)
	var had_marks := not _interruptions.is_empty()
	var steps := next_tick - previous
	var rate := int(run.get("speed", steps if steps in [1,2,4] else 1))
	for id: int in _interruptions.keys():
		if _motions.has(id) or _targets[id].down or _interruptions[id].expired(steps, rate):
			_interruptions.erase(id)
	# Identify a real interception by its source, even if cancellation
	# precedes that source's contact in the same packet.
	for event: Dictionary in events:
		if int(event.get("tick", -1)) < previous or int(event.tick) >= next_tick:
			continue
		if (event.kind == "interrupted" and event.get("reason") == "death"
				and event.get("attack") == "counter" and event.get("threat") == "flank"):
			for hit: Contact in _contacts.get_children():
				if (hit.tick == int(event.tick) and hit.fatal() and hit.slot >= 2
						and hit.actor_id == int(event.get("victim_id", -1))
						and hit.victim_id == int(event.get("actor_id", -1))
						and int(event.get("start_tick", hit.tick)) < hit.tick
						and hit.tick < int(event.get("contact_tick", -1))
						and int(event.get("action_id", 0)) > 0 and hit.action_id > 0
						and hit.action_id != int(event.action_id)):
					hit.exchange = Contact.Exchange.CANCELLED
					break
		elif event.kind == "interrupted" and event.get("reason") == "stagger" and event.has("by_action_id"):
			var enemy := int(event.get("actor_id", -1))
			if not _targets.has(enemy) or not _members.has(int(event.get("victim_id", -1))):
				continue
			for hit: Contact in _contacts.get_children():
				if not _members.has(hit.actor_id):
					continue
				var mark := hit.interruption(event, _members[hit.actor_id].emblem)
				if mark == null:
					continue
				if not _motions.has(enemy) and not _targets[enemy].down:
					_interruptions[enemy] = mark
				if is_same(event, tempo):
					hit.pair_ticks = int(event.pair_ticks)
				break
	_render(selected, view)
	if (_scoped and not _attempt_id.is_empty() and _room == 1 and not _reinforced
			and _path_id == _route_id and _route_id in [8, 9]):
		_tracks = Impacts.opening_tracks(_tracks, _route_id, _tick, steps, _motions, _targets, _members, _contacts)
	if had_marks or not _interruptions.is_empty():
		_contacts.queue_redraw()
	_focus.present(view)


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
	var care: bool = event.get("attack") == "mend"
	if care:
		if not _members.has(actor) or not _members.has(int(event.victim_id)) or event.kind == "contact":
			return
	elif event.kind == "heal" or _members.has(actor) == _members.has(int(event.victim_id)):
		return
	var motion: Motion = _motions.get(actor)
	if care and event.kind == "heal" and int(event.get("restored", 0)) <= 0:
		if motion != null and motion.id == int(event.action_id) and not motion.struck:
			_motions.erase(actor)
		return
	match event.kind:
		"started":
			motion = Motion.new(event)
			# В пятёрке каждый корпус следует своему замаху. Поздний
			# контакт без начала не восстанавливает подготовку.
			motion.ranked = (_targets.size() == 5 and _targets.has(actor)
					and motion.attack == "counter" and motion.threat in ["pressure", "flank"]
					and motion.id > 0 and motion.id == event.action_id and actor == event.actor_id
					and motion.aim == event.victim_id and motion.start == event.tick
					and motion.due == event.contact_tick and motion.due > motion.start)
			_motions[actor] = motion
		"interrupted":
			if motion != null and motion.id == int(event.action_id):
				if (_route_id == 2 and _targets.size() == 5 and _targets.has(actor) and not motion.struck
						and motion.last_pose != Vector2.INF and event.get("reason") in ["death", "stagger"]):
					_targets[actor].arrest(motion.last_pose, _tick, RECOVERY)
				_motions.erase(actor)
		"contact", "heal":
			if motion == null or motion.id != int(event.action_id):
				# A view can start at the moment of impact.
				motion = Motion.new(event)
				_motions[actor] = motion
			for prior: Contact in _contacts.get_children():
				if prior.actor_id != actor or prior.action_id != motion.id:
					continue
				if prior.victim_id == int(event.victim_id):
					return
				if care and prior.restored > 0 and prior.tick == int(event.tick):
					# Both positive recipients share one provider and action.
					# Only the first contact owns the fork, including self-care.
					if prior.second_patient < 0:
						prior.second_patient = int(event.victim_id)
					else:
						return
			if (not motion.struck and _members.has(actor) and not care and motion.victims.size() == 1
					and motion.aim != int(event.victim_id)):
				motion.aim = int(event.victim_id)
				motion.destination = Vector2.INF
			motion.struck = true
			var hit := Contact.new()
			hit.configure(event, motion.aim, _roster[actor].assault)
			hit.response = 1.0 if event.get("active", false) else 0.0
			hit.facet = int(event.get("facet", -1))
			hit.broken = event.get("split", false)
			hit.fan = event.get("wide", false)
			motion.fan = motion.fan or hit.fan
			hit.redirected = motion.redirected == hit.victim_id and event.get("reaction") == "assault"
			if hit.guardian == hit.victim_id or not _members.has(hit.guardian):
				hit.guardian = -1
			hit.slot = _roster[actor].slot
			hit.massive = _roster[actor].is_heavy()
			_contacts.add_child(hit)
			if care:
				hit.provider = _members[actor].emblem
				hit.rear_patient = _members[hit.victim_id].slot >= 2
				return
			var victim := _roster[hit.victim_id]
			if hit.hp_loss > 0 and hit.hp_after >= 0:
				var danger: Motion = _motions.get(hit.victim_id)
				if (hit.slot >= 2 and not hit.fatal() and danger != null and not danger.struck
						and danger.threat == "flank" and danger.aim == actor
						and danger.start < hit.tick and hit.tick < danger.due
						and danger.id > 0 and hit.action_id > 0 and danger.id != hit.action_id):
					danger.reply_id = hit.action_id
					hit.exchange = Contact.Exchange.REPLY
				elif (motion.reply_id > 0 and motion.aim == hit.victim_id
						and event.get("threat") == "flank" and motion.due == hit.tick):
					hit.exchange = Contact.Exchange.RETURNED
			if victim.down and hit.fatal() and victim.fall_tick < 0:
				victim.fall_tick = hit.tick


func _render(selected: int, view: Dictionary) -> void:
	var incoming: Dictionary[int, Contact] = {}
	var pending: Dictionary[int, int] = {}
	var presses: Dictionary[int, float] = {}
	for hit: Contact in _contacts.get_children():
		if hit.shown and hit.response > 0.0:
			hit.response = maxf(0.0, roundf(hit.response * Impacts.FRAMES) - 1.0) / Impacts.FRAMES
		if hit.shown and hit.response <= 0.0 and _tick - hit.tick >= Contact.END:
			_contacts.remove_child(hit)
			hit.queue_free()
			continue
		if not hit.shown:
			pending[hit.actor_id] = hit.action_id
		var strike: Motion = _motions.get(hit.actor_id)
		if (hit.response > 0.0 and strike != null and strike.id == hit.action_id
				and strike.due == hit.tick and _members.has(hit.actor_id)):
			presses[hit.actor_id] = hit.response
		if hit.restored > 0:
			continue
		if hit.empty_contact():
			continue
		# Keep a damaging hit visible if a second simultaneous blow was fully stopped.
		var other: Contact = incoming.get(hit.victim_id)
		if (other != null and _members.has(hit.victim_id)
				and (not other.shown or _tick - other.tick < Contact.EDGE_TICKS)):
			other.crowded = true
			hit.crowded = true
		if other == null or other.tick != hit.tick or (not hit.stopped and not other.fatal()):
			incoming[hit.victim_id] = hit

	for id: int in _motions.keys():
		var motion := _motions[id]
		var peak: bool = pending.get(id, -1) == motion.id
		if not peak and (_roster[id].down or (motion.struck and not presses.has(id) and _tick - motion.due >= RECOVERY)):
			_motions.erase(id)
	var sides := {}
	if _route_id == 9 and _path_id == 9 and not _reinforced and _room == 1:
		sides = Impacts.pressure_sides(view, _contacts, _motions, _targets)
	var warned: Dictionary[int, bool] = {}
	for attacker: int in _motions:
		var move := _motions[attacker]
		if not move.struck and move.attack != "mend":
			for victim in move.victims:
				warned[victim] = true
				if move.attack in ["sweep", "brace_hit"] and _members.has(attacker) and _targets.has(victim):
					_targets[victim].expect_cut(_members[attacker].emblem,
							"assault" if move.redirected == victim else move.attack)
	for id: int in _members:
		var member := _members[id]
		var aim := member.chosen if member.slot >= 0 else selected
		if _motions.has(id) and _motions[id].attack != "mend":
			aim = _motions[id].aim
		if _targets.has(aim):
			member.facing = member.aim_at(_targets[aim])
			# Рамка шкалы отмечает следующий выбор. Кольцо на полу остаётся
			# под адресатом клинка до конца видимой фазы контакта.
			if _members.size() == 1 and _motions.has(id) and _motions[id].attack != "mend":
				var current := _motions[id]
				if not current.struck or pending.has(id) or _tick-current.due < Contact.EDGE_TICKS:
					for target_id in _targets:
						_targets[target_id].ring_selected = target_id == aim

	for id: int in _roster:
		_roster[id].warn(warned.has(id))
		var actor := _roster[id]
		var hit: Contact = incoming.get(id)
		var age := RECOVERY if hit == null else (float(_tick - hit.tick) if hit.shown else 0.0)
		# A fighter can hit and be hit on the same step. Keep the attack
		# silhouette and use a short colour response instead of replacing it.
		# Общий красный силуэт маскировал разницу между ответом и залпом.
		# Основной блик остаётся в точке контакта, тело отзывается мягче.
		var impact := Color(1.18, 0.93, 0.87)
		if hit != null and hit.stopped:
			impact = Color(0.78, 1.24, 1.48)
		var pressure := 0.0
		if _route_id == 2 and _targets.has(id) and _motions.has(id) and not _motions[id].struck:
			# The body yields under a hit without resetting the announced attack.
			pressure = 5.0 * (1.0 - smoothstep(0.0, 8.0, age))
		var response := hit.response if hit != null else 0.0
		actor.impact_tint(Color.WHITE.lerp(impact, response), pressure)
		if _motions.has(id):
			var motion := _motions[id]
			var peak: bool = pending.get(id, -1) == motion.id
			var phase := (_tick - motion.start) / float(maxi(1, motion.due - motion.start))
			if motion.struck:
				phase = 0.0 if peak else (_tick - motion.due) / RECOVERY
			actor.using_reserve = motion.reserve and (not motion.struck or peak)
			actor.using_reaction = motion.redirected >= 0 and not motion.struck
			if motion.attack == "mend":
				if not motion.struck:
					_members[motion.aim].prepare_aid(actor.emblem)
				actor.advance(actor.home, phase, not motion.struck, motion.attack)
				continue
			if motion.destination == Vector2.INF:
				motion.destination = _destination(id, motion.aim)
			if not motion.struck and motion.attack != "basic":
				# Use the announced lanes, independent of the order of animation
				# updates or a new selection while the blade is already moving.
				actor.charge_aim = _roster[motion.aim].home - actor.home
				if motion.attack == "sweep" and motion.victims.size() == 2:
					for other in motion.victims:
						if other != motion.aim and _targets.has(other):
							actor.sweep_aim = _targets[other].home - actor.home
			if not motion.threat.is_empty():
				var victim := _roster[motion.aim]
				var show_row := _route_id in [7, 8, 9] or (_route_id == 2 and _targets.size() == 5)
				actor.signal_intent(motion.threat, phase, victim.emblem if victim.slot >= 0 else -1,
						motion.late, not motion.struck, victim.slot if show_row else -1,
						motion.reply_id > 0, sides.get(id, 0.0), motion.ranked and _tick < motion.due)
			# Announced breadth is only a preparation. Recover from the actual contacts.
			var multiple := motion.fan if motion.struck else motion.victims.size() > 1
			actor.advance(motion.destination, phase, not motion.struck, motion.attack, multiple)
			if presses.has(id):
				actor.press(presses[id], multiple)
			if not motion.struck:
				motion.last_pose = actor.position
		elif actor.down:
			actor.idle(actor.fall_tick if age == 0.0 else _tick)
		elif age < RECOVERY:
			actor.react(age / RECOVERY, hit.heavy, hit.stopped, hit.secondary)
		else:
			actor.idle(_tick)

	# Стрелка на полу и дуга замаха смотрят на одного живого участника.
	# Обе позиции известны только после шага всех фигур в этом кадре.
	for id: int in _targets:
		var enemy := _targets[id]
		if not enemy.follow_recipient or enemy.down:
			continue
		var move: Motion = _motions.get(id)
		if (move == null or move.struck or move.attack != "counter"
				or move.threat not in ["pressure", "flank"] or not _members.has(move.aim)):
			continue
		var recipient := _members[move.aim]
		if not recipient.down:
			enemy.charge_aim = recipient.position - enemy.position

	for hit: Contact in _contacts.get_children():
		var source := _roster[hit.actor_id]
		var victim := _roster[hit.victim_id]
		var elapsed := _tick - hit.tick if hit.shown else 0
		if hit.restored > 0:
			victim.remember_cut(hit.hp_after - hit.restored, hit.restored, false, Mend.HERB, elapsed, true)
			# Unlike a spark on the floor, the receipt follows its recipient.
			hit.place(Vector2.ZERO, victim.position, Vector2.UP, _tick)
			continue
		var tint := hit.threat_color() if _members.has(hit.victim_id) else Company.TONES[source.emblem]
		victim.remember_cut(hit.hp_after, hit.hp_loss, false, tint, elapsed)
		if hit.shield_loss > 0:
			victim.remember_cut(hit.shield_after, hit.shield_loss, true, tint, elapsed)
			if hit.broken:
				victim.show_break(elapsed)
		if hit.redirected and not hit.shown:
			source.using_reaction = true
		if hit.guardian >= 0:
			var guardian := _members[hit.guardian]
			guardian.brace_response(hit.response)
			if not hit.shown:
				guardian.using_reaction = true
				hit.guard_origin = guardian.position + Vector2(0, -25)
				hit.guard_emblem = guardian.emblem
				hit.recipient_emblem = victim.emblem
		if hit.pair_blocked > 0 or hit.pair_ticks > 0:
			var beneficiary := victim if hit.pair_blocked > 0 else source
			# A front fighter can recoil over a rear ally's last brace badge.
			# Replace the fighter's own pair seal briefly instead of crossing that row.
			var level := 13 if beneficiary.slot in [0, 1] else -14
			hit.pair_origin = beneficiary.position + Vector2(-93, level)
			hit.pair_emblem = beneficiary.emblem
		var mark := _mark(hit.actor_id, hit.victim_id) + (victim.position - victim.home)
		var axis := mark - source.position
		if hit.school != null:
			if not hit.shown:
				hit.school.capture(mark, _members)
			hit.school.brace_provider(_members, hit.response)
		hit.place(source.position + source.reach(), mark, axis, _tick)


func _mark(actor: int, victim: int) -> Vector2:
	var point := _roster[victim].impact_point()
	if _hero.slot >= 0:
		# Distinct points on a shared target, including two heroes using
		# the same skill and five enemies aiming at the front fighter.
		var source := _roster[actor]
		if source.slot >= 0:
			return point + FACETS[source.slot]
		if _targets.size() >= 3:
			# The compact enemy front has up to three places.
			var back := source.home.x > 850
			var lane := (0 if source.home.y < 390 else 1) if back else (
					2 if source.home.y < 350 else (4 if source.home.y > 430 else 3))
			return point + FACETS[lane]
		var spread := clampf((source.home.y - 399.0) / 155.0, -1.0, 1.0)
		var paired := ((_route_id in [6, 9] and _room == 1)
				or (_route_id in [7, 8, 9] and _room == 2))
		if paired and _targets.has(actor):
			# Separate contact points even if both strokes arrive at once.
			point.y += -15.0 if source.home.y < HERO_MARK.y else 15.0
		else:
			point.y += spread * 19.0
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
			if _route_id == 0 and _members.size() == 1 and actor.slot < 2 and _targets.size() <= 2:
				# При свободном переднем ряду шагнуть в полосу цели. Клинок
				# доходит до переднего края фигуры, с запасом на встречный шаг.
				var offset := destination - actor.home
				return actor.home + Vector2(clampf(offset.x-25,0,118),clampf(offset.y,-135,135))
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
