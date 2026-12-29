extends "res://actors/a/actor.gd"

const Company := preload("res://r02/insignia/company.gd")
const VISOR := preload("res://r02/field/knight/helm.svg")
const LAMES := preload("res://r02/field/knight/lames.svg")
const MITTEN := preload("res://r02/field/knight/mitten.svg")
const COAT := preload("res://r02/field/knight/coat.svg")
const SHOULDER := preload("res://r02/field/knight/shoulder.svg")
const CLOTH := preload("res://r02/field/knight/cloth.svg")
const SPLIT := preload("res://r02/field/knight/split.svg")
const CRESCENT := preload("res://r02/field/knight/crescent.svg")
const FINERY := [
	preload("res://r02/field/knight/pennon.svg"),
	preload("res://r02/field/knight/antlers.svg"),
	preload("res://r02/field/knight/cowl.svg"),
]
const BOOT := preload("res://r02/field/knight/boot.svg")
const GUARD := preload("res://r02/field/knight/guard.svg")

static var _fleece_edge := PackedVector2Array([Vector2(-10, -5), Vector2(-4, -10),
		Vector2(4, -10), Vector2(12, -5), Vector2(8, -4), Vector2(7, -6),
		Vector2(4, -5), Vector2(2, -7), Vector2(-2, -6), Vector2(-5, -7), Vector2(-6, -4)])
static var _scales_edge := PackedVector2Array([Vector2(-6, 6), Vector2(-2, 9),
		Vector2(2, 7.5), Vector2(6, 9), Vector2(10, 5)])
# Follow the vamp of boot.svg in sole coordinates, above the welt.
static var _vamp := PackedVector2Array([Vector2(0, -4.1), Vector2(5.7, -4.9),
		Vector2(8.2, -3.95), Vector2(8.65, -2.35), Vector2(6.1, -1.3),
		Vector2(0.5, -0.5)])
static var _boot_lining := PackedVector2Array([Vector2(-4.6, -2.2), Vector2(-4, -5),
		Vector2(-2, -6.4), Vector2(0, -4.8), Vector2(2, -6), Vector2(4.5, -5.3),
		Vector2(5, -2.8), Vector2(2.5, -3.4), Vector2(1, -1.5),
		Vector2(-1, -3), Vector2(-3.2, -1.2)])
static var _toe_cap := PackedVector2Array([Vector2(2.2, -4.4), Vector2(5.7, -4.9),
		Vector2(8.2, -3.95), Vector2(8.65, -2.35), Vector2(5.3, -1.3)])

# Cuff profiles in the forearm plate's local space, with the elbow at zero.
static var _ribbed_rim := PackedVector2Array([Vector2(-5, 0), Vector2(-3, -3),
		Vector2(-1.6, -0.5), Vector2(0, -4), Vector2(1.6, -0.5), Vector2(3, -3),
		Vector2(5, 0), Vector2(4, 5), Vector2(0, 7), Vector2(-4, 5)])
static var _folded_rim := PackedVector2Array([Vector2(-5, 0), Vector2(-3, -2.5),
		Vector2(3, -2.5), Vector2(5, 0), Vector2(4, 5), Vector2(0, 7),
		Vector2(-4, 5)])

# The short folded plate keeps a flat end behind the boss at rear-row scale.
static var _rear_fold := PackedVector2Array([Vector2(-5, 0), Vector2(-4, -2.5),
		Vector2(4, -2.5), Vector2(5, 0), Vector2(4, 5), Vector2(2, 6),
		Vector2(-2, 6), Vector2(-4, 5)])

const SIZE := 1.90
const STEP := 40.0 / SIZE
const EDGE := Vector2(6.0, 2.7)
const POINT := Vector2(40, 0)
const OUTLINE := Color("#12131d")
const BRONZE := Color("#bc8849")
const LIGHT := Color("#ffe4a3")
const SILVER := Color("#d1e0df")
const IRON := Color("#49596e")

var _tint := Color(1.05, 0.96, 0.89)
var _sign_x := 1.0
var _direction := Vector2.RIGHT
var _hips: Vector2
var _torso: Vector2
var _head: Vector2
var _tilt: float
var _nod: float
var _far: Vector2
var _near: Vector2
var _fist: Vector2
var _elbow: Vector2
var _grip: Vector2
var _angle: float
var _tip: Vector2
var _base: Vector2
var _breath: float
var _step: float
var _stride: float
var _load: float
var _drive: float
var _follow: float
var _kick: float
var _hurt: float
var _down: float
var _drag: float
var _flutter: float
var _belt: float
var dash := Vector2.ZERO
var stroke := ""
var broad_cut := false
var _pressure := 0.0
var _brace_response := 0.0
var _wide_press := false
var _defensive := false
var _ready_blocks := 0
var _school_move := ""
var _branch := ""
var _parry := 0.0
var _absorb := 0.0
var _offer := 0.0
var tailored := false
var _emblem := -1
var _rear := false
var _stride_span := STEP
var _ceiling := INF


# Replace all slots together, even across two sets with identical presence flags.
# The caller supplies only this actor's worn snapshot, never a candidate item.
func wear_snapshot(gear: Dictionary) -> void:
	set_blade(gear.get("wide", false))
	set_gear(gear.get("chest", false), gear.get("gloves", false), gear.get("boots", false))
	set_shapes(gear.get("shapes", {}))


func identify(emblem: int, rear: bool) -> void:
	_emblem = emblem
	_rear = rear
	_stride_span = 32.0 / scale.x
	# Leave the preceding row its complete status strip, including cover.
	# The larger courtyard figures have open space above them.
	_ceiling = (95.0 if rear else 106.0) / scale.x if scale.x < 1.4 else INF
	queue_redraw()


func set_stance(defensive: bool, blocks: int, move := "", branch := "") -> void:
	if _defensive == defensive and _ready_blocks == blocks and _school_move == move and _branch == branch:
		return
	_defensive = defensive
	_ready_blocks = blocks
	_school_move = move
	_branch = branch
	queue_redraw()


func _init() -> void:
	pose("idle", 0.0, Vector2(201, -110))


func set_light(mode: int) -> void:
	match mode:
		0: _tint = Color(0.99, 1.08, 1.14)
		2: _tint = Color(0.69, 0.85, 1.12)
		_: _tint = Color(1.05, 0.96, 0.89)
	queue_redraw()


