extends RefCounted

const DARK := Color("10252b")
const BRASS := Color("e6bb72")
const PALE := Color("f5e3b8")
const BUNDLE_ROUTE := 10
const BUNDLE_FIELDS := {"location_id":10, "scene_id":4, "battle_id":4,
		"difficulty":0, "condition":"normal", "grant_version":7}
const TILE := Color("bc5d3b")
const SHALE := Color("779699")


# Only the departure identifies the work. Neither the scenery nor the
# location alone is a key, and a header cannot override the battle.
static func harbor_task(row: Dictionary, run: Dictionary = {}) -> int:
	var live := not run.is_empty()
	if not live and row.get("unlocked") != true:
		return -1
	var task: Variant = row.get("route_id", run.get("route_id")) if live else row.get("id")
	if task == BUNDLE_ROUTE:
		# The arena supplies the whole key. The current assignment repeats
		# scene, difficulty and condition, but not battle or grant version.
		if live and (row.get("route_id") != task or run.get("route_id") != task
				or row.get("room") != run.get("room")
				or row.get("order") != null or run.get("order") != null):
			return -1
		for key: String in BUNDLE_FIELDS:
			var expected: Variant = BUNDLE_FIELDS[key]
			if row.get(key) != expected or (run.has(key) and run[key] != expected):
				return -1
			if live and key in ["scene_id", "difficulty", "condition"] and not run.has(key):
				return -1
		return BUNDLE_ROUTE
	if task != 3 and task != 4:
		return -1
	if not live:
		return int(task) if row.get("location_id") == 10 else -1
	# Original departures also work with the shorter historical header.
	var condition: Variant = row.get("condition", run.get("condition"))
	var expected_fields := {"location_id":10, "scene_id":task, "route_id":task,
			"condition":condition, "difficulty":1 if condition == "fortified" else 0}
	for key: String in expected_fields:
		if (row.get(key, run.get(key)) != expected_fields[key]
				or run.get(key, expected_fields[key]) != expected_fields[key]):
			return -1
	return int(task)


# Draw only the selected, open departure. The same seal fits a 76×76
# inset on a comparison card and the existing 80×80 map focus.
static func harbor(canvas: CanvasItem, route: Dictionary, center: Vector2) -> bool:
	var task := harbor_task(route)
	if task < 0:
		return false
	var level: Variant = route.get("difficulty")
	harbor_seal(canvas, center, task, int(level) if level == 0 or level == 1 else -1)
	return true


# The live field has an assignment, not a browsing row. Share the artwork
# without inventing an "unlocked" flag or turning an assignment ID into a route.
static func harbor_seal(canvas: CanvasItem, center: Vector2, task: int, rank: int) -> void:
	if task not in [3, 4, BUNDLE_ROUTE]:
		return
	canvas.draw_set_transform(center)
	canvas.draw_circle(Vector2.ZERO, 36, DARK, true, -1, true)
	canvas.draw_circle(Vector2.ZERO, 34, Color("24475a"), true, -1, true)
	canvas.draw_arc(Vector2.ZERO, 35, 0, TAU, 56, BRASS, 2, true)
	for y: int in [13, 18, 23]:
		var span := 35 - y / 2.0
		canvas.draw_line(Vector2(-span,y), Vector2(span,y), Color("589692"), 2, true)
	canvas.draw_set_transform(center + Vector2(-7, -1), 0, Vector2.ONE * 0.9)
	draw(canvas, 10)
	canvas.draw_set_transform(center)
	canvas.draw_line(Vector2(-19,8), Vector2(3,8), DARK, 2, true)
	if rank == 0 or rank == 1:
		for i in range(rank + 1):
			var top := Vector2(0, -30 + i * 7)
			var cut := PackedVector2Array([top + Vector2(-9,4),top,top + Vector2(9,4)])
			canvas.draw_polyline(cut, DARK, 6, true)
			canvas.draw_polyline(cut, PALE if rank == 0 else Color("ff9961"), 3, true)
	if task == BUNDLE_ROUTE:
		canvas.draw_set_transform(center + Vector2(10, 7))
		_bundle(canvas)
	else:
		canvas.draw_set_transform(center + Vector2(13, 9))
		if task == 3:
			_cargo(canvas)
		else:
			_coil(canvas)
	canvas.draw_set_transform(Vector2.ZERO)


static func _bundle(canvas: CanvasItem) -> void:
	# A bound bale, with an ivory maker’s mark. No rarity or reward colour.
	var sack := PackedVector2Array([Vector2(-13,-10), Vector2(-7,-14), Vector2(9,-13),
			Vector2(14,-7), Vector2(13,9), Vector2(8,13), Vector2(-10,13), Vector2(-14,8)])
	canvas.draw_colored_polygon(sack, Color("a46542"))
	canvas.draw_polyline(sack + PackedVector2Array([sack[0]]), DARK, 3, true)
	canvas.draw_line(Vector2(-11,-9), Vector2(9,-10), BRASS, 2, true)
	for side: int in [-1,1]:
		var binding := PackedVector2Array([Vector2(7*side,-12), Vector2(10*side,-5),
				Vector2(10*side,7), Vector2(7*side,12)])
		canvas.draw_polyline(binding, PALE, 2, true)
	canvas.draw_rect(Rect2(-8,-9,16,20), DARK)
	# Four raised fingers, folded thumb and a separate brass cuff.
	for i in 4:
		var x := -3 + 3*i
		var top: int = [-5,-8,-7,-4][i]
		canvas.draw_rect(Rect2(x,top,2,1-top), PALE)
	canvas.draw_line(Vector2(-6,-1), Vector2(-3,4), PALE, 2.5, true)
	canvas.draw_colored_polygon(PackedVector2Array([Vector2(-3,0), Vector2(8,0),
			Vector2(5,6), Vector2(-2,6)]), PALE)
	canvas.draw_rect(Rect2(-3,7,9,2), BRASS)


