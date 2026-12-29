extends Node2D

const LIMBS := preload("res://r02/field/beast/limbs.svg")
const MASS := preload("res://r02/field/beast/mass.svg")
const Marks := preload("res://r02/insignia/marks.gd")
const Mend := preload("res://r02/field/mend.gd")
const Intent := preload("res://r02/field/intent.gd")
const GuardFlash := preload("res://r02/field/guard_flash.gd")
const RALLY := preload("res://r02/insignia/rally.svg")
const RELAY := preload("res://r02/insignia/relay.svg")
const HERO := preload("res://r02/field/knight/actor.tscn")
const NORMAL := preload("res://r02/field/beast/actor.tscn")
const ARMORED := preload("res://r02/field/heavy.tscn")
const LIGHT := preload("res://features/room_details/light.svg")
const INK := Color("#121625")
const GOLD := Color("#f6ce83")
const COPPER := Color("#ff986b")
const JADE := Color("#76d6af")
const BLOOD := Color("#ef7860")
const FALL := 22.0
const BADGE_HALF_SIZE := Vector2(15, 17) # Includes the outline and antialiasing.
const Company := preload("res://r02/insignia/company.gd")
const Knight := preload("res://r02/field/knight/actor.gd")
const Beast := preload("res://r02/field/beast/actor.gd")
const HIGH := Vector2(0.916515, -0.4)
const MID := Vector2(0.992774, -0.12)
const LOW := Vector2(0.979796, 0.2)

var home: Vector2
var facing: Vector2
var charge_aim := Vector2.ZERO
var follow_recipient := false
var sweep_aim := Vector2.ZERO
var fall_tick := -int(FALL)
var down := false
var _arrest_tick := -1
var _arrest_span := 0.0
var _arrest_offset := Vector2.ZERO
var _model
var _bar_above := false
var _leader := false
var _raised_at := -1
var _ambient := Color.WHITE
var _hp_limit := 0
var _guard_limit := 0
var _cuts: Array[Rect2] = []
var _inks: Array[Color] = []
var _hero := false
var _reinforced := false
var _armored := false
var _compact := false
var _radius: float
var _health: float
var _guard: float
var _selected := false
var ring_selected := false
var _targeted := false
var _lanes: Dictionary[int, String] = {}
var last_stand := false
var _intent: Intent
var _threat := ""
var _charge := 0.0
var _crossing_water := false
var _scene_id := -1
var _landing := 0.0
var _light := -1.0
var _shadow := Vector2.ZERO
var _grounded := 1.0
var _pulse := 0.0
var _skill := ""
var _passive := ""
var _pair: Texture2D
var _spent := false
var _reserve: Texture2D
var _reaction: Texture2D
var _reserve_spent := false
var _reaction_spent := false
var using_reserve := false
var using_reaction := false
var _cover := 0
var _rally_pending := false
var _relay_action := -1
var _ward_charges := 0
var _ward_emblem := -1
var ward_action := -1
var ward_owner := -1
var assault := false
var hero_id := ""
const ESCORT := preload("res://r02/insignia/escort.svg")
const LOST := preload("res://r02/insignia/escort_failed.svg")
var escort := ""
var slot := -1
var chosen := 0
var emblem := 0
var clear_rear_blade := false
var _care: Mend


func founder(at: Vector2, equipment: Dictionary) -> void:
	_hero = true
	_setup(HERO, at, MID, Knight.SIZE, 48.0)
	equip(equipment)


func join_party(at: Vector2, row: Dictionary, style_id: int, solo := false) -> void:
	_hero = true
	_compact = true
	hero_id = str(row.hero_id)
	emblem = style_id
	slot = int(row.slot)
	var rear := slot >= 2
	_setup(HERO, at, MID, 1.76 if solo else (1.12 if rear else 1.32), 34.0 if rear else 38.0)
	_model.identify(emblem, rear)


func aim_at(target) -> Vector2:
	if slot < 0:
		return -target.facing
	return (target.home - home).normalized()


func equip(equipment: Dictionary) -> void:
	_model.wear_snapshot(equipment)


func style(view: Dictionary, members: Dictionary = {}) -> void:
	chosen = int(view.get("selected", 0))
	var build: Dictionary = view.build if view.get("build") is Dictionary else {}
	_passive = str(build.get("passive", ""))
	var pair: Variant = view.get("pair")
	_pair = Marks.texture(pair) if pair is String and pair in ["guard", "tempo"] else null
	_spent = view.get("pair_spent") == true
	match view.get("reserve"):
		"sweep": _reserve = Marks.texture("reserve_sweep")
		"brace_hit": _reserve = Marks.texture("reserve_brace_hit")
		_: _reserve = null
	match view.get("reaction"):
		"assault": _reaction = Marks.texture("reaction_assault")
		"defense": _reaction = Marks.texture("reaction_defense")
		_: _reaction = null
	_reserve_spent = view.get("reserve_spent") == true
	_reaction_spent = view.get("reaction_spent") == true
	_cover = clampi(int(view.get("brace_remaining", 0)), 0, 2)
	# These reserves belong to their recipient, even when their provider
	# is down. Neither specialization nor spent alone grants a reserve.
	_rally_pending = view.get("rally_pending", false) == true
	_relay_action = int(view.get("relay_action_id", -1))
	_ward_charges = clampi(int(view.get("cover_remaining", 0)), 0, 2)
	ward_action = int(view.get("cover_action_id", -1)) if _ward_charges > 0 else -1
	ward_owner = int(view.get("cover_actor_id", -1)) if _ward_charges > 0 else -1
	_ward_emblem = members[ward_owner].emblem if members.has(ward_owner) and ward_action >= 0 else -1
	var move := str(build.get("secondary", ""))
	var branch := str(build.get("branch", ""))
	assault = branch == "assault"
	_model.set_stance(move == "brace_hit", _cover, move, branch)
	queue_redraw()