# Project the live pose onto one floor draw list. The shoulders and weapon
# follow the rig even when an ally is turned left in the courtyard.
func cast_on(layer: CanvasItem, at: Vector2, shear: Vector2, density: float, wet: float) -> void:
	var unit := scale.x
	var flip := Vector2(_sign_x, 1)
	var projection := Transform2D(Vector2.RIGHT * unit, -shear * unit, at)
	var shoulder := projection * (_torso * flip)
	var crown := projection * (_head * flip)
	var ink := Color(0.044, 0.033, 0.067, density * (1.0 - 0.55 * _down))
	var hem := projection * ((_hips + Vector2(-14 - _drag, 19)) * flip)
	layer.draw_line(at, shoulder, ink, 19 * unit, true)
	layer.draw_line(hem, shoulder, ink, (15 if _rear else 23) * unit, true)
	layer.draw_circle(crown, 10.5 * unit, ink, true, -1, true)
	layer.draw_line(shoulder, projection * _base, ink, 6 * unit, true)
	layer.draw_line(projection * _base, projection * _tip, ink, 3 * unit, true)
	if wet > 0.0 and _down < 1.0:
		var mirror := Transform2D(Vector2.RIGHT * unit, Vector2(0, -0.62 * unit), at)
		var sheen := Color(0.63, 0.75, 0.86, wet * (1.0 - _down))
		# Break the reflection at the lower hem and the joint of the blade.
		layer.draw_set_transform_matrix(mirror * Transform2D(Vector2(_sign_x, 0), Vector2.DOWN, _torso * flip))
		layer.draw_texture_rect(COAT, Rect2(-15, -12, 30, 35), false, sheen)
		layer.draw_set_transform(Vector2.ZERO)
		var grip := mirror * _base
		var point := mirror * _tip
		layer.draw_line(grip, grip.lerp(point, 0.48), sheen, 3.2 * unit, true)
		layer.draw_line(grip.lerp(point, 0.57), point, sheen, 1.7 * unit, true)


func blade_tip() -> Vector2:
	return _tip


func blade_base() -> Vector2:
	return _base


func _pulse(t: float, start: float, peak: float, end: float) -> float:
	return smoothstep(start, peak, t) * (1.0 - smoothstep(peak, end, t))


func pose(action: String, phase: float, facing: Vector2) -> void:
	super.pose(action, phase, facing)
	_pressure = 0.0
	if _brace_response > 0.0:
		_brace_response = 0.0
		queue_redraw()
	_wide_press = false
	_sign_x = -1.0 if facing.x < 0.0 else 1.0
	_direction = Vector2(absf(facing.x), facing.y).normalized()
	if _direction.is_zero_approx():
		_direction = Vector2(201, -110).normalized()
	var cycle := TAU * _phase
	_parry = 1.0 - smoothstep(0.07, 0.62, _phase) if action == "cover" else 0.0
	_absorb = _pulse(_phase, 0.0, 0.23, 0.70) if action == "cover" else 0.0
	_offer = 0.0
	if action == "offer":
		_offer = smoothstep(0.0, 0.85, _phase)
	elif action == "release":
		_offer = 1.0 - smoothstep(0.14, 1.0, _phase)
	_breath = sin(cycle) if action == "idle" else 0.0
	_step = sin(cycle) if action == "walk" else 0.0
	_stride = 1.0 - cos(cycle) if action == "walk" else 0.0
	_hurt = _pulse(_phase, 0.0, 0.21, 1.0) if action == "hit" else 0.0
	_down = smoothstep(0.02, 0.90, _phase) if action == "fall" else 0.0

	# A single clock on both sides of contact. The shoulders start before the wrist.
	var t := -1.0
	if action == "windup":
		t = _phase - 1.0
	elif action == "strike":
		t = _phase
	var release := smoothstep(-0.39, 0.0, t)
	_load = smoothstep(-1.0, -0.44, t) * (1.0 - release)
	_drive = release * (1.0 - smoothstep(0.24, 1.0, t))
	_follow = _pulse(t, 0.0, 0.14, 0.38)
	if broad_cut:
		_follow = _pulse(t, 0.0, 0.29, 0.72)
	elif stroke == "power_strike":
		# Keep the point in the cut briefly, then let the shoulders take
		# the weight. Neither the contact key nor the planted foot moves.
		_follow = _pulse(t, 0.04, 0.25, 0.65)
	_kick = _pulse(t, 0.12, 0.34, 0.73)
	var guard_weight := (1.0 - _down) * (1.0 - _drive) * (1.0 - _hurt)
	var crouch := guard_weight * (1.6 if _defensive else 0.0) + _parry * 3.2
	if _school_move == "cover":
		crouch += 3.2 * guard_weight + 1.6 * _load
	elif _school_move == "sunder":
		crouch += 3.8 * _load
	# First the knees give, then the shoulder touches down. The head
	# trails the roll and the hand opens away from the torso.
	var dip := _pulse(_phase, 0.0, 0.32, 0.71) if action == "fall" else 0.0
	var settle := _pulse(_phase, 0.64, 0.80, 1.0) if action == "fall" else 0.0
	var swing := _load if stroke == "sweep" else 0.0
	var brace := _load if stroke == "brace_hit" else 0.0
	var overhead := _load if stroke == "power_strike" and not broad_cut else 0.0
	if broad_cut:
		swing += _load
	_hips = Vector2(1.65 * _step - 3.4 * _load + 4.7 * _drive - 3.8 * _hurt, -29)
	_hips += Vector2(-9.0 * _down, 25.0 * _down + 5.0 * dip)
	_hips += Vector2(-4, 3) * _absorb + Vector2(0, -2) * settle
	_hips += Vector2(-2, 4) * _offer
	# Pivot through the exposed shoulder or compress behind the leading fist.
	_hips.x -= 2.4 * brace
	_hips.y += 4.0 * brace + 3.2 * swing - 2.2 * overhead
	_hips.y += (2.1 if _rear else 0.0) * guard_weight + crouch + 3.4 * _load + 3.8 * _drive + 1.3 * _follow - 2.4 * _step * _step
	_tilt = 0.09 + 0.07 * _step - 0.18 * _load + 0.31 * _drive + 0.08 * _follow
	if _rear:
		_tilt += 0.14 * guard_weight
	if _school_move == "sunder":
		_tilt += 0.10 * guard_weight - 0.24 * _load
	elif _school_move == "cover":
		_tilt -= 0.12 * guard_weight
	_tilt -= 0.12 * _kick + 0.34 * _hurt + 1.61 * _down
	_tilt += 0.24 * dip - 0.12 * settle - 0.16 * _absorb
	_tilt -= 0.16 * _offer
	_tilt += 0.19 * swing - 0.16 * brace - 0.12 * overhead
	if broad_cut:
		_tilt += 0.09 * _follow
	_torso = _hips + Vector2(0, -19 - 0.9 * _breath + 2.0 * _hurt).rotated(_tilt)
	_nod = 0.08 * _step + 0.13 * _load + 0.26 * _drive - 0.32 * _hurt - 1.37 * _down
	_nod += 0.28 * _offer
	_nod += 0.24 * dip + 0.18 * settle + 0.11 * _absorb
	_nod += (_direction.y + 0.48) * 0.38
	_head = _torso + Vector2(2.4, -16.8 + 0.8 * _load).rotated(_tilt * 0.73)
	_head += Vector2(-3, 5) * _down
	_head.y = maxf(_head.y, 19.0 - _ceiling)
	var span := Vector2(10.2 - 4.8 * _load - 2.4 * _drive - 0.94 * _stride,
			3.5 + 2.4 * _load - 5.4 * _drive - 1.55 * _stride).rotated(_tilt)
	span += Vector2(3, -4) * brace + Vector2(-4, 6) * swing + Vector2(2, -4) * overhead
	_far = _torso - span
	_near = _torso + span
	_fist = _far + Vector2(14, 12) + Vector2(4, -8) * _load + Vector2(-17, 3) * _drive
	_fist += Vector2(-4, 1.3) * _stride + Vector2(2, -11) * _hurt + Vector2(-18, -21) * _down
	if _school_move == "cover":
		_fist += Vector2(8, -9) * guard_weight
		if stroke == "cover":
			_fist += Vector2(-9, -10) * _load
	if _ready_blocks > 0 and _action != "fall":
		_fist = _fist.lerp(_torso + Vector2(18, -4), guard_weight)
	if stroke == "brace_hit":
		_fist = _fist.lerp(_torso + Vector2(19, -6), maxf(brace, _drive))
	elif stroke == "sweep" or broad_cut:
		_fist += Vector2(-10, 4) * swing + Vector2(-5, -6) * _follow
	if _parry > 0.0:
		_fist = _fist.lerp(Vector2(14 - 4 * _absorb, -26 + 2 * _absorb), _parry)
	if _offer > 0.0:
		_fist = _fist.lerp(_torso + Vector2(-18, -6), _offer)
	_weapon(t)
	_cloth_motion(t, cycle)


