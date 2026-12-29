extends "res://verification/desktop_entry.gd"

const Art := preload("res://r02/gear/art.gd")
const Detail := preload("res://r02/gear/chasing.gd")
const Atlas := preload("res://r02/gear/treasures.gd")
const MODELS := [
	[{"slot":0,"shape":"b"}, {"slot":1,"shape":"i"}, {"slot":12}],
	[{"slot":0,"shape":"c"}, {"slot":1,"shape":"h"}, {"slot":8}],
]
var _drawn := false
var _checked := false


# Сравниваем контуры до применения цвета, света, поворота и масштаба.
# Данные приходят из настоящих вызовов Art для всех трёх представлений.
class Trace:
	extends "res://r02/gear/chasing.gd"
	var contours: Array = []
	var cell := -1

	func _init(canvas: Control, radius: float, light: float, socket: bool, item: Dictionary) -> void:
		super(canvas, radius, light, socket, item)

	func carve(slot: int, index: int) -> void:
		cell = index
		super.carve(slot,index)

	func _panel(coords: Array, top: Color, base: Color, edge: Color, width := 1.1) -> void:
		contours.append(coords)
		super._panel(coords,top,base,edge,width)


class Proof:
	extends "res://r02/gear/art.gd"
	var trace: Trace
	var plates := []

	func _init(canvas: Control) -> void:
		super(canvas)

	func _chasing(item: Dictionary, radius: float, socket: bool) -> Chasing:
		trace = Trace.new(_canvas,radius,light,socket,item)
		return trace

	func _plate(tone: Color, vertices: Array) -> void:
		plates.append(vertices)
		super._plate(tone,vertices)

	func observe(view: int, item: Dictionary) -> Array:
		trace = null
		plates.clear()
		var at := Vector2(90,90)
		var slot: int = item.slot
		match view:
			0: tile(at,slot,item,18)
			1: showpiece(at,slot,item,72)
			2: icon(at,slot,item,27)
		if trace == null or trace.cell != Treasures.cell(slot,item): return []
		if view == 2 and slot < 2 and plates != [Chasing.blank(trace.cell)]: return []
		return trace.contours


static func samples(alternate := false) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for model: Dictionary in MODELS[int(alternate)]:
		for _column in 3:
			var item := model.duplicate()
			item.id = str(300 + result.size())
			item.rank = "+0"
			item.color = "#96caff"
			result.append(item)
	return result


# В строке меняется только id. Справа от крупной вещи видны рабочие
# размеры плитки и круглого значка, в том числе радиус меньше 20.
static func paint(canvas: Control, light := 0.0, alternate := false) -> void:
	var art := Art.new(canvas)
	art.light = light
	var items := samples(alternate)
	var cell := canvas.size / 3.0
	# Обе колонки значков сохраняют рабочие радиусы при масштабе 125%.
	var step := maxf(78.0,cell.x*0.18)
	var room := cell.x-2.0*step-6.0
	var large := minf(room*0.44,cell.y*0.398)
	for i in items.size():
		var corner := Vector2(i%3,i/3)*cell
		var item := items[i]
		var slot: int = item.slot
		canvas.draw_rect(Rect2(corner,cell),Color("08151d"))
		canvas.draw_rect(Rect2(corner,cell).grow(-2),Color("0d202d"))
		art.showpiece(corner+Vector2(room*0.5,cell.y*0.5),slot,item,large)
		for radius in [35,18]:
			var at := corner + Vector2(room+step*0.5,cell.y*(0.34 if radius==35 else 0.70))
			art.tile(at,slot,item,radius)
			art.icon(at+Vector2(step,0),slot,item,radius)


func _serials() -> bool:
	for missing in [{},{"id":""},{"id":"?"},{"id":null}]:
		if not _check(Detail.style_for(missing)==0,"Без номера должен оставаться исходный рисунок"):
			return false
	var ids := ["18446744073709551612","18446744073709551613","18446744073709551614"]
	for i in ids.size():
		if not _check(Detail.style_for({"id":ids[i]}) == i+1,
				"Длинные номера должны различаться с точностью до последней цифры"): return false
	return true


