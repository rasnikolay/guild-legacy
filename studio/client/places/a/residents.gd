extends Node2D

const Resident := preload("res://places/a/resident.gd")
const Company := preload("res://r02/insignia/company.gd")
const Yard := preload("res://places/a/yard.gd")
const PLACES := [Vector2(854, 472), Vector2(765, 377), Vector2(957, 447)]
const FORECOURT := [Vector2(-188, 6), Vector2(0, -18), Vector2(188, -5)]
const DIRECTIONS: Array[Vector2] = [Vector2(-0.74, 0.62), Vector2(0.78, 0.62), Vector2(0.65, 0.76)]
const SIZES := [1.95, 1.48, 1.64]
const INK := Color("#121625")
const WALK := 1.34
const TRAIL := 1.8
var _figures: Array[Resident] = []
var _free: Dictionary[String, bool] = {}
var _rows: Array = []
var _placements: Dictionary[String, int] = {}
var _occupied := false
var _chosen := -1
var _brace_capacity := [0, 0, 0]
var _arrivals: Dictionary[int, float] = {}
var _departures: Dictionary[int, float] = {}
# Порог живёт по времени события, даже если сам шаг уже пропущен.
var _show_step: Array[bool] = [false, false, false]
var _idle_since: Dictionary[int, float] = {}
var _resuming := false
var _time := -1.0
var _sky := Vector3.ZERO
var _warmth := [0.0, 0.0, 0.0]
var reduced_motion := false:
	set(value):
		if value == reduced_motion:
			return
		reduced_motion = value
		_show_step.fill(false)
		_resuming = not value
		_time = -1.0
var forecourt := false:
	set(value):
		if value != forecourt:
			forecourt = value
			_time = -1.0


func _place(index: int) -> Vector2:
	# PLACES заданы на мостовой. Размер фигур меняет длину шага,
	# но не расстояния между точками опоры на рисунке.
	return FORECOURT[index] if forecourt else transform.affine_inverse() * PLACES[index]


func _ready() -> void:
	y_sort_enabled = true
	for i in PLACES.size():
		var figure := Resident.new()
		figure.scale = Vector2.ONE * float(SIZES[i])
		figure.identify(i, i == 1)
		figure.tailored = true
		figure.hide()
		add_child(figure)
		_figures.append(figure)


func soften(group: CanvasGroup) -> void:
	add_child(group)
	for figure in _figures:
		figure.reparent(group, false)


func clear_motion() -> void:
	_arrivals.clear()
	_departures.clear()
	_show_step.fill(false)
	_idle_since.clear()
	_resuming = false
	_time = -1.0
	queue_redraw()


func present(rows: Array, reset: bool, seconds: float, selected: Variant = null) -> void:
	if not reset and rows == _rows:
		_focus_member(selected)
		return
	_rows = rows.duplicate(true)
	# Keep places reserved for absent members. Only compare two confirmed
	# snapshots from the same campaign. Opening a profile is not a return.
	var ids: Array[String] = []
	for row: Dictionary in rows:
		ids.append(str(row.hero_id))
	var palette := Company.palette(ids)
	var next: Dictionary[String, bool] = {}
	if reset or palette != _placements:
		clear_motion()
		_free.clear()
	_placements = palette
	_occupied = false
	_brace_capacity.fill(0)
	for figure in _figures:
		figure.hide()
	for row: Dictionary in rows:
		var id := str(row.hero_id)
		var i := palette[id]
		if not row.get("free") is bool:
			_arrivals.erase(i)
			_departures.erase(i)
			_idle_since.erase(i)
			_show_step[i] = false
			continue
		var available: bool = row.free
		next[id] = available
		if _free.has(id) and available != _free[id]:
			_arrivals.erase(i)
			_departures.erase(i)
			_show_step[i] = not reduced_motion
			if available:
				_arrivals[i] = seconds
				_idle_since[i] = seconds + WALK
			else:
				_departures[i] = seconds
		if not available:
			continue
		_occupied = true
		# Capacity of this worn selection, not charges remaining in a fight.
		var capacity: Variant = row.get("brace_capacity")
		if (capacity is int or capacity is float) and (capacity == 1 or capacity == 2):
			_brace_capacity[i] = int(capacity)
		var figure := _figures[i]
		figure.show_member(id,row.get("equipment",{}))
	_free = next
	queue_redraw()
	_focus_member(selected)
	_time = -1.0
	visible = not rows.is_empty()


func _focus_member(selected: Variant) -> void:
	var index := -1
	if selected is String and not selected.is_empty() and _free.get(selected,false):
		index = _placements.get(selected,-1)
	if _chosen != index:
		_chosen = index
		queue_redraw()