# One value per pose, independent of how many recipients share the stroke.
# Neither the hand nor the blade tip moves at the contact key.
func press(response: float, multiple: bool) -> void:
	if _action != "strike":
		return
	_pressure = response
	_wide_press = multiple and broad_cut
	queue_redraw()


# Pose clears the previous frame. Several charges can be spent together;
# keep one compression, independent of recipient order and of the blade.
func brace_response(weight: float) -> void:
	if weight > _brace_response and _action != "fall":
		_brace_response = minf(weight, 1.0)
		queue_redraw()


static func contact_pose(direction: Vector2) -> Vector3:
	var downstage := smoothstep(-0.45, 0.18, direction.normalized().y)
	return Vector3(26.5, -27.8 + 5.4 * downstage, lerpf(-0.55, 0.46, downstage))


static func contact_tip(direction: Vector2) -> Vector2:
	var key := contact_pose(direction)
	return (Vector2(key.x, key.y) + POINT.rotated(key.z)) * SIZE


func _weapon(t: float) -> void:
	var lift := smoothstep(-1.0, -0.37, t)
	var sweep := clampf((t + 0.37) / 0.37, 0.0, 1.0)
	var cut := sweep * sweep * (1.55 - 0.55 * sweep)
	var recovery := 1.0 - smoothstep(0.28, 1.0, t)
	var raised := lift * (1.0 - cut)
	var extended := cut * recovery
	var guard := Vector2(22, -34) + Vector2(-2, -0.7) * _stride
	guard += Vector2(1.6 * _step, -1.5 * _step * _step - _breath)
	var rest := -0.87 + _step * 0.10 + _breath * 0.043 + (_direction.y + 0.48) * 0.35
	var key := contact_pose(_direction)
	var cut_angle := key.z
	var reach := Vector2(key.x, key.y)
	# Only the path to the key pose changes. At contact every blade ends at reach.
	var chamber := Vector2(17, -71)
	var angle := -2.87
	if stroke == "sweep":
		chamber = Vector2(2, -40)
		angle = -3.48
	elif stroke == "brace_hit":
		chamber = Vector2(13, -31)
		angle = -0.27
	elif stroke == "cover":
		chamber = Vector2(10, -26)
		angle = -1.14
	elif stroke == "sunder":
		chamber = Vector2(6, -66)
		angle = -1.95
	elif stroke == "basic":
		chamber = Vector2(14, -53)
		angle = -1.68
	if _ceiling < INF:
		# In formation the cut is wound across the shoulder, not overhead.
		if stroke == "power_strike":
			chamber = Vector2(7, -54)
			angle = -2.96
		elif stroke == "sunder":
			chamber = Vector2(9, -42)
			angle = -2.32
		elif stroke == "basic":
			chamber = Vector2(18, -40)
	if broad_cut:
		# Wind across the belt, then let the wrist carry past the same contact key.
		chamber = Vector2(0, -35)
		angle = -3.32
	if _rear:
		guard += Vector2(3, 5)
		rest += 0.27
	if _defensive:
		guard += Vector2(-4, -5)
		rest -= 0.37
	elif _school_move == "cover":
		guard += Vector2(-7, 4)
		rest -= 0.45
	elif _school_move == "sunder":
		guard += Vector2(2, -3)
		rest += 0.31
	_grip = guard + (chamber - guard) * raised + (reach - guard) * extended
	_grip.x += 6.0 * sin(lift * PI) + 10.0 * sin(cut * PI)
	_grip += (Vector2(5, 1) if broad_cut else Vector2(2, 4)) * _follow + Vector2(-3, -3.2) * _kick
	_grip += Vector2(-6, -7) * _hurt
	_angle = rest + (angle - rest) * raised + (cut_angle - rest) * extended
	# Carry the broad stroke sideways. A downward flick here would put the
	# point through the ground when aiming at the lowest row.
	_angle += (0.06 if broad_cut else 0.49) * _follow - 0.27 * _kick - 0.52 * _hurt
	# Keep the point above the floor as the wrist collapses, also
	# for a lowered rear guard. Body and blade finish at different times.
	_grip = _grip.lerp(Vector2(-4, -4), _down)
	_grip += Vector2(-6, -8) * _parry + Vector2(-3, 3) * _absorb
	_angle -= 0.53 * _parry - 0.18 * _absorb
	_angle = lerpf(_angle, 0.045, _down)
	# Plant both feet, lower the sword and lift the other hand.
	_grip = _grip.lerp(Vector2(17, -23), _offer)
	_angle = lerpf(_angle, 0.39, _offer)
	_elbow = Vector2(6, -29) + Vector2(-2, -1.0) * _stride
	_elbow += Vector2(_step * 1.8, -2.0 * _step * _step - 0.5 * _breath)
	_elbow += (chamber - Vector2(7, -51)) * 0.68 * raised + Vector2(5, 0) * extended
	_elbow += Vector2(4, 3.6) * sin(lift * PI) + Vector2(8.4, 6.8) * sin(cut * PI)
	_elbow += Vector2(-4, -5) * _parry + Vector2(-2, 6) * _offer
	_elbow.y += 2.2 * _follow - 2.2 * _kick
	_elbow += Vector2(-6, -3) * _hurt + Vector2(-25, 30) * _down
	if _ceiling < INF:
		# Fold the elbow rather than shortening the weapon. Bounds include
		# the longest pommel, the guard and the bevel. Strike(0) stays free.
		var sine := sin(_angle)
		var rise := maxf(-42.0 * sine, 30.0 * sine) + 16.0 * absf(cos(_angle))
		var lower := maxf(0.0, rise - _grip.y - _ceiling)
		_grip.y += lower
		_elbow.y += 0.62 * lower
	var flip := Vector2(_sign_x, 1.0)
	_tip = (_grip + POINT.rotated(_angle)) * flip
	_base = (_grip + EDGE.rotated(_angle)) * flip