static func _cargo(canvas: CanvasItem) -> void:
	canvas.draw_rect(Rect2(-13,-12,26,25), DARK)
	canvas.draw_rect(Rect2(-11,-10,22,21), BRASS)
	canvas.draw_rect(Rect2(-8,-7,16,15), Color("8c4532"))
	canvas.draw_line(Vector2(-8,-7), Vector2(8,8), PALE, 3, true)
	canvas.draw_line(Vector2(-8,8), Vector2(8,-7), BRASS, 3, true)
	canvas.draw_rect(Rect2(-10,-10,20,2), PALE)


static func _coil(canvas: CanvasItem) -> void:
	canvas.draw_circle(Vector2.ZERO, 15, DARK, true, -1, true)
	for r in [7, 12]:
		canvas.draw_arc(Vector2.ZERO, r, 0, TAU, 32, BRASS, 3.5, true)
		canvas.draw_arc(Vector2.ZERO, r, PI, 1.8 * PI, 12, PALE, 2, true)
	for i in 12:
		var ray := Vector2.from_angle(i * TAU / 12)
		canvas.draw_line(ray * 10, ray.rotated(0.13) * 14, Color("854532"), 1.5, true)
	canvas.draw_line(Vector2(-5,5), Vector2(-16,15), DARK, 6, true)
	canvas.draw_line(Vector2(-5,5), Vector2(-16,15), PALE, 3, true)


# В локальных координатах медальона, после установки масштаба картой.
static func draw(canvas: CanvasItem, id: int) -> void:
	match id:
		0:
			_tower(canvas,0,13,31)
			canvas.draw_circle(Vector2(0,5),6,DARK)
			canvas.draw_rect(Rect2(-6,5,12,9),DARK)
			canvas.draw_line(Vector2(-18,14),Vector2(18,14),BRASS,3,true)
		1,11:
			for side in [-1,1]:
				var p := Vector2(9*side,-18 if side < 0 else -12)
				var foot := Vector2(21*side,13)
				var start := Vector2(-4*side,13)
				canvas.draw_colored_polygon(PackedVector2Array([p,foot,start]),PALE if id == 11 else SHALE)
				canvas.draw_colored_polygon(PackedVector2Array([p,foot,Vector2(10*side,13)]),Color("45616c"))
				canvas.draw_colored_polygon(PackedVector2Array([p,p+Vector2(-5,12),p+Vector2(5,12)]),Color.WHITE)
			if id == 11:
				canvas.draw_line(Vector2(-16,17),Vector2(15,17),BRASS,2,true)
		2:
			for x in [-12,11,0]:
				var y := 0 if x == 0 else 8
				canvas.draw_line(Vector2(x,y),Vector2(x,14),BRASS,3,true)
				canvas.draw_colored_polygon(PackedVector2Array([Vector2(x,-20+y),Vector2(x+9,6+y),Vector2(x-9,6+y)]),
					Color("93d0a5") if x == 0 else Color("4a9182"))
			canvas.draw_line(Vector2(-14,17),Vector2(14,17),SHALE,2,true)
		10:
			canvas.draw_line(Vector2(0,-21),Vector2(0,8),BRASS,2,true)
			canvas.draw_colored_polygon(PackedVector2Array([Vector2(3,-18),Vector2(17,4),Vector2(3,4)]),PALE)
			canvas.draw_colored_polygon(PackedVector2Array([Vector2(-4,-13),Vector2(-4,4),Vector2(-15,4)]),TILE)
			canvas.draw_colored_polygon(PackedVector2Array([Vector2(-20,7),Vector2(20,7),Vector2(11,15),Vector2(-12,15)]),BRASS)
		12:
			for side in [-1,1]:
				canvas.draw_line(Vector2(-14*side,16),Vector2(15*side,-17),PALE,4,true)
				canvas.draw_line(Vector2(-15*side,3),Vector2(-3*side,15),BRASS,3,true)
		13:
			canvas.draw_arc(Vector2(0,11),15,PI,TAU,24,PALE,5,true)
			canvas.draw_line(Vector2(-18,-7),Vector2(18,-7),BRASS,3,true)
			for x in [-17,17]:
				canvas.draw_line(Vector2(x,-14),Vector2(x,10),BRASS,4,true)
			canvas.draw_line(Vector2(-15,15),Vector2(15,15),SHALE,3,true)
		14:
			_tower(canvas,-10,14,24)
			_tower(canvas,10,14,24)
			canvas.draw_line(Vector2.ZERO,Vector2(0,13),DARK,5)
		_:
			canvas.draw_circle(Vector2.ZERO,7,BRASS)


static func _tower(canvas: CanvasItem, x: int, y: int, h: int) -> void:
	canvas.draw_rect(Rect2(x-9,y-h+6,18,h-6),PALE)
	canvas.draw_rect(Rect2(x+2,y-h+6,7,h-6),SHALE)
	canvas.draw_colored_polygon(PackedVector2Array([Vector2(x-12,y-h+6),Vector2(x,y-h-5),
		Vector2(x+12,y-h+6)]),TILE)
	canvas.draw_line(Vector2(x-12,y-h+6),Vector2(x+12,y-h+6),BRASS,2)
