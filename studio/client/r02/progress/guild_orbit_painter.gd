extends RefCounted

const Art := preload("res://r02/progress/guild_orbit_art.gd")
const Chart := preload("res://r02/progress/guild_orbit_chart.gd")
const UI := preload("res://studio/design/ui.gd")
const AQUA := Color("78f6d5")
const AMBER := Color("efbd67")
const EDGES := [Color("608583"), Color("c5eeeb"), AMBER, AQUA]
const FACES := [Color("153136"), Color("295063"), Color("8c591e"), Color("105d53")]

var _canvas: Control
var _chart: Chart
var _bounds: Rect2
var _scale: float
var _detail: int
var _text_scale: float
var _hovered: int
var _labels: Array[Rect2] = []
var _screen := PackedVector2Array()


func _init(canvas: Control, chart: Chart) -> void:
	_canvas = canvas
	_chart = chart


func _image(texture: Texture2D, at: Vector2, dimensions: Vector2, tint := Color.WHITE) -> void:
	_canvas.draw_texture_rect(texture, Rect2(at - dimensions * 0.5, dimensions), false, tint)


func _light(at: Vector2, radius: float, color: Color) -> void:
	_image(Art.light(), at, Vector2.ONE * radius * 2.0, color)


func _diamond(at: Vector2, r: float, color: Color) -> void:
	_canvas.draw_colored_polygon(PackedVector2Array([at + Vector2.UP * r, at + Vector2.RIGHT * r,
			at + Vector2.DOWN * r, at + Vector2.LEFT * r]), color)


func _style(point: Chart.Point) -> int:
	if point.owned():
		return Art.OWNED
	if point.step >= 0 or point.id == _chart.chosen:
		return Art.PREVIEW
	return Art.AVAILABLE if point.available else Art.DEEP


func _link(link: Chart.Link) -> void:
	var a := _screen[link.a.id]
	var b := _screen[link.b.id]
	if not _bounds.intersects(Rect2(a, b - a).abs().grow(6.0)):
		return
	var plan := link.planned()
	var owned := link.a.owned() and link.b.owned()
	if _detail < Chart.RANKS and not plan and not owned and link.terminal():
		return
	var alpha := 1.0 if _chart.in_sector(link.a) or _chart.in_sector(link.b) else 0.25
	var far := _detail == Chart.OVERVIEW
	var width := maxf(1.0, _scale * (2.1 if far else 1.25))
	var tint := Color("709596")
	if plan:
		tint = Color("38cda9")
		width = maxf(2.4, _scale * (4.0 if far else 2.6))
	elif owned:
		tint = Color("dfaa56")
		width = maxf(1.8, _scale * (3.0 if far else 1.9))
	_canvas.draw_line(a, b, Color("031116", alpha * 0.86), width + maxf(1.5, 1.6 * _scale), true)
	if link.bridge and not plan and not owned:
		tint = Color("e3c682")
		_canvas.draw_dashed_line(a, b, Color(tint, alpha), width, maxf(2.0, 2.1 * _scale))
	else:
		_canvas.draw_line(a, b, Color(tint, alpha), width, true)
	if plan or owned:
		var shine := Color("cdffed") if plan else Color("ffecab")
		_canvas.draw_line(a, b, Color(shine, alpha), width * 0.39, true)
	if link.bridge:
		var mid := (a + b) * 0.5
		var r := maxf(3.1, 3.7 * _scale)
		_diamond(mid, r, Color(tint, alpha))
		_diamond(mid, r * 0.7, Color("061820", alpha))
	# Малый узел может быть началом маршрута, даже когда его ранг скрыт.
	if plan and _detail != Chart.RANKS:
		if link.a.step == 0 and link.a.tier < 0:
			_diamond(a, 3.4 * _scale, AMBER)
		if link.b.step == 0 and link.b.tier < 0:
			_diamond(b, 3.4 * _scale, AMBER)


