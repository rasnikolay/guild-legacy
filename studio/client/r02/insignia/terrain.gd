extends Control

const VALLEY := preload("res://r02/landscapes/valley.png")
const PAPER := preload("res://r02/landscapes/paper/Paper004_1K-JPG_Color.jpg")
const GRAIN := preload("res://r02/landscapes/paper/grain.gdshader")
const PAINTING_SIZE := Vector2(1184,424)
const GLOW := preload("res://features/room_details/light.svg")
const Landmark := preload("res://r02/landscapes/landmark.gd")
const Ledger := preload("res://r02/insignia/ledger.gd")
const INK := Color("102330")
const LIGHT := Color("ffdb8d")
const NONE := Vector2(-100,-100)
# География определяет только композицию. Связи приходят с текущей картой.
const COLUMNS := [[0,12],[1,10],[2,13],[14,11]]

var _paper := Sprite2D.new()
var _points := {}
var _ids := {}
var _names := {}
var _roads: Array[Vector2i] = []
var _selected := -1
var _departure: Dictionary = {}
var _shield_kind := ""
var _pan: Tween
var _destination := Vector2.ZERO


func _init() -> void:
	size = Vector2(792,400)
	clip_contents = true
	mouse_filter = MOUSE_FILTER_IGNORE
	_paper.centered = false
	_paper.texture = VALLEY
	_paper.scale = PAINTING_SIZE / VALLEY.get_size()
	var grain := ShaderMaterial.new()
	grain.shader = GRAIN
	grain.set_shader_parameter("paper", PAPER)
	grain.set_shader_parameter("painting_size", PAINTING_SIZE)
	_paper.material = grain
	_paper.modulate = Color("c2d2db")
	_paper.show_behind_parent = true
	add_child(_paper)
	visibility_changed.connect(_settle)
	hide()


func _settle() -> void:
	if _pan != null:
		_pan.kill()
		_pan = null
	_paper.position = _destination


static func _id(value: Variant) -> int:
	if (value is int or value is float) and value >= 0 and value == int(value):
		return int(value)
	return -1


func present(places: Array, index: int, edges: Array, route: Dictionary = {}, left: int = -1) -> void:
	var previous := _ids.duplicate()
	_points.clear()
	_names.clear()
	_ids.clear()
	_roads.clear()
	_departure = {}
	_shield_kind = ""
	_selected = -1
	for i in places.size():
		var row: Variant = places[i]
		if not row is Dictionary or row.get("unlocked",true) != true:
			continue
		var id := _id(row.get("location_id"))
		if id < 0 or _ids.has(id):
			continue
		_ids[id] = i
		_names[i] = str(row.get("location",row.get("title","")))
	_arrange()
	if not _points.has(index):
		_points.clear()
		_ids.clear()
		_names.clear()
		hide()
		return
	_selected = index
	# places contains one representative per location. Only the current
	# route can identify its task and difficulty, including during inspection.
	if route.get("unlocked") == true and _ids.get(_id(route.get("location_id")), -1) == index:
		_departure = route.duplicate()
		# The owner matches the opening against the current path and lineup.
		# A missing result or an unshielded room cannot imply a broken shield.
		var risk: Variant = route.get("risk")
		if left >= 0 and risk is Dictionary and _id(route.get("id")) >= 0:
			var initial := _id(risk.get("final_shield"))
			if initial > 0 and left <= initial:
				_shield_kind = "shield_open" if left == 0 else "shield"
	for edge in edges:
		if not edge is Dictionary:
			continue
		var a := _id(edge.get("from"))
		var b := _id(edge.get("to"))
		if a == b or not _ids.has(a) or not _ids.has(b):
			continue
		if not _points.has(_ids[a]) or not _points.has(_ids[b]):
			continue
		var road := Vector2i(_ids[a],_ids[b])
		if not road in _roads:
			_roads.append(road)
	var target := Vector2(-196 - (point(index).x-396)*0.58, -point(index).y * 0.08)
	if not is_visible_in_tree() or previous != _ids:
		_destination = target
		_settle()
	elif target != _destination:
		if _pan != null:
			_pan.kill()
		_destination = target
		_pan = create_tween()
		_pan.tween_property(_paper,"position",target,0.22).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	show()
	queue_redraw()


func point(i: int) -> Vector2:
	return _points.get(i,NONE)


