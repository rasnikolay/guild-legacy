extends RefCounted

# Контуры и пропорции из circle.html. В снимке приходит только ключ значка.
const Light := preload("res://r02/progress/personal_art.gd")
const GOLD := Color("efc987")
const MINT := Color("9ff2d9")
const EDGE := Color("69898165")
const PATHS := {
	"a0":"M8 40l10-10m-5-7 12 12M18 25 34 8l7-1-1 7-17 16m-3-3L35 13M7 36l5 5",
	"a1":"M24 5 41 11C40 29 36 37 24 43 12 37 8 29 7 11Z M24 11l10 4q-1 14-10 21V11L14 15q1 14 10 21",
	"a2":"M8 12H35l-7-6m7 6-7 6M40 36H13l7-6m-7 6 7 6M8 22l8 3m16-2 8 3m-16-8v12",
	"a3":"M10 24H39L27 12m12 12L27 36M6 17h13M6 31h13m3-15 8 8-8 8",
	"a4":"M23 41C12 36 8 25 8 14l15-6 10 4M23 41q7-4 9-10M42 8 20 30m0-12v12h12m-5-8h14",
	"a5":"M5 22C2 9 17 4 24 16 32 4 46 9 43 22Q40 30 24 42 8 30 5 22m9 2h6l4-7 4 14 3-7h4",
	"a6":"M28 42C41 37 47 28 34 15q-1 6-5 8Q31 12 19 5C25 19 5 21 9 33q2 6 11 9-7-9 4-16-2 5 3 8t1 8Z",
	"a7":"M12 37 8 20Q8 8 24 6 40 8 40 20l-4 17-8 5-1-14 8-5-11 2-11-2 8 5-1 14Z M8 19l11-2 5-11 5 11 11 2M24 13v7m-11 9 3 6m19-6-3 6",
	"b0":"M11 9h15v12l5 4 8 2q4 2 3 7l-4 3H8v-9l5-6ZM13 16h7m-9 14 9 1 4 2h16M8 41h13m5 0h9",
	"b1":"M11 17a6 6 0 1 0 12 0 6 6 0 1 0-12 0M5 38v-4q12-16 24 0v4zM30 7v14m-7-7h14m-7 13h8m-4-4v8",
	"b2":"M24 4 40 12v13l-8 11-8 7-8-7-8-11V12Z M24 14l9 5-4 10-5 4-5-4-4-10Z M24 4v10M8 25l9-2m23 2-9-2",
	"b3":"M6 26l4 9 7-4q10-2 21 2L29 9Q22 21 12 24Z M9 25l4 8m5-12 5 10 1 8-6 1-3-8m19-20 8 19",
	"b4":"M7 10l12-4 12 4v4L18 19l-1 15Q7 27 7 10ZM24 23l10-4 9 4q-1 12-10 18c-6-4-9-10-9-18z M33 26v8m-4-4h8",
	"b5":"M7 32l11-11 9 9 7-7m-4-4h9v9M5 15h13M11.5 9v12m7 11 7 7 16-16",
	"b6":"M8 37 35 10m-8 0h9v9M8 37l2-8m-2 8 8-2M20 40 41 19m-7 0h7v7M7 26 28 5m-7 0h7v7",
	"b7":"M12 42V7q8-5 16 0t14 1l-5 8 5 7q-8 5-15 1t-15-1M8 41h9m8-31 2 5 5 2-5 1-2 4-2-4-5-1 5-2zM21 33h18l-5-5m5 5-5 5",
	"c0":"M4 24Q24 1 44 24 24 47 4 24Zm12 0a8 8 0 1 0 16 0 8 8 0 1 0-16 0m8-3v6m0-22v4m0 30v4",
	"c1":"M8 40C8 25 17 7 40 6q0 12-5 15l-9 1 6 3q-7 9-19 9M6 43l25-27",
	"c2":"M7 24h13m-7-7v14m12-16q9 9 0 18M31 9q15 15 0 30M19 11l4-4m-4 30 4 4",
	"c3":"M26 5 14 20h8L12 42l25-24h-9l6-13ZM5 13h9M4 27h10m15 7h12",
	"c4":"M8 24a16 16 0 1 0 32 0 16 16 0 1 0-32 0M24 4v11m0 18v11M4 24h11m18 0h11m-20-5 5 5-5 5-5-5z",
	"c5":"M6 17h21q8 0 8-6t-9-3M5 24h32q7 0 6 6t-10 2M9 31h10q5 0 5 5t-7 3",
	"c6":"M6 26l14-17 13 13-14 17zM17 25l4-5 4 4-4 5ZM27 10l14 12-14 17",
	"c7":"M17 6C20 19 21 20 33 23 21 26 20 27 17 40 14 27 13 26 2 23 13 20 14 19 17 6Z M32 4Q34 16 45 18 34 21 32 34M34 27l-3 8-7 2 7 2 2 6 2-6 7-2-6-2Z M17 19v8",
	"d0":"M5 37Q8 8 40 8 37 40 9 37M5 42l26-25M20 27V17m0 10h10",
	"d1":"M8 39 31 16l3 3-23 23ZM9 13Q23 3 35 15q7 7 5 21L29 20 22 15Z",
	"d2":"M12 14h24l5 12v13H7V26z M16 14l2-7h12l2 7M7 26h34M14 23v9m20-9v9M18 34h12",
	"d3":"M5 25l8-10 13-2 10 7 7 13-9 6H14l-9-7zM5 25l12 2 10-14M17 27l-3 12m3-12 13-1 6-6m-6 6 4 13",
	"d4":"M6 13h23l12 8H18Zm0 0v8l12 8h23v-8M18 21v8M6 26v4l12 8h23v-4m-23 0v4",
	"d5":"M5 9h38L29 26v12l-10 3V26Zm9 7h20M23 22h3",
	"d6":"M12 6h24M12 42h24M15 7q0 13 9 17-9 4-9 17M33 7q0 13-9 17 9 4 9 17M17 15h14m-13 22 6-7 6 7Z",
	"d7":"M5 27h35l-3 6H11ZM8 27V17A10 10 0 0 1 18 7h10a10 10 0 0 1 10 10v10M13 18h10M28 27V17a10 10 0 0 0-10-10M9 38a5 5 0 1 0 10 0 5 5 0 0 0-10 0m17 0a5 5 0 1 0 10 0 5 5 0 0 0-10 0m6-11 4-7",
	"r":"M24 6v26M14 40q10-4 10-13 0 9 10 13M8 40q12-4 12-11C20 20 5 30 5 16q3 6 11 5-7-6-1-12-1 9 9 11 10-2 9-11 6 6-1 12 8 1 11-5 0 14-15 13 0 9 12 11M20 10l4-6 4 6-4 5Z",
}
const CORNER := """<path d="M1 47V1h46M6 38V6h32M3 32C24 31 5 14 29 14L18 3M5 18l9 11Q14 5 32 3M4 4l9 9" fill="none" stroke="#cca765" stroke-width="1.5"/>
<path d="M4 4v9L13 4ZM18 18l9-2-11 11Z" fill="#edc979"/>"""
const VINE := """<path d="M39 18C87 54 97-15 177-8Q119-9 96 16C78 35 124 48 124 23Q124 10 113 16C104 23 119 28 118 21M39-21Q58-52 82-33C114-11 138-24 150-41M53 3Q121-44 157-12" stroke="#dab26b" stroke-width="1.3" fill="none"/>
<path d="M92-32Q93-26 97-25 93-24 92-18 91-24 87-25 91-26 92-32M157 1L161 9 157 16 153 9Z" fill="#ffe295"/>
<circle cx="172" cy="-8" r="2" fill="#ffecac"/>"""
const LEAF := """<g transform="translate(%s %s) rotate(%s) scale(%s)">
<path d="M0 0C-11-3-7-16 0-28 1-18 12-9 0 0Z" fill="%s"/>
<path d="M0 0Q-3-10 0-28Q0-17 1-9Z" fill="#e1cf8c" opacity=".58"/></g>"""
static var _icons := {}
static var _corner: Texture2D
static var _sprig: Texture2D