func opponent(at: Vector2, founder_at: Vector2, armored: bool, solo: bool,
		compact := false, rear := false) -> void:
	var direction := -MID
	if at.y < founder_at.y - 60.0:
		direction = -HIGH
	elif at.y > founder_at.y:
		direction = -LOW
	_armored = armored or solo
	_compact = compact
	# Reserve the space between the two rows for the crossing sword arm.
	_bar_above = not compact and not solo and at.y < founder_at.y - 60.0
	if _armored:
		_setup(ARMORED, at, direction, 1.04 if compact else 2.3, 48.0 if compact else 92.0)
	elif compact:
		_setup(NORMAL, at, direction, 0.98 if rear else 1.04, 48.0)
		_model.crested = rear
	else:
		_setup(NORMAL, at, direction, Beast.SIZE * 0.875, 72.0)


func set_region(scene_id: int, reinforced: bool) -> void:
	_model.habitat = scene_id
	if not _armored:
		_model.mineral = _model.crested if _compact else home.y < 390.0
		# Only the two large unarmoured positions form the opening pair.
		_model.pair_side = signf(home.y - 390.0) if scene_id == 6 and not _compact else 0.0
	_reinforced = reinforced


func _setup(scene: PackedScene, at: Vector2, direction: Vector2, size: float, radius: float) -> void:
	home = at
	facing = direction
	_radius = radius
	_model = scene.instantiate()
	_model.scale = Vector2.ONE * size
	if not _hero and not _armored:
		_model.gait = 70.0 / (Beast.STRIDE * size)
	add_child(_model)


func status(hp: int, maximum: int, shield: int, capacity: int, selected: bool, tick: int) -> void:
	clear_impact()
	_hp_limit = maximum
	_guard_limit = capacity
	_health = clampf(float(hp) / maxi(1, maximum), 0.0, 1.0)
	_guard = clampf(float(shield) / maxi(1, capacity), 0.0, 1.0)
	if _armored:
		# Щит и текущая атака независимы. При срыве замаха убираем
		# верхний удар, при продолжении его снова задаст advance.
		_model.overhand = false
		_model.break_elapsed = -1
		_model.set_guard(shield > 0)
		if _leader and _raised_at >= 0:
			_model.unfold = 1.0 - smoothstep(0.0, 14.0, tick - _raised_at)
			if shield <= 0 or hp <= 0:
				_model.first_fold = false
				_model.unfold = 0.0
		_model.set_footwork(Vector2.ZERO, 0.0, 0.0, 0.0)
	down = hp <= 0
	if not down:
		fall_tick = -int(FALL)
		_grounded = 1.0
	_selected = selected
	ring_selected = selected
	_pulse = 0.5 + 0.5 * sin(tick * TAU / 64.0)
	if _care != null:
		_care.providers.clear()
		_care.hide()
	_charge = 0.0
	charge_aim = Vector2.ZERO
	sweep_aim = Vector2.ZERO
	_lanes.clear()
	using_reserve = false
	using_reaction = false
	_landing = 0.0
	_threat = ""
	if not _armored and not _hero:
		_model.rank_lift = 0.0
		if _scene_id in [2, 7, 8, 9]:
			_model.pair_side = 0.0
	if _intent != null:
		_intent.hide()
	position = home
	if _arrest_tick >= 0:
		var elapsed := tick - _arrest_tick
		if down:
			position += _arrest_offset
		elif elapsed < _arrest_span:
			var progress := 1.0 - smoothstep(0.0, _arrest_span, elapsed)
			position += _arrest_offset * progress
			if _armored:
				_model.set_footwork(_arrest_offset / _model.scale.x, progress,
						smoothstep(0.12, 0.74, progress), smoothstep(0.35, 1.0, progress))
		else:
			_arrest_tick = -1
	queue_redraw()


func arrest(at: Vector2, tick: int, recovery: float) -> void:
	# Stop at the last displayed step, even when the frame crossed the
	# cancellation. A fallen body stays there. Only a survivor steps back.
	_arrest_tick = tick
	_arrest_span = recovery
	_arrest_offset = at - home
	position = at


func mark_leader() -> void:
	_leader = true
	_model.crowned = true


