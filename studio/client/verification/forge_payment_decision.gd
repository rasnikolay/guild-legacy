extends SceneTree

const Payment := preload("res://r02/forge/payment.gd")
const HOME := {"campaign_id":"A","revision":"7","gold":"6"}
const ORIGIN := {"item":"1","key":"k","mode":"sharpen"}
const REQUEST := {"op":"confirm","key":"k"}


func _initialize() -> void:
	var payment := Payment.new(HOME, ORIGIN)
	for case in [
		[HOME, ORIGIN, false,true, Payment.Decision.REFRESH],
		[{"campaign_id":"A","revision":"8","gold":"15"},ORIGIN,false,true,Payment.Decision.REFRESH],
		[{"campaign_id":"B"},ORIGIN,false,true,Payment.Decision.CANCEL],
		[HOME,{"item":"2","key":"k","mode":"sharpen"},false,true,Payment.Decision.CANCEL],
		[HOME,ORIGIN,true,true,Payment.Decision.CANCEL],
		[HOME,ORIGIN,false,false,Payment.Decision.CANCEL],
	]:
		payment = Payment.new(HOME, ORIGIN)
		if payment.on_settled(HOME,case[0],REQUEST,case[1],case[2],case[3]) != case[4]:
			quit(1)
			return
		if payment.on_settled(HOME,case[0],{},case[1],case[2],case[3]) != Payment.Decision.PASS:
			quit(1)
			return
	print("GL_FORGE_PAYMENT_DECISION_OK")
	quit(0)
