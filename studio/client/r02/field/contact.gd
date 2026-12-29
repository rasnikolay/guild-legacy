extends Node2D

# One node per (actor_id, action_id, victim_id). Geometry freezes at the first drawn
# contact, so another physics pulse cannot erase it or drag its sparks.
const Marks := preload("res://r02/insignia/marks.gd")
const Company := preload("res://r02/insignia/company.gd")
const Mend := preload("res://r02/field/mend.gd")
const SchoolFX := preload("res://r02/field/school_fx.gd")
const Intent := preload("res://r02/field/intent.gd")
const END := 15
const EDGE_TICKS := 9.0
const ICE := Color("#97e2f2")
const FIRE := Color("#ffb157")
const STEEL := Color("#b5dfff")
const PAPER := Color("#fff3cd")

enum Exchange { NONE, REPLY, CANCELLED, RETURNED }
var exchange := Exchange.NONE
var action_id: int
var actor_id: int
var slot := -1
var victim_id: int
var tick: int
var shown := false
# Active presentation time supplied by the field. This never drives the trail.
var response := -1.0
var facet := -1
var fan := false
var _path := PackedVector2Array()
var restored := 0
var second_patient := -1
var crowded := false
var hp_loss := 0
var hp_after := 0
var shield_loss := 0
var shield_after := 0
var provider := -1
var rear_patient := false
var pair_blocked := 0
var pair_ticks := 0
var pair_origin := Vector2.ZERO
var pair_emblem := -1
var school: SchoolFX
var _move := ""
var _threat := ""
var _blocked_fraction := 0.0
var heavy := false
var guarded := false
var stopped := false
var secondary := false
var _sweep := false
var _brace := false
var _reserve := false
var redirected := false
var guardian := -1
var guard_origin := Vector2.ZERO
var guard_emblem := -1
var recipient_emblem := -1
var guard_via := Vector2.INF
var _absorbed := false
var broken := false
var massive := false
var _age := 0
var _tip: Vector2
var _axis: Vector2


# Field уже сверил группу, попытку, зал и места. Проверяем переход
# от готовой связки к расходу по тому же герою до обновления его позы.
static func match_guards(impacts: Dictionary, view: Dictionary, members: Dictionary) -> void:
	var seen := {}
	for hit: Dictionary in impacts.values():
		if hit.attack != "counter" or hit.get("threat") != "flank":
			continue
		var victim := int(hit.victim_id)
		var first := not seen.has(victim)
		seen[victim] = true
		if not hit.has("pair_blocked"):
			continue
		var owner = members[victim]
		if (not first or owner._spent or owner._pair != Marks.texture("guard") or owner.hero_id.is_empty()
				or not _guard_matches(hit, view, owner.hero_id)):
			hit.erase("pair_blocked")


# Один первый срыв тяжёлого замаха за зал. Снимок ещё не заменил
# готовую связку владельца, сам контакт проверит interruption().
static func tempo_event(events: Array, previous: int, view: Dictionary, members: Dictionary) -> Dictionary:
	var run: Dictionary = view.get("run", {})
	if (not run.get("attempt_id") is String or run.attempt_id.is_empty()
			or not run.has_all(["id", "cycle", "room"]) or run.room != view.get("room")):
		return {}
	var chosen := {}
	for event: Dictionary in events:
		if event.get("kind") != "interrupted" or event.get("threat") != "heavy" or event.get("reason") != "stagger":
			continue
		var tick: Variant = event.get("tick")
		if typeof(tick) not in [TYPE_INT, TYPE_FLOAT] or tick < previous or tick >= view.tick:
			continue
		if not chosen.is_empty() and not event.has("pair_ticks"):
			continue
		var saved: Variant = event.get("pair_ticks")
		if (not chosen.is_empty() or typeof(saved) not in [TYPE_INT, TYPE_FLOAT]
				or saved != int(saved) or saved < 1 or saved > 30):
			return {}
		for key in ["action_id", "by_action_id", "by_actor_id", "contact_tick"]:
			var n: Variant = event.get(key)
			if typeof(n) not in [TYPE_INT, TYPE_FLOAT] or n != int(n) or n < 0:
				return {}
		if (event.action_id == 0 or event.by_action_id == 0 or event.action_id == event.by_action_id
				or event.contact_tick <= tick or event.contact_tick - tick >= 28):
			return {}
		var actor := int(event.by_actor_id)
		var owner = members.get(actor)
		if owner == null or owner._spent or owner._pair != Marks.texture("tempo") or owner.hero_id.is_empty():
			return {}
		for row: Dictionary in view.get("heroes", []):
			if row.actor_id != actor and row.hero_id != owner.hero_id:
				continue
			if (not chosen.is_empty() or row.hero_id != owner.hero_id or row.actor_id != actor
					or row.get("pair") != "tempo" or row.get("pair_spent") != true or row.get("pair_ticks") != saved):
				return {}
			chosen = event
	return chosen