static func _image(body: String, view := "0 0 48 48", w := 96, h := 96) -> Texture2D:
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="%s">%s</svg>'
	var image := Image.new()
	if image.load_svg_from_string(svg % [w, h, view, body]) != OK:
		return null
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


static func icon(key: String) -> Texture2D:
	if not PATHS.has(key): key = "r"
	if not _icons.has(key):
		var line := '<path d="%s" fill="none" stroke="white" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>'
		_icons[key] = _image(line % PATHS[key])
	return _icons[key]


static func frame(panel: Control) -> void:
	var size := panel.size
	var across := Vector2(size.x, 0)
	panel.draw_polygon(PackedVector2Array([Vector2.ZERO, across, size, size - across]),
			PackedColorArray([Color("0d2b30"), Color("0d2b30"), Color("07191e"), Color("07191e")]))
	var bounds := Rect2(Vector2.ZERO, size)
	panel.draw_rect(bounds.grow(-0.5), Color("90764a"), false, 1)
	panel.draw_rect(bounds.grow(-4.5), Color("90764960"), false, 1)
	if _corner == null: _corner = _image(CORNER)
	for x in [0, 1]:
		for y in [0, 1]:
			panel.draw_set_transform(size * Vector2(x, y), 0, Vector2(1 - 2*x, 1 - 2*y))
			panel.draw_texture_rect(_corner, Rect2(0, 0, 39, 39), false)
	panel.draw_set_transform(Vector2.ZERO)


