extends "res://r02/field/knight/actor.gd"

## Место на площади определяет свет, размер и опору. Своя фигура спутника
## следует за той же точкой и носит те же вещи, что в бою главы.
const Actors := preload("res://actors/company.gd")
var companion: Node2D
var _landing: Node2D
var person := ""


# У походки спутников конец цикла — полный размах, а не стойка.
# На последнем полушаге убираем мах рук и переносим каждую стопу
# в её собственную точку покоя. Рисунок, экипировка и суставы те же.
class LastStep:
	static func settle(m: Actors.Hood.Motion, phase: float) -> Actors.Hood.Motion:
		var weight := 1.0 - smoothstep(0.5, 1.0, phase)
		m.step *= weight
		m.lift *= weight
		return m


class HoodLanding extends Actors.Hood:
	func _motion() -> Motion:
		return LastStep.settle(super(), _phase)

	func _leg(hips: Vector2, limb: float, m: Motion, side: float) -> void:
		var swing := m.step
		m.step -= (4.5 / 10.0) * smoothstep(0.5, 1.0, _phase)
		super(hips, limb, m, side)
		m.step = swing


class CopperLanding extends Actors.Copper:
	func _motion() -> Motion:
		return LastStep.settle(super(), _phase)

	func _leg(hips: Vector2, limb: float, m: Motion, side: float) -> void:
		var swing := m.step
		m.step -= side * (9.0 / 12.0) * smoothstep(0.5, 1.0, _phase)
		super(hips, limb, m, side)
		m.step = swing


func show_member(id: String, equipment: Dictionary) -> void:
	if person != id:
		if companion:
			remove_child(companion)
			companion.queue_free()
			companion = null
			remove_child(_landing)
			_landing.queue_free()
			_landing = null
		person = id
		if id in ["2","3"]:
			companion = Actors.make(int(id))
			add_child(companion)
			_landing = HoodLanding.new() if id == "2" else CopperLanding.new()
			_landing.hide()
			add_child(_landing)
		queue_redraw()
	wear_snapshot(equipment)
	if companion:
		Actors.dress(companion,equipment)
		Actors.dress(_landing,equipment)
	show()


func _draw() -> void:
	if not companion: super()


func pose(action: String, phase: float, facing: Vector2) -> void:
	super(action,phase,facing)
	if companion:
		var settling := action == "walk" and phase > 0.5
		if settling != _landing.visible:
			# До первой перерисовки оставляем отражение последнего видимого клинка.
			var previous := _visible_model()
			_landing.visible = settling
			companion.visible = not settling
			var next := _visible_model()
			next.handle = previous.handle
			next.tip = previous.tip
		_visible_model().pose(action,phase,facing)


func _visible_model() -> Node2D:
	return _landing if _landing.visible else companion


func blade_tip() -> Vector2:
	if companion: return _visible_model().tip
	return super()


func blade_base() -> Vector2:
	if companion: return _visible_model().handle
	return super()


func cast_on(layer: CanvasItem, at: Vector2, shear: Vector2, density: float, wet: float) -> void:
	if not companion:
		super(layer,at,shear,density,wet)
		return
	var unit := scale.x
	var projection := Transform2D(Vector2.RIGHT*unit,-shear*unit,at)
	var ink := Color(0.044,0.033,0.067,density)
	var heavy := person=="3"
	var head := Vector2(3,-51 if heavy else -59)
	var shoulder := head*0.72
	layer.draw_line(at,projection*shoulder,ink,(24 if heavy else 17)*unit,true)
	layer.draw_circle(projection*head,unit*(13 if heavy else 11),ink,true,-1,true)
	var grip := blade_base()
	var tip := blade_tip()
	if grip == Vector2.ZERO: return
	layer.draw_line(projection*shoulder,projection*grip,ink,6*unit,true)
	if tip==grip: return
	layer.draw_line(projection*grip,projection*tip,ink,3*unit,true)
	if wet>0.0:
		var mirror := Transform2D(Vector2.RIGHT*unit,Vector2(0,-0.62*unit),at)
		var sheen := Color(0.63,0.75,0.86,wet)
		layer.draw_line(mirror*grip,mirror*grip.lerp(tip,0.48),sheen,3.2*unit,true)
		layer.draw_line(mirror*grip.lerp(tip,0.57),mirror*tip,sheen,1.7*unit,true)