func _cloth_motion(t: float, cycle: float) -> void:
	# Two delayed responses leave the collar first and the weighted hem last.
	_drag = -6.0 * _pulse(t, -0.90, -0.27, 0.08) + 13.0 * _pulse(t, -0.14, 0.19, 0.86)
	_flutter = 5.0 * _pulse(t, -0.65, -0.16, 0.32) - 7.0 * _pulse(t, 0.15, 0.46, 1.0)
	_belt = 0.46 * _pulse(t, -0.85, -0.23, 0.15) - 0.66 * _pulse(t, -0.13, 0.20, 0.92)
	if _action == "walk":
		_drag += 4.2 * _stride - 2.6 * _step
		_flutter += 2.1 * sin(2.0 * cycle) - 1.2 * _stride
		_belt += 0.21 * _step - 0.16 * _stride
	elif _action == "idle":
		_flutter += 1.6 * _breath + 0.6 * sin(2.0 * cycle)
		_drag += 1.4 * (1.0 - cos(cycle))
		_belt += 0.08 * _breath
	elif _action == "hit":
		_drag -= 6.0 * _pulse(_phase, 0.0, 0.38, 1.0)
		_flutter += 4.0 * _pulse(_phase, 0.15, 0.58, 1.0)
		_belt += 0.38 * _pulse(_phase, 0.0, 0.30, 1.0)


func _axes(at: Vector2, angle: float = 0.0, stretch: Vector2 = Vector2.ONE) -> void:
	var local := Transform2D(angle, at)
	local.x *= stretch.x
	local.y *= stretch.y
	draw_set_transform_matrix(Transform2D(Vector2(_sign_x, 0), Vector2.DOWN, Vector2.ZERO) * local)


func _paint(texture: Texture2D, box: Rect2, shade: Color = Color.WHITE) -> void:
	draw_texture_rect(texture, box, false, _tint * shade)


func _line(a: Vector2, b: Vector2, w: float, color: Color) -> void:
	draw_line(a, b, color * _tint, w, true)


func _disc(at: Vector2, radius: float, color: Color) -> void:
	draw_circle(at, radius, color * _tint, true, -1.0, true)


func _stud(at: Vector2, size: float) -> void:
	_disc(at, size, Color("#48221d"))
	_disc(at - Vector2.ONE * (0.10 * size), size * 0.82, BRONZE)
	_disc(at - Vector2.ONE * (0.29 * size), size * 0.42, LIGHT)