func raise_guard(step: int, now: int) -> void:
	if not _leader or down or _guard <= 0.0 or _raised_at >= 0:
		return
	_raised_at = step
	_model.unfold = 1.0 - smoothstep(0.0, 14.0, now - step)
	_model.first_fold = true
	_model.queue_redraw()


func is_heavy() -> bool:
	return _armored


func expect_cut(lane: int, attack: String) -> void:
	_lanes[lane] = attack


func warn(targeted: bool) -> void:
	if _targeted != targeted:
		_targeted = targeted
		queue_redraw()


func illuminate(light: float, scene_id := 1) -> void:
	if _light == light and _scene_id == scene_id:
		return
	_light = light
	_scene_id = scene_id
	if _hero:
		_model.tailored = true
	_crossing_water = scene_id == 7
	var evening := 1.0 - absf(light - 1.0)
	var night := maxf(0.0, light - 1.0)
	var tone := Color(0.96, 1.05, 1.12).lerp(Color(1.09, 0.89, 0.78), evening)
	var moon := Color(0.77, 0.91, 1.19)
	if scene_id == 0:
		tone = Color(0.89, 1.05, 1.13).lerp(Color(1.07, 0.99, 0.87), evening)
		moon = Color(1.12, 0.90, 0.76)
	elif scene_id == 2:
		tone = Color(0.95, 1.09, 0.96).lerp(Color(0.83, 1.06, 1.12), evening)
	elif scene_id == 3:
		tone = Color(0.88, 1.09, 1.12).lerp(Color(1.11, 0.99, 0.84), evening)
		moon = Color(0.76, 1.01, 1.15)
	elif scene_id == 4:
		tone = Color(1.12, 0.98, 0.87).lerp(Color(1.16, 0.85, 0.69), evening)
		moon = Color(1.09, 0.89, 0.92)
	elif scene_id == 5:
		tone = Color(1.09, 1.02, 0.94).lerp(Color(0.94, 1.05, 1.17), evening)
		moon = Color(0.91, 0.86, 1.14)
	elif scene_id == 6:
		tone = Color(1.11, 0.96, 0.83).lerp(Color(1.0, 0.94, 1.12), evening)
		moon = Color(0.84, 0.93, 1.13)
	elif scene_id == 9:
		tone = Color(1.12, 0.96, 0.86).lerp(Color(1.19, 0.83, 0.65), evening)
		moon = Color(1.14, 0.86, 0.81)
	elif _crossing_water or scene_id == 8:
		tone = Color(0.85, 1.08, 1.06).lerp(Color(1.13, 0.94, 0.77), evening)
		moon = Color(0.75, 0.96, 1.18)
	_ambient = tone.lerp(moon, night)
	_model.modulate = _ambient
	_shadow = Vector2(0.44 + 0.51 * evening - 0.94 * night, 0.25 + 0.13 * evening)
	if scene_id == 6:
		_shadow = Vector2(clampf((640.0 - home.x) / 620.0, -0.5, 0.5), 0.35)
	elif scene_id == 7:
		_shadow = Vector2(-0.57 + 1.14 * evening, 0.28)
	elif scene_id == 3:
		_shadow = Vector2(0.38 - 0.76 * evening, 0.45)
	elif scene_id == 4:
		_shadow = Vector2(clampf((640.0 - home.x) / 370.0, -0.8, 0.8), 0.22)
	elif scene_id == 5:
		_shadow = Vector2(0.79 - 1.58 * evening, 0.24 + 0.12 * night)
	elif scene_id == 2:
		# The canopy shaft is mirrored with the grove in the middle room.
		_shadow = Vector2(0.52 - 1.04 * evening, 0.30 - 0.09 * night)
	if scene_id == 0:
		# Opposing lamps leave a shallow pool of shade between them.
		_shadow = Vector2(clampf((640.0 - home.x) / 490.0, -0.65, 0.65), 0.27 + 0.12 * night)
	queue_redraw()


func idle(tick: int) -> void:
	if down:
		var fall := clampf((tick - fall_tick) / FALL, 0.0, 1.0)
		var residual := 0.42 if _hero or _armored else 0.0
		_grounded = lerpf(1.0, residual, smoothstep(0.16, 0.94, fall))
		_model.pose("fall", (tick - fall_tick) / FALL, facing)
	else:
		_model.pose("idle", fposmod(tick / (95.0 if _armored else 72.0) + home.x / 170.0 + home.y / 237.0, 1.0), facing)


func walk(phase: float, heading: Vector2) -> void:
	# Keep the calibrated combat direction intact while walking.
	_model.pose("walk", phase, heading)


func prepare_aid(provider: int) -> void:
	# A marker belongs above the weapon. Allocate only for the recipient
	# of an actual announced windup, never for a legacy formation.
	if _care == null:
		_care = Mend.new()
		_care.rear_row = slot >= 2
		add_child(_care)
	_care.providers.append(provider)
	_care.show()
	_care.queue_redraw()


