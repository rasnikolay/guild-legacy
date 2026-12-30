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
		[{"campaign_id":"B","revision":"7"},ORIGIN,false,true,Payment.Decision.CANCEL],
		[{"campaign_id":"A"},ORIGIN,false,true,Payment.Decision.CANCEL],
		[{"campaign_id":"A","revision":"6"},ORIGIN,false,true,Payment.Decision.CANCEL],
		[{"campaign_id":"A","revision":"10"},ORIGIN,false,true,Payment.Decision.REFRESH],
		[{"campaign_id":"A","revision":"18446744073709551615"},ORIGIN,false,true,Payment.Decision.REFRESH],
		[HOME,{"item":"2","key":"k","mode":"sharpen"},false,true,Payment.Decision.CANCEL],
		[HOME,ORIGIN,true,true,Payment.Decision.CANCEL],
		[HOME,ORIGIN,false,false,Payment.Decision.CANCEL],
	]:
		payment = Payment.new(HOME, ORIGIN)
		if payment.on_settled(HOME,case[0],REQUEST,case[1],case[2],case[3]) != case[4]:
			quit(1)
			return
		if payment.on_settled(HOME,case[0],REQUEST,case[1],case[2],case[3]) != Payment.Decision.CANCEL:
			quit(1)
			return
		if payment.on_settled(HOME,case[0],{},case[1],case[2],case[3]) != Payment.Decision.PASS:
			quit(1)
			return
	for invalid in ["", "08", 8, "18446744073709551616", "+8"]:
		payment = Payment.new(HOME,ORIGIN)
		var changed := {"campaign_id":"A","revision":invalid}
		if payment.on_settled(HOME,changed,REQUEST,ORIGIN,false,true) != Payment.Decision.CANCEL:
			quit(1)
			return
	for case in [
		[HOME,ORIGIN,{"op":"confirm","key":"other"}],
		[HOME,ORIGIN,{"op":"forge","key":"k"}],
		[{"campaign_id":"A","revision":"8"},ORIGIN,REQUEST],
		[HOME,{},REQUEST],
		[HOME,{"item":"1","mode":"sharpen"},REQUEST],
	]:
		payment = Payment.new(HOME,case[1])
		if payment.on_settled(case[0],HOME,case[2],case[1],false,true) != Payment.Decision.CANCEL:
			quit(1)
			return
	print("GL_FORGE_PAYMENT_DECISION_OK")
	quit(0)
