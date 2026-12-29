extends Control

# Геометрия, герб, камеи и чеканка из docs/design/sketches/mastery.html.
const UI := preload("ui.gd")
const ART := preload("mastery/circle.svg")
const SYMBOL := {"training":0, "watch":1, "breach":2, "infirmary":3, "guild_drill":4}
const ANGLES := {
	1:[180], 2:[180,0], 3:[192,348,90], 4:[218,322,142,38], 5:[144,36,216,324,90],
}
const LIMIT := 5
enum State { LOCKED, AVAILABLE, LEARNED }

var seals: Array[Button] = []
var enter := UI.button("Открыть школу", "primary")
var title := UI.label("", "title")
var reason := UI.label("", "text", UI.MUTED)
var _caption := UI.label("ВЫБРАНА ШКОЛА", "key", UI.MUTED)
var _symbols: Array[int] = []
var _states: Array[State] = []
var _orbit := Rect2()
var _compass := Rect2()


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	for i in LIMIT:
		var seal := UI.button("", "plain")
		seal.toggle_mode = true
		seal.hide()
		for state: String in UI.STATES + ["focus"]:
			seal.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		seal.draw.connect(_draw_seal.bind(i))
		var caption := UI.label("", "item")
		var status := UI.label("", "text")
		for label: Label in [caption, status]:
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			label.mouse_filter = MOUSE_FILTER_IGNORE
			label.add_theme_color_override("font_outline_color", Color("0d1921"))
			label.add_theme_constant_override("outline_size", 4)
			seal.add_child(label)
		seals.append(seal)
		_symbols.append(0)
		_states.append(State.LOCKED)
		add_child(seal)
	for label: Label in [_caption, title, reason]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.mouse_filter = MOUSE_FILTER_IGNORE
		label.add_theme_constant_override("line_spacing", 0)
		add_child(label)
	reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reason.clip_text = true
	enter.add_theme_font_override("font", UI.face("item"))
	add_child(enter)


func set_seal(index: int, study: String, text: String, status: String, state: State, chosen: bool) -> void:
	var seal := seals[index]
	_symbols[index] = SYMBOL.get(study, 0)
	_states[index] = state
	seal.set_pressed_no_signal(chosen)
	seal.get_child(0).text = text
	seal.get_child(0).add_theme_color_override("font_color", UI.GOLD if chosen else UI.TITLE)
	seal.get_child(1).text = status
	seal.get_child(1).add_theme_color_override("font_color", UI.GOOD if state == State.LEARNED else UI.MUTED)
	seal.accessibility_name = text + ". " + status
	seal.show()
	seal.queue_redraw()


static func fit(label: Label, rect: Rect2, px: int) -> void:
	var font := label.get_theme_font("font")
	while px > 16 and font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > rect.size.x:
		px -= 1
	label.add_theme_font_size_override("font_size", px)
	label.position = rect.position
	label.size = rect.size


func arrange(width: float, count: int, zoom: float) -> void:
	position = Vector2(0, 174)
	size = Vector2(width, 546)
	var narrow := width < 960
	var center := Vector2(width / 2, 242)
	var radii := Vector2(width * (0.39 if count >= 4 else 0.339), 184 if count >= 4 else 166)
	_orbit = Rect2(center - radii, 2 * radii)
	var span := minf(282, width * 0.293)
	var diameter := clampf(width * 0.106, 92, 136)
	for i in LIMIT:
		var seal := seals[i]
		seal.visible = i < count
		if not seal.visible: continue
		var point := center + radii * Vector2.from_angle(deg_to_rad(ANGLES[count][i]))
		var art := diameter
		if count in [3,5] and i == count - 1:
			art = 96
		seal.position = (point - Vector2(span, art) / 2).round()
		seal.size = Vector2(span, art + 62)
		fit(seal.get_child(0), Rect2(0, art, span, 32), roundi((19 if narrow else 23) * zoom))
		fit(seal.get_child(1), Rect2(0, art+32, span, 28), roundi(16 * zoom))
		seal.queue_redraw()
	var x := center.x
	var middle := minf(400, width * 0.32)
	var top := 84 if count in [3,5] else 117
	var side := 48 if narrow else 58
	_compass = Rect2(x - side/2.0, top, side, side)
	top += side + 5
	fit(_caption, Rect2(x-middle/2, top, middle, 24), roundi(12 * zoom))
	fit(title, Rect2(x-middle/2, top + 24, middle, 46), roundi(30 * zoom))
	reason.add_theme_font_size_override("font_size", roundi(16 * zoom))
	reason.position = Vector2(x-middle/2, top + 72)
	reason.size = Vector2(middle, 76)
	enter.add_theme_font_size_override("font_size", roundi(18 * zoom))
	enter.position = Vector2(x-112, top + 154)
	enter.size = Vector2(224, 50)
	queue_redraw()