func signal_intent(kind: String, phase: float, victim: int, late: bool, preparing: bool,
		seat := -1, answered := false, pressure_side := 0.0, ranked := false) -> void:
	_threat = kind
	if ranked and preparing and _compact and not _armored and not _hero:
		_model.rank_lift = 1.0 if _model.crested else -1.0
	if _scene_id == 9 and not _armored and not _hero:
		_model.pair_side = pressure_side if kind == "pressure" else 0.0
	elif _scene_id in [2, 7, 8] and not _armored and not _hero:
		_model.pair_side = signf(home.y - 390.0) if kind == "flank" else 0.0
	if not preparing:
		return
	if _intent == null:
		_intent = Intent.new()
		_intent.position = Vector2(_radius + 4, -0.74 * _radius)
		add_child(_intent)
	_intent.stack = _compact and _scene_id == 2
	_intent.seat = seat
	_intent.answered = answered
	_intent.display(kind, phase, victim, late)


func advance(destination: Vector2, phase: float, preparing: bool, skill: String, multiple := false) -> void:
	_arrest_tick = -1
	_skill = skill
	if _hero:
		_model.stroke = skill
		_model.broad_cut = multiple and (skill == "power_strike" or (skill == "sweep" and not preparing))
	var t := clampf(phase, 0.0, 1.0)
	if skill == "mend":
		_model.pose("offer" if preparing else "release", t, facing)
		return
	# Delay the heavy transfer, then settle more slowly. Both curves
	# preserve the authoritative endpoints at 0 and 1.
	if skill == "sweep":
		t = t * (1.36 - 0.36 * t) if preparing else t * t
	elif skill == "brace_hit":
		t = t * (0.54 + 0.46 * t) if preparing else t * (1.36 - 0.36 * t)
	elif skill == "sunder":
		t = t * t if preparing else t * (0.66 + 0.34 * t)
	elif skill == "cover" and preparing:
		t = t * (1.34 - 0.34 * t)
	elif _threat == "heavy":
		t = t * t if preparing else t * (0.58 + 0.42 * t)
	elif _threat == "pressure" and preparing:
		t = 1.0 - (1.0 - t) * (1.0 - 0.34 * t)
	if _armored:
		# The heavy figure plants one foot and transfers weight to the other.
		_model.overhand = _threat == "heavy"
		var step := t if preparing else 1.0 - t
		var body := smoothstep(0.18, 1.0, t) if preparing else 1.0 - smoothstep(0.08, 1.0, t)
		_model.set_footwork((destination - home) / _model.scale.x, body,
				smoothstep(0.12, 0.74, step), smoothstep(0.35, 1.0, step))
	else:
		_model.dash = (destination - home) / _model.scale.x
	var sidestep := 0.0
	if preparing and _threat == "flank":
		sidestep = 10.0 if home.y >= 390 else -10.0
	if not _hero and not _armored:
		_model.sidestep = sidestep / _model.scale.x
	if preparing:
		position = home.lerp(destination, smoothstep(0.18, 1.0, t))
		position.y += sidestep * sin(PI * t)
		if skill != "basic":
			_charge = smoothstep(0.0, 0.65, t)
		_model.pose("windup", t, facing)
	else:
		_landing = 1.0 - smoothstep(0.0, 0.65, t)
		position = destination.lerp(home, smoothstep(0.08, 1.0, t))
		_model.pose("strike", t, facing)


func press(response: float, multiple: bool) -> void:
	if _hero and not down and response > 0.0:
		_model.press(clampf(response, 0.0, 1.0), multiple)


func brace_response(weight: float) -> void:
	if _hero and not down:
		_model.brace_response(weight)


func clear_impact() -> void:
	_cuts.clear()
	_inks.clear()
	impact_tint(Color.WHITE, 0.0)
	queue_redraw()


func impact_tint(tint: Color, pressure: float) -> void:
	# Leave intent, targeting and health independent of the body flash.
	_model.modulate = _ambient * tint
	_model.position = -facing * pressure


func react(phase: float, strong: bool, stopped: bool, secondary: bool) -> void:
	if _crossing_water:
		_landing = maxf(_landing, 1.0 - smoothstep(0.0, 0.56, phase))
	if stopped:
		_model.pose("cover", phase, facing)
		return
	if not _hero and not _armored:
		# The shell recoils over planted hind legs. Translating the root also
		# pulled the contact shadow and the gauge away from the actual hit.
		_model.impact_weight = 1.48 if strong else (0.62 if secondary else 1.0)
		_model.pose("hit", phase, facing)
		return
	var recoil := smoothstep(0.0, 0.22, phase) * (1.0 - smoothstep(0.27, 1.0, phase))
	var distance := 16.0 if strong else (5.0 if secondary else 8.0)
	position -= facing * recoil * distance
	_model.pose("hit", phase, facing)


func impact_point() -> Vector2:
	if _hero:
		return home + Vector2(26, -48) * (_model.scale.x / Knight.SIZE)
	if _armored:
		return home + Vector2(-49, -66) * (_model.scale.x / 2.3)
	var rim := Beast.CONTACT + Vector2.DOWN * 10.0
	return home + (Vector2.UP * 10.0 + rim.rotated(Beast.BEARING.angle_to(facing))) * _model.scale.x