func _draw() -> void:
	var far_step := _foot(false)
	var near_step := _foot(true)
	_contact(far_step)
	_contact(near_step)
	_cape()
	_stepping_leg(far_step, false)
	_stepping_leg(near_step, true)
	var shoulder := _near + Vector2(4, -2 if _wide_press else 2) * _pressure
	var elbow := _elbow + Vector2(3, -4 if _wide_press else 2) * _pressure
	var rear_elbow := _far + Vector2(-1, 15) + Vector2(6, -2) * _load
	rear_elbow += Vector2(-6, -2) * _drive + Vector2(-12, -16) * _down
	var wrist := _fist
	if _brace_response > 0.0:
		wrist = _fist.move_toward(_torso + Vector2(6, 1), 5.0 * _brace_response)
		rear_elbow += (wrist - _fist) * 0.55
	_sleeve(_far, rear_elbow)
	_plate(rear_elbow, wrist, 0.82, Color("#abb4c1"))
	_hand(wrist, 0.25 + 0.4 * _brace_response)
	_axes(_far, _tilt - 0.23)
	_paint(SHOULDER, Rect2(-10, -9, 20, 17), Color("#c3c6cd"))
	_axes(_torso, _tilt)
	_paint(COAT, Rect2(-15, -12, 30, 35), Color.WHITE if _chest else Color("#bc8980"))
	if _chest_trim != Vector2.ZERO:
		_trim(_chest_trim)
	_baldric()
	if _chest:
		_axes(_torso, _tilt)
		var ridge := PackedVector2Array([Vector2(-12, -6), Vector2(2, 3), Vector2(13, -7)])
		draw_polyline(ridge, OUTLINE, 4.0, true)
		draw_polyline(ridge, Color("#b1d6e0") * _tint, 2.1, true)
		_stud(Vector2(2, 3), 2.0)
	_sleeve(shoulder, elbow)
	_axes(shoulder, (elbow - shoulder).angle() * 0.36 - 0.53)
	if _chest:
		_paint(LAMES, Rect2(-13, -12, 30, 24))
		_shoulder_finish()
	elif _rear:
		_paint(SHOULDER, Rect2(-10, -8, 20, 16), Color("#e8bf9e"))
	else:
		_paint(SHOULDER, Rect2(-11.5, -10.5, 23, 21))
	if _emblem >= 0:
		# The brooch follows the near shoulder, but its crest stays upright.
		_axes(shoulder, 0.0)
		Company.stamp(self, Vector2.ZERO, _emblem, 5.4)
	_axes(_head, _nod)
	_paint(VISOR, Rect2(-11.5, -11.5, 23, 23))
	if _emblem >= 0:
		if _ceiling < INF:
			# Short travel crests clear the row above. Keep the head turn
			# on the visor and let the soft material trail behind it.
			_axes(_head, _nod * _down, Vector2(1.0, 0.88))
		_crest()
	_plate(elbow, _grip, 0.94)
	# Inherit the mirrored, pressure-adjusted plate axes. The grip and blade
	# still paint over the cuff when the arm folds during a swing.
	_sword_cuff()
	_axes(_grip, _angle, Vector2(POINT.x / TIP, 1.0))
	if _blade_trim == Vector2.ZERO:
		_original_sword(_drive)
	else:
		_shaped_blade(_drive)
		_shaped_hilt()
	# Keep the engraving between the bevels, behind the actual contact point.
	# These two square blanks share a profile but carry different cuts in Art.
	if _blade_trim == BLADE_TRIM["f"]:
		for x: float in [15, 22, 29]:
			_line(Vector2(x, -2.9), Vector2(x, 2.9), 2.6, OUTLINE)
			_line(Vector2(x + 1.7, -2.8), Vector2(x + 1.7, 2.8), 1.1, SILVER)
	elif _blade_trim == BLADE_TRIM["g"]:
		_line(Vector2(12, 0), Vector2(30, 0), 5.2, OUTLINE)
		_line(Vector2(15, 0), Vector2(29, 0), 1.9, SILVER)
		_line(Vector2(12, -2), Vector2(12, 2), 2.6, BRONZE)
	elif _wide and _blade_trim != BLADE_TRIM["d"] and _blade_trim != BLADE_TRIM["e"]:
		# A dark fuller and a brass heel, always inside the existing bevel.
		_line(Vector2(9, 0), Vector2(22, 0), 2.2, OUTLINE)
		_line(Vector2(9, -2.6), Vector2(9, 2.6), 2.6, BRONZE)
	if _blade_trim == BLADE_TRIM["a"]:
		# Вилка и тонкий медный дол хорошо видны даже в общем строю.
		_line(Vector2(9,0),Vector2(29,0),2.1,OUTLINE)
		_line(Vector2(10,0),Vector2(24,0),0.9,BRONZE)
		for side: float in [-1,1]:
			_stud(Vector2(15,side*10),1.9)
	elif _blade_trim == BLADE_TRIM["b"]:
		_line(Vector2(8,0),Vector2(22,0),1.3,OUTLINE)
		_stud(Vector2(6,-8),1.8)
	elif _blade_trim == BLADE_TRIM["c"]:
		_line(Vector2(10,-2),Vector2(29,-2),1.2,SILVER)
		_line(Vector2(12,2),Vector2(19,2),1.0,BRONZE)
	elif _blade_trim == BLADE_TRIM["d"]:
		# Дол изгибается вместе с обухом. Блик зависит от наклона кисти,
		# поэтому не бежит по оружию, когда бой остановлен.
		var crest := PackedVector2Array(Sabre.RIDGE)
		draw_polyline(crest,OUTLINE*_tint,2.6,true)
		draw_polyline(crest,Sabre.INLAY*_tint,1.5,true)
		var glint := clampf(0.5+0.5*sin(6.0*_angle),0.0,1.0)
		_line(crest[2],crest[3],1.6,SILVER.lerp(Color.WHITE,glint))
		_stud(Vector2(5,-3),2.8)
		_disc(Vector2(5,-3),1.5,Color("72e2d7"))
		# Винты на сгибах гарды читаются даже при неподвижной кисти.
		_stud(Sabre.BOW[2], 1.65)
		_stud(Sabre.BOW[4], 1.65)
		# Two brass tails on the curved grip.
		for i in 2:
			var end := Vector2(-20 - 3 * i + _belt * 3.0, 7 + 4 * i - _follow * 7.0)
			_line(Vector2(-9, 0), end, 2.3, Color("#ca693a"))
			_stud(end, 1.1)
	elif _blade_trim == BLADE_TRIM["e"]:
		draw_colored_polygon(PackedVector2Array([Vector2(18,1),Vector2(33,1),
			Vector2(29,8),Vector2(21,6)]),Color("274664")*_tint)
		_line(Vector2(21,5),Vector2(29,7),1.5,LIGHT)
		_line(Vector2(-10, -4), Vector2(-10, 4), 3.8, Color("#8ab6ca"))
		_stud(Vector2(-10, 0), 2.4)
	if _school_move == "sunder":
		# A copper wedge at the crossguard, independent of blade shape.
		_line(Vector2(-2, -8), Vector2(1, 8), 4, OUTLINE)
		_line(Vector2(-2, -8), Vector2(1, 8), 2.7, Color("#ff9754"))
		if _branch == "breaker":
			_line(Vector2(3, -7), Vector2(6, 6), 2.5, LIGHT)
	_hand(_grip, _angle)
	if _school_move == "cover":
		_draw_vambrace(wrist)
	if _offer > 0.0:
		_bowl()
	# A shared last charge has already disappeared from the new snapshot.
	var intercept := _brace_response if _defensive else 0.0
	if (_ready_blocks > 0 or _parry > 0.0 or intercept > 0.0) and _action != "fall":
		_draw_cover(wrist, intercept)
	draw_set_transform(Vector2.ZERO)


