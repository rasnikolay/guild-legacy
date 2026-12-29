extends RefCounted

# Две сетки на одном наборе кнопок. При смене ширины остаются фокус,
# удерживаемая вещь и открытая панель, меняется только геометрия.
const Stock := preload("stock.gd")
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
	if button.icon != null: available.x -= button.get_theme_constant("icon_max_width")+4
	while points > 15 and (font.get_height(points) > available.y or
			font.get_string_size(button.text,HORIZONTAL_ALIGNMENT_LEFT,-1,points).x > available.x):
		points -= 1
	if button.get_theme_font_size("font_size") != points:
		button.add_theme_font_size_override("font_size",points)


func size_actions() -> void:
	var g = host
	if g._review.visible: return
	var factor: float = g._board.text_scale
	var narrow: bool = g._board.narrow
	if g._board.solo:
		place(g.heroes,Rect2(270,12,212,46) if narrow else Rect2(414,12,342,46))
	else:
		place(g.heroes,Rect2(336,12,151,46) if narrow else Rect2(708,12,192,46))
	g.heroes.add_theme_constant_override("icon_max_width",32 if narrow else 40)
	g.heroes.fit_caption()
	var shift := 0 if g._undo.visible else (116 if narrow else 122)
	place(g._collections,Rect2(493+shift,12,98,46) if narrow else Rect2(916+shift,12,106,46))
	place(g._open_sets,Rect2(598+shift,12,98,46) if narrow else Rect2(1030+shift,12,108,46))
	place(g._retry,Rect2(515,126,108,44) if narrow else Rect2(650,78,106,40))
	if narrow:
		place(g._hold,Rect2(670,126,138,44) if g._board.inventory_tab else Rect2(515,126,108,44))
	else:
		place(g._hold,Rect2(540,78,104,40) if g._retry.visible else Rect2(632,78,124,40))
	for button: Button in [g._inventory_tab,g._compare_tab,g._equip,g._trial,g._forge,g._fit_menu,g._goal,g._fit,g._others,g._hold,g._retry,g._pin,
			g._more,g._undo,g._collections,g._open_sets,g._filter,g._quality,g._sort,g._reset,g.heroes] + g._rings + g._party:
		if not button.visible or button.size.x <= 0: continue
		var base := 21 if button == g._equip else (18 if button in [g._fit,g._fit_menu] else 16)
		if button in [g._filter,g._quality,g._sort,g._reset]: base = 17 if narrow else 15
		if button in [g._more,g._collections,g._inventory_tab,g._compare_tab]: base = 18
		button_size(button,base,factor)


