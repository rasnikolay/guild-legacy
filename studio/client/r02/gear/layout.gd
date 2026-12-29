extends RefCounted

# Две сетки на одном наборе кнопок. При смене ширины остаются фокус,
# удерживаемая вещь и открытая панель, меняется только геометрия.
const Row := preload("res://r02/gear/row.gd")
var host: Control
var window: Window
var saved: Vector2i
var changing := false
var physical: Vector2i
var zoom: float


func attach(control: Control) -> void:
	host = control
	control.resized.connect(arrange)
	control.visibility_changed.connect(update)
	control.tree_exiting.connect(release)
	update()
	arrange()


func release() -> void:
	if not is_instance_valid(window): return
	var old := window
	window = null
	old.size_changed.disconnect(update)
	old.content_scale_size = saved


func update() -> void:
	if changing or not host.is_inside_tree(): return
	if not host.is_visible_in_tree():
		release()
		return
	if host.get_viewport() != host.get_window(): return
	if window == null:
		window = host.get_window()
		saved = window.content_scale_size
		window.size_changed.connect(update)
	physical = window.size
	if physical.y <= 0 or physical.x <= 0: return
	zoom = window.content_scale_factor
	var width := clampi(roundi(720.0*physical.x/physical.y),740,1280)
	var canvas := Vector2i(width,720)
	if window.content_scale_size != canvas:
		changing = true
		window.content_scale_size = canvas
		changing = false
	arrange()


static func place(node: Control, rect: Rect2) -> void:
	node.position = rect.position
	node.size = rect.size


static func center(host_size: Vector2, page: Control, extent: Vector2) -> void:
	page.size = extent
	page.pivot_offset = extent/2
	page.position = (host_size-extent)/2
	page.scale = Vector2.ONE*minf(host_size.x/extent.x,host_size.y/extent.y)


# Центрируем всю сетку один раз, а шрифт увеличиваем внутри отведённого
# места. Подпись действия должна по-прежнему помещаться вместе со значком.
static func button_size(button: Button, base: int, factor: float) -> void:
	var points := roundi(base * factor)
	var font := button.get_theme_font("font")
	var available := button.size - button.get_theme_stylebox("normal").get_minimum_size()
	if button.icon != null: available.x -= 24
	while points > 15 and (font.get_height(points) > available.y or
			font.get_string_size(button.text,HORIZONTAL_ALIGNMENT_LEFT,-1,points).x > available.x):
		points -= 1
	if button.get_theme_font_size("font_size") != points:
		button.add_theme_font_size_override("font_size",points)


func size_actions() -> void:
	var g = host
	if g._review.visible: return
	var factor: float = g._board.text_scale
	for button: Button in [g._equip,g._trial,g._forge,g._goal,g._fit,g._others,g._hold,g._retry,g._pin,
			g._more,g._undo,g._collections,g._open_sets,g._filter,g._sort,g.heroes] + g._rings + g._party:
		if not button.visible or button.size.x <= 0: continue
		var base := 21 if button in [g._fit,g._equip] else 17
		if button in [g._filter,g._sort]: base = 15
		if button in [g._more,g._collections]: base = 18
		button_size(button,base,factor)


