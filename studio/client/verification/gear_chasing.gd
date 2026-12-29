extends "res://verification/desktop_entry.gd"

const Art := preload("res://r02/gear/art.gd")
const Detail := preload("res://r02/gear/chasing.gd")
const Atlas := preload("res://r02/gear/treasures.gd")
const GROUPS := ["abcdefg","hi","jk","lm"]
const ACTIVE := Color("183545")
const REST := Color("0d202d")
var _drawn := false
var _intact := true


static func samples() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for slot in GROUPS.size():
		for shape in GROUPS[slot]:
			result.append({"slot":slot,"shape":shape,"color":"#96caff"})
	for slot in range(4,16):
		result.append({"slot":slot,"color":"#c6cfd3"})
	for family in [1,2,5]:
		result.append({"slot":12,"color":"#9ce3b9","part":{"family":family,"index":1}})
	return result


# Для съёмки подсоединить paint к draw полноэкранного Control.
# Повторный кадр меняет только свет, а не содержимое и размер ячеек.
static func paint(canvas: Control, light: float, items: Array[Dictionary]) -> void:
	var art := Art.new(canvas)
	art.light = light
	var unit := minf(canvas.size.x / 7.0,canvas.size.y / 4.0)
	var origin := (canvas.size-Vector2(7,4)*unit)*0.5
	canvas.draw_rect(Rect2(Vector2.ZERO,canvas.size),Color("08151d"))
	for i in items.size():
		var item := items[i]
		var slot: int = item.slot
		var corner := origin + Vector2(i%7,i/7)*unit
		canvas.draw_rect(Rect2(corner,Vector2.ONE*unit).grow(-2),REST.lerp(ACTIVE,light*0.35))
		art.showpiece(corner+Vector2(0.5,0.35)*unit,slot,item,unit*0.30)
		art.tile(corner+Vector2(0.29,0.80)*unit,slot,item,unit*0.16)
		art.icon(corner+Vector2(0.71,0.80)*unit,slot,item,unit*0.16)


func _render(canvas: Control, light: float) -> void:
	var data := samples()
	var before := data.duplicate(true)
	paint(canvas,light,data)
	_drawn = true
	_intact = _intact and before == data


func _forms() -> bool:
	var profiles := {}
	for item in samples():
		var slot: int = item.slot
		var index := Atlas.cell(slot,item)
		if not _check(is_finite(Detail.orientation(slot,index)), "Поворот должен быть конечным"): return false
		if not item.has("shape"): continue
		if not _check(not profiles.has(index) and Detail.finish(index) == 0,
				"У каждой формы должен быть свой профиль без подмены семейной окраской"): return false
		profiles[index] = true
		item.id = "2048"
		item.pinned = true
		if not _check(index == Atlas.cell(slot,item),"Номер и закрепление не должны менять форму"): return false
	return _check(profiles.size() == 13,"Проверка должна включать все профили")


func _materials() -> bool:
	var tones := []
	for family in [1,2,5]:
		var item := {"part":{"family":family}}
		var left := Detail.finish(Atlas.cell(12,item))
		var right := Detail.finish(Atlas.cell(13,item))
		if not _check(left == right and Detail.ENAMEL[left] not in tones,
				"Огранка должна сохранять расцветку семейства при смене руки"): return false
		tones.append(Detail.ENAMEL[left])
	return true


func _edges() -> bool:
	var seen := []
	for shape in GROUPS[0]:
		var rows := Detail.profile(Atlas.cell(0,{"shape":shape}))
		if not _check(rows.size()>=3 and rows not in seen,
				"Профили должны различаться до добавления отделки"): return false
		var y := -INF
		for row in rows:
			if not _check(row.x < row.y and row.y < row.z and row.w > y and absf(row.w)<=38.0,
					"Ребро и выточка должны идти между кромками без перегиба"): return false
			y = row.w
		seen.append(rows)
	return true


func _run() -> void:
	if not _forms() or not _materials() or not _edges(): return
	var canvas := Control.new()
	root.add_child(canvas)
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for height in [1040,1107]:
		root.size = Vector2i(1710,height)
		for ratio in [1.0,1.25]:
			root.content_scale_factor = ratio
			for value in [0.0,1.0]:
				var draw_sheet := _render.bind(canvas,value)
				_drawn = false
				canvas.draw.connect(draw_sheet)
				canvas.queue_redraw()
				await process_frame
				await process_frame
				canvas.draw.disconnect(draw_sheet)
				if not _check(_drawn and _intact and not errors.failed,
						"Все три представления должны рисоваться без изменений данных"): return
	print("GL_GEAR_CHASING_OK")
	quit(0)
