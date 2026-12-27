extends Node2D

const Knight := preload("res://r02/field/knight/actor.gd")
const Company := preload("res://r02/insignia/company.gd")
const PLACES := [Vector2(854, 472), Vector2(765, 377), Vector2(994, 478)]
const DIRECTIONS: Array[Vector2] = [Vector2(-0.74, 0.62), Vector2(0.78, 0.62), Vector2(0.65, 0.76)]
const SIZES := [1.95, 1.48, 1.64]
const INK := Color("#121625")
var _figures: Array[Knight] = []
var _free: Dictionary[String, bool] = {}
var _rows: Array = []
var _placements: Dictionary[String, int] = {}
var _occupied := false
var _arrivals: Dictionary[int, float] = {}
var _departures: Dictionary[int, float] = {}
var _time := -1.0
var _sky := Vector3.ZERO


func _ready() -> void:
	y_sort_enabled = true
	for i in PLACES.size():
		var figure := Knight.new()
		figure.scale = Vector2.ONE * float(SIZES[i])
		figure.identify(i, i == 1)
		figure.tailored = true
		figure.hide()
		add_child(figure)
		_figures.append(figure)


func clear_motion() -> void:
	_arrivals.clear()
	_departures.clear()
	_time = -1.0
	queue_redraw()


func present(rows: Array, reset: bool, seconds: float) -> void:
	if not reset and rows == _rows:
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
	if reset:
		_free.clear()
	_placements = palette
	_occupied = false
	for figure in _figures:
		figure.hide()
	for row: Dictionary in rows:
		var id := str(row.hero_id)
		var i := palette[id]
		var available: bool = row.free
		next[id] = available
		if _free.has(id) and available != _free[id]:
			_arrivals.erase(i)
			_departures.erase(i)
			if available:
				_arrivals[i] = seconds
			else:
				_departures[i] = seconds
		if not available:
			continue
		_occupied = true
		var figure := _figures[i]
		var gear: Dictionary = row.equipment
		figure.set_blade(gear.get("wide", false))
		figure.set_gear(gear.get("chest", false), gear.get("gloves", false), gear.get("boots", false))
		figure.set_shapes(gear.get("shapes", {}))
		figure.show()
	_free = next
	_time = -1.0
	visible = not rows.is_empty()


func seek(seconds: float, sky: Vector3) -> void:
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
		figure.modulate = light
		var at: Vector2 = PLACES[i]
		var heading: Vector2 = DIRECTIONS[i].normalized()
		var age := _time - float(_arrivals.get(i, -10.0))
		if age < 1.34:
			# identify() gives the feet a 32 px half-stride independent of size.
			var progress := smoothstep(0.0, 1.34, age)
			figure.position = at - heading * 64.0 * (1.0 - progress)
			figure.pose("walk", progress, heading)
		else:
			_arrivals.erase(i)
			figure.position = at
			figure.pose("idle", fposmod(_time * (0.50 + i * 0.043) + i * 0.37, 1.0), heading)
	for i: int in _departures.keys():
		if _time - _departures[i] >= 1.8:
			_departures.erase(i)
	queue_redraw()


func _draw() -> void:
	for i in _figures.size():
		var figure := _figures[i]
		if figure.visible:
			var size := figure.scale.x
			var base := figure.position
			var sun := _sky.x * (1.0 - 0.74 * _sky.y)
			var cast := Vector2(lerpf(-0.54, 0.39, sun), 0.34)
			figure.cast_on(self, base, cast, 0.12 + 0.13 * sun, 0.27 * _sky.y)
			draw_set_transform(base, 0, Vector2(1.0, 0.39))
			draw_circle(Vector2.ZERO, 16.0 * size, Color(INK, 0.24 + 0.08 * sun), true, -1, true)
			draw_set_transform(Vector2.ZERO)
		elif _departures.has(i):
			_tracks(i, clampf((_time - _departures[i]) / 1.8, 0.0, 1.0))


func _tracks(index: int, age: float) -> void:
	# A fading footprint, never a busy hero standing in the courtyard.
	var origin: Vector2 = PLACES[index]
	for j in 4:
		var at := origin + Vector2(11 * j, 9 * j - 7 * (j % 2))
		var strength := maxf(0.0, 1.0 - age * (1.55 - 0.18 * j))
		draw_set_transform(at, 0.35, Vector2(1.0, 0.52))
		draw_rect(Rect2(-6, -4, 9, 8), Color(INK, 0.65 * strength))
		draw_rect(Rect2(-11, -4, 3, 8), Color(INK, 0.53 * strength))
		draw_arc(Vector2.ZERO, 4.0 + 16 * age, 0, PI, 12,
				Color(0.72, 0.84, 0.88, _sky.y * strength), 1.4)
	draw_set_transform(Vector2.ZERO)