static func _guard_matches(hit: Dictionary, view: Dictionary, hero: String) -> bool:
	var run: Dictionary = view.get("run", {})
	if (not run.get("attempt_id") is String or run.attempt_id.is_empty()
			or not run.has_all(["id", "cycle", "room"]) or run.room != view.get("room")
			or not view.get("heroes") is Array
			or typeof(hit.pair_blocked) not in [TYPE_INT, TYPE_FLOAT]
			or hit.pair_blocked != int(hit.pair_blocked) or int(hit.pair_blocked) not in [1, 2, 3]):
		return false
	var remaining := int(hit.get("blocked", 0))
	var raw: Variant = hit.get("raw_damage")
	if (typeof(raw) not in [TYPE_INT, TYPE_FLOAT] or raw != int(raw)
			or remaining + hit.get("damage", 0) > raw):
		return false
	for key in ["brace_blocked", "cover_blocked", "formation_blocked"]:
		var part: Variant = hit.get(key, 0)
		if typeof(part) not in [TYPE_INT, TYPE_FLOAT] or part < 0 or part != int(part):
			return false
		remaining -= int(part)
	if remaining < hit.pair_blocked:
		return false
	var found := false
	for row: Dictionary in view.heroes:
		if row.hero_id != hero and row.actor_id != hit.victim_id:
			continue
		if (found or row.hero_id != hero or row.actor_id != hit.victim_id
				or row.get("pair") != "guard" or row.get("pair_spent") != true
				or row.get("pair_blocked") != hit.pair_blocked
				or typeof(row.get("blocked")) not in [TYPE_INT, TYPE_FLOAT]
				or row.blocked != int(row.blocked) or row.blocked < hit.blocked):
			return false
		found = true
	return found


func configure(event: Dictionary, primary: int, assault: bool) -> void:
	action_id = int(event.action_id)
	actor_id = int(event.actor_id)
	victim_id = int(event.victim_id)
	tick = int(event.tick)
	_move = event.attack
	hp_after = int(event.get("hp", -1))
	if event.get("kind") == "heal":
		restored = int(event.restored)
		return
	hp_loss = int(event.get("damage", 0))
	shield_loss = int(event.get("shield_loss", 0))
	shield_after = int(event.get("shield", -1))
	if (_move in ["cover", "sunder"] or int(event.get("cover_blocked", 0)) > 0
			or int(event.get("formation_blocked", 0)) > 0
			or (_move == "basic" and int(event.get("relay_damage", 0)) > 0
					and event.has("relay_action_id"))):
		school = SchoolFX.new(event)
	if event.attack == "counter":
		_threat = str(event.get("threat", ""))
		if _threat == "flank":
			pair_blocked = int(event.get("pair_blocked", 0))
		if int(event.get("raw_damage", 0)) > 0:
			_blocked_fraction = clampf(float(event.get("blocked", 0)) / float(event.raw_damage), 0.0, 1.0)
	heavy = event.attack == "power_strike" or _threat == "heavy"
	_sweep = event.attack == "sweep"
	_brace = event.attack == "brace_hit"
	_reserve = (_sweep or _brace) and event.get("slot") == "reserve"
	secondary = _sweep and victim_id != primary and not assault
	var saved: Variant = event.get("brace_blocked")
	_absorbed = (saved is int or saved is float) and (saved == 1 or saved == 2)
	if _absorbed and _threat == "flank" and event.get("reaction") == "defense":
		guardian = _interceptor(event)
	guarded = int(event.get("shield_loss", 0)) > 0 or int(event.get("blocked", 0)) > 0
	stopped = guarded and int(event.get("damage", 0)) == 0
	broken = shield_loss > 0 and shield_after == 0


