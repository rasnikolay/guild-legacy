extends "res://r02/forge/interior.gd"

# Оба интерьера нарисованы на холсте 1672 × 941. Камера, управление,
# подсветка и область щелчка по фигуре общие с кузницей.
const INN := preload("inn.png")
var hostess := smith
var table := bench
var door := Spot.new()


func _ready() -> void:
	header = 0
	super()
	_caption(hostess, "Гости", "У стойки · познакомиться со спутниками")
	_caption(table, "Спутники", "У очага · спутники гильдии")
	_add(door, "Во двор", "Выйти во двор")
	door.add_theme_font_override("font", UI.face("item"))
	for state in UI.STATES:
		door.add_theme_stylebox_override(state, table.get_theme_stylebox(state))
	door.visible = false


func _caption(spot: Spot, title: String, hint: String) -> void:
	spot.text = title
	spot.tooltip_text = hint
	spot.accessibility_name = hint


func present(guests: bool, preview: bool) -> void:
	update(guests, true, false, preview)
	if not preview:
		inspect.tooltip_text = "Осмотреть таверну без панели"
		inspect.accessibility_name = inspect.tooltip_text


func arrange() -> void:
	# На невысокой панораме оставляем в кадре лицо хозяйки и стол у очага.
	if _step == 0:
		_aim = Vector2(0.445, 0.34)
	super.arrange()
	if door.is_inside_tree():
		super._place(door, Vector2(0.90, 0.45), 0.31, size.y < 360)


func _place(spot: Spot, _point: Vector2, _height: float, compact: bool) -> void:
	if looking:
		spot.hide()
	elif spot == hostess:
		# На узком холсте столешница обрезана. Сдвигаем подпись к краю стойки.
		var at := Vector2(0.48, 0.55) if compact else Vector2(0.295, 0.79)
		super._place(spot, at, 0.39 if compact else 0.67, compact)
	else:
		super._place(spot, Vector2(0.678, 0.565), 0.24, compact)


func _draw() -> void:
	draw_texture_rect(INN, _picture, false)
	for i in 32:
		var step := size.y * 0.18 / 32
		draw_rect(Rect2(0, size.y - (i+1)*step, size.x, step+0.25), Color(0.08,0.04,0.02,0.5*(1-i/32.0)))
	draw_style_box(UI.box(Color("071119eb"), UI.BRONZE), _lens.grow(1))
	for button in [center, closer, inspect]:
		var start: Vector2 = button.position - Vector2(4 if size.y >= 360 else 0, 0)
		draw_line(start, start + Vector2(0, 40), Color("d6ba8650"), 1)
