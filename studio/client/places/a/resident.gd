extends "res://r02/field/knight/actor.gd"

## Место на площади определяет свет, размер и опору. Своя фигура спутника
## следует за той же точкой и носит те же вещи, что в бою главы.
const Actors := preload("res://actors/company.gd")
var companion: Node2D
var person := ""


func show_member(id: String, equipment: Dictionary) -> void:
	if person != id:
		if companion:
			remove_child(companion)
			companion.queue_free()
			companion = null
		person = id
		if id in ["2","3"]:
			companion = Actors.make(int(id))
			add_child(companion)
		queue_redraw()
	wear_snapshot(equipment)
	if companion:
		Actors.dress(companion,equipment)
	show()


func _draw() -> void:
	if not companion: super()


func pose(action: String, phase: float, facing: Vector2) -> void:
	super(action,phase,facing)
	if companion: companion.pose(action,phase,facing)


func blade_tip() -> Vector2:
	if companion: return companion.tip
	return super()


func blade_base() -> Vector2:
	if companion: return companion.handle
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