# JSON numbers may be floats. Never truncate an absent or partial ID to
# the first actor, whose ID really can be zero.
func _interceptor(event: Dictionary) -> int:
	for key in ["brace_actor_id", "brace_action_id", "blocked", "raw_damage"]:
		var value: Variant = event.get(key)
		if not (value is int or value is float) or value < 0 or value != int(value):
			return -1
	if (event.brace_action_id == 0 or event.brace_actor_id == victim_id
			or event.brace_blocked > event.blocked or event.blocked > event.raw_damage):
		return -1
	return int(event.brace_actor_id)


func place(tip: Vector2, mark: Vector2, axis: Vector2, now: int) -> void:
	if not shown or restored > 0:
		position = mark
	if not shown:
		_tip = tip - mark
		_axis = axis.normalized()
		if _move != "mend" and not empty_contact():
			_trace()
	else:
		_age = now - tick
	queue_redraw()


func fatal() -> bool:
	# A later contact with an already fallen recipient may also carry hp=0.
	return hp_loss > 0 and hp_after == 0


func empty_contact() -> bool:
	return hp_after == 0 and hp_loss == 0 and not guarded


func threat_color() -> Color:
	return Intent.COLORS.get(_threat, STEEL)


func _pigment() -> Color:
	var friendly := actor_id == 0 or slot >= 0
	var tint := ICE if guarded else (FIRE if friendly else STEEL)
	if not guarded and Intent.COLORS.has(_threat):
		tint = Intent.COLORS[_threat]
	if _sweep:
		tint = Color("#82ffca")
	elif _brace:
		tint = ICE
	elif _move == "cover":
		tint = SchoolFX.JADE
	elif _move == "sunder":
		tint = SchoolFX.COPPER
	return tint


func _trace() -> void:
	var side := _axis.orthogonal()
	# A short arc follows the edge. For a sweep its branches terminate
	# at the individual targets; a counter enters from its own lane.
	var tail := _tip - _axis * (61.0 if heavy else 39.0) + side * 23.0
	var long_arc := _tip.length() > 100.0
	if long_arc:
		tail = _tip
	var bend := _tip.lerp(Vector2.ZERO, 0.5) - side * (36.0 if long_arc else 14.0)
	if _threat == "pressure":
		bend = tail * 0.5
	elif _threat == "flank":
		bend.y += 52.0 if _tip.y > 0 else -52.0
	elif _sweep:
		bend -= side * (28.0 if secondary else 42.0)
	elif fan and _move == "power_strike":
		# A waist-high cut opens from one edge. Keep each endpoint on its own mark.
		bend.y = _tip.y * 0.72
	elif _move == "power_strike":
		# Один противник — рубка сверху. Не рисуем расходящуюся по полу волну.
		if not long_arc:
			tail = _tip + Vector2.UP * 47.0 - _axis * 12.0
		bend = tail * 0.48 + Vector2.UP * 12.0
	elif _move == "basic":
		if not long_arc:
			tail = _tip - _axis * 28.0
		bend = tail * 0.5
	elif _brace or _move == "sunder":
		bend = tail * 0.5
	elif _move == "cover":
		bend += side * 47.0
	if slot >= 0 and long_arc:
		# Send the back row above or below the front pair, keeping
		# separate lanes even at the same tick.
		bend.y += [-14.0, 14.0, -68.0, 0.0, 68.0][slot]
		# A steep branch drawn through the first body looks like an attack
		# from that body. Bow towards the sword, keeping both keys exact.
		if fan and absf(_tip.y) > absf(_tip.x) and not redirected:
			bend.x = _tip.x * 0.5 - minf(110.0, absf(_tip.y) * 0.64)
			bend.y = _tip.y * 0.48
	_path.resize(13)
	for i in 13:
		var t := i / 12.0
		_path[i] = tail.lerp(bend, t).lerp(bend.lerp(Vector2.ZERO, t), t)