static func crest(panel: Control, center: Vector2, height: float, key: String, group: int) -> void:
	if _sprig == null:
		var body := VINE
		for i in 8:
			body += LEAF % [58 + 12*i, 22 - sin(i * 0.22)*28, 124 if i%2 else 45,
					0.89 - i*0.038, "#b3925b" if i%2 else "#648e70"]
		_sprig = _image(body, "0 -65 185 130", 370, 260)
	var scale := height / 130.0
	for side in [-1, 1]:
		panel.draw_set_transform(center, 0, Vector2(side, 1) * scale)
		panel.draw_texture_rect(_sprig, Rect2(0, -65, 185, 130), false)
	panel.draw_set_transform(center, 0, Vector2.ONE * scale)
	for i in 72:
		var ray := Vector2.from_angle(i * TAU / 72)
		panel.draw_line(ray * 52, ray * (67 if i%3 == 0 else 59), Color("b09a66a0"), 1, true)
	var shade := Color("39464a") if group == 0 else Color("3e473c") if group == 3 else Color("144542")
	panel.draw_circle(Vector2.ZERO, 55, Color("08242a"), true, -1, true)
	panel.draw_circle(Vector2.ZERO, 50, Color("0e3336"), true, -1, true)
	panel.draw_circle(Vector2.ZERO, 44, shade, true, -1, true)
	for radius in [55, 50, 44]:
		panel.draw_arc(Vector2.ZERO, radius, 0, TAU, 96, GOLD if radius != 50 else Color("b18a50"), 1.65, true)
	for i in 40:
		var tick := Vector2.from_angle(i * TAU / 40)
		panel.draw_line(tick * 39, tick * (42 if i%2 else 40), Color("c29b5ae6"), 1, true)
	Light.glow(panel, Vector2.ZERO, 96, Color("65e9c52d"))
	for i in 4:
		panel.draw_set_transform(center, TAU * i / 4, Vector2.ONE * scale)
		panel.draw_colored_polygon(PackedVector2Array([Vector2(0,-63), Vector2(7,-52),
				Vector2(0,-43), Vector2(-7,-52)]), GOLD)
		panel.draw_colored_polygon(PackedVector2Array([Vector2(0,-59), Vector2(4,-52),
				Vector2(0,-47), Vector2(-4,-52)]), Color("16897a"))
	panel.draw_set_transform(center, 0, Vector2.ONE * scale)
	panel.draw_texture_rect(icon(key), Rect2(-34,-34,68,68), false, Color("ffe4a0"))
	panel.draw_set_transform(Vector2.ZERO)


static func jewel(canvas: CanvasItem, at: Vector2, height: float) -> void:
	var r := height * 0.5
	var top := at + Vector2.UP * r
	var base := at + Vector2.DOWN * r
	var left := at + Vector2.LEFT * r * 0.76
	var right := at + Vector2.RIGHT * r * 0.76
	canvas.draw_colored_polygon(PackedVector2Array([top, right, base, left]), Color("a9672f"))
	canvas.draw_colored_polygon(PackedVector2Array([top, right, at, left]), Color("ffd379"))
	canvas.draw_colored_polygon(PackedVector2Array([at.lerp(top,0.72), at.lerp(right,0.5),
			at.lerp(base,0.55), at.lerp(left,0.5)]), Color("fff7de"))
	canvas.draw_polyline(PackedVector2Array([top, right, base, left, top]), Color("ffe5a0"), 1, true)