func _gem(point: Chart.Point, at: Vector2, radius: float, state: int, alpha: float) -> void:
	var metal: Color = EDGES[state]
	_canvas.draw_circle(at, radius * 1.06, Color("03151b", alpha), true, -1.0, true)
	_canvas.draw_circle(at, radius * 0.87, Color(FACES[state], alpha), true, -1.0, true)
	_canvas.draw_arc(at, radius * 0.88, 0, TAU, 28, Color(metal, alpha), maxf(0.9, radius * 0.08), true)
	if point.rank > 0:
		var end := TAU * point.rank / maxi(1, point.limit) - PI / 2
		_canvas.draw_arc(at, radius, -PI / 2, end, 38, Color("ffe292", alpha), maxf(1.2, radius * 0.1), true)
		if point.rank == point.limit:
			_diamond(at + Vector2.DOWN * radius, 0.17 * radius, Color("ffe8ae", alpha))
	var tint := Color(Art.INK[state], alpha)
	if point.rank > 0 or point.step >= 0 or point.id == _chart.chosen:
		var number := str(point.rank)
		if point.rank == 0 and point.step > 0 and point.id != _chart.chosen:
			number = "+1"
		var px := mini(roundi(14.0 * _text_scale), floori(radius * (1.07 if number.length() == 1 else 0.9)))
		if px >= 9:
			_center_text(at, number, UI.face("key"), px, tint)
			return
	var cut := PackedVector2Array()
	match point.limit:
		6: _diamond(at, radius * 0.58, tint)
		8: cut = PackedVector2Array([Vector2(0,-0.6), Vector2(0.54,0.42), Vector2(-0.54,0.42)])
		10:
			for i in 8:
				cut.append(Vector2.from_angle(i * PI / 4) * (0.62 if i % 2 == 0 else 0.26))
		12: _canvas.draw_rect(Rect2(at - Vector2.ONE * radius * 0.37, Vector2.ONE * radius * 0.74), tint)
		_:
			for i in 5:
				cut.append(Vector2.from_angle(i * TAU / 5 - PI / 2) * 0.54)
	if not cut.is_empty():
		for i in cut.size():
			cut[i] = at + cut[i] * radius
		_canvas.draw_colored_polygon(cut, tint)


func _point(point: Chart.Point) -> void:
	var at := _screen[point.id]
	var r := point.radius(_detail) * _scale
	var state := _style(point)
	var hot := point.id == _hovered
	var selected := point.id == _chart.chosen
	var alpha := 1.0 if hot or _chart.in_sector(point) else 0.33
	var tint: Color = EDGES[state]
	if selected or hot or point.step >= 0 or point.id == 0:
		_light(at, r * (2.55 if selected else 2.1), Color(tint, 0.64 if selected else 0.38))
	if point.tier < 0:
		_gem(point, at, r, state, alpha)
	else:
		_image(Art.plate(point.tier,state), at, Vector2(3.4,2.72) * r, Color(Color.WHITE,alpha))
		if point.id != 0:
			var side := r * (1.08 if point.tier == 3 else 1.17)
			_image(Art.icon(point.icon), at, Vector2.ONE * side, Color(Art.INK[state],alpha))
	if hot or selected:
		var focus: Color = Color("fff3bc") if hot else Art.INK[state]
		var edge := r * 1.19
		for i in 4:
			var angle := (i * 2 + 1) * PI / 4
			_canvas.draw_arc(at, edge, angle - 0.26, angle + 0.26, 10, focus, maxf(1.2, r * 0.031), true)
			_diamond(at + Vector2.from_angle(angle) * edge, clampf(r * 0.09,1.3,3.8), focus)


func _center_text(at: Vector2, text: String, face: Font, px: int, color: Color) -> void:
	var width := face.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
	var baseline := at + Vector2(-width * 0.5, (face.get_ascent(px) - face.get_descent(px)) * 0.5)
	_canvas.draw_string(face,baseline.round(),text,HORIZONTAL_ALIGNMENT_LEFT,-1,px,color)


func _caption(point: Chart.Point) -> void:
	var at := _screen[point.id]
	var selected := _chart.chosen == point.id
	var heart := point.id == 0
	if heart and _detail != Chart.OVERVIEW:
		return
	if point.tier == 3:
		if _detail == Chart.OVERVIEW and not selected and absf(absf(point.at.x) - absf(point.at.y)) > 1:
			return
	elif not heart and not (selected and _detail > Chart.OVERVIEW and point.tier > 0):
		return
	var face := UI.face("title")
	var px := roundi((11.0 if heart else 13.0) * _text_scale)
	var lines := point.title.split(" ",false,1) if heart else PackedStringArray([point.title])
	var width := 0.0
	for line in lines:
		width = maxf(width, face.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x)
	var height := face.get_height(px)
	var box := Vector2(width + (6 if heart else 14), height * lines.size() + 2.0)
	var up := (_detail == Chart.OVERVIEW and not heart and point.at.y < 0) or (point.tier in [1,2] and _detail == Chart.RANKS)
	var offset := point.radius(_detail) * _scale + 2.0 + box.y * 0.5
	if _detail == Chart.RANKS and point.tier in [1,2]:
		offset += 11.0 * _scale
	var center := at + Vector2.DOWN * (-offset if up else offset)
	if center.y < box.y * 0.5 or center.y > _bounds.size.y - box.y * 0.5:
		center.y = at.y + (offset if up else -offset)
	center.x = clampf(center.x, box.x * 0.5 + 2.0, _bounds.size.x - box.x * 0.5 - 2.0)
	var rect := Rect2(center - box * 0.5, box)
	if not _bounds.encloses(rect):
		return
	for other in _labels:
		if other.intersects(rect):
			return
	_labels.append(rect)
	var tint := UI.GOLD if point.owned() else (UI.GOOD if selected else UI.TITLE)
	if not _chart.in_sector(point):
		tint.a = 0.61
	_canvas.draw_rect(rect,Color("04141ce0"))
	for i in lines.size():
		var pos := Vector2(center.x, rect.position.y + 1.0 + (i + 0.5) * height)
		_center_text(pos, lines[i], face, px, tint)


