extends Control

# Обе панорамы из buildings.html совпадают по мосту и башням.
# Мастерская слева от ворот, лесопилка справа. Координаты в пикселях PNG.
const UI := preload("../design/ui.gd")
const SkyLayer := preload("../sky_layer.gd")
const EMPTY := preload("yard-open.png")
const BUILT := preload("yard-works.png")
const SCAFFOLD := preload("scaffold.svg")
const SITES := [Vector2(1360,732), Vector2(231,687)]
const PATCHES := [Rect2(1110,532,562,409), Rect2(0,498,449,443)]
const FRAME := Vector2(302,154)
signal helped

var seconds := UI.button("", "selected")
var marker := UI.label("", "control", UI.TITLE)
var _hoist := Node2D.new()
var _air := SkyLayer.new(SkyLayer.View.WORKSITE)
var _tick := 0.0
var _index := 0
var _works := []
var _unit := 1.0
var _origin := Vector2.ZERO


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	clip_contents = true
	add_child(_air)
	_hoist.draw.connect(_lift)
	add_child(_hoist)
	seconds.custom_minimum_size = Vector2(68, UI.HIT)
	seconds.add_theme_font_override("font", UI.face("item"))
	seconds.add_theme_font_size_override("font_size", UI.TYPE.item.x)
	seconds.tooltip_text = "Ускорить на 1 с"
	seconds.focus_mode = FOCUS_NONE
	seconds.pressed.connect(func(): helped.emit())
	add_child(seconds)
	marker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	marker.add_theme_stylebox_override("normal", UI.box(Color(UI.DARK,0.96), UI.BRONZE))
	marker.custom_minimum_size = Vector2(158, UI.HIT)
	marker.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(marker)
	resized.connect(_frame)
	clear()


func set_sky(source: SkyLayer.Daylight) -> void:
	_air.set_sky(source)


func clear() -> void:
	set_process(false)
	_works = []
	seconds.hide()
	marker.hide()
	_hoist.hide()
	_frame()


func present(works: Array, index: int, reduced: bool) -> void:
	_works = works
	_index = index
	_air.reduced = reduced
	var work: Dictionary = works[index]
	var running: bool = work.remaining_secs > 0
	seconds.visible = running
	seconds.disabled = not work.can_assist
	seconds.text = "%d с" % work.remaining_secs
	seconds.accessibility_name = work.name + " · " + seconds.text + " · " + seconds.tooltip_text
	marker.visible = not running
	marker.text = "Построено" if work.built else "Место стройки"
	_hoist.visible = running
	set_process(running and not reduced)
	_frame()


func _frame() -> void:
	if not size.x or not size.y: return
	var world := EMPTY.get_size()
	# На высоком холсте берём крупный план участка, на низком видны обе стороны.
	_unit = maxf(maxf(size.x / world.x, size.y / world.y), minf(size.x / 900, size.y / 455))
	_origin = (size / 2 - SITES[_index] * _unit).clamp(size - world * _unit, Vector2.ZERO)
	_air.frame = Rect2(_origin, world * _unit)
	_air.queue_redraw()
	var center: Vector2 = _origin + SITES[_index] * _unit
	_hoist.position = center - FRAME * _unit / 2
	_hoist.scale = Vector2.ONE * (_unit * FRAME.x / 240)
	for node: Control in [seconds, marker]:
		node.reset_size()
		var y := -8.0
		if node == seconds:
			# В узком окне оставляем под цифрами место для груза на канате.
			y = minf(0, 60 * _unit - 44)
		elif not _works.is_empty() and _works[_index].built:
			y = -180.0 * _unit
		node.position = (center + Vector2(0, y) - node.size / 2).clamp(
			Vector2.ONE * 4, size - node.size - Vector2.ONE * 4).round()
	queue_redraw()


func _draw() -> void:
	draw_set_transform(_origin, 0, Vector2.ONE * _unit)
	draw_texture(EMPTY, Vector2.ZERO)
	for i in _works.size():
		if _works[i].built:
			draw_texture_rect_region(BUILT, PATCHES[i], PATCHES[i])
		elif _works[i].remaining_secs > 0:
			draw_texture_rect(SCAFFOLD, Rect2(SITES[i] - FRAME / 2, FRAME), false)
	draw_set_transform(Vector2.ZERO)


func _process(delta: float) -> void:
	_tick = fmod(_tick + delta, 3.2)
	_hoist.queue_redraw()


func _lift() -> void:
	# Канат натянут, связка досок замедляется в крайних точках.
	var y := 62.0 + 21.0 * cos(TAU * _tick / 3.2)
	var dark := Color("382012")
	_hoist.draw_line(Vector2(180, 10), Vector2(180, y - 18), dark, 3, true)
	_hoist.draw_polyline(PackedVector2Array([Vector2(159,y),Vector2(180,y-18),Vector2(203,y)]), dark, 3, true)
	for i in 2:
		var plank := Rect2(151 - 4*i, y + 8*i, 60 + 8*i, 8)
		_hoist.draw_rect(plank, dark)
		_hoist.draw_rect(plank.grow(-1), Color("b4743d"))
		_hoist.draw_line(plank.position + Vector2(1,2), Vector2(plank.end.x-1,plank.position.y+2), UI.GOLD, 1)