func space_guard(members: Dictionary, reserved: Array[Vector2]) -> void:
	# Freeze the bend with the first contact. The two seals stay upright.
	if guard_via != Vector2.INF:
		reserved.append(guard_via)
		return
	var middle := guard_origin.lerp(position, 0.5)
	for offset: float in [18, -32, 62, -72, 108, -120, 156, -168, -220, -270]:
		var point := middle + Vector2(offset, 0)
		if point.x > 630 or point.x < 225:
			continue
		var free_space := true
		for member in members.values():
			var delta: Vector2 = point - member.position
			if Rect2(-140, -65, 238, 138).has_point(delta):
				free_space = false
				break
		for other in reserved:
			if absf(other.x - point.x) < 52 and absf(other.y - point.y) < 22:
				free_space = false
		if free_space:
			guard_via = point
			break
	if guard_via == Vector2.INF:
		# Three party members allow at most two other transfers in the hall.
		guard_via = Vector2(170 - 54 * reserved.size(), middle.y)
	reserved.append(guard_via)


func paint_below(layer: Node2D) -> void:
	# Keep the transfer behind HP and the hands, even after the edge fades.
	if _move == "cover" and school != null and _age < END:
		layer.draw_set_transform(position)
		school.links_below(layer, _age / float(END))
		layer.draw_set_transform(Vector2.ZERO)
	if _path.is_empty() or _age >= EDGE_TICKS:
		return
	if guard_emblem >= 0:
		# The donor is identified by the incoming event even after the
		# original brace action and its own trail have left the screen.
		var alpha := 1.0 - smoothstep(5.0, EDGE_TICKS, _age)
		var via := guard_via
		var link := PackedVector2Array([guard_origin, via, position])
		layer.draw_polyline(link, Color(ICE, 0.68 * alpha), 3.5, true)
		if alpha >= 0.32:
			Company.transfer(layer, via, guard_emblem, recipient_emblem)
	var tint := threat_color() if _move == "counter" else _pigment()
	# After a four-step packet the next drawn sample can already be
	# seven steps old. Let the tail recede first, keeping the cut legible.
	var across := _tip.length_squared() > 10000.0 and not empty_contact()
	var energy := 1.0 - smoothstep(4.0 if across else 0.0, EDGE_TICKS, _age)
	var width := 2.2 if secondary else 3.4 if fan else (7.0 if heavy or _move == "sunder" else 4.8)
	var colors := PackedColorArray()
	for i in 13:
		var t := i / 12.0
		var trail := smoothstep(t * 4.0, EDGE_TICKS, _age) if across else 1.0 - energy
		colors.append(Color(tint, (1.0 - trail) * lerpf(0.13, 0.72, t)))
	layer.draw_set_transform(position)
	# Only the confirmed breaker gets a split edge along its own frozen path.
	# Facet order and skill colour cannot identify the author.
	if broken and facet >= 0 and slot >= 0:
		layer.draw_polyline(_path, Color(Intent.INK, energy), 7.0 * energy, true)
		layer.draw_polyline(_path, Color(PAPER, energy), 5.0 * energy, true)
		layer.draw_polyline(_path, Color(Intent.INK, energy), 2.0 * energy, true)
		layer.draw_set_transform(Vector2.ZERO)
		return
	if across:
		if fan and slot >= 0:
			layer.draw_polyline(_path, Color(tint, 0.20 * energy), (width + 7.0) * energy, true)
		layer.draw_polyline(_path, Color(Intent.INK, 0.54 * energy), width * energy + 2.4, true)
	layer.draw_polyline_colors(_path, colors, width * energy, true)
	layer.draw_polyline(_path, Color(Color.WHITE, energy * (0.36 if fan else 0.78)), 1.4, true)
	layer.draw_set_transform(Vector2.ZERO)