func _arrange() -> void:
	var columns := []
	var rest := _ids.keys()
	for pair in COLUMNS:
		var column := []
		for id in pair:
			if _ids.has(id):
				column.append(id)
				rest.erase(id)
		if not column.is_empty():
			columns.append(column)
	for id in rest:
		if columns.size() < 4:
			columns.append([id])
		else:
			for column in columns:
				if column.size() == 1:
					column.append(id)
					break
	for j in columns.size():
		var x := 396 + (j - (columns.size()-1)*0.5) * minf(316,588.0/maxi(1,columns.size()-1))
		var column: Array = columns[j]
		for k in column.size():
			_points[_ids[column[k]]] = Vector2(x,174 if column.size()==1 else 84+k*180)


func _draw() -> void:
	for road in _roads:
		if _selected in [road.x,road.y]:
			_path(road)
	for id in _ids:
		var i: int = _ids[id]
		if _points.has(i):
			_pin(point(i),id,_names[i],i == _selected)
	draw_rect(Rect2(1,1,790,398),Color("aa986f"),false,2)


func _path(road: Vector2i) -> void:
	var a := point(road.x)
	var b := point(road.y)
	var path := PackedVector2Array([a])
	# Дальние переправы проходят под подписями или в просвете между рядами.
	if absf(a.x-b.x) > 320:
		var side := signf(b.x-a.x)
		var y := 368 if b.y > 210 else 188
		for p: Vector2 in _points.values():
			if y == 188 and p.y == 174 and p.x > minf(a.x,b.x) and p.x < maxf(a.x,b.x):
				y = 96
		path.append(Vector2(a.x+side*98,a.y+18))
		path.append(Vector2(a.x+side*98,y))
		path.append(Vector2(b.x-side*98,y))
		path.append(Vector2(b.x-side*98,b.y+18))
	else:
		path.append(a.lerp(b,0.5) + Vector2(0,-14))
	path.append(b)
	draw_polyline(path,INK,9,true)
	draw_polyline(path,LIGHT,3,true)
	var end := b.move_toward(path[-2],56)
	var axis := end.direction_to(b)
	var arrow := PackedVector2Array([end-axis.rotated(0.65)*10,end,end-axis.rotated(-0.65)*10])
	draw_polyline(arrow,INK,7,true)
	draw_polyline(arrow,LIGHT,3,true)


func _pin(at: Vector2, id: int, caption: String, chosen: bool) -> void:
	var rim := LIGHT if chosen else Color("9bb9b9")
	var radius := 37 if chosen else 30
	if chosen:
		draw_texture_rect(GLOW,Rect2(at-Vector2(76,76),Vector2(152,152)),false,Color("ffd67abb"))
	# At the entrance there are no links to mask. Let the valley show
	# through the focus ring and ground the gate on its own terrace.
	var entrance := id == 0 and _points.size() == 1
	if not entrance:
		draw_circle(at+Vector2(0,4),radius+2,Color("08151bc0"))
		draw_circle(at,radius,INK,true,-1,true)
		draw_circle(at,radius-2,rim,false,3 if chosen else 1.5,true)
	if chosen:
		if not entrance:
			draw_circle(at,30,Color("334758"))
		_selection(at)
	if entrance:
		_gate(at)
	elif not (chosen and id == 10 and Landmark.harbor(self, _departure, at)):
		draw_set_transform(at,0,Vector2.ONE*(1.12 if chosen else 0.94))
		Landmark.draw(self,id)
	draw_set_transform(Vector2.ZERO,0)
	if caption.is_empty():
		return
	var font := get_theme_default_font()
	var px := 17
	while px > 14 and font.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x > 176:
		px -= 1
	var half := minf(92,10+font.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x/2)
	draw_rect(Rect2(at.x-half,at.y+44,2*half,29),INK)
	if chosen:
		draw_line(at+Vector2(-half,73),at+Vector2(half,73),LIGHT,2)
	draw_string(font,at+Vector2(-88,64),caption,HORIZONTAL_ALIGNMENT_CENTER,176,px,LIGHT if chosen else Color.WHITE)


