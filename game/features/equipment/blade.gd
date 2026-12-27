extends Control

# Один рисунок для большого клинка и миниатюр. Ось проходит вдоль лезвия.
var wide := false:
	set(value):
		wide = value
		queue_redraw()

var gleam := 1.0:
	set(value):
		gleam = value
		queue_redraw()

const INK := Color("#0c151c")
const BRASS := Color("#c38a48")
const LIGHT := Color("#ffe4a3")
const SHADE := Color("#72432c")


func _draw() -> void:
	var zoom := minf(size.x / 400.0, size.y / 315.0)
	var center := size * 0.5
	var angle := deg_to_rad(-37.5)
	var base := Vector2(-96, -21 if wide else -13)
	var top := Vector2(118, -23) if wide else Vector2(137, -10)
	var tip := Vector2(205, -28) if wide else Vector2(205, 0)
	var heel := Vector2(156, 28) if wide else Vector2(137, 10)
	var lower := Vector2(base.x, -base.y)
	var outline := PackedVector2Array([base, top, tip, heel, lower, base])
	draw_set_transform(center + Vector2(4, 9) * zoom, angle, Vector2.ONE * zoom)
	var shadow := Color("#030b1199")
	draw_colored_polygon(outline.slice(0, 5), shadow)
	draw_line(Vector2(-201, 0), Vector2(-94, 0), shadow, 22, true)
	draw_line(Vector2(-91, -60), Vector2(-91, 60), shadow, 15, true)

	draw_set_transform(center, angle, Vector2.ONE * zoom)
	var ridge := Vector2(142, 0)
	var root := Vector2(-96, 0)
	draw_polygon([base, top, ridge, root], [
		Color("#77929e"), Color("#faffff"), Color("#b4d4de"), Color("#dae6e5")
	])
	draw_polygon([root, ridge, heel, lower], [
		Color("#354958"), Color("#95b2bf"), Color("#587386"), Color("#233742")
	])
	draw_colored_polygon([top, tip, ridge], Color("#ebf7fa"))
	draw_colored_polygon([ridge, tip, heel], Color("#96b3c2"))
	draw_polyline(outline, INK, 3, true)
	draw_polyline([base, top, tip], Color("#fcffff"), 2, true)
	draw_polyline([lower, heel, tip], Color("#c5dfe6"), 2, true)
	draw_line(root, ridge, Color("#f3f8f6"), 1.5, true)
	if wide:
		draw_colored_polygon([Vector2(-87, -12), Vector2(135, -12),
			Vector2(114, -6), Vector2(-87, -6)], Color("#476270"))
		draw_line(Vector2(-62, -9), Vector2(103, -9), LIGHT, 1.5, true)
		draw_line(Vector2(148, 23), Vector2(165, 2), Color("#5d798b"), 2, true)
	else:
		draw_colored_polygon([Vector2(-80, -4), Vector2(84, 0),
			Vector2(-80, 4)], Color("#395565"))
		draw_line(Vector2(-70, 0), Vector2(43, 0), Color("#9fc1c9"), 1.5, true)
	_draw_hilt()
	if gleam > 0.0 and gleam < 1.0:
		_draw_gleam()


func _draw_gleam() -> void:
	# Блик проходит по ребру между гардой и остриём, не меняя габаритов клинка.
	var center := Vector2(lerpf(-42, 136, gleam), 0)
	var light := Color("#fff3c9")
	light.a = sin(PI * gleam)
	draw_line(center - Vector2(34, 0), center + Vector2(16, 0), light, 4, true)
	draw_colored_polygon([
		center - Vector2(6, 0), center - Vector2(0, 20),
		center + Vector2(6, 0), center + Vector2(0, 20)
	], light)


func _draw_hilt() -> void:
	draw_rect(Rect2(-190, -10, 95, 20), INK)
	for turn in 8:
		var x := -184 + turn * 10
		draw_polygon([Vector2(x, -8), Vector2(x + 9, -8),
			Vector2(x + 4, 8), Vector2(x - 5, 8)], [
			Color("#ac7050"), Color("#75422e"), Color("#311d20"), Color("#562e23")
		])
	for x in [-187, -111]:
		draw_rect(Rect2(x, -11, 7, 22), BRASS)
		draw_rect(Rect2(x, -10, 6, 6), LIGHT)
		draw_rect(Rect2(x, 6, 7, 5), SHADE)
	var pommel := Vector2(-195, 0)
	draw_circle(pommel, 15, INK, true, -1, true)
	draw_circle(pommel, 13, BRASS, true, -1, true)
	draw_arc(pommel, 12, PI, TAU, 20, LIGHT, 3, true)
	draw_circle(pommel, 8, SHADE, true, -1, true)
	draw_circle(pommel, 5, LIGHT, true, -1, true)

	# Два крыла гарды выгнуты в сторону острия.
	for side in [-1, 1]:
		var reach := 69 if wide else 58
		var outer := Vector2(-69, reach * side)
		var corner := Vector2(-90, (reach - 6) * side)
		var inner := Vector2(-84, (reach - 22) * side)
		var edge := Vector2(-72, (reach - 17) * side)
		var back := Vector2(-106, 0)
		var front := Vector2(-79, 0)
		draw_colored_polygon([back, corner, outer, edge, inner, front], BRASS)
		draw_colored_polygon([back, corner, outer, Vector2(-94, 0)], SHADE)
		draw_polyline([back, corner, outer, edge, inner, front], INK, 2, true)
		draw_polyline([corner, outer, edge], LIGHT, 3, true)
		draw_line(inner, front, LIGHT, 2, true)
	var mount := PackedVector2Array([
		Vector2(-113, 0), Vector2(-93, -23), Vector2(-55, 0), Vector2(-93, 23)
	])
	draw_polygon(mount, [BRASS, LIGHT, BRASS, SHADE])
	draw_polyline([mount[0], mount[1], mount[2], mount[3], mount[0]], INK, 2, true)
	var stone := Color("#ce6245") if wide else Color("#4db9bb")
	draw_polygon([Vector2(-105, 0), Vector2(-92, -13),
		Vector2(-74, 0), Vector2(-92, 13)], [INK, stone.lightened(0.5), stone, INK])
	draw_line(Vector2(-102, 0), Vector2(-92, -10), Color("#fff9d8"), 2, true)
