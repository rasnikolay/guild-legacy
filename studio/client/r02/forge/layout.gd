extends RefCounted

# На узком экране изображение над карточками, на широком — рядом с прогнозом.
const Details := preload("res://r02/forge/details.gd")
const UI := preload("res://studio/design/ui.gd")
const Finish := preload("res://r02/forge/fittings.gd")
var host: Control
var window: Window
var saved: Vector2i
var physical: Vector2i
var zoom: float
var changing := false
var _limit := 0.0


func attach(control: Control) -> void:
	host = control
	control.resized.connect(arrange)
	control.visibility_changed.connect(update)
	control.tree_exiting.connect(release)
	control.get_node("Forecast/Scroll/Inset/Body").minimum_size_changed.connect(_fit_quote, CONNECT_DEFERRED)
	update()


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
	if host.get_viewport() == host.get_window():
		if window == null:
			window = host.get_window()
			saved = window.content_scale_size
			window.size_changed.connect(update)
		physical = window.size
		zoom = window.content_scale_factor
		if physical.x <= 0 or physical.y <= 0: return
		var canvas := Vector2i(clampi(roundi(720.0 * physical.x / physical.y), 740, 1280), 720)
		if window.content_scale_size != canvas:
			# В момент передачи холста прежняя сцена ещё может слушать size_changed.
			changing = true
			window.content_scale_size = canvas
			changing = false
	arrange()


func _place(node: Control, x: float, y: float, width: float, height: float) -> void:
	node.position = Vector2(x, y)
	node.size = Vector2(width, height)


func arrange() -> void:
	var f = host
	if not f.is_inside_tree() or not f._room.is_inside_tree(): return
	f._down = null
	var w: float = f.size.x
	var h: float = f.size.y
	if w <= 0 or h <= 0: return
	var narrow := w <= 930 or w / h < 1.4
	var compact := h < 660
	var top := 72 if not compact and not narrow else 60
	var pad := 14 if narrow else 20 if compact else 32
	var split := 0.0 if narrow else w - roundf(maxf(408, w * 460 / 1280))
	var comparison: bool = f._offer.get("context") == "Если надеть" and f._offer.has("worn")
	# Дополнительная строка сравнения занимает место над сметой.
	var floor_y := roundf(h * 0.46) if narrow else float(top)
	if narrow and compact and f._view.get("owner_id") == "": floor_y -= UI.INSET
	var width := w - split - pad * 2
	var left := split + pad
	var col := floorf(width * 0.46) if narrow else width
	var x := left + col + 16 if narrow else left
	var span := w - pad - x
	var tab_y := floor_y + (12 if narrow else 15 if compact else 30)
	var tab_h := 48 if compact or narrow else 52
	f._room.header = top
	f._room.margin = pad
	_place(f._room, 0, top, w if narrow or f._looking else split, (h if f._looking or not narrow else floor_y)-top)
	_place(f._desk, split, floor_y, w-split, h-floor_y)
	_place(f._head, 0, 0, w, top)
	_place(f.get_node("TopLine"),0,top-1,w,1)
	_place(f.get_node("BottomLine"),split,floor_y,w if narrow else 1,1 if narrow else h-floor_y)
	_header(f, w, top, pad, narrow)
	var lip := 4 if not narrow and not compact else 0
	_place(f._tabs,left-lip,tab_y,col+2*lip,tab_h)
	for button: Button in [f._sharpen,f._salvage]:
		Finish.tab(button, button.button_pressed, narrow)
		var offset := 0.0 if button == f._sharpen else col / 2
		_place(button,left+offset+4-(lip if button == f._sharpen else 0),tab_y+4,col/2-8+lip,tab_h-8)
	var card_y := tab_y + tab_h + (8 if compact else 12)
	var card_h := 68 if compact else 82
	Finish.finish(f.get_node("Pick"), "plain", 15)
	_place(f._card,left,card_y,col if narrow or not f.get_node("Pick").visible else col-90,card_h)
	_place(f.get_node("Pick"),left if narrow else left+col-82,card_y+card_h if narrow else card_y+(card_h-40)/2,col if narrow else 82.0,40)
	var begin := tab_y if narrow else card_y + card_h + (28 if f._receipt.visible else 6)
	# Обе цели разнесены даже при длинном прогнозе и быстром втором клике.
	var review_y := h - (106 if compact else 144)
	var confirm_y := h - (54 if compact else 84)
	# В узкой панели нет вторичных кнопок под ценой. При нехватке
	# подтверждение недоступно и резервировать его место незачем.
	if narrow and f._review.disabled: review_y = confirm_y
	if not narrow and f._message.visible:
		review_y = confirm_y - (66 if compact else 78)
	_limit = review_y - 6 - begin
	f._message.add_theme_font_size_override("font_size", 14 if compact or narrow else 15)
	f._message.max_lines_visible = 5 if narrow else 3
	if narrow:
		var height := minf(110, h-card_y-card_h-24)
		_place(f._message,left,card_y+card_h+12,col,height)
	else:
		_place(f._message,x,review_y,span,confirm_y-review_y-6)
	_place(f._receipt,left,card_y+card_h+(42 if narrow else 0),col,20)
	_place(f.get_node("Forecast"),x,begin,span,_limit)
	Details.fit(f._forecast, compact or narrow, comparison)
	Details.fit(f._item, compact)
	for button: Button in [f._review,f._confirm]:
		Finish.finish(button, "primary", 16 if compact else 18, "control")
		_place(button,x,review_y if button == f._review else confirm_y,span,44 if compact else 52)
	if f._confirm.visible and not f._confirm.disabled and f._mode == f.SHARPEN and f._training_key.is_empty():
		Finish.order(f._confirm, f._view, f._offer.confirm)
	var tools: Array[Button] = []
	for b: Button in [f._alloy, f._configure]:
		if b.visible: tools.append(b)
	for i in tools.size():
		var button := tools[i]
		var tw := (col-8)/2 if tools.size() == 2 else col
		Finish.finish(button, "plain", 14 if narrow else 16)
		button.add_theme_constant_override("icon_max_width", 18)
		_place(button, left + i*(tw+8), h-(50 if compact else 72), tw,40)
	_drawer(f, pad, top, floor_y, split, w, h, narrow)
	_fit_quote()
	for sheet: Control in [f._workshop, f._specialties]:
		sheet.pivot_offset = Vector2(640, 360)
		sheet.scale = Vector2.ONE * minf(w / 1280, h / 720)