func _selection(at: Vector2) -> void:
	# The inner ring belongs to keyboard focus. The outside stitch belongs
	# to the inspected departure, never to the last victory or a hover.
	var danger: Variant = _departure.get("danger")
	var raised := _id(_departure.get("difficulty")) == 1 and _id(_departure.get("id")) >= 0
	if raised and danger is String and not danger.strip_edges().is_empty():
		for side: float in [0.0, PI]:
			for i in range(-3,4):
				var angle := side + i * 0.32
				draw_arc(at, 44, angle - 0.115, angle + 0.115, 6, INK, 5, true)
				draw_arc(at, 44, angle - 0.10, angle + 0.10, 6, LIGHT, 2.5, true)
		if _shield_kind.is_empty():
			Ledger.mark(self, at - Vector2(0,55), "danger", false)
			return
	if not _shield_kind.is_empty():
		# Three pixels above the 80×80 keyboard focus, even in the top row.
		Ledger.mark(self, at - Vector2(0,55), _shield_kind, true)
	else:
		draw_polyline(PackedVector2Array([at+Vector2(-9,-54),at+Vector2(0,-45),
				at+Vector2(9,-54)]),LIGHT,4,true)


func _gate(at: Vector2) -> void:
	# Остаток скалы под воротами виден за пределами кольца выбора.
	draw_set_transform(at+Vector2(-6,22),0,Vector2(1,0.21))
	draw_circle(Vector2.ZERO,62,Color("0c212d66"),true,-1,true)
	draw_circle(Vector2.ZERO,47,Color("0c212dbb"),true,-1,true)
	draw_set_transform(at,0)
	for side: int in [-1,1]:
		draw_set_transform(at,0,Vector2(side,1))
		for tree: Vector2 in [Vector2(54,18),Vector2(44,14),Vector2(35,12)]:
			var h := 17.0 if tree.x == 54 else 26.0
			draw_colored_polygon(PackedVector2Array([tree,tree+Vector2(-7,-2),
					tree+Vector2(0,-h),tree+Vector2(7,-2)]),Color("163c40"))
			draw_line(tree+Vector2(0,-h),tree+Vector2(side*5,-5),Color("729372"),2,true)
		draw_colored_polygon(PackedVector2Array([Vector2(0,12),Vector2(38,10),
				Vector2(57,21),Vector2(31,29),Vector2(0,33)]),INK)
		draw_colored_polygon(PackedVector2Array([Vector2(0,12),Vector2(36,11),
				Vector2(51,20),Vector2(23,24),Vector2(0,23)]),Color("968059"))
		for block in 3:
			var corner := Vector2(15 + block*10,24 - block*1.3)
			draw_line(corner,corner+Vector2(8,-1),Color("edc889"),2,true)
			draw_line(corner+Vector2(1,2),corner+Vector2(7,1),Color("53666a"),2,true)
	draw_set_transform(at,0)
	for step in 4:
		var w := 8+step*2
		draw_rect(Rect2(-w,15+step*3,w*2,3),Color("574937"))
		draw_line(Vector2(-w,15+step*3),Vector2(w,15+step*3),LIGHT,1)
	for side: int in [-1,1]:
		var x := 20*side
		draw_rect(Rect2(x-8,-10,16,29),INK)
		draw_rect(Rect2(x-6,-9,12,26),Color("86918b"))
		draw_rect(Rect2(x+1,-9,5,26),Color("eac58b"))
		draw_line(Vector2(x-7,14),Vector2(x+6,14),INK,2)
		draw_line(Vector2(x-7,-7),Vector2(x+6,-7),Color("574937"),3)
		draw_rect(Rect2(x-2,-4,3,7),INK)
		draw_colored_polygon(PackedVector2Array([Vector2(x-10,-9),Vector2(x,-22),Vector2(x+10,-9)]),Color("773428"))
		draw_line(Vector2(x,-22),Vector2(x+10,-9),Color("ffb96a"),2,true)
		draw_line(Vector2(x-9,-9),Vector2(x+9,-9),LIGHT,2)
	draw_rect(Rect2(-14,-16,28,33),INK)
	draw_set_transform(at,0,Vector2.ONE*1.25)
	Landmark.draw(self,0)
	draw_arc(Vector2(0,5),6,PI,TAU,16,LIGHT,1.4,true)
	draw_texture_rect(GLOW,Rect2(-14,-4,28,28),false,Color("ffab48"))
	draw_line(Vector2(-4,12),Vector2(4,12),LIGHT,2)
	draw_colored_polygon(PackedVector2Array([Vector2(-4,12),Vector2(4,12),
			Vector2(8,21),Vector2(-8,21)]), Color("ffcd6488"))