func _hint(point: Chart.Point) -> void:
	var at := _screen[point.id]
	var r := point.radius(_detail) * _scale
	var title := UI.face("title")
	var body := UI.face("text")
	var px := roundi(14 * _text_scale)
	var big := roundi(18 * _text_scale)
	var small := roundi(13 * _text_scale)
	var width := minf(316 * _text_scale, _bounds.size.x - 42)
	var content := point.effect
	var status := _chart.state(point)
	var line := body.get_height(px)
	var text_height := body.get_multiline_string_size(content, HORIZONTAL_ALIGNMENT_LEFT, width, px).y
	var footer := body.get_multiline_string_size(status, HORIZONTAL_ALIGNMENT_LEFT, width, small).y
	var box := Vector2(width + 28, text_height + footer + line + title.get_height(big) + 52)
	var origin := at + Vector2(-box.x * 0.5, -box.y - r - 12)
	if origin.y < 6:
		origin.y = at.y + r + 12
	origin = origin.clamp(Vector2(6,6), _bounds.size - box - Vector2(6,6)).round()
	var rect := Rect2(origin,box)
	_canvas.draw_rect(rect.grow(4),Color("010a1088"))
	_canvas.draw_rect(rect,Color("0a2229fc"))
	_canvas.draw_rect(rect,Color("af905b"),false,1.0)
	var pen := origin + Vector2(14,12)
	_canvas.draw_string(body,pen + Vector2.DOWN * body.get_ascent(small),point.heading(),HORIZONTAL_ALIGNMENT_LEFT,width,small,UI.GOLD)
	pen.y += line + 3
	_canvas.draw_string(title,pen + Vector2.DOWN * title.get_ascent(big),point.title,HORIZONTAL_ALIGNMENT_LEFT,width,big,UI.TITLE)
	pen.y += title.get_height(big) + 7
	_canvas.draw_multiline_string(body,pen + Vector2.DOWN * body.get_ascent(px),content,HORIZONTAL_ALIGNMENT_LEFT,width,px,-1,UI.INK)
	pen.y += text_height + 9
	_canvas.draw_line(pen,pen + Vector2.RIGHT * width,UI.RULE)
	pen.y += 8
	_canvas.draw_multiline_string(body,pen + Vector2.DOWN * body.get_ascent(small),status,HORIZONTAL_ALIGNMENT_LEFT,width,small,-1,UI.GOOD if _chart.locked.is_empty() else UI.WARN)


func paint(origin: Vector2, unit: float, detail: int, text_scale: float, hover: int) -> void:
	_bounds = Rect2(Vector2.ZERO, _canvas.size)
	_scale = unit
	_detail = detail
	_text_scale = text_scale
	_hovered = hover
	_canvas.draw_texture_rect(Art.sky(), _bounds, false)
	_image(Art.dial(), origin, Art.DIAL_SIZE * unit)
	_screen.resize(_chart.nodes.size())
	_labels.clear()
	var shown: Array[Chart.Point] = []
	var markers := PackedVector2Array()
	for point in _chart.nodes:
		var at := origin + point.at * unit
		_screen[point.id] = at
		if not _bounds.grow(60 * unit).has_point(at):
			continue
		if point.tier in [1, 2]:
			var alpha := 0.62 if detail == Chart.OVERVIEW else 0.94
			_image(Art.constellation(), at, Vector2.ONE * 48 * unit, Color(Color.WHITE,alpha))
			if not point.visible_at(detail,_chart.chosen):
				markers.append(at)
		if point.visible_at(detail,_chart.chosen):
			shown.append(point)
	for link in _chart.links:
		_link(link)
	for at in markers:
		_diamond(at, 7.8 * unit, Color("081820"))
		_diamond(at, 6.7 * unit, Color("729596"))
	for point in shown:
		if point.id != _chart.chosen:
			_point(point)
	if _chart.valid(_chart.chosen):
		var chosen := _chart.nodes[_chart.chosen]
		if _bounds.grow(55 * unit).has_point(_screen[chosen.id]):
			_point(chosen)
			_caption(chosen)
	for point in shown:
		if point.id != _chart.chosen:
			_caption(point)
	if _chart.valid(hover):
		_hint(_chart.nodes[hover])