func _fit_quote() -> void:
	if not is_instance_valid(host) or not host.is_inside_tree() or _limit <= 0: return
	var panel := host.get_node("Forecast") as PanelContainer
	var body := panel.get_node("Scroll/Inset/Body") as VBoxContainer
	panel.size.y = minf(_limit, body.get_combined_minimum_size().y + panel.get_theme_stylebox("panel").get_minimum_size().y)
	host.get_node("Review").position.y = panel.get_rect().end.y + 4


func _header(f, w: float, top: int, pad: int, narrow: bool) -> void:
	var px := 14 if narrow else 16
	var bw := ceilf(UI.face("text").get_string_size(f._back.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x) + (18 if narrow else 36)
	bw = maxf(bw, 100 if narrow else 132)
	Finish.finish(f._back, "plain", px)
	f._back.add_theme_stylebox_override("normal", UI.box(Color("0a141e"), UI.BRONZE))
	_place(f._back,pad, (top-40)/2, bw,40)
	var start := pad+bw+(12 if narrow else 22)
	var title: Label = f.get_node("Title")
	title.add_theme_font_size_override("font_size",25 if narrow else 35)
	_place(title,start,0,120 if narrow else 190,top)
	var stock_w := minf(w-start-(120 if narrow else 192)-pad, 534)
	f._stock.visible = not f._amounts.is_empty() and stock_w >= 248
	_place(f._stock,w-pad-stock_w,0,stock_w,top)


func _drawer(f, pad: int, top: int, floor_y: float, split: float, w: float, h: float, narrow: bool) -> void:
	var width := w-pad*2 if narrow else split-pad*2
	var height := floor_y-top-10 if narrow else minf(470, h-top-pad*2)
	var at := top+4.0 if narrow else roundf((h+top-height)/2)
	_place(f.get_node("Item"),0,0,w,h)
	_place(f._item,pad,at,width,height-50)
	Finish.finish(f._close_info, "normal", 16)
	_place(f._close_info,pad+width-148,at+height-42,148,40)