# Authored contact offsets in field space for strike(0). Both blades share a tip.
func reach() -> Vector2:
	if _hero:
		return Knight.contact_tip(facing) * (_model.scale.x / Knight.SIZE)
	if _armored:
		var palm := facing * Vector2(42, 18 + 26 * maxf(0.0, -facing.y))
		palm += Vector2(10 * facing.y, -4 * facing.x - 9)
		return palm * _model.scale.x
	return Beast.COUNTER.rotated(Beast.BEARING.angle_to(facing)) * _model.scale.x


func _bar_rect() -> Rect2:
	if _hero and _compact:
		return Rect2(-10 if clear_rear_blade else -34, 34, 58, 6)
	var offset := -22.0 if _hero else (0.0 if _compact else 14.0)
	var center := Vector2(offset, 46.0 if _compact else _radius * 0.66 + 19.0).round()
	if _bar_above:
		# Leave room for the blade tip at the top of the windup.
		center.y = -148.0 if _armored else -136.0
	var span := 58.0 if _compact else (92.0 if _hero or _armored else 72.0)
	var height := 14.0 if _guard > 0.0 else 6.0
	return Rect2(center - Vector2(span * 0.5, 3), Vector2(span, height))


func _badge_center(bar: Rect2) -> Vector2:
	return Vector2(bar.end.x + 20.0, bar.position.y + 5.0)


func contains_point(point: Vector2) -> bool:
	if down:
		return false
	var local := point - position
	var bar := _bar_rect()
	if bar.grow_individual(5, 11, 5, 11).has_point(local):
		return true
	if _guard > 0.0:
		var badge := Rect2(_badge_center(bar) - BADGE_HALF_SIZE, BADGE_HALF_SIZE * 2.0)
		if badge.has_point(local):
			return true
	if _armored:
		return (local + Vector2(0, _radius * 0.52)).length() <= _radius + 2.0
	return (local + Vector2(0, 5)).length() <= _radius + 4.0


func cast_on(floor_layer: Node2D) -> void:
	if _grounded <= 0.0:
		return
	var wet := 0.0 if _scene_id in [2, 4, 5] else 0.17 * _grounded
	if _scene_id == 3:
		wet *= 0.45
	elif _scene_id == 6:
		wet *= 0.29
	elif _scene_id == 7 and position.y >= 348.0 and position.y < 548.0:
		wet = 0.0
	if _hero:
		_model.cast_on(floor_layer, position, _shadow, 0.22 + 0.04 * _light, wet)
		return
	var unit: float = _model.scale.x
	var extent := Vector2(70, 56) if _armored else Vector2(80, 68)
	var rise := (46.0 if _armored else 14.0) * unit * _grounded
	var tilt := facing.angle() - PI
	var center := position + _shadow * rise
	var cut := Rect2(-extent * 0.5, extent)
	var image := MASS if _armored else LIMBS
	var ink := Color(0.055, 0.037, 0.08, (0.32 + 0.06 * _light) * _grounded)
	# Keep the broad leg silhouette on the floor. Split its former opacity
	# between the footprint and the shell instead of stacking two full shadows.
	if not _armored:
		_model.cast_on(floor_layer, position, _shadow, Color(ink, ink.a * 0.72), wet)
		ink.a *= 0.38
	floor_layer.draw_set_transform(center, tilt, Vector2(unit, unit * 0.77))
	floor_layer.draw_texture_rect(image, cut, false, ink)
	if _armored and wet > 0.0:
		floor_layer.draw_set_transform(position + Vector2.DOWN * rise * 0.6,
				-tilt, Vector2(unit, -unit * 0.52))
		floor_layer.draw_texture_rect(image, cut, false, Color(0.16, 0.25, 0.34, wet))
	floor_layer.draw_set_transform(Vector2.ZERO)


