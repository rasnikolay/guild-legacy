extends RefCounted

## Отдельные детали в wolf.svg. Все координаты в единицах viewBox.
## Поза полностью восстанавливается по событию и его фазе, включая паузу.
const IMAGE := preload("wolf.svg")
const RESOLUTION := 6.0
const SCALE := 0.77
const FAR := Color("778396")
const BODY := Rect2(0,0,100,72)
const HEAD := Rect2(100,0,72,72)
const TAIL := Rect2(172,0,80,54)
const SHOULDER := Rect2(0,72,44,50)
const FOREARM := Rect2(44,72,28,50)
const THIGH := Rect2(72,72,40,50)
const SHIN := Rect2(112,72,30,50)
const HOCK := Rect2(142,72,28,50)
const PAW := Rect2(170,72,32,40)
const JAW := Rect2(202,72,62,40)


static func _part(node: Node2D, cell: Rect2, pivot: Vector2, at: Vector2, angle: float, tint := Color.WHITE) -> void:
	node.draw_set_transform((at - Vector2(6,0)) * SCALE, angle, Vector2.ONE * SCALE)
	node.draw_texture_rect_region(IMAGE,Rect2(-pivot,cell.size),
			Rect2(cell.position * RESOLUTION, cell.size * RESOLUTION),tint)


# Пересечение двух дуг даёт положение сустава при фиксированной лапе.
# Передний локоть смотрит назад, колено задней лапы сгибается вперёд.
static func joint(a: Vector2, b: Vector2, upper: float, lower: float, side: float) -> Vector2:
	var d := a.distance_to(b)
	var axis := a.direction_to(b)
	if d < 0.01: return a + Vector2(upper * side,0)
	var along := clampf((upper*upper - lower*lower + d*d) / (2*d), -upper, upper)
	return a + axis * along + axis.orthogonal() * side * sqrt(maxf(0,upper*upper - along*along))


static func _front(node: Node2D, shoulder: Vector2, paw: Vector2, tint: Color) -> void:
	var elbow := joint(shoulder,paw,22,23,1)
	_part(node,FOREARM,Vector2(13,19),elbow,Vector2.DOWN.angle_to(paw-elbow),tint)
	_part(node,SHOULDER,Vector2(22,19),shoulder,Vector2.DOWN.angle_to(elbow-shoulder),tint)
	_part(node,PAW,Vector2(18,21),paw,0,tint)


static func _hind(node: Node2D, hip: Vector2, paw: Vector2, tint: Color, fallen: float) -> void:
	var heel := paw + Vector2(7+5*fallen,-12+6*fallen)
	var knee := joint(hip,heel,23,19,-1)
	_part(node,HOCK,Vector2(13,19),heel,Vector2.DOWN.angle_to(paw-heel),tint)
	_part(node,SHIN,Vector2(15,19),knee,Vector2.DOWN.angle_to(heel-knee),tint)
	_part(node,THIGH,Vector2(20,19),hip,Vector2.DOWN.angle_to(knee-hip),tint)
	_part(node,PAW,Vector2(18,21),paw,0,tint)


static func paint(node: Node2D, action: String, phase: float) -> void:
	var breath := sin(phase*TAU) if action=="idle" else 0.0
	var lunge := smoothstep(0.35,1.0,phase) if action=="windup" else 0.0
	var lift := sin(PI*phase) if action=="windup" else 0.0
	if action=="strike":
		lunge=1.0-smoothstep(0.05,0.86,phase)
		lift=sin(PI*phase)
	var recoil := sin(PI*phase) if action=="hit" else 0.0
	var fall := smoothstep(0,0.96,phase) if action=="fall" else 0.0
	var center := Vector2(-4*lunge+6*recoil+6*fall,-46+1.25*breath+4*lift+2*recoil+27*fall)
	var pitch := -0.07*lift+0.07*recoil-0.09*fall
	var shoulder := center+Vector2(-24,1).rotated(pitch)
	var hip := center+Vector2(25,2).rotated(pitch)
	var tail := center+Vector2(33,-5).rotated(pitch)
	var head := center+Vector2(-37-7*lunge+4*recoil,-6+0.7*breath+6*lift+5*fall).rotated(pitch)
	var tilt := 0.035*breath-0.14*lunge+0.23*recoil+0.06*fall
	var jaw := head+Vector2(-10,6).rotated(tilt)
	_part(node,TAIL,Vector2(12,21),tail,0.25+0.13*breath-0.37*lunge+0.08*recoil-0.34*fall)
	_hind(node,hip+Vector2(-5,1),Vector2(20+11*lunge,-7-5*lift),FAR,fall)
	_front(node,shoulder+Vector2(5,2),Vector2(-13-12*lunge+4*fall,-6-7*lift),FAR)
	_part(node,BODY,Vector2(50,36),center,pitch)
	_hind(node,hip,Vector2(35+8*lunge+10*fall,-4-4*lift),Color.WHITE,fall)
	_front(node,shoulder,Vector2(-34-10*lunge-12*fall,-4-3*lift),Color.WHITE)
	_part(node,JAW,Vector2(29,22),jaw,tilt-0.04-0.33*lunge-0.12*recoil)
	_part(node,HEAD,Vector2(45,43),head,tilt)
	if fall>0.8:
		node.draw_line(Vector2(-22,-7),Vector2(-14,-8),Color("#1a2936"),5,true)
	node.draw_set_transform(Vector2.ZERO)
