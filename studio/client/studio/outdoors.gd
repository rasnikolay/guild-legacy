extends Node2D
## Небо общее для открытых мест. Часы движения жителей нужны только двору.

const Daylight := preload("daylight.gd")
const SkyLayer := preload("sky_layer.gd")
const Weather := Daylight.Weather
const SPAN := 6.4
const LINE := Vector2(0.986, 0.167)
const Geometry := preload("res://studio/desktop/yard/geometry.gd")
const Parallax := preload("res://studio/desktop/yard/parallax.gd")
const SceneryParallax := preload("res://studio/desktop/scenery_parallax.gd")
const PIVOT := Vector2(990, 475)
const YARD_SCALE := 1.45
const FIGURE_SCALE := 0.26
var _has_snapshot := false
var _has_roster := false
var _two_groups := false
var home := true
var location := 0
var sky := Daylight.new()
var weather: int:
	get: return sky.weather
var seconds := 0.0
var _mix := 0.0
var painted_yard := Geometry.PAINTED
var _warehouse: Node2D
var _parallax: Parallax
var _terrace := SceneryParallax.new()
var _terrace_frame := Vector2.ZERO
var _terrace_rest := Vector2.ZERO
var _parallax_place := -1
var _home_ui: CanvasItem
var parallax_enabled: bool = false:
	set(value):
		if value != parallax_enabled:
			parallax_enabled = value
			_sync_parallax()


func _ready() -> void:
	set_process_input(false)
	if painted_yard and home:
		_parallax = $Yard.install($A)
		# В настройках скрывают только Home. В отдельной учебной сцене
		# этого слоя может не быть.
		_home_ui = get_node_or_null("../Home") as CanvasItem
		if _home_ui:
			_home_ui.visibility_changed.connect(_sync_parallax)
		var air := SkyLayer.new(SkyLayer.View.YARD)
		air.parallax = _parallax
		$A.add_child(air)
		air.set_sky(sky)
		var terrace := SkyLayer.new(SkyLayer.View.TERRACE)
		$B.add_child(terrace)
		$B.move_child(terrace, 1)
		terrace.set_sky(sky)
		$B.visibility_changed.connect(_sync_parallax)
		# Рост у ближней стены около 40 единиц, как у кузнеца. Масштаб
		# общий для походки, теней, отражений и следов на мостовой.
		$Residents.scale = Vector2.ONE * FIGURE_SCALE
		$Residents.soften(preload("res://studio/desktop/yard/courtyard.gd").SoftLayer.new())
		$Actors/Hero.scale *= FIGURE_SCALE
	else:
		_warehouse = preload("res://studio/desktop/warehouse.gd").new()
		$Yard.add_child(_warehouse)
	visibility_changed.connect(_clear_hidden_motion)
	set_time(0.0)


func _clear_hidden_motion() -> void:
	_sync_parallax()
	if is_inside_tree() and not is_visible_in_tree() and _has_snapshot:
		$Residents.clear_motion()


func set_parallax(enabled: bool) -> void:
	parallax_enabled = enabled


func _sync_parallax(reset := false) -> void:
	if not _parallax:
		return
	var allowed: bool = parallax_enabled and not sky.reduced and is_visible_in_tree() \
			and home and painted_yard and (location == 0 or $B.is_visible_in_tree()) \
			and (not _home_ui or _home_ui.is_visible_in_tree())
	var active: int = location if allowed and _mix == float(location) else -1
	if not reset and active == _parallax_place and (allowed or _terrace.shift == Vector2.ZERO):
		return
	_parallax_place = active
	set_process_input(active >= 0)
	_parallax.reset()
	_terrace_frame = Vector2.ZERO
	# При уходе с террасы гасим сдвиг вместе с видом. В меню, при
	# скрытии и при снятии флага сразу возвращаем исходный рисунок.
	if allowed and not reset and _mix != float(location) and $B.visible:
		_terrace.center()
	else:
		_terrace.reset()
	if active == 0 and transform != Transform2D.IDENTITY:
		_parallax.frame_yard(transform)
	elif active == 1:
		_frame_terrace()


func _frame_terrace() -> void:
	var frame := get_viewport_rect().size
	var focus := transform.affine_inverse() * (frame * 0.5)
	if _terrace_frame != frame:
		_terrace_frame = frame
		_terrace_rest = focus
		_terrace.reset()
	_terrace.fit($B, $B/Distance.material, Geometry.FRAME, Vector2(12, 4))
	_terrace.pan(focus - _terrace_rest)


func _input(event: InputEvent) -> void:
	# Перетаскивание двигает камеру через Home. События остаются у игры.
	if not event is InputEventMouseMotion or event.button_mask != 0:
		return
	if _parallax_place == 0:
		_parallax.point(event.position, transform)
	elif _parallax_place == 1:
		if _terrace_frame != get_viewport_rect().size:
			_frame_terrace()
		_terrace.point(event.position / _terrace_frame)


