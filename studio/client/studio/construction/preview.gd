extends "construction.gd"

# Изолированный образец без адаптера и сохранений. Время и запасы живут до выхода.
const NAMES := ["Лесопилка", "Камнерезная мастерская"]
const DURATION := [30,35]
const COST := [18,12]
var amounts := [21,12]
var remaining := [0,0]
var built := [false,false]
var guarded := [true,true]
var _carry := [0,0]
var _generation := 0
var _stamp := 0


func _ready() -> void:
	super()
	room.back.text = "В галерею"
	requested.connect(_answer)
	_stamp = Time.get_ticks_msec()
	open()


func _rate(i: int) -> int:
	if not guarded[i]: return 0
	return ([24,16] if built[i] else [18,12])[i]


func _advance(elapsed: int) -> void:
	for i in 2:
		var before := mini(elapsed,remaining[i])
		_carry[i] += before * _rate(i)
		if before > 0:
			remaining[i] -= before
			if remaining[i] == 0: built[i] = true
		_carry[i] += (elapsed - before) * _rate(i)
		amounts[i] += floori(_carry[i] / 60.0)
		_carry[i] %= 60


func snapshot() -> Dictionary:
	var plots := []
	var works := []
	var busy: bool = remaining.max() > 0
	var enough: bool = amounts[0] >= COST[0] and amounts[1] >= COST[1]
	for i in 2:
		plots.append({"stock":str(amounts[i]),"resource_name":["Брёвна","Камень"][i],
			"guard":str(i+1) if guarded[i] else "", "rate":str(_rate(i)), "name":["Лес","Каменоломня"][i]})
		works.append({"index":i,"resource_index":i,"key":Workroom.KEYS[i],"name":NAMES[i],
			"cost":[str(COST[0]),str(COST[1]),"0","0","0","0"],
			"deficit":[str(maxi(0,COST[0]-amounts[0])),str(maxi(0,COST[1]-amounts[1])),"0","0","0","0"],
			"duration_secs":DURATION[i],"remaining_secs":remaining[i],"built":built[i],
			"can_build":not built[i] and not busy and enough,"can_assist":remaining[i] > 0,
			"rate":str(_rate(i)), "future_rate":str([24,16][i]) if guarded[i] else "0",
			"bonus_rate":str([6,4][i]), "reason":"Дождитесь окончания стройки." if busy else "Нужно больше материалов."})
	for i in 4: plots.append({"guard":""})
	return {"campaign_id":"gallery","lands":{"key":"gallery-%d" % _generation,
		"revision":str(_generation),"plots":plots,"works":works}}


func _answer(request: Dictionary) -> void:
	var elapsed := floori((Time.get_ticks_msec() - _stamp) / 1000.0)
	_stamp += elapsed * 1000
	_advance(elapsed)
	var ok := true
	if request.op == "land" and request.order.action != "settle":
		var i: int = request.order.index
		var work: Dictionary = snapshot().lands.works[i]
		if request.order.action == "build" and work.can_build:
			for j in 2: amounts[j] -= COST[j]
			remaining[i] = DURATION[i]
		elif request.order.action == "assist" and work.can_assist:
			remaining[i] -= 1
			built[i] = remaining[i] == 0
		else:
			ok = false
	_generation += 1
	receive({"ok":ok,"home":snapshot()})