func arrange() -> void:
	var g = host
	if not g.is_inside_tree() or not g._review.is_inside_tree() or g.size.y <= 0 or g.size.x <= 0: return
	var b = g._board
	var narrow: bool = g.size.x/g.size.y < 1.48
	var focused := g.get_viewport().gui_get_focus_owner()
	var in_grid: bool = focused is Row and focused in g._rows
	var changed: bool = b.narrow != narrow
	if changed:
		var source: Control = g._choice.source if g._choice.visible else focused
		b.inventory_tab = narrow and ((in_grid and g._browsing) or source in [g._filter,g._quality,g._sort,g._reset,g._prev,g._next])
	b.narrow = narrow
	b.text_scale = clampf(zoom,1.0,1.25)
	center(g.size,b,Vector2(820,770) if narrow else Vector2(1280,720))
	g._review.layout(narrow,b.text_scale)
	if g._review.visible:
		# Освобождённые кнопки получат новые координаты при release().
		return
	b.portrait.arrange(narrow,b.text_scale)
	for i in g._slots.size():
		var left: bool = i in b.LEFT
		var row: int = (b.LEFT if left else b.RIGHT).find(i)
		place(g._slots[i], Rect2(4 if left else 259,82+row*85,68,76) if narrow
			else Rect2(2 if left else 316,81+row*79,82,76))
	place(g._back,Rect2(12 if narrow else 20,13,48,44))
	place(g._undo,Rect2(704,12,108,46) if narrow else Rect2(1146,12,114,46))
	for i in 3:
		g._party[i].add_theme_constant_override("icon_max_width",18 if narrow else 30)
		place(g._party[i],Rect2(67+i*90,12,84,46) if narrow else Rect2(296+i*136,9,128,52))
	place(g._inventory_tab,Rect2(339,77,228,43))
	place(g._compare_tab,Rect2(581,77,228,43))
	place(g._filter,Rect2(339,178,228,48) if narrow else Rect2(414,124,166,40))
	place(g._quality,Rect2(581,178,228,48) if narrow else Rect2(590,124,166,40))
	place(g._sort,Rect2(339,236,228,48) if narrow else Rect2(414,172,166,40))
	place(g._reset,Rect2(581,236,228,48) if narrow else Rect2(590,172,166,40))
	place(g._prev,Rect2(339,634,66,50) if narrow else Rect2(414,588,48,42))
	place(g._next,Rect2(743,634,66,50) if narrow else Rect2(708,588,48,42))
	place(g._fit_menu,Rect2(78,556,175,50) if narrow else Rect2(92,640,216,54))
	place(g._pin,Rect2(765,126,44,44) if narrow else Rect2(967,76,150,44))
	place(g._more,Rect2(628,126,132,44) if narrow else Rect2(1124,76,136,44))
	place(g._trial,Rect2(78,620,175,50) if narrow else Rect2(414,640,166,54))
	place(g._forge,Rect2(78,684,175,50) if narrow else Rect2(590,640,166,54))
	var x := 339 if narrow else 790
	var bottom := 698 if narrow else 640
	place(g._equip,Rect2(x,bottom,470,56))
	for i in 2:
		place(g._rings[i],Rect2(x+i*242,180 if narrow else 130,228,42))
	place(b.pair,Rect2(x,126 if narrow else 76,470,bottom-(196 if narrow else 146)))
	place(b.get_node("Notice"),Rect2(x,bottom-64,470,56))
	place(g._stroke,Rect2(x,bottom-4,470,2))
	place(b.details,Rect2(x,224 if narrow else 174,470,bottom-(294 if narrow else 244)))
	place(g._bar,Rect2(802,300,14,316) if narrow else Rect2(755,224,12,350))
	var stock = g._catalog
	stock.columns = Stock.NARROW_COLUMNS if narrow else Stock.WIDE_COLUMNS
	stock.count = Stock.NARROW_COUNT if narrow else Stock.WIDE_COUNT
	for i in g._rows.size():
		var col: int = i%stock.columns
		var row: int = i/stock.columns
		place(g._rows[i],Rect2(342+col*79,300+row*109,70,98) if narrow
			else Rect2(414+col*87,224+row*91,81,86))
	if stock.full:
		# При смене размера страницы прежняя кнопка получит новый ID.
		var id: String = g._selected_id
		if in_grid and stock.held.is_empty():
			id = focused._item.get("id","")
		var found: bool = stock.reveal(id)
		if not found: stock.start -= stock.start%stock.count
		g._grid()
		if in_grid and (not narrow or b.inventory_tab):
			var index: int = g._index_of(stock.rows,id) - stock.start
			if found and index >= 0 and index < stock.count:
				g._rows[index].grab_focus()
			else:
				g._filter.grab_focus()
	if changed and not stock.full: g._grid()
	if g._choice.visible: g._choice.reposition()
	if g._fitting.visible: g._fitting.reposition()
	g._notice.add_theme_font_size_override("font_size",b.points(17))
	b.get_node("Details/Text").add_theme_font_size_override("font_size",b.points(18))
	g._controls()
	b.refresh_pair()
	if changed and (focused in [g._inventory_tab,g._compare_tab] or (in_grid and narrow and not b.inventory_tab)):
		g._restore()
