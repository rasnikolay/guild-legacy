extends Control

signal observed_actor_changed(actor_id: int)

# Local observation only. Actor 0 is a valid member, including in a solo fight.
const Fighter := preload("res://r02/field/fighter.gd")
const Contact := preload("res://r02/field/contact.gd")
const Company := preload("res://r02/insignia/company.gd")
const Role := preload("res://r02/insignia/role.gd")
const BADGE := Rect2(-72, -90, 30, 30)
const INK := Color("#121625")
const DANGER := Color("#ff9063")

var _members: Dictionary[int, Fighter]
var _targets: Dictionary[int, Fighter]
var _actors: Node2D
var _contacts: Node2D
var _windups: Array = []
var _actor := -1
var _faint := Node2D.new()
var _badge := Role.new()
var _roles: Dictionary[int, String] = {}


func bind(stage: Node2D, actors: Node2D, contacts: Node2D,
		members: Dictionary[int, Fighter], targets: Dictionary[int, Fighter]) -> void:
	_members = members
	_targets = targets
	_actors = actors
	_contacts = contacts
	hide()
	stage.add_child(self)
	stage.move_child(self, actors.get_index())
	size = Vector2(1280, 720)
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	focus_mode = FOCUS_ALL
	tooltip_text = "Наблюдать за героем · Стрелки — сменить · Повторный щелчок — весь отряд"
	focus_entered.connect(_enter, CONNECT_DEFERRED)
	focus_exited.connect(_select.bind(-1))
	add_child(_faint)
	_faint.modulate.a = 0.32
	_faint.draw.connect(_draw_faint)
	add_child(_badge)
	_badge.size = BADGE.size


func reset() -> void:
	_windups = []
	_roles.clear()
	_select(-1)
	hide()


func present(view: Dictionary) -> void:
	if view.finished or not view.has("heroes"):
		reset()
		return
	_windups = view.get("windups", [])
	_roles.clear()
	for row: Dictionary in view.heroes:
		var id := int(row.actor_id)
		if _members.has(id) and _members[id].hero_id == row.get("hero_id"):
			_roles[id] = Role.from_build(row)
	show()
	if _actor >= 0:
		if not _roles.has(_actor) or _members[_actor].down:
			_select(-1)
			release_focus()
		else:
			_refresh()


func _pick(point: Vector2) -> int:
	var found := -1
	var hand := -1
	var nearest := 14.0
	for id: int in _members:
		var hero := _members[id]
		if hero.down or not _roles.has(id):
			continue
		# Include the torso above the footprint used for ground interaction.
		var enlarged: bool = (_members.size() == 1 and hero.slot in [0, 1]
				and is_equal_approx(hero._model.scale.y, 1.76))
		var height := 115 if enlarged else 79
		var torso := Rect2(hero.position - Vector2(26, height), Vector2(52, height + 1))
		if hero.contains_point(point) or torso.has_point(point):
			if found < 0 or hero.position.y >= _members[found].position.y:
				found = id
		# Prefer a visible body over a neighbouring grip. Never pick by blade tip.
		var grip: Vector2 = hero.position + hero._model.transform * hero._model.blade_base()
		var distance := point.distance_to(grip)
		if distance < nearest:
			nearest = distance
			hand = id
	if found >= 0:
		return found
	if _badge.visible and _badge.get_rect().has_point(point):
		return _actor
	return hand


func _has_point(point: Vector2) -> bool:
	return _pick(point) >= 0


func _enter() -> void:
	# После GUI-события щелчок уже выбрал фигуру. Для Tab берём первую.
	if has_focus() and _actor < 0:
		_move(1)


func _move(direction: int) -> void:
	var ids: Array[int] = []
	for id: int in _members:
		if _roles.has(id) and not _members[id].down:
			ids.append(id)
	if ids.is_empty():
		return
	ids.sort_custom(func(a: int, b: int) -> bool: return _members[a].slot < _members[b].slot)
	var index := ids.find(_actor)
	if index < 0:
		index = -1 if direction > 0 else 0
	_select(ids[posmod(index + direction, ids.size())])


func _direction(event: InputEvent) -> int:
	if not event is InputEventKey or not event.pressed or event.echo:
		return 0
	if event.ctrl_pressed or event.meta_pressed or event.alt_pressed or event.shift_pressed:
		return 0
	match event.keycode:
		KEY_LEFT, KEY_UP: return -1
		KEY_RIGHT, KEY_DOWN: return 1
	return 0


