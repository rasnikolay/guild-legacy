extends "res://features/actors/actor.gd"

# Одна система поз для портрета на карте и противника в записи арены.
const Wolf := preload("wolf.gd")
const PLATES := ["945337","227784","63475b","6875a7","4975a5"]
const GLOW := ["ffd476","89ffde","ff8548","fff4a8","a3fcff"]
const DARK := Color("111929")
var region := 0
var art := 1
var shield := false
var tone := Color.WHITE
var rim := Color.WHITE
var glow := Color.WHITE

func dress(stage: int, shape: int, armored: bool) -> void:
	region=(stage-1)/40
	texture_filter=TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	art=shape
	shield=armored
	tone=Color(PLATES[region]).lightened(0.08*(shape%3))
	glow=Color(GLOW[region])
	rim=glow.lerp(Color.WHITE,0.27)
	queue_redraw()

func _shell(p: Vector2, width: float, h: float, dye: Color, edge := true) -> void:
	var shape := PackedVector2Array()
	for i in 12:
		shape.append(p+Vector2(cos(i*TAU/12)*width,sin(i*TAU/12)*h))
	draw_colored_polygon(shape,dye)
	if edge:
		shape.append(shape[0])
		draw_polyline(shape,DARK,2.1,true)
		draw_polyline(shape.slice(7,11),rim,1.3,true)

func _point(p: Vector2,tip: Vector2,w: float,ink: Color) -> void:
	var offset := (tip-p).normalized().orthogonal()*w
	draw_colored_polygon(PackedVector2Array([p-offset,tip,p+offset]),ink)
	draw_colored_polygon(PackedVector2Array([p-offset,tip,p]),ink.darkened(0.38))
	draw_line(p+offset,tip,rim,1.1,true)

func _limb(p: Vector2, joint: Vector2, end: Vector2, w: float, shade: Color) -> void:
	_stroke(p,joint,w+3,w,DARK)
	_stroke(joint,end,w+1,w*0.47,DARK)
	_stroke(p,joint,w,w*0.64,shade)
	_stroke(joint,end,w*0.7,w*0.26,shade)
	_shell(joint,0.38*w,0.43*w,shade)
	_point(end,end+Vector2(-10,1),w*0.25,rim)

func _wing(p: Vector2, lift: float, scale_y: float) -> void:
	var elbow := p+Vector2(19,-38-lift)*scale_y
	var tip := elbow+Vector2(52,-24+lift*0.6)
	for i in 6:
		var base := elbow.lerp(p,i*0.16)
		_point(base,tip+Vector2(-i*3,i*9+5*sin(i)),8,tone.lerp(glow,0.09*i))
	_stroke(p,elbow,11,6,DARK)
	_stroke(elbow,tip,6,1,rim)

func _draw() -> void:
	if region==0 and art==1:
		_shadow(Vector2.ZERO,39,9,1.12)
		Wolf.paint(self,_action,_phase)
		return
	var wave := sin(_phase*TAU) if _action=="idle" else 0.0
	var load_up := smoothstep(0,0.7,_phase) if _action=="windup" else 0.0
	var strike := 1.0-smoothstep(0.04,0.76,_phase) if _action=="strike" else 0.0
	var pain := sin(PI*_phase) if _action=="hit" else 0.0
	var fall := smoothstep(0,0.86,_phase) if _action=="fall" else 0.0
	var air := region==3 or (region==1 and art==2) or (region==4 and art==5)
	var tall := art in [4,6] or (region==2 and art==2)
	var crab := region==1 and art in [1,3]
	var armored := tone.darkened(0.36).lerp(Color("b03a3d"),pain*0.67)
	var lift := (7*wave+19 if air else 0.0)*(1.0-fall)
	var body := Vector2(1+load_up*9+pain*8-strike*12,-31-18*int(tall)-lift+wave*1.6+load_up*5)
	body.y=lerpf(body.y,-12,fall)
	_shadow(Vector2.ZERO,39,10,1.12)
	if air:
		_wing(body+Vector2(-11,1),10*wave+14*load_up-13*strike,0.84)
	if not tall:
		var a := body+Vector2(14,1)
		for j in 5:
			var b := a+Vector2(8+sin(j)*3,-sin(j*0.68+wave*0.6)*7+fall*2)
			_stroke(a,b,13-j*2,11-j*2,armored)
			if j==4:
				_point(a,b+Vector2(9,-7),6,glow)
			a=b
	if crab:
		for j in 5:
			_limb(body,body+Vector2(j*14-32,-7),Vector2(j*22-48,-2),9,armored)
	else:
		for j in [-1,1]:
			var dx: int = j*(13 if tall else 21)
			var foot := Vector2(dx+4+fall*13,-3-lift)
			_limb(body+Vector2(dx*0.55,3),body+Vector2(dx+4,15),foot,17,armored)
	_shell(body,32 if not tall else 24,21 if not tall else 28,armored)
	for i in 4:
		var collar := body+Vector2(i*9-12,-6+absf(i-1.6)*2)
		_shell(collar,11,15,tone.darkened(i*0.06))
		if region in [2,4] or art>=3:
			_point(collar-Vector2(1,10),collar+Vector2(9,-25-4*sin(i)),6,tone)
	if air:
		_wing(body+Vector2(5,-5),12*wave+12*load_up-15*strike,1.0)
	var head := body+Vector2(-28 if not tall else -9,-7 if not tall else -23)
	head+=Vector2(-11*strike+load_up*5,3*wave+fall*13-9*load_up+strike*8)
	if art>=3:
		for i in [-1,1]:
			var root_pos := head+Vector2(8*i,-8)
			var knee := root_pos+Vector2(12*i,-14+wave*2)
			_stroke(root_pos,knee,8,4,glow)
			_point(knee,knee+Vector2(-5+4*i,-14),3,glow)
			if region==0 or art==6:
				_point(knee,knee+Vector2(12*i,-5),3,glow)
	_shell(head,18,16,tone)
	_point(head+Vector2(2,-7),head+Vector2(17,-23),8,armored)
	_point(head+Vector2(-5,5),head+Vector2(-30,12-3*strike),10,armored)
	_point(head+Vector2(-18,10),head+Vector2(-23,17+strike*3),3,rim)
	if art in [2,4,6]:
		_point(head+Vector2(-23,11),head+Vector2(-31,-5),4,rim)
	if tall or crab:
		var claw := body+Vector2(3+load_up*9-strike*29,13-load_up*23+strike*10)
		_limb(body+Vector2(14,-6),body+Vector2(29,8),claw,20,tone)
		if crab:
			_shell(claw,13,9,armored)
			for i in [-1,1]:
				_point(claw,claw+Vector2(-23,i*8),6,glow)
		else:
			var end := claw+Vector2(-29-strike*24,-43+47*strike)
			_stroke(claw,end,4,5,rim)
			_point(end,end+Vector2(-20,-6),12,glow)
	if fall<0.7:
		var eye := head-Vector2(9,2)
		for i in 4:
			draw_circle(eye,10-i*2,Color(glow,0.12))
		_stroke(eye-Vector2(5,-1),eye+Vector2(3,-2),2,4,Color.WHITE)
	if shield and fall==0.0:
		draw_arc(body,52,1.94,4.4,48,Color("65d9ff4f"),9,true)
		draw_arc(body,54,1.88,4.45,48,Color("cbefff"),2,true)