func _shoulder_finish() -> void:
	# Leave the brooch in the middle clear. Use the same fleece and
	# scalloped mail as the inventory collar, following the near arm.
	if _chest_trim == CHEST_TRIM["h"]:
		draw_colored_polygon(_fleece_edge, LINING * _tint)
		_line(Vector2(-4, -9), Vector2(4, -9), 1.7, Color("#bd8554"))
	elif _chest_trim == CHEST_TRIM["i"]:
		draw_polyline(_scales_edge, OUTLINE, 4.0, true)
		draw_polyline(_scales_edge, SILVER * _tint, 1.9, true)


func _bowl() -> void:
	var size := smoothstep(0.0, 0.45, _offer)
	_axes(_fist + Vector2(0, -4), 0.0, Vector2.ONE * size)
	var lip := PackedVector2Array([Vector2(-9, -5), Vector2(9, -5),
			Vector2(5, 1), Vector2(-5, 1), Vector2(-9, -5)])
	draw_colored_polygon(lip.slice(0, 4), BRONZE * _tint)
	draw_polyline(lip, OUTLINE, 2.4, true)
	_line(lip[0], lip[1], 2.4, LIGHT)
	for i in (2 if _branch == "medic" else 1):
		var side := -1.0 if i == 0 else 1.0
		var sprig := PackedVector2Array([Vector2(0, -6), Vector2(8 * side, -10),
				Vector2(8 * side, -16), Vector2(2 * side, -13)])
		draw_colored_polygon(sprig, Color("#8ab989") * _tint)
		_line(sprig[0], sprig[2], 1.5, LIGHT)


func _crest() -> void:
	if tailored:
		var frame := Rect2(-16, -19, 32, 20)
		if _emblem == 0:
			# Fix the socket to the visor as the plume trails the turn.
			var width := 28.0 + 0.72 * _flutter - 2.0 * _step
			frame = Rect2(4 - width, -20, width, 15)
		_paint(FINERY[_emblem], frame)
		return
	# Follow the helmet transform, including the fall and the delayed turn.
	match _emblem:
		0:
			var plume := Vector2(-20 - _flutter, -15 + _step * 3)
			_line(Vector2(1, -8), Vector2(-5, -17), 6.0, BRONZE)
			_line(Vector2(-5, -17), plume, 5.0, Color("#d86835"))
			_line(Vector2(-5, -19), plume, 1.4, LIGHT)
		1:
			for side: float in [-1.0, 1.0]:
				var root := Vector2(side * 7, -4)
				var peak := Vector2(side * 14, -17)
				_line(root, peak, 5.5, OUTLINE)
				_line(root, peak, 3.2, Color("#81dfce"))
		2:
			var hood := PackedVector2Array([Vector2(-12, 4), Vector2(-14, -8),
					Vector2(-5, -16), Vector2(10, -9), Vector2(13, -3)])
			draw_polyline(hood, OUTLINE, 7.0, true)
			draw_polyline(hood, Color("#999fd9") * _tint, 4.2, true)


func _draw_vambrace(wrist: Vector2) -> void:
	_axes(wrist, -0.22 - 0.31 * _load + 0.19 * _drive + 0.4 * _brace_response)
	# The rim turns edge-on and the bright fold closes around the boss.
	# During preparation the plate keeps its ordinary flat profile.
	var fold := 3.5 * _brace_response
	var plate := PackedVector2Array([Vector2(-7 + fold, -11), Vector2(-2, -8), Vector2(2, -11),
			Vector2(7 - fold, -8), Vector2(6.47, 0), Vector2(6 - fold, 7),
			Vector2(-1, 12), Vector2(-7 + fold, 7), Vector2(-7, 0)])
	draw_colored_polygon(plate, Color("#224f5e") * _tint)
	plate.append(plate[0])
	draw_polyline(plate, OUTLINE, 3.7, true)
	draw_polyline(plate, Color("#75eed6") * _tint, 1.9, true)
	if _brace_response > 0.0:
		var ridge := Vector2(fold, 0)
		_line(Vector2(0, -6), ridge, 2.1, GLINT)
		_line(ridge, Vector2(0, 7), 2.1, GLINT)
	else:
		_line(Vector2(0, -6), Vector2(0, 7), 2.1, SILVER)
	if _branch == "warden":
		_line(Vector2(-5, -4), Vector2(5, -4), 2.4, LIGHT)
	_stud(Vector2.ZERO, 2.7)


func _draw_cover(wrist: Vector2, intercept: float) -> void:
	var extent := 1.0 if _ready_blocks > 0 else smoothstep(0.0, 0.4, _parry)
	extent = maxf(extent, smoothstep(0.0, 0.5, intercept))
	_axes(wrist, -0.18 + 0.28 * _parry + 0.4 * intercept, Vector2.ONE * extent)
	var edge := PackedVector2Array([Vector2(0, -13), Vector2(8, -9),
			Vector2(7, 5), Vector2(0, 13), Vector2(-6, 5), Vector2(-7, -9)])
	draw_colored_polygon(edge, Color("#30475d"))
	var closed := edge.duplicate()
	closed.append(edge[0])
	draw_polyline(closed, OUTLINE, 3.3, true)
	draw_polyline(closed, Color("#a2e8ff"), 1.6, true)
	_line(Vector2(0, -9), Vector2(0, 8), 1.8, SILVER)
	_stud(Vector2.ZERO, 3.1)