func _idle_phase(index: int) -> float:
	if reduced_motion:
		return 0.0
	var rate := 0.50 + index * 0.043
	# После переключения начинаем со стойки, не догоняя часы двора.
	if _resuming:
		_idle_since[index] = _time
	if _idle_since.has(index):
		return fposmod(maxf(_time - _idle_since[index], 0.0) * rate, 1.0)
	return fposmod(_time * rate + index * 0.37, 1.0)


func seek(seconds: float, sky: Vector3, fire: float) -> void:
	var sample_time := floorf(seconds * 30.0) / 30.0
	if _time == sample_time or (_time >= 0.0 and not _occupied and _departures.is_empty()):
		return
	_time = sample_time
	_sky = sky
	var light := Color("#89a4df").lerp(Color.WHITE, sky.x * (1.0 - 0.46 * sky.y))
	for i in _figures.size():
		var figure := _figures[i]
		if not figure.visible:
			continue
		var at := _place(i)
		var heading: Vector2 = DIRECTIONS[i].normalized()
		var age := _time - float(_arrivals.get(i, -10.0))
		if _show_step[i] and age < WALK:
			# identify() gives the feet a 32 px half-stride independent of size.
			var progress := smoothstep(0.0, WALK, age)
			figure.position = at - heading * 64.0 * (1.0 - progress)
			figure.pose("walk", progress, heading)
		else:
			if age >= WALK + 0.4:
				_arrivals.erase(i)
			figure.position = at
			figure.pose("idle", _idle_phase(i), heading)
		# Compare in courtyard coordinates, even in the tighter group framing.
		var distance := (transform * figure.position).distance_to(Yard.HEARTH)
		var warm := fire * (1.0 - smoothstep(104.0, 344.0, distance))
		_warmth[i] = warm
		figure.modulate = light.lerp(Color(1.23, 1.01, 0.89), warm * 0.62)
	_resuming = false
	for i: int in _departures.keys():
		if _time - _departures[i] >= TRAIL:
			_departures.erase(i)
	queue_redraw()


# Only this lane touches the upper edge of the wooden threshold. The
# forecourt uses a different transform and its steps never cross the wood.
func threshold_weight() -> float:
	if forecourt or _time < 0.0:
		return 0.0
	if _departures.has(0):
		var elapsed := _time - _departures[0]
		return smoothstep(0.0, WALK * 0.25, elapsed) * (1.0 - smoothstep(WALK * 0.25, TRAIL, elapsed))
	if _arrivals.has(0):
		var elapsed := _time - _arrivals[0]
		return smoothstep(0.0, WALK, elapsed) * (1.0 - smoothstep(WALK, WALK + 0.4, elapsed))
	return 0.0


func _draw() -> void:
	for i in _figures.size():
		var figure := _figures[i]
		if figure.visible:
			var size := figure.scale.x
			var base := figure.position
			var sun := _sky.x * (1.0 - 0.74 * _sky.y)
			if _show_step[i] and _arrivals.has(i):
				_land(i, _time - _arrivals[i])
			if i == _chosen:
				var tone := Company.TONES[i]
				draw_set_transform(base,0,Vector2(size,size*0.36))
				draw_texture_rect(Yard.GLOW,Rect2(-48,-48,96,96),false,Color(tone,0.75))
				draw_arc(Vector2.ZERO,23,0.18,PI-0.18,30,INK,3,true)
				draw_arc(Vector2.ZERO,23,0.18,PI-0.18,30,tone,1.6,true)
				draw_colored_polygon(PackedVector2Array([Vector2(-3,23),Vector2(0,17),
					Vector2(3,23),Vector2(0,29)]),tone)
				draw_set_transform(Vector2.ZERO)
			# Направление солнечной тени совпадает с кладкой даже в сумерках.
			var cast := Vector2(lerpf(-0.23,-0.54,sun),0.29)
			var warm: float = _warmth[i]
			if warm > 0.0:
				var away := (transform * base - Yard.HEARTH).normalized()
				cast = cast.lerp(away * Vector2(0.78, 0.44), warm)
				if _sky.y > 0.05:
					_glint(figure, warm * _sky.y)
			figure.cast_on(self, base, cast, 0.1 + 0.08 * sun, 0.27 * _sky.y)
			draw_set_transform(base, 0, Vector2(size, size * 0.39))
			draw_texture_rect(Yard.GLOW, Rect2(-34, -34, 68, 68), false, Color(INK, 0.55 + 0.2 * sun))
			draw_set_transform(Vector2.ZERO)
			if i == _chosen:
				# The resting blade crosses the right half of the arc. Follow
				# the ellipse outwards from the first notch on the left.
				for n in range(_brace_capacity[i]):
					var offset: Vector2 = Vector2(-7.5, -1.8) * n
					var inner: Vector2 = base + (Vector2(-8, 5.6) + offset) * size
					var outer: Vector2 = base + (Vector2(-11, 9.6) + offset) * size
					draw_line(inner, outer, INK, 4.0 * size, true)
					draw_line(inner, outer, Color("fff0c4"), 2.0 * size, true)
		elif _show_step[i] and _departures.has(i):
			_tracks(i, _time - _departures[i])