func _unhandled_key_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or get_viewport().gui_get_focus_owner() != null:
		return
	var direction := _direction(event)
	if direction == 0:
		return
	grab_focus()
	if not has_focus():
		return
	_move(direction)
	get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var id := _pick(event.position)
		if id == _actor:
			release_focus()
		else:
			_select(id)
		accept_event()
	elif has_focus():
		var direction := _direction(event)
		if direction != 0:
			_move(direction)
			accept_event()


func _select(id: int) -> void:
	if id >= 0 and (not _roles.has(id) or not _members.has(id) or _members[id].down):
		return
	if id == _actor:
		return
	_actor = id
	_refresh()
	_actors.queue_redraw()
	observed_actor_changed.emit(id)


func muted(hit: Contact) -> bool:
	if _actor >= 0 and hit.school != null and hit.school._action > 0:
		if hit.school._cover > 0 and hit.school._source == _actor:
			return false
		if (hit.school._action == hit.action_id and hit.school._source == hit.actor_id
				and _actor in hit.school._ids):
			return false
	return (_actor >= 0 and hit.actor_id != _actor and hit.victim_id != _actor
			and hit.guardian != _actor and hit.second_patient != _actor)


func _refresh() -> void:
	var role: String = _roles.get(_actor, "")
	if _badge._id != role:
		_badge.present(role)
	if _badge.visible:
		_badge.position = _members[_actor].position + BADGE.position
	for hit: Contact in _contacts.get_children():
		hit.self_modulate.a = 0.5 if muted(hit) else 1.0
	_faint.queue_redraw()
	queue_redraw()


func _draw_faint() -> void:
	if _actor >= 0:
		for hit: Contact in _contacts.get_children():
			if muted(hit):
				hit.paint_below(_faint)


func _draw() -> void:
	if _actor < 0 or not _members.has(_actor):
		return
	var hero := _members[_actor]
	var tone := Company.TONES[hero.emblem]
	# Broken oval below the feet leaves both the figure and vitals clear.
	draw_set_transform(hero.position, 0.0, Vector2(1.0, 0.36))
	for angle: float in [0.0, PI]:
		draw_arc(Vector2.ZERO, 44, angle - 1.33, angle + 1.33, 24, INK, 9.0, true)
		draw_arc(Vector2.ZERO, 44, angle - 1.33, angle + 1.33, 24, tone, 4.0, true)
	draw_set_transform(Vector2.ZERO)
	# Carry the personal colour behind the role without stamping a second
	# emblem next to the identical mark beside HP on older snapshots.
	if _badge.visible:
		var pin := _badge.get_rect().get_center()
		var ribbon := PackedVector2Array([pin + Vector2(-10,4), pin + Vector2(10,4),
				pin + Vector2(9,25), pin + Vector2(0,19), pin + Vector2(-9,25)])
		draw_colored_polygon(ribbon,INK)
		draw_polyline(PackedVector2Array([pin + Vector2(-7,13),pin + Vector2(-7,21),
				pin + Vector2(0,16),pin + Vector2(7,21),pin + Vector2(7,13)]),tone,2.4,true)
	elif hero.slot < 0:
		Company.stamp(self, hero.position + Vector2(-54, 0), hero.emblem, 9)
	for windup: Dictionary in _windups:
		var source := int(windup.get("actor_id", -1))
		if source == _actor and windup.get("attack") != "mend":
			for victim in windup.get("victim_ids", []):
				_mark(int(victim), tone, 1)
		elif _targets.has(source) and (int(windup.get("victim_id", -1)) == _actor
				or _actor in windup.get("victim_ids", [])):
			_mark(source, DANGER, -1)


func _mark(id: int, tint: Color, direction: int) -> void:
	if not _targets.has(id) or _targets[id].down:
		return
	var tip := _targets[id].position + Vector2(-42 * direction, 0)
	var base := tip - Vector2(9 * direction, 0)
	var wedge := PackedVector2Array([base + Vector2.UP * 7, tip, base + Vector2.DOWN * 7])
	draw_polyline(wedge, INK, 6.0, true)
	draw_polyline(wedge, tint, 3.0, true)