static func emblem(canvas: CanvasItem, rect: Rect2, column: int) -> void:
	canvas.draw_texture_rect_region(ART, rect, Rect2(column * 208, 0, 208, 208))


static func _diamond(canvas: CanvasItem, p: Vector2, edge: Color, r: float) -> void:
	var points := PackedVector2Array([p+Vector2.UP*r, p+Vector2.RIGHT*r*0.75,
			p+Vector2.DOWN*r, p+Vector2.LEFT*r*0.75, p+Vector2.UP*r])
	canvas.draw_colored_polygon(points, Color("192329"))
	canvas.draw_polyline(points, edge, 1.4, true)
	canvas.draw_circle(p, r * 0.24, UI.GOLD, true, -1, true)


func _draw() -> void:
	var center := _orbit.get_center()
	var radii := _orbit.size / 2
	for inset in [0,5]:
		var path := PackedVector2Array()
		for step in 161:
			path.append(center + (radii - Vector2.ONE * inset) * Vector2.from_angle(TAU * step / 160))
		draw_polyline(path, Color("998562b8") if inset == 0 else Color("76674e80"), 1, true)
	_diamond(self, center + Vector2.UP * radii.y, UI.BRONZE, 11)
	emblem(self, _compass, 0)


func _draw_seal(index: int) -> void:
	var seal := seals[index]
	var center := Vector2(seal.size.x / 2, seal.get_child(0).position.y / 2)
	var active := seal.button_pressed
	var r := center.y * (0.89 if active else 0.81)
	var edge := UI.FOCUS if seal.is_hovered() or seal.has_focus() else UI.GOLD if active else UI.BRONZE
	var ink := Color("ffe198") if active else Color("c6c6b3")
	if _states[index] == State.LOCKED and not active:
		ink = Color("98a5a4")
	if active or seal.is_hovered():
		for i in 12:
			seal.draw_circle(center, r + i * 4, Color("f5b35806"), true, -1, true)
	seal.draw_circle(center, r, Color("101b20"), true, -1, true)
	seal.draw_arc(center, r, 0, TAU, 96, edge, 2 if seal.has_focus() else 1, true)
	if seal.has_focus():
		seal.draw_arc(center, r + 5, 0, TAU, 96, UI.FOCUS, 1.5, true)
	seal.draw_circle(center, r*0.92, Color("422f1e") if active else Color("17272c"), true, -1, true)
	for ratio: float in [0.92, 0.82]:
		seal.draw_arc(center, r*ratio, 0, TAU, 96, Color(edge,0.6), 1, true)
	if _states[index] == State.LEARNED:
		seal.draw_arc(center, r*0.96, 0, TAU, 96, UI.GOLD, 2, true)
	for i in 4:
		_diamond(seal, center + Vector2.from_angle(i*PI/2) * r, edge, r*0.14)
	if _states[index] == State.LOCKED:
		lock(seal, center+Vector2(0.75,0.65)*r)
	var half := Vector2.ONE * r * 0.72
	seal.draw_texture_rect_region(ART, Rect2(center-half, half*2), Rect2(_symbols[index]*208,208,208,208), ink)


static func lock(canvas: CanvasItem, at: Vector2) -> void:
	canvas.draw_circle(at,11,UI.DARK,true,-1,true)
	canvas.draw_arc(at,11,0,TAU,32,UI.BRONZE,1,true)
	canvas.draw_arc(at + Vector2.UP,3,PI,TAU,16,UI.GOLD,1.5,true)
	canvas.draw_rect(Rect2(at-Vector2(4,1),Vector2(8,6)),UI.GOLD,false,1.4,true)
