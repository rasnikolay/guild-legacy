extends Node2D

const Air := preload("scenery/air.gd")
const Trail := preload("trail.gd")
const Panorama := preload("panorama.gd")
const FRAME_TIME := 1.0 / 30.0
var place := -1
var seconds := 0.0
var reduced := false
var _elapsed := 0.0
var _sky := Node2D.new()
var _edge := Node2D.new()
var _road := Node2D.new()
var _feet := Node2D.new()
var _material: ShaderMaterial
var _frame := Rect2()
var _extent := Vector2.ZERO
var _look := Vector2.ZERO
var _trail: Trail
var _passed := 0
var _goal := -1
var _company: Node2D


func _init() -> void:
	hide()
	for layer in [_sky, _edge, _road, _feet]:
		add_child(layer)
	_sky.draw.connect(_draw_sky)
	_edge.draw.connect(_draw_edge)
	_road.draw.connect(_draw_road)
	_feet.draw.connect(_draw_feet)


func frame(index: int, extent: Vector2, rect: Rect2, surface: ShaderMaterial, still: bool) -> void:
	if place != index or still != reduced:
		seconds = 0.0
	place = index
	reduced = still
	_material = surface
	_frame = rect
	_extent = extent
	_sky.scale = rect.size / Panorama.LOGICAL
	_edge.scale = _sky.scale
	_road.scale = extent / Panorama.LOGICAL
	_look = Vector2.INF
	look(Vector2.ZERO)
	show()
	seek(seconds)


func mark(trail: Trail, passed: int, goal: int, company: Node2D) -> void:
	_trail = trail
	_passed = passed
	_goal = goal
	_company = company
	_road.queue_redraw()
	_feet.queue_redraw()


func walk() -> void:
	_feet.queue_redraw()


func look(shift: Vector2) -> void:
	if shift == _look: return
	_look = shift
	_sky.position = _frame.position + shift * _extent * 0.74
	_edge.position = _frame.position - shift * _extent * 0.72


# Нет собственного _process. Часы идут только по приглашению видимой страницы.
func advance(delta: float) -> void:
	if reduced or not is_visible_in_tree() or delta <= 0.0: return
	_elapsed += minf(delta,0.10)
	if _elapsed >= FRAME_TIME:
		seek(seconds + _elapsed)


func seek(time: float) -> void:
	seconds = 0.0 if reduced else maxf(0.0,time)
	_elapsed = 0.0
	if place < 0: return
	if _material:
		var source: Vector2 = Air.SOURCES[place] / Panorama.LOGICAL
		_material.set_shader_parameter(&"climate",Vector4(place/4,seconds,source.x,source.y))
	_sky.queue_redraw()
	_edge.queue_redraw()


func _draw_sky() -> void:
	var back: bool = _trail != null and _trail.stops[-1].x < _trail.stops[0].x
	Air.sky(_sky,place,seconds,reduced,back)


func _draw_edge() -> void:
	Air.edge(_edge,place,seconds,reduced)


func _draw_road() -> void:
	if not _trail: return
	# Следуем длине дуги, в том числе там, где дорога меняет направление.
	# Отпечатки заканчиваются у последней действительно достигнутой метки.
	var end := mini(_passed,_trail.stops.size()-1)
	for i in end:
		var start := _trail.distances[i]
		var span := _trail.distances[i+1]-start
		var steps := maxi(0,floori((span-52.0)/13.0))
		for j in steps:
			var d := start + span*0.5 + (j-(steps-1)*0.5)*13.0
			var along := (_trail.curve.sample_baked(d+1)-_trail.curve.sample_baked(d-1)).normalized()
			var across := along.orthogonal()
			var p := _trail.curve.sample_baked(d) + across*(2.5 if j%2==0 else -2.5)
			_road.draw_line(p-along*2.7,p+along*2.7,Color("211d1bb3"),3.6,true)
			_road.draw_line(p-along*2.5+across,p+along*2.5+across,Color("fbe3adac"),1.4,true)
	if _goal >= 0 and _goal < _trail.stops.size():
		Air.pool(_road,_trail.stops[_goal],Vector2(70,46),Color("ffd47168"))


func _draw_feet() -> void:
	if not _company: return
	for actor: Node2D in _company.get_children():
		var p := actor.position
		var s := actor.scale.abs()
		Air.pool(_feet,p-Vector2(0,30)*s,Vector2(51,67)*s,Color("0615258c"))
		Air.pool(_feet,p+Vector2(3,1)*s,Vector2(31,9)*s,Color("130f1cd1"))