func set_reduced_motion(reduced: bool) -> void:
	if sky.reduced == reduced and $Residents.reduced_motion == reduced: return
	sky.reduced = reduced
	$Residents.reduced_motion = reduced
	_sync_parallax()
	_apply()


func present_home(snapshot: Dictionary, reset := false) -> void:
	if reset:
		seconds = 0.0
	if reset or not is_visible_in_tree():
		_mix = float(location)
	sky.reduced = snapshot.get("reduced_motion", false) == true
	_sync_parallax(reset)
	_has_snapshot = true
	set_gear(snapshot.get("equipment", {}))
	var yard: Dictionary = snapshot.get("yard", {})
	var roster: Array = yard.get("heroes", [])
	_has_roster = not roster.is_empty()
	var focus = snapshot.get("focus")
	var plan = focus.get("distribution") if focus is Dictionary else null
	_two_groups = plan is Dictionary and plan.get("groups") is Array and plan.groups.size() == 2
	_frame_residents()
	$Residents.reduced_motion = sky.reduced
	$Residents.present(roster, reset, seconds, snapshot.get("hero_id"))
	$Yard.set_briefing(snapshot.get("briefing"))
	$Yard.workshop = yard.get("workshop", false) == true
	$Yard.infirmary = yard.get("infirmary", false) == true
	$Yard.configure(snapshot.get("forge", false), yard.get("training", false),
			yard.get("guild_drill", false), _founder_role(snapshot))
	_apply()


static func _founder_role(snapshot: Dictionary) -> String:
	var founder: Variant = snapshot.get("founder_id")
	if not founder is String or founder.is_empty() or not snapshot.get("heroes") is Array:
		return ""
	for hero in snapshot.heroes:
		if hero is Dictionary and hero.get("id") == founder:
			var role: Variant = hero.get("role")
			if role is Dictionary and role.get("id") is String:
				return role.id
			return ""
	return ""


func set_gear(gear: Dictionary) -> void:
	$Actors/Hero.set_blade(gear.get("wide", false))
	$Actors/Hero.set_gear(gear.get("chest", false), gear.get("gloves", false),
			gear.get("boots", false))
	$Actors/Hero.set_shapes(gear.get("shapes", {}))


static func yard_transform(factor: float, frame := Geometry.FRAME) -> Transform2D:
	# Масштаб равномерен по обеим осям. При 80% рисунок превышает
	# размер окна минимум на 16%, оставляя запас хода со всех сторон.
	var ratio := frame / Geometry.FRAME
	var framing := clampf(factor, 0.8, 2.0) * YARD_SCALE * maxf(ratio.x, ratio.y)
	var origin := PIVOT * (ratio - Vector2.ONE * framing)
	return Transform2D(0.0, Vector2.ONE * framing, 0.0, origin)


func set_zoom(factor: float) -> void:
	frame_yard(yard_transform(factor))


func frame_yard(view: Transform2D) -> void:
	transform = view
	if _parallax_place == 0:
		_parallax.frame_yard(view)
	elif _parallax_place == 1:
		_frame_terrace()
	$A.frame_haze(scale.x, PIVOT)
	_frame_residents()


func _frame_residents() -> void:
	if painted_yard:
		return
	# The two contribution rows cover the usual standing places through
	# y=428. Stage the company below them, including the first walking pose.
	$Residents.forecourt = _two_groups
	if not _two_groups:
		$Residents.transform = Transform2D.IDENTITY
		return
	var zoom := scale.x
	var close := inverse_lerp(1.0, 2.5, zoom)
	var unit := lerpf(0.63, 0.74, close)
	var center := Vector2(933, lerpf(578.0, 598.0, close))
	$Residents.scale = Vector2.ONE * (unit / zoom)
	$Residents.position = (center - position) / zoom


func rainfall() -> float:
	return sky.conditions.y


func set_weather(mode: int) -> void:
	sky.set_weather(mode)


func set_place(index: int, direct := false) -> void:
	location = clampi(index, 0, 1)
	if direct:
		_mix = float(location)
		_apply()
	_sync_parallax()


func advance(delta: float) -> void:
	sky.advance(delta)
	if not is_visible_in_tree():
		return
	seconds += delta
	if _mix != float(location):
		_mix = move_toward(_mix, float(location), delta * 2.8)
		if _mix == float(location):
			_sync_parallax()
	if _parallax_place == 0:
		_parallax.advance(delta)
	elif _parallax_place == 1 or _terrace.shift != Vector2.ZERO:
		_terrace.advance(delta)
	_apply()


func set_time(t: float) -> void:
	seconds = maxf(0.0, t)
	sky.seek(seconds)
	_mix = float(location)
	_sync_parallax()
	_apply()