# x,y = sole pivot on the ground, z = clearance, w = roll.
func _foot(near_side: bool) -> Vector4:
	var side := 1.0 if near_side else -1.0
	var p := 0.5 if near_side else 0.0
	if _action == "walk":
		p = fposmod(_phase + p, 1.0)
	# Oppose the root exactly during stance. Smoothstep gives the same
	# relative velocity entering and leaving the airborne part of the step.
	var advance := _stride_span * (0.5 - 2.0 * p + 2.0 * smoothstep(0.5, 1.0, p))
	var point := Vector2(1.9, 4.7) * side + _direction * advance
	var lift := 0.0
	var roll := 0.16 if near_side else -0.11
	if _action == "walk":
		var air := maxf(0.0, p - 0.5) * TAU
		lift = 8.6 * sin(air) * sin(air)
		roll = 0.32 * _pulse(p, 0.38, 0.62, 0.82)
		roll -= 0.22 * _pulse(fposmod(p + 0.25, 1.0), 0.07, 0.19, 0.31)
	elif near_side:
		roll += 0.21 * _drive + 0.10 * _follow - 0.16 * _load
	else:
		roll += 0.11 * _drive - 0.15 * _hurt
	if _action == "windup" or _action == "strike":
		# The leading foot leaves first and lands while the blade is still moving.
		var out := _action == "windup"
		var root := smoothstep(0.18,1.0,_phase) if out else smoothstep(0.08,1.0,_phase)
		var front := near_side != out
		var start := (0.13 if out else 0.02) + (0.0 if front else 0.23)
		var end := (0.83 if out else 0.78) + (0.0 if front else 0.17)
		var s := smoothstep(start,end,_phase)
		point += dash * (s - root) * (1.0 if out else -1.0)
		lift = 7.6 * sin(PI * s)
		roll += 0.25 * sin(s * TAU)
	if _action == "fall":
		var slip := smoothstep(0.13 if near_side else 0.32, 0.84, _phase)
		point += Vector2(13 if near_side else 7, -2.0 * side) * slip
		lift = 3.4 * sin(PI * slip)
	elif _action == "cover":
		# The rear heel takes the load while the forward toe pivots.
		roll += (0.32 if near_side else -0.10) * _absorb
	return Vector4(point.x, point.y, lift, roll + 0.24 * _down)


func _contact(foot: Vector4) -> void:
	_axes(Vector2(foot.x + 1.4, foot.y), -0.17, Vector2(1, 0.40))
	var density := (1.0 - foot.z * 0.095) * (1.0 - absf(foot.w))
	for i: int in range(5):
		_disc(Vector2.ZERO, 9.0 - i, Color(0.035, 0.028, 0.047, 0.25 * density))
	if tailored and _action in ["windup", "strike", "cover"] and foot.z < 2.0:
		# A compressed edge shadow moves with the planted toe or heel.
		var pivot := 5.4 if foot.w > 0 else -3.8
		var pressure := (1.0 - smoothstep(0.0, 2.0, foot.z)) * maxf(_load, maxf(_drive, _absorb))
		_line(Vector2(pivot - 4, 3), Vector2(pivot + 4, 3), 5, Color(OUTLINE, pressure * 0.85))
		_line(Vector2(pivot - 2, 6), Vector2(pivot + 5, 6), 2.6, Color(LIGHT, pressure * 0.68))


func _stepping_leg(foot: Vector4, near_side: bool) -> void:
	var side := 1.0 if near_side else -1.0
	var sole := Vector2(foot.x, foot.y - foot.z)
	var pivot := Vector2(6.6 if foot.w > 0 else -3.0, 0)
	var boot := sole + pivot - pivot.rotated(foot.w)
	var ankle := boot + Vector2(-0.9, -4.1).rotated(foot.w)
	var hip := _hips + Vector2(4.0, 1.2) * side
	var compression := clampf((27.0 - hip.distance_to(ankle)) / 13.0, 0.0, 1.0)
	var knee := hip.lerp(ankle, 0.48) + Vector2(4.6 + compression * 5.2, -2.0 * compression)
	if _action == "walk":
		knee += Vector2(0.48, -0.29) * foot.z
	elif _action == "windup" or _action == "strike":
		knee += Vector2(0.43, -0.44) * foot.z
	knee += Vector2(-4, -6.5 + 2.5 * side) * _down
	_axes(Vector2.ZERO)
	_line(hip, knee, 11.6, OUTLINE)
	_line(hip, knee, 9.2, Color("#382629"))
	_line(hip + Vector2(-2, 0), knee + Vector2(-2, 0), 2.4, Color("#714135"))
	_axes(boot, foot.w)
	_paint(BOOT, Rect2(-5.4, -8.0, 15.0, 10.1), Color.WHITE if _boots else Color("#b28266"))
	if _boots_trim == BOOTS_TRIM["m"]:
		draw_colored_polygon(_vamp, HIDE * _tint)
		_line(Vector2(1, -3.3), Vector2(5.6, -3.9), 1.8, RUST)
		_line(Vector2(5.6, -3.9), Vector2(7.7, -3.1), 1.2, BRONZE)
	_plate(knee, ankle, 1.02 if near_side else 0.92)
	# The cuff sits over the greave. The sole and its pivot stay fixed.
	if _boots_trim != Vector2.ZERO:
		_axes(ankle, foot.w, Vector2.ONE * 0.56)
		_trim(_boots_trim)
	if _boots_trim == BOOTS_TRIM["m"]:
		_axes(ankle, foot.w)
		_line(Vector2(-4, -2.1), Vector2(4, -2.8), 3.8, HIDE)
		draw_colored_polygon(_boot_lining, LINING * _tint)
	elif _boots_trim == BOOTS_TRIM["l"]:
		_axes(boot, foot.w)
		draw_colored_polygon(_toe_cap, IRON * _tint)
		_line(Vector2(2.6, -3.9), Vector2(5.7, -4.1), 1.65, SILVER)
		_line(Vector2(5.7, -4.1), Vector2(8.1, -3.1), 1.5, GLINT)
	elif _boots:
		_axes(ankle, foot.w)
		_line(Vector2(2, 1), Vector2(9, 2), 3.8, OUTLINE)
		_line(Vector2(2, 0), Vector2(8, 1), 2.3, SILVER)
	# Three overlapping lames hang from the hip, clear of the moving knee.
	_axes(hip, (knee - hip).angle() - PI * 0.5)
	for i: int in range(2, -1, -1):
		var y := 3.2 * i
		var edge := PackedVector2Array([Vector2(-5.2, y), Vector2(-4.3, y + 3.8),
				Vector2(1.1, y + 5.3), Vector2(5.1, y + 3.1), Vector2(5.7, y)])
		draw_colored_polygon(edge, Color("#26303e") * _tint)
		draw_polyline(edge, OUTLINE * _tint, 1.15, true)
		_line(edge[1], edge[2], 0.77, BRONZE if i == 2 else IRON)
		_line(edge[0], edge[1], 0.96, SILVER)
		_stud(Vector2(-2.8, y + 2.3), 0.7)