func _draw() -> void:
	if not is_visible_in_tree():
		return
	shown = true
	if _move == "mend":
		Mend.restore(self, provider, rear_patient, restored, _age / float(END))
		return
	if empty_contact():
		# The committed swing remains on the actor, without a false branch.
		return
	var tint := _pigment()
	var energy := 1.0 - smoothstep(2.0, EDGE_TICKS, _age)
	var side := _axis.orthogonal()
	if energy > 0.0:
		# Only the cutting edge belongs in front of the silhouettes.
		var tangent := -_path[11].normalized()
		var extent := 9.0 if secondary else 13.0 if fan else 21.0
		draw_line(-tangent * extent, Vector2.ZERO, Color(tint, energy), 4.5 * energy, true)
		if _move == "counter" and fatal():
			# Tie the final cut to this particular trail, not the last event in the packet.
			for sign_y: float in [-1, 1]:
				var arm := Vector2(3.2, 3.2 * sign_y)
				draw_line(-arm, arm, Color("#321d22", energy), 4, true)
				draw_line(-arm, arm, Color("#fff3cd", energy), 2, true)
		if redirected:
			var fork := -_axis * 8.0
			draw_polyline(PackedVector2Array([fork + side * 6.0, Vector2.ZERO,
					fork - side * 6.0]), Color(1.0, 0.75, 0.3, energy), 3, true)
		if _reserve:
			var along := -_path[11].normalized()
			var notch := along.orthogonal() * 4.0
			for depth: float in [9.0, 15.0]:
				var at := -along * depth
				draw_line(at - notch, at + notch, Color(1.0, 0.79, 0.36, energy), 2.5, true)
		if (_brace or _absorbed) and not crowded and facet < 0:
			# The straight crossbar is reserved for an actual brace and its block.
			var length := 23.0 if _absorbed else 14.0
			draw_line(-side * length, side * length, Color(ICE, energy), 5.0, true)
			draw_line(-side * length, side * length, Color(Color.WHITE, energy), 1.5, true)
		if (crowded or facet >= 0) and guarded:
			# Keep the deflection on the incoming side of its own contact.
			var edge := -tangent * 4.0
			var across := tangent.orthogonal() * 3.6
			draw_line(edge - across, edge + across, Color(ICE, energy), 2.2, true)
		elif guarded:
			var a := (-_axis).angle()
			var gap := 0.25 + 0.4 * (1.0 - energy) if broken else 0.0
			if _blocked_fraction > 0.0:
				draw_arc(Vector2.ZERO, 19, a - _blocked_fraction, a + _blocked_fraction,
						12, Color(Color.WHITE, energy), 2.5, true)
			for sign_y: float in [-1.0, 1.0]:
				var center := a + sign_y * (0.53 + gap)
				draw_arc(Vector2.ZERO, 36.0 - 13.0 * energy, center - 0.52, center + 0.52,
						12, Color(ICE, energy), 3.0, true)
	if _age < END and (massive or (_threat == "heavy" and not fan)):
		var ripple := _age / float(END)
		draw_set_transform(Vector2.DOWN * 19.0, 0.0, Vector2(1.0, 0.38))
		draw_arc(Vector2.ZERO, 14.0 + 41.0 * ripple, 0.2, PI - 0.2, 24,
				Color(tint, 0.72 * (1.0 - ripple)), 3.0 - 2.0 * ripple, true)
		draw_set_transform(Vector2.ZERO)
	var life := clampf(_age / float(END), 0.0, 1.0)
	if school != null:
		school.paint(self, _axis, life, response)
	var weight := energy if response < 0.0 else response
	# Only the shared fracture needs to sit above its own sparks.
	var over_sparks := broken and facet >= 0 and _age < END
	if not over_sparks and weight > 0.0 and not (_move == "counter" and fatal()):
		_imprint(-_path[11].normalized(), weight)
	if _age >= END:
		return
	if pair_emblem >= 0:
		_pair_response(life)
	# Keep sparks inside the struck silhouette. A deflection sheds them
	# towards the attacking hand, a cut continues along the final tangent.
	var axis := -_axis if guarded else -_path[11].normalized()
	var rays := 3 if fan or crowded else (7 if heavy else 5)
	for i in rays:
		var spread := (i / float(rays - 1) - 0.5) * (2.4 if guarded else 1.25)
		var ray := axis.rotated(spread)
		var drift := ray * (18.0 + (i * 7 % 13)) * (0.72 if secondary else 1.0)
		var head := ray * 6.0 + drift * life + Vector2.DOWN * 13.0 * life * life
		draw_line(head - drift * 0.22, head, Color(ICE if guarded else tint, 1.0 - life), 2.2, true)
	if over_sparks and weight > 0.0:
		_imprint(-_path[11].normalized(), weight)
	if exchange != Exchange.NONE:
		# Keep the hook within this strike's facet even in a five-way volley.
		var alpha := 1.0 - smoothstep(0.5, 1.0, life)
		var ink := Color(Intent.INK, alpha)
		var hook := Color(Intent.COLORS.flank, alpha)
		var angle := _axis.angle()
		if exchange == Exchange.CANCELLED:
			for turn in [0.0, PI]:
				var a: float = angle + turn
				draw_arc(Vector2.ZERO, 5.0, a - 0.9, a + 0.9, 8, ink, 4, true)
				draw_arc(Vector2.ZERO, 5.0, a - 0.9, a + 0.9, 8, hook, 2, true)
		else:
			var start := angle - 1.9 + life * 0.6
			draw_arc(Vector2.ZERO, 5.0, start, start + 3.8, 14, ink, 4, true)
			draw_arc(Vector2.ZERO, 5.0, start, start + 3.8, 14, hook, 2, true)