func _draw_ground() -> void:
	# Projection on the floor stays attached to the feet, even in a lunge.
	var radius := _radius * (0.72 if _hero else 0.89)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.32))
	draw_circle(Vector2.ZERO, radius, Color(0.035, 0.022, 0.04, 0.26 * _grounded))
	draw_set_transform(Vector2.ZERO)
	if _scene_id == 0 and _landing > 0.0 and not down:
		var shine := Color("#ffd299") if home.x < 640 else Color("#81dfd9")
		var r := radius + (1.0 - _landing) * 13.0
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.34))
		draw_arc(Vector2.ZERO, r, 0.38, 1.65, 12, Color(shine, 0.58 * _landing), 3, true)
		draw_arc(Vector2.ZERO, r + 5.0, 1.06, 2.46, 12, Color(shine, 0.32 * _landing), 2, true)
		draw_set_transform(Vector2.ZERO)
	if _scene_id == 2 and _landing > 0.0 and not down:
		# Keep crushed leaves low and behind the heel, away from the contact.
		var age := 1.0 - _landing
		for i in (3 if _armored else 2):
			var base := Vector2(-signf(facing.x) * (radius * 0.7 + age * (14 + 6 * i)),
					6 * i - 4 - (9 + i * 4) * sin(PI * age))
			var tip := Vector2.from_angle(0.6 * i + age * 3.2) * 6
			var vein := tip.orthogonal() * 0.48
			draw_colored_polygon(PackedVector2Array([base - tip, base + vein, base + tip, base - vein]),
					Color(Color("#b3bf67") if i == 0 else Color("#bc8457"), _landing * 0.86))
	if _scene_id in [3, 4] and _landing > 0.0 and not down:
		# Both paintings have 31 px courses. Never slide the seam with the heel.
		var seam := 194.0 + 31.0 * roundf((position.y - 194.0) / 31.0) - position.y
		var span := 24.0 + (22.0 if _armored else 9.0) * _landing
		var wood := Color("#9ce7de") if _scene_id == 3 else Color("#ffb56e")
		draw_line(Vector2(-span, seam), Vector2(span, seam), Color(INK, 0.72 * _landing), 3)
		for edge: float in [-1, 1]:
			var end := Vector2(edge * span, seam + 2.0)
			draw_line(end, end - Vector2(edge * span * 0.66, 0), Color(wood, 0.6 * _landing), 1.7)
	if _scene_id == 5 and _landing > 0.0 and not down:
		var dust := 1.0 - _landing
		var drift := Vector2(-signf(facing.x) * radius, -6.0) * dust
		var span := Vector2(1.0, 0.31) * radius * (0.7 + 0.68 * dust)
		draw_texture_rect(LIGHT, Rect2(drift - span, span * 2.0), false,
				Color(0.98, 0.84, 0.64, 0.58 * _landing))
		for i in (4 if _armored else 2):
			var stone := drift + Vector2(6 * (i - 1), -sin(dust * PI) * (6 + i * 4))
			draw_line(stone, stone + Vector2(4, i - 2), Color(0.96, 0.87, 0.7, _landing), 2.0, true)
	if _crossing_water and _landing > 0.0 and not down:
		_draw_footing()


func _draw_footing() -> void:
	# The seam stays fixed to the painted deck during recoil.
	var span := 34.0 + _landing * (20.0 if _armored else 10.0)
	if position.y >= 348.0 and position.y < 548.0:
		var seam := 348.0 + 20.0 * roundf((position.y - 348.0) / 20.0) - position.y
		var edge := Vector2(span, seam)
		draw_line(Vector2(-span, seam), edge, Color(0.10, 0.07, 0.06, 0.74 * _landing), 3)
		draw_line(Vector2(-span, seam + 2), edge + Vector2.DOWN * 2,
				Color(1.0, 0.73, 0.39, 0.58 * _landing), 1.5)
	else:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.33))
		for angle: float in [0.0, PI]:
			draw_arc(Vector2.ZERO, span + 5.0, angle - 0.56, angle + 0.56, 8,
					Color(0.68, 0.92, 0.88, 0.48 * _landing), 2.2, true)
		draw_set_transform(Vector2.ZERO)


func _draw() -> void:
	if _light >= 0.0:
		_draw_ground()
	# Leave the broken seal by the fallen member, even without an HP bar.
	if not escort.is_empty():
		draw_texture_rect(LOST if escort == "escort_failed" else ESCORT,
				Rect2(-103, 27, 20, 20), false)
	if down:
		_draw_cuts()
		return
	if ring_selected:
		_draw_selection()
	elif _targeted:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.66))
		draw_arc(Vector2.ZERO, _radius, PI * 0.2, PI * 0.8, 24, COPPER if _hero else GOLD, 2.5, true)
		draw_set_transform(Vector2.ZERO)
	if _charge > 0.0:
		_draw_charge()
	_draw_vitals()


func _draw_selection() -> void:
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.66))
	var radius := _radius + 1.6 * _pulse
	draw_circle(Vector2.ZERO, radius, Color(1.0, 0.59, 0.14, 0.11))
	for i in 4:
		var a := i * PI * 0.5
		draw_arc(Vector2.ZERO, radius, a + 0.15, a + PI * 0.5 - 0.15, 24, INK, 5.0, true)
		draw_arc(Vector2.ZERO, radius, a + 0.15, a + PI * 0.5 - 0.15, 24, GOLD, 2.5, true)
		var ray := Vector2.from_angle(a)
		var center := ray * radius
		var fin := ray.orthogonal() * 5.0
		draw_colored_polygon(PackedVector2Array([
			center - ray * 7.0, center + fin, center + ray * 9.0, center - fin,
		]), GOLD)
	draw_set_transform(Vector2.ZERO)