func arrange() -> void:
	var g = host
	if not g.is_inside_tree() or not g._review.is_inside_tree() or g.size.y <= 0 or g.size.x <= 0: return
	var b = g._board
	var narrow: bool = g.size.x/g.size.y < 1.48
	b.narrow = narrow
	b.text_scale = clampf(zoom,1.0,1.25)
	center(g.size,b,Vector2(820,770) if narrow else Vector2(1280,720))
	g._review.layout(narrow,b.text_scale)
	if g._review.visible:
		# Освобождённые кнопки получат новые координаты при release().
		return
	for i in g._slots.size():
		var left: bool = i in b.LEFT
		var row: int = (b.LEFT if left else b.RIGHT).find(i)
		place(g._slots[i], Rect2(5 if left else 269,74+row*53,58,48) if narrow
			else Rect2(32 if left else 317,76+row*68,72,60))
	place(g._back,Rect2(12 if narrow else 32,16,48,44))
	place(g.heroes,Rect2(336,12,151,46) if narrow else Rect2(676,16,194,46))
	place(g._collections,Rect2(493,12,98,46) if narrow else Rect2(879,16,114,46))
	place(g._open_sets,Rect2(598,12,98,46) if narrow else Rect2(1002,16,123,46))
	place(g._undo,Rect2(704,12,108,46) if narrow else Rect2(1135,16,113,46))
	for i in 3:
		place(g._party[i],Rect2(67+i*90,12,84,46) if narrow else Rect2(295+i*127,16,119,46))
	place(g._filter,Rect2(7,505,179,42) if narrow else Rect2(417,123,176,43))
	place(g._sort,Rect2(193,505,134,42) if narrow else Rect2(602,123,146,43))
	place(g._prev,Rect2(7,716,53,43) if narrow else Rect2(417,576,50,43))
	place(g._next,Rect2(274,716,53,43) if narrow else Rect2(698,576,50,43))
	place(g._pin,Rect2(339,703,149,50) if narrow else Rect2(417,633,161,55))
	place(g._more,Rect2(498,703,150,50) if narrow else Rect2(588,633,160,55))
	place(g._retry,Rect2(658,703,150,50) if narrow else Rect2(518,76,108,39))
	place(g._goal,Rect2(339,646,149,47) if narrow else Rect2(32,633,102,55))
	place(g._fit,Rect2(498,646,150,47) if narrow else Rect2(142,633,148,55))
	place(g._others,Rect2(658,646,150,47) if narrow else Rect2(298,633,107,55))
	place(g._hold,Rect2(658,703,150,50) if narrow else Rect2(634,76,114,39))
	var x := 339 if narrow else 778
	place(g._trial,Rect2(x+188,76,137,42))
	place(g._forge,Rect2(x+333,76,137,42))
	place(g._equip,Rect2(x,589 if narrow else 633,470,48 if narrow else 55))
	for i in 2:
		place(g._rings[i],Rect2(x+i*242,126,228,42))
	place(b.pair,Rect2(x,76,470,466 if narrow else 498))
	place(b.get_node("Notice"),Rect2(x,544 if narrow else 577,470,42 if narrow else 50))
	place(g._stroke,Rect2(x,584 if narrow else 629,470,2))
	place(b.details,Rect2(x,174,470,365 if narrow else 398))
	place(g._bar,Rect2(312,551,14,156) if narrow else Rect2(733,176,14,390))
	var stock = g._catalog
	stock.columns = 6 if narrow else 5
	stock.count = 18 if narrow else 30
	for i in g._rows.size():
		var col: int = i%stock.columns
		var row: int = i/stock.columns
		place(g._rows[i],Rect2(8+col*54,554+row*53,48,47) if narrow
			else Rect2(420+col*68,175+row*66,55,55))
	if stock.full:
		# При смене размера страницы прежняя кнопка получит новый ID.
		var focused := host.get_viewport().gui_get_focus_owner()
		var in_grid: bool = focused is Row and focused in g._rows
		var id: String = g._selected_id
		if in_grid and stock.held.is_empty():
			id = focused._item.get("id","")
		var found: bool = stock.reveal(id)
		if not found: stock.start -= stock.start%stock.count
		g._grid()
		if in_grid:
			var index: int = g._index_of(stock.rows,id) - stock.start
			if found and index >= 0 and index < stock.count:
				g._rows[index].grab_focus()
			else:
				g._filter.grab_focus()
	if g._choice.visible: g._choice.reposition()
	g._notice.add_theme_font_size_override("font_size",b.points(17))
	b.get_node("Details/Text").add_theme_font_size_override("font_size",b.points(18))
	g._controls()
	b.refresh_pair()