func _imprint(tangent: Vector2, strength: float) -> void:
	if tangent.is_zero_approx():
		tangent = _axis if not _axis.is_zero_approx() else Vector2.RIGHT
	# Two bevels open in opposite directions, each around its real contact.
	# Keep the underlying trail and its endpoint absolutely unchanged.
	if facet >= 0:
		tangent = tangent.rotated(-0.45 if facet == 0 else 0.45)
	var ink := Color(Intent.INK, strength)
	var light := Color(ICE if guarded else PAPER, strength)
	var side := tangent.orthogonal()
	if broken:
		_fracture(tangent, strength)
	elif facet >= 0:
		# The closest two anchors are 14.86 units apart.
		var bevel := PackedVector2Array([-side * 4 - tangent * 2.5, Vector2.ZERO,
				side * 4 - tangent * 2.5])
		draw_polyline(bevel, ink, 4, true)
		draw_polyline(bevel, light, 2, true)
	elif stopped:
		draw_arc(Vector2.ZERO, 4.5, 0, TAU, 12, ink, 5, true)
		draw_arc(Vector2.ZERO, 4.5, 0, TAU, 12, light, 2.5, true)
	elif fan and not redirected:
		var wing := side * (7.0 if secondary else 9.0)
		var fork := -tangent * 11.0
		var cut := PackedVector2Array([fork + wing, Vector2.ZERO, fork - wing])
		draw_polyline(cut, ink, 6, true)
		draw_polyline(cut, light, 2.8, true)
	elif slot >= 0:
		var edge := side * 3.5
		var heel := -tangent * 5.0
		var tip := -tangent * (9.0 if secondary else 13.0 if fan else 21.0)
		draw_line(tip, Vector2.ZERO, ink, 8, true)
		draw_colored_polygon(PackedVector2Array([tip, heel + edge, Vector2.ZERO, heel - edge]), light)
	else:
		draw_circle(Vector2.ZERO, (3.4 if crowded else 7.0) * strength, light)