func _draw_charge() -> void:
	var tint := GOLD if _hero else COPPER
	if Intent.COLORS.has(_threat):
		tint = Intent.COLORS[_threat]
	if _skill == "sweep":
		tint = JADE
	elif _skill == "brace_hit":
		tint = GuardFlash.ICE
	elif _skill == "cover":
		tint = Color("#75eed6")
	elif _skill == "sunder":
		tint = Color("#ff9754")
	var light := Vector2(_radius * 1.4, _radius * 0.75)
	var aim := facing if charge_aim.is_zero_approx() else charge_aim.normalized()
	var center := aim * _radius * 0.6
	draw_texture_rect(LIGHT, Rect2(center - light, light * 2.0), false, Color(tint, 0.36 * _charge))
	# Invert the floor projection when aiming. Keep the lower edge above
	# the compact hero's gauge even when the target is far downstage.
	var outer := _radius + (24.5 if _threat == "heavy" else 18.5)
	var floor_scale := Vector2(1.0, minf(0.66, (absf(_bar_rect().position.y) - 5.0) / outer))
	draw_set_transform(Vector2.ZERO, 0.0, floor_scale)
	var a := (aim / floor_scale).angle()
	var spread := 0.9 * _charge
	var radius := _radius + 15.0 - _charge * 6.0
	if _threat == "heavy":
		for offset in [0, 6]:
			_charge_arc(radius + offset, a, spread, tint)
	elif _threat == "flank":
		var bend := 0.63 if home.y >= 390.0 else -0.63
		# В первом зале обход уже читается по боковому шагу. К концу
		# замаха ось дуги должна совпасть с направлением стрелки.
		var turn := 1.0 if follow_recipient else 0.68
		_charge_arc(radius, a + bend * (1.0 - _charge * turn), spread, tint)
	elif _skill == "sweep":
		if sweep_aim.is_zero_approx():
			_charge_arc(radius, a, spread, tint)
		else:
			var b := (sweep_aim / floor_scale).angle()
			var mid := (a + b) * 0.5
			var gap := maxf(0.31, absf(a - b) * 0.5)
			var half_span := minf(0.45, gap - 0.10) * _charge
			_charge_arc(radius, mid - gap, half_span, tint)
			_charge_arc(radius, mid + gap, half_span, tint)
	elif _skill == "brace_hit":
		var normal := Vector2.from_angle(a)
		var edge := normal * radius
		var cross := normal.orthogonal() * (9.0 + 15.0 * _charge)
		draw_polyline(PackedVector2Array([edge - cross - normal * 6.0, edge,
				edge + cross - normal * 6.0]), Color(tint, _charge), 5, true)
	else:
		_charge_arc(radius, a, spread, tint)
	draw_set_transform(Vector2.ZERO)


func _charge_arc(radius: float, angle: float, spread: float, tint: Color) -> void:
	draw_arc(Vector2.ZERO, radius, angle - spread, angle + spread, 18, Color(INK, 0.82 * _charge), 7, true)
	draw_arc(Vector2.ZERO, radius, angle - spread, angle + spread, 18, Color(tint, _charge), 3.5, true)


func show_break(elapsed: int) -> void:
	if _armored and not down and _guard_limit > 0 and _guard == 0.0:
		_model.break_elapsed = elapsed


# Adjacent pieces are the exact intervals lost to different contacts. Keep
# these local to the moving bar, never infer a wound from a snapshot delta.
func remember_cut(after: int, loss: int, armor: bool, tone: Color, age: int, healing := false) -> void:
	var limit := _guard_limit if armor else _hp_limit
	if loss <= 0 or after < 0 or after + loss > limit or (armor and _guard <= 0.0):
		return
	var bar := _bar_rect()
	var unit := bar.size.x / limit
	var start := bar.position + Vector2(after * unit, 8 if armor else 0)
	# A wound and its treatment can cover the same interval on one tick.
	# Keep the middle of the hero's bar free for the latest confirmed HP.
	if _hero and not healing:
		start.y += 4.0
	_cuts.append(Rect2(start, Vector2(loss * unit, 2 if _hero else 5)))
	var ink := tone.lerp(GuardFlash.ICE if armor else Color.WHITE, 0.32)
	_inks.append(Color(ink, 0.9 * (1.0 - smoothstep(2.0, 15.0, age))))


func _draw_cuts() -> void:
	for i in _cuts.size():
		draw_rect(_cuts[i], _inks[i])


func _draw_vitals() -> void:
	var bar := _bar_rect()
	var span := bar.size.x
	var left := bar.position
	var tint := JADE if _hero else BLOOD
	draw_rect(bar.grow(3.0), INK)
	draw_rect(bar, Color("#3d3040"))
	draw_rect(Rect2(left, Vector2(span * _health, 6)), tint)
	draw_rect(Rect2(left, Vector2(span * _health, 2)), tint.lightened(0.46))
	if _guard > 0.0:
		draw_rect(Rect2(left + Vector2(0, 8), Vector2(span * _guard, 6)), GuardFlash.ICE)
	_draw_cuts()
	if last_stand:
		for i in 3:
			var notch := left + Vector2(span - 5 - i * 5, 0)
			draw_line(notch + Vector2(-3, 5), notch, Color("#ffdf86"), 2, true)
	if _hero:
		_draw_traits(bar)
	elif _reinforced:
		var pin := left + Vector2(-8, 3)
		draw_rect(Rect2(pin - Vector2(6, 8), Vector2(12, 16)), INK)
		for y: int in [0, 5]:
			draw_polyline(PackedVector2Array([pin + Vector2(-4, y),
					pin + Vector2(0, y - 4), pin + Vector2(4, y)]), Color("#ffa566"), 2, true)
	for lane: int in _lanes:
		var at := left + Vector2(span * 0.5 + 17 * (lane - 1), -10)
		draw_circle(at, 7, INK)
		if _lanes[lane] == "assault":
			draw_polyline(PackedVector2Array([at + Vector2(-4, 3), at + Vector2(-1, -3),
					at + Vector2(1, 2), at + Vector2(4, -4)]), GOLD, 2.5, true)
		elif _lanes[lane] == "sweep":
			draw_arc(at + Vector2(4, 4), 8, PI, 1.5 * PI, 8, JADE, 3, true)
		else:
			draw_polyline(PackedVector2Array([at + Vector2(-4, -4), at + Vector2(-4, 2),
					at + Vector2(0, 4), at + Vector2(4, 2), at + Vector2(4, -4)]), GuardFlash.ICE, 2.5, true)
	if _selected:
		draw_rect(bar.grow(3.0), GOLD, false, 1.0)
	if _guard > 0.0:
		GuardFlash.draw_badge(self, _badge_center(bar), 1.0, 1.0)