func _apply() -> void:
	var light := sky.conditions
	$B.modulate.a = smoothstep(0.0, 1.0, _mix)
	$Rain.set_surface($B.modulate.a, painted_yard and home)
	$A.visible = _mix < 1.0
	$Yard.visible = home and $A.visible
	if $Yard.visible:
		$Yard.set_daylight(sky)
		if _warehouse:
			_warehouse.modulate = Color("7488a8").lerp(Color.WHITE, light.x * (1.0 - 0.48 * light.y))
	$B.visible = _mix > 0.0
	for layer in [$A, $B, $Sun]:
		if layer.visible:
			layer.set_environment(sky.motion, light.x, light.y, light.z)
	if $B.visible:
		$B.set_temperature(sky.temperature)
	$Rain.set_environment(sky.motion, light.x, 0.0 if sky.reduced else light.y, light.z)
	if painted_yard and $Yard.visible:
		$A/Depth.modulate = sky.tint
		# Оставляем мокрый блеск на камне и в паузе после последней капли.
		$A/Wet.modulate.a = maxf($A/Wet.modulate.a, 0.41 * sky.wetness)
	$Actors/B.visible = not home
	$Actors/C.visible = not home
	$Residents.visible = home and _has_roster
	$Actors/Hero.visible = not home or not _has_snapshot
	if home and _has_snapshot:
		if $Residents.visible:
			$Residents.seek(seconds, light, $Yard.firelight() * (1.0 - $B.modulate.a) if $Yard.visible else 0.0)
		$Yard.threshold_weight = $Residents.threshold_weight() if $Residents.visible else 0.0
	elif home:
		$Actors/Hero.contact_adjustment = 0.0
		$Actors/Hero.brace = 0.0
		$Actors/Hero.position = Vector2(854, 472)
		$Actors/Hero.pose("idle", fposmod(seconds * 0.55, 1.0), Vector2(-0.74, 0.62))
	else:
		_rehearse(fposmod(seconds, SPAN))


func _rehearse(t: float) -> void:
	# Фазы подготовки заканчиваются точно на первом кадре контакта.
	var hero = $Actors/Hero
	var partner = $Actors/B
	var guard = $Actors/C
	var approach := smoothstep(0.25, 1.72, t)
	var retreat := smoothstep(4.44, 6.14, t)
	var walk := approach - retreat
	var hit := sin(PI * smoothstep(2.12, 2.49, t))
	var reply := sin(PI * smoothstep(3.62, 4.04, t))
	var travel := -LINE * 40.0
	var shift := smoothstep(3.22, 3.62, t) - smoothstep(3.8, 4.3, t)
	# Ближняя стопа начинает шаг вперёд и завершает шаг назад.
	var near_step := smoothstep(3.22, 3.42, t) - smoothstep(4.05, 4.3, t)
	var far_step := smoothstep(3.42, 3.62, t) - smoothstep(3.8, 4.05, t)
	hero.contact_adjustment = -0.15
	hero.brace = smoothstep(3.22, 3.56, t) - smoothstep(3.65, 4.1, t)
	guard.contact_offset = Vector2(-5.5, -26)
	hero.position = Vector2(356, 416) + LINE * (204.0 * walk - 16.0 * reply)
	guard.position = Vector2(878, 503) - LINE * (146.0 * walk - 16.0 * hit) + travel * shift
	guard.set_footwork(travel / guard.scale, shift, near_step, far_step)
	partner.position = Vector2(361, 527) + Vector2(60, -8) * walk
	partner.pose("idle", fposmod(t * 0.46875, 1.0), Vector2(0.86, -0.5))
	guard.set_guard(t < 2.12 or t >= 4.44)
	var idle := fposmod(t * 0.625, 1.0)
	if (t >= 0.25 and t < 1.72) or (t >= 4.44 and t < 6.14):
		hero.pose("walk", fposmod(walk * 3.0, 1.0), LINE)
		guard.pose("walk", fposmod(walk * 2.0, 1.0), -LINE)
	elif t >= 1.72 and t < 2.12:
		hero.pose("windup", (t - 1.72) / 0.4, LINE)
		guard.pose("idle", idle, -LINE)
	elif t >= 2.12 and t < 2.58:
		hero.pose("strike", (t - 2.12) / 0.46, LINE)
		guard.pose("hit", (t - 2.12) / 0.46, -LINE)
	elif t >= 3.22 and t < 3.62:
		hero.pose("idle", idle, LINE)
		guard.pose("windup", (t - 3.22) / 0.4, -LINE)
	elif t >= 3.62 and t < 4.1:
		guard.pose("strike", (t - 3.62) / 0.48, -LINE)
		hero.pose("hit", (t - 3.62) / 0.48, LINE)
	else:
		hero.pose("idle", idle, LINE)
		guard.pose("idle", idle, -LINE)