func _fracture(tangent: Vector2, strength: float) -> void:
	# The jagged seam stays on this attacker's facet, even in a volley.
	var side := tangent.orthogonal()
	if facet >= 0:
		# Two light halves with an ink channel, within the 14.86-unit pitch.
		draw_circle(Vector2.ZERO, 7.0, Color(Intent.INK, strength), true, -1, true)
		for direction: float in [-1, 1]:
			var along := tangent * direction
			var across := side * direction
			var shard := PackedVector2Array([across * 5 + along, across * 2 + along * 5,
					along * 5 - across * 2, along * 2 - across * 5,
					along * 2.5 - across, across + along * 0.6])
			draw_colored_polygon(shard, Color(PAPER, strength))
		return
	var extent := 6.0
	var seam := PackedVector2Array([-side * extent, -tangent * 2 - side,
			tangent * 2 + side, side * extent])
	draw_polyline(seam, Color(Intent.INK, strength), 4.5, true)
	draw_polyline(seam, Color(PAPER, strength), 2, true)
	for direction: float in [-1, 1]:
		var outward := side * direction
		var point := outward * (6 + 4 * (1.0 - strength)) - tangent * 4
		var chip := PackedVector2Array([point, point + outward * 4 - tangent * 3,
				point + outward * 3 + tangent * 2])
		draw_colored_polygon(chip, Color(ICE, strength))


func _pair_response(life: float) -> void:
	# Follow the beneficiary, even if the body recoils after the hit.
	var at := pair_origin - position
	var fade := 1.0 - smoothstep(0.52, 1.0, life)
	var ink := Color("#10202d", fade)
	draw_circle(at, 13, ink)
	if pair_blocked > 0:
		for i in pair_blocked:
			var x := (i - (pair_blocked - 1) * 0.5) * 6.0
			var root := at + Vector2(x, 1 - 4 * sin(PI * life))
			var plate := PackedVector2Array([root + Vector2(-2, -6), root + Vector2(2, -6),
					root + Vector2(2, 4), root + Vector2(0, 7), root + Vector2(-2, 4)])
			draw_colored_polygon(plate, Color(0.45, 1.0, 0.86, fade))
	elif pair_ticks > 0:
		var start := -PI * 0.5
		var end := start + TAU * pair_ticks / 30.0
		draw_arc(at, 11, start, end, 24, Color(1.0, 0.72, 0.32, fade), 3, true)
		draw_line(at + Vector2.from_angle(end) * 8, at + Vector2.from_angle(end) * 13,
				Color(Color.WHITE, fade), 2, true)
		if fade >= 0.3:
			Company.stamp(self, at, pair_emblem, 7.0 * fade)


# Живёт отдельно от следа клинка. После первого рисунка отсчитываем
# только принятые игровые шаги в темпе отряда, без таймера во время паузы.
class Interruption:
	var emblem: int
	var threat: String
	var drawn := false
	var pulses := 0.0

	func _init(style: int, kind: String) -> void:
		emblem = style
		threat = kind

	func expired(steps: int, speed: int) -> bool:
		if drawn and speed in [1,2,4]:
			pulses += float(steps) / speed
		return pulses >= 10.0 # 10 из 60 импульсов за секунду, около 167 мс.

	func paint(layer: Node2D, at: Vector2) -> void:
		drawn = true
		var tint: Color = Intent.COLORS.get(threat, Color("#ffd589"))
		layer.draw_circle(at,18,Intent.INK,true,-1,true)
		for turn: float in [0.0,PI]:
			var center := turn + 0.71
			var offset := at + Vector2.from_angle(center)*2
			layer.draw_arc(offset,15,center-1.22,center+1.22,18,Intent.INK,7,true)
			layer.draw_arc(offset,15,center-1.22,center+1.22,18,tint,3,true)
		var cut := Vector2(14,-16)
		layer.draw_line(at-cut,at+cut,Intent.INK,6,true)
		layer.draw_line(at-cut,at+cut,Color.WHITE,3,true)
		Company.stamp(layer,at,emblem,11)


func interruption(event: Dictionary, style: int) -> Interruption:
	if (event.get("kind") != "interrupted" or event.get("reason") != "stagger"
			or event.get("attack") != "counter"
			or restored > 0 or _move == "counter" or style < 0 or style >= Company.TONES.size()
			or event.get("tick") != tick or event.get("actor_id") != victim_id
			or event.get("by_actor_id") != actor_id or event.get("by_action_id") != action_id):
		return null
	return Interruption.new(style,str(event.get("threat","")))