func _choice_badge(icon: Texture2D, at: Vector2, spent: bool, active: bool) -> void:
	var box := Rect2(at, Vector2(18, 18))
	var dim := spent and not active
	draw_texture_rect(icon, box, false, Color("#8794a0") if dim else Color.WHITE)
	if active:
		draw_line(box.position, box.position + Vector2(18, 0), GOLD, 3)
	elif dim:
		draw_line(box.position + Vector2(2, 16), box.position + Vector2(16, 2), INK, 3, true)
		draw_line(box.position + Vector2(2, 16), box.position + Vector2(16, 2), Color("#ced4db"), 1.5, true)


func _draw_traits(bar: Rect2) -> void:
	var pin := bar.position + Vector2(-14, 3)
	if _reserve != null:
		_choice_badge(_reserve, Vector2(-110, -52) if slot >= 2 else Vector2(49, -16),
				_reserve_spent, using_reserve)
	if _reaction != null:
		_choice_badge(_reaction, Vector2(-90, -52) if slot >= 2 else Vector2(49, 5),
				_reaction_spent, using_reaction)
	if _pair != null:
		var tint := Color("#89969f") if _spent else Color.WHITE
		draw_texture_rect(_pair, Rect2(-103, 3, 20, 20), false, tint)
		if _spent:
			draw_line(Vector2(-101, 21), Vector2(-85, 5), INK, 4, true)
			draw_line(Vector2(-101, 21), Vector2(-85, 5), Color("#c0c5c6"), 1.6, true)
	if _compact:
		Company.stamp(self, pin - Vector2(21, 0), emblem, 10.0)
		if _targeted and _scene_id in [7, 8, 9]:
			var at := pin - Vector2(21, 0)
			var start := -PI * 0.48 if slot < 2 else PI * 0.52
			draw_arc(at, 10.4, start, start + PI * 0.96, 15,
					Intent.FRONT if slot < 2 else Intent.BACK, 2.4, true)
		if _rally_pending:
			draw_texture_rect(RALLY, Rect2(-77, 5, 18, 18), false)
		if _relay_action >= 0:
			draw_texture_rect(RELAY, Rect2(-56, 5, 18, 18), false)
	if _passive == "momentum":
		for i in 2:
			var point := pin + Vector2(i * 6 - 4, 0)
			var line := PackedVector2Array([point + Vector2(-4, -6), point + Vector2(1, 0),
					point + Vector2(-4, 6)])
			draw_polyline(line, INK, 5.0, true)
			draw_polyline(line, JADE, 2.4, true)
	elif _passive == "formation_guard":
		draw_circle(pin, 9.0, INK)
		draw_arc(pin + Vector2.DOWN, 6, PI, TAU, 12, Color("#75eed6"), 2, true)
		for x in [-4, 0, 4]:
			draw_line(pin + Vector2(x, 0), pin + Vector2(x, 5), Color("#75eed6"), 2)
	elif _passive == "focus":
		draw_circle(pin, 9.0, INK)
		draw_arc(pin, 6, 0, TAU, 18, COPPER, 2, true)
		draw_circle(pin, 2.3, GOLD)
	elif _passive == "vigor":
		draw_circle(pin, 9.0, INK)
		draw_line(pin - Vector2(5, 0), pin + Vector2(5, 0), JADE, 3.5)
		draw_line(pin - Vector2(0, 5), pin + Vector2(0, 5), JADE, 3.5)
	if _ward_emblem >= 0:
		# Independent of the brace badges. Use only the space beneath HP.
		var seal := bar.position + Vector2(8, 17)
		Company.stamp(self, seal, _ward_emblem, 7.0)
		for i in _ward_charges:
			var at := seal + Vector2(17 + 15 * i, 0)
			var tile := PackedVector2Array([at + Vector2(-6, -5), at + Vector2(6, -5),
					at + Vector2(5, 1), at + Vector2(0, 6), at + Vector2(-5, 1)])
			draw_colored_polygon(tile, INK)
			draw_polyline(tile, Color("#75eed6"), 2, true)
	for i in _cover:
		GuardFlash.draw_badge(self, bar.end + Vector2(14 + i * 19, -3), 0.7, 1.0)