func _stable(art: Proof, item: Dictionary, view: int, original: Array) -> bool:
	var changed := item.duplicate(true)
	changed.pinned = true
	changed.rank = "+3"
	changed.key = "fresh"
	art.light = 1.0
	if not _check(art.observe(view,changed) == original,
			"Подсветка, закрепление, заточка и ключ команды не должны менять крой"): return false
	art.light = 0.0
	var other := item.duplicate()
	other.id = str(int(item.id)+1)
	art.observe(view,other)
	return _check(art.observe(view,item) == original,
			"Возврат к экземпляру должен восстановить все контуры")


func _matching(variants: Array) -> bool:
	for column in 3:
		var views: Array = variants[column]
		# Хотя бы один общий контур, отсутствующий у обеих соседних
		# вещей. Одного совпадения номера варианта было бы недостаточно.
		var unique := false
		for contour in views[0]:
			if contour not in views[1] or contour not in views[2]: continue
			unique = true
			for other in 3:
				if other == column: continue
				for drawing in variants[other]:
					if contour in drawing: unique = false
			if unique: break
		if not _check(unique,"Каждый вариант должен иметь свой контур во всех трёх представлениях"):
			return false
	return true


func _outline(item: Dictionary, contours: Array) -> bool:
	var style := Detail.style_for(item)
	if item.slot == 0:
		return _check(Detail.GUARDS[style] in contours and Detail.GRIP in contours
				and Detail.POMMELS[style] in contours, "Эфес должен сохранять все три части при уменьшении")
	if item.slot != 1: return true
	if not _check(Detail.CAPS[style] in contours, "Плечевая пластина должна оставаться видимой"): return false
	for panel: Array in contours:
		for p in Detail._points(panel):
			if p.y < 0: continue
			var limit := 14.5 if p.y >= 8.0 and p.y <= 17.0 else 18.0
			if not _check(absf(p.x) <= limit, "На талии и подоле не должно быть боковых выступов"): return false
	return true


func _pictures(canvas: Control) -> bool:
	var art := Proof.new(canvas)
	for alternate in [false,true]:
		var items := samples(alternate)
		var before := items.duplicate(true)
		for row in 3:
			var reference := items[row*3]
			var index := Atlas.cell(reference.slot,reference)
			var variants := []
			for column in 3:
				var item := items[row*3+column]
				if not _check(Atlas.cell(item.slot,item) == index and item.color == reference.color,
						"Все три образца должны иметь один профиль и одну редкость"): return false
				var views := []
				for view in 3:
					var contours := art.observe(view,item)
					if not _check(not contours.is_empty(),"Отделка должна быть на выбранном профиле"): return false
					if not _outline(item,contours): return false
					if not _stable(art,item,view,contours): return false
					views.append(contours)
				variants.append(views)
			if not _matching(variants): return false
		if not _check(items == before,"Оформление не должно менять данные вещей"): return false
	return true


func _render(canvas: Control, alternate: bool) -> void:
	if not _checked:
		_checked = _pictures(canvas)
		if not _checked: return
	paint(canvas,0.0,alternate)
	_drawn = true


func _run() -> void:
	if not _serials(): return
	var canvas := Control.new()
	root.add_child(canvas)
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for height in [1040,1107]:
		root.size = Vector2i(1710,height)
		root.content_scale_size = Vector2i(roundi(720.0*1710/height),720)
		for ratio in [1.0,1.25]:
			root.content_scale_factor = ratio
			for alternate in [false,true]:
				var show_sheet := _render.bind(canvas,alternate)
				_drawn = false
				canvas.draw.connect(show_sheet)
				canvas.queue_redraw()
				await process_frame
				await process_frame
				canvas.draw.disconnect(show_sheet)
				if not _check(_drawn and _checked and not errors.failed,
						"Лист экземпляров должен отрисоваться без ошибок"): return
	print("GL_GEAR_VARIANTS_OK")
	quit(0)