func _plate(joint: Vector2, end: Vector2, width: float, shade: Color = Color.WHITE) -> void:
	var length := joint.distance_to(end)
	_axes(joint, (end - joint).angle() - PI * 0.5)
	_line(Vector2.ZERO, Vector2(0, length), 7.7 * width, OUTLINE)
	_paint(GUARD, Rect2(-6 * width, -4.7, width * 12.0, length + 5.8), shade)


func _sword_cuff() -> void:
	if _gloves_trim != GLOVES_TRIM["j"] and _gloves_trim != GLOVES_TRIM["k"]:
		return
	var ribbed := _gloves_trim == GLOVES_TRIM["j"]
	var rim := _ribbed_rim if ribbed else (_rear_fold if _rear else _folded_rim)
	draw_colored_polygon(rim, (BLUE if ribbed else RUST) * _tint)
	draw_polyline(rim, OUTLINE * _tint, 1.2, true)
	_line(rim[-1], rim[0], 1.2, OUTLINE)
	# Repeat the bag relief on the larger surface, clear of the pommel.
	if ribbed:
		_line(Vector2(-3, -2), Vector2(-3, 3), 1.65, SILVER)
		_line(Vector2(0, -3), Vector2(0, 5), 1.8, GLINT)
		_line(Vector2(3, -2), Vector2(3, 3), 1.65, SILVER)
	elif _rear:
		# A dark seat separates the broad cap from the straight fold at 1.12×.
		_line(Vector2(-3.4, -1.4), Vector2(3.4, -1.4), 1.2, BRONZE)
		var center := Vector2(0, 2.45)
		_disc(center, 3.2, OUTLINE)
		_disc(center, 2.55, BRONZE)
		_disc(center - Vector2(0.35, 0.35), 1.95, LIGHT)
	else:
		_line(Vector2(-3, -1.5), Vector2(3, -1.5), 1.6, LIGHT)
		_stud(Vector2(0, 2.5), 2.6)


func _sleeve(shoulder: Vector2, joint: Vector2) -> void:
	_axes(shoulder, (joint - shoulder).angle() - PI * 0.5)
	var length := shoulder.distance_to(joint)
	_line(Vector2.ZERO, Vector2(0, length), 11.6, OUTLINE)
	_line(Vector2.ZERO, Vector2(0, length), 9.4, Color("#392932"))
	for i: int in range(3):
		var y := length * 0.42 + i * 2.1
		_line(Vector2(-4, y), Vector2(2.4, y + 0.9), 1.7, IRON)
		_line(Vector2(-4, y), Vector2(-1.6, y + 0.6), 0.67, SILVER)


func _hand(at: Vector2, angle: float) -> void:
	if not _gloves:
		# The inherited bare hand sets its own canvas transform. Reflect its
		# wrist too, otherwise removing gloves detaches it when facing left.
		_glove(at * Vector2(_sign_x, 1.0), angle if _sign_x > 0 else PI - angle)
		return
	_axes(at, angle)
	_paint(MITTEN, Rect2(-6, -5.25, 12, 10.5))
	if _gloves_trim != Vector2.ZERO:
		_axes(at, angle, Vector2.ONE * 0.52)
		_trim(_gloves_trim)



func _baldric() -> void:
	_axes(_hips + Vector2(-6, -1.0).rotated(_tilt), _tilt + 0.27 - _belt + 0.5 * _down)
	_line(Vector2.ZERO, Vector2(0, 13), 4.4, OUTLINE)
	_line(Vector2.ZERO, Vector2(0, 12.8), 3.2, Color("#652f21"))
	_line(Vector2(-1.3, 0), Vector2(-1.3, 12), 0.64, Color("#d4854d"))
	_line(Vector2(-1.7, 11.2), Vector2(1.7, 11.2), 1.3, BRONZE)
	_stud(Vector2(0, 2.4), 1.6)
	_axes(_hips + Vector2(2, -0.8), _tilt - 0.2 - _belt * 0.58 + 1.3 * _down)
	_line(Vector2.ZERO, Vector2(0, 8.8), 2.85, OUTLINE)
	_line(Vector2.ZERO, Vector2(0, 8.3), 1.74, Color("#8a4c34"))
	_stud(Vector2(0, 7.2), 1.0)


func _cape() -> void:
	_axes(Vector2.ZERO)
	var pin := _torso + Vector2(-4, -7).rotated(_tilt)
	var delta := Vector2(-17.2 - _drag, 55 - 0.36 * _drag - 2.2 * _drive)
	if _rear:
		delta.y -= 14.0
	delta = delta.lerp(Vector2(17, 7), _down)
	var cloth := _tint
	var weave := CLOTH
	if tailored and _emblem >= 0:
		weave = SPLIT if _emblem == 1 else (CRESCENT if _emblem == 2 else CLOTH)
	elif _emblem == 1:
		cloth *= Color(0.52, 1.36, 1.25)
	elif _emblem == 2:
		cloth *= Color(0.77, 0.84, 1.45)
	var colors := PackedColorArray([cloth])
	var left := Vector2.ZERO
	var right := Vector2.ZERO
	const BANDS := 18
	for i: int in range(BANDS + 1):
		var v := float(i) / BANDS
		var bow := sin(v * PI)
		var center := pin + delta * v + Vector2(-5.6 * bow * (1.0 - _down), 0.0)
		center += Vector2(_flutter * v * sin(v * 5.0 - 1.0), _flutter * v * v * 0.60)
		var width := 24.0 - (8.0 * v if _rear else 0.0)
		var span := Vector2(width + 0.9 * bow, -0.3 + v * (1.5 + _flutter * 0.34))
		span = span.rotated(-1.47 * _down)
		if i > 0:
			var u := float(i - 1) / BANDS
			var quad := PackedVector2Array([left, right, center + span, center - span])
			var uv := PackedVector2Array([Vector2(0, u), Vector2(1, u), Vector2(1, v), Vector2(0, v)])
			draw_polygon(quad, colors, uv, weave)
		left = center - span
		right = center + span