func _glint(figure: Resident, strength: float) -> void:
	if figure.blade_base()==figure.blade_tip(): return
	# Broken reflections follow the actual mirrored blade in Knight.cast_on.
	var mirror := figure.scale * Vector2(1.0, -0.62)
	var start := figure.position + mirror * figure.blade_base()
	var end := figure.position + mirror * figure.blade_tip()
	for i in 3:
		var t := 0.28 + i * 0.3
		if not reduced_motion:
			t += 0.06 * sin(_time * 4.0 + i)
		var at := start.lerp(end, t)
		var span := Vector2.RIGHT * (6 - i)
		draw_line(at - span, at + span, Color(Yard.EMBER, strength * 0.76), 2.4, true)
		draw_line(at, at + span * 0.6, Color("#ffe4a3", strength), 1.2, true)


func _land(index: int, elapsed: float) -> void:
	# Knight._foot plants the near sole halfway through the stride and
	# the far sole at its end. The water stays where the sole touched.
	var near := elapsed < WALK
	var age := (elapsed - (WALK * 0.5 if near else WALK)) / 0.4
	if age < 0.0 or age >= 1.0:
		return
	var heading := DIRECTIONS[index].normalized()
	var offset := Vector2(signf(heading.x) * 1.9, 4.7) * float(SIZES[index]) - heading * 16.0
	var at := _place(index) + (offset if near else -offset)
	# Dry grit slips back from the planted sole, not from the moving
	# centre of the figure. Fade it into the existing rain ripple.
	var dry := 1.0 - smoothstep(0.0, 0.4, _sky.y)
	if dry > 0.0:
		var dust := Company.TONES[index].lerp(Color("#dbb78a"), 0.68)
		var edge := at - heading * (7.0 + 13.0 * age)
		for side: float in [-1.0, 1.0]:
			var grit := edge + heading.orthogonal() * side * (4.0 + 6.0 * age)
			var tail := grit - heading * (5.0 - 3.0 * age)
			draw_line(grit, tail, Color(INK, dry * 0.6 * (1.0 - age)), 4.0, true)
			draw_line(grit, tail, Color(dust, dry * (1.0 - age)), 2.0, true)
	if _sky.y <= 0.05:
		return
	draw_set_transform(at, 0.0, Vector2(1.0, 0.38))
	var strength := _sky.y * (1.0 - age)
	draw_arc(Vector2.ZERO, 6 + 22 * age, 0.15, 2.73, 14, Color(INK, strength * 0.54), 4, true)
	draw_arc(Vector2.ZERO, 7 + 22 * age, 0.35, 2.54, 14, Color("#c2e9fc", strength), 2, true)
	draw_set_transform(Vector2.ZERO)


# Four prints span the same ground as one 64 px walk cycle. Sample
# from yard time so dropped frames cannot restart or bunch the steps.
static func _print_age(elapsed: float, step: int) -> float:
	var start := WALK * 0.25 * step
	return (elapsed - start) / (TRAIL - start)


func _tracks(index: int, elapsed: float) -> void:
	# Retrace this resident's path to the gate. The toe points outwards.
	var origin := _place(index)
	var heading := -DIRECTIONS[index].normalized()
	var size := float(SIZES[index]) / 1.64
	var wash := Company.TONES[index].lerp(Color("#b8e3fc"), _sky.y * 0.75)
	for j in 4:
		var age := _print_age(elapsed, j)
		if age < 0.0 or age >= 1.0:
			continue
		var side := 1.0 if j % 2 == 0 else -1.0
		var at := origin + heading * (5.0 + 17.0 * j) + heading.orthogonal() * side * 4.5
		var strength := 1.0 - smoothstep(0.08, 1.0, age)
		draw_set_transform(at, heading.angle() + side * 0.1, Vector2(size, size * 0.8))
		draw_colored_polygon(PackedVector2Array([Vector2(-1, -4), Vector2(5, -4),
				Vector2(8, -1), Vector2(6, 3), Vector2(-1, 4)]), Color(INK, 0.78 * strength))
		draw_rect(Rect2(-8, -3, 5, 6), Color(INK, 0.64 * strength))
		draw_line(Vector2(6, 3), Vector2(0, 4), Color(wash, 0.75 * strength), 1.6, true)
		if _sky.y > 0.05:
			draw_set_transform(at, 0.0, Vector2(1.0, 0.38))
			draw_arc(Vector2.ZERO, 5.0 + 17 * age, 0.1, 2.6, 12, Color(wash, _sky.y * strength), 1.6)
	draw_set_transform(Vector2.ZERO)
