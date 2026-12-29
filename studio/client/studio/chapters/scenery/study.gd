extends Control

# Самостоятельная декорация. Никаких записей в реестре маршрутов,
# кнопок этапов и обращения к кампании у этого полотна нет.
const Plate := preload("plate.gd")
const Relief := preload("../relief.gd")
const Trail := preload("../trail.gd")
const FRAME := Vector2(840,480)
var relief := Relief.new()
var path: Trail
var paused := false
var _far := Node2D.new()
var _middle := Node2D.new()
var _moving := Node2D.new()
var _stone := Node2D.new()
var _rim := Node2D.new()
var _view := Vector2.ZERO
var _index := -1


func _ready() -> void:
	clip_contents = true
	mouse_filter = MOUSE_FILTER_IGNORE
	for node in [_far,_middle,_moving,_stone,relief,_rim]: add_child(node)
	_far.draw.connect(_paint.bind(_far,0))
	_middle.draw.connect(_paint.bind(_middle,1))
	_moving.draw.connect(_paint.bind(_moving,2))
	_stone.draw.connect(_paint.bind(_stone,3))
	_rim.draw.connect(_paint.bind(_rim,4))
	resized.connect(_fit)
	visibility_changed.connect(_visibility)


func _visibility() -> void:
	if not is_visible_in_tree(): look(Vector2.ZERO)


func configure(chapter: int, section: int, reduced: bool) -> void:
	assert(chapter in range(6,11) and section in range(4))
	_index = (chapter-1)*4 + section
	paused = false
	# Нейтральная учебная выборка. Точки нужны лишь для сверки глубины
	# и порядка штрихов на дороге, в том числе при ходе справа налево.
	var stops := PackedVector2Array()
	for i in 10:
		var u := i/9.0
		var x := lerpf(56,784,1.0-u if section%2 else u)
		var y := 281 + 27*sin(8*u+section*1.35) + 10*cos(13*u+chapter)
		stops.append(Vector2(x,y))
	path = Trail.new(stops)
	relief.reduced = reduced
	relief.mark(path,4,4,null)
	_fit()
	seek(0.0)
	for node in [_far,_middle,_moving,_stone,_rim]: node.queue_redraw()


func _fit() -> void:
	if _index<0: return
	for node in [_far,_middle,_moving,_stone,_rim]: node.scale = size/FRAME
	if relief.is_node_ready():
		relief.frame(_index,size,Rect2(Vector2.ZERO,size),null,relief.reduced)
	look(Vector2.ZERO)


func look(unit: Vector2) -> void:
	_view = Vector2.ZERO if relief.reduced or not is_visible_in_tree() else unit.clamp(-Vector2.ONE,Vector2.ONE)
	var pixels := (get_viewport().get_final_transform()*get_global_transform_with_canvas()).get_scale().abs()
	var shift := _view*Vector2(8,3)/pixels.max(Vector2.ONE*0.1)
	_far.position = shift
	_middle.position = shift*0.48
	_moving.position = _middle.position
	_rim.position = -shift*0.72
	relief.look(shift / size.max(Vector2.ONE))


func seek(time: float) -> void:
	relief.seek(time)
	_moving.queue_redraw()


func advance(delta: float) -> void:
	if paused or relief.reduced or not is_visible_in_tree(): return
	var last := relief.seconds
	relief.advance(delta)
	if last != relief.seconds: _moving.queue_redraw()


func _paint(canvas: Node2D, layer: int) -> void:
	if _index<0: return
	var brush := Plate.new(canvas,_index)
	match layer:
		0: brush.sky()
		1: brush.horizon()
		2: brush.motion(relief.seconds,relief.reduced)
		3: brush.route(path)
		4: brush.edge()
