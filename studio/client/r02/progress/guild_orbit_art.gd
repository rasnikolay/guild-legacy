extends RefCounted

# Авторские векторные контуры эскиза. Изображения общие для всех открытий карты.
const DEEP := 0
const AVAILABLE := 1
const OWNED := 2
const PREVIEW := 3
const DIAL_SIZE := Vector2(1260, 840)
const PALETTES := [
	["789995", "233f43", "0a1f26", "bcd1ca", "325054"],
	["bfe3de", "3c6870", "153b44", "eafff8", "598c91"],
	["dcab61", "986627", "482f16", "ffebac", "895625"],
	["7af4ce", "1a7865", "083933", "dbfff2", "36a98d"],
]
const INK := [Color("c4d6cf"), Color("efffff"), Color("ffe6a4"), Color("defff4")]
const CardArt := preload("res://r02/progress/guild_card_art.gd")
const GLYPHS := CardArt.PATHS
const GOLD := """<defs>
<linearGradient id="gold" x1="0" x2="0.35" y1="0" y2="1">
<stop offset="0" stop-color="#fff1b1"/><stop offset="0.34" stop-color="#e4b468"/>
<stop offset="0.63" stop-color="#876538"/><stop offset="1" stop-color="#e9c27a"/>
</linearGradient></defs>"""
const STAR := '<path d="M0 -9 Q1 -1 6 0 Q1 1 0 9 Q-1 1 -6 0 Q-1 -1 0 -9Z"/>'
const LEAF := '<path d="M0 0 C-11 -3 -7 -16 0 -28 C1 -18 12 -9 0 0Z"/><path d="M0 0 Q-3 -10 0 -28 L1 -9Z" fill="#e1cf8c" opacity=".58"/>'
static var _cache := {}


static func _texture(key: String, content: String, pixels: Vector2i, box: String) -> Texture2D:
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="%s">' % [pixels.x, pixels.y, box]
	svg += content + "</svg>"
	var image := Image.new()
	if image.load_svg_from_string(svg) != OK:
		push_warning("Не удалось отрисовать элемент круга гильдии: " + key)
		image = Image.create(2, 2, false, Image.FORMAT_RGBA8)
		image.fill(Color.TRANSPARENT)
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	_cache[key] = texture
	return texture


static func _pair(element: String) -> String:
	return element + '<g transform="scale(-1 1)">' + element + '</g>'


static func _rays(count: int, radius: float, major: float, minor: float, tint: String, weight: float) -> String:
	var segments := PackedStringArray()
	for i in count:
		var ray := Vector2.from_angle(i * TAU / count)
		var a := ray * radius
		var b := ray * (radius + (major if i % 3 == 0 else minor))
		segments.append("M%.2f %.2f L%.2f %.2f" % [a.x, a.y, b.x, b.y])
	return '<path fill="none" stroke="%s" stroke-width="%.2f" d="%s"/>' % [tint, weight, " ".join(segments)]


static func light() -> Texture2D:
	if _cache.has("light"):
		return _cache.light
	var glow := """<defs><radialGradient id="halo">
<stop offset="0" stop-color="white"/><stop offset=".27" stop-color="white" stop-opacity=".73"/>
<stop offset=".63" stop-color="white" stop-opacity=".26"/><stop offset="1" stop-color="white" stop-opacity="0"/>
</radialGradient></defs><circle r="50" fill="url(#halo)"/>"""
	return _texture("light", glow, Vector2i(192, 192), "-50 -50 100 100")


static func icon(code: String) -> Texture2D:
	var key := code if GLYPHS.has(code) else "r"
	if _cache.has(key):
		return _cache[key]
	var svg := '<path fill="white" fill-opacity=".08" stroke="white" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round" d="%s"/>' % GLYPHS[key]
	return _texture(key, svg, Vector2i(144, 144), "0 0 48 48")


static func sky() -> Texture2D:
	if _cache.has("sky"):
		return _cache.sky
	var layer := """<defs>
<linearGradient id="sky" x1="0" y1="0" x2="0" y2="1">
<stop offset="0" stop-color="#06141b"/><stop offset=".45" stop-color="#13363c"/>
<stop offset=".72" stop-color="#21494b"/><stop offset="1" stop-color="#07171f"/>
</linearGradient>
<radialGradient id="mist"><stop offset="0" stop-color="#548475" stop-opacity=".46"/>
<stop offset="1" stop-color="#326056" stop-opacity="0"/></radialGradient>
</defs>
<rect width="898" height="590" fill="url(#sky)"/>
<ellipse cx="451" cy="339" rx="570" ry="215" fill="url(#mist)"/>"""
	var rng := RandomNumberGenerator.new()
	rng.seed = 45571
	for i in 215:
		var hue := "#bedbc2" if i % 4 != 0 else "#f8d683"
		layer += '<g transform="translate(%d %d) scale(%.2f)" fill="%s" opacity=".85">%s</g>' % [
			rng.randi_range(0, 898), rng.randi_range(0, 540), rng.randf_range(0.09, 0.39), hue, STAR]
	for i in 3:
		var body := "M-32 600"
		for j in 35:
			var x := j * 29 - 30
			var y := 372 + 41 * i + rng.randi_range(-40, 35) + 32 * sin(j * 0.17)
			body += "L%d %.1f" % [x, y]
		layer += '<path d="%s V600Z" fill="%s"/>' % [body, ["#183940", "#102d35", "#0a242d"][i]]
	var keep := '<g fill="#071d26">'
	for i in 9:
		var x := 6 + 13 * i
		var height := rng.randi_range(32, 83)
		keep += '<path d="M%d 512 v-%d h-3 l10 -27 10 27 h-3 v%dZ"/>' % [x, height, height]
		keep += '<path d="M%d %d v-13 l12 4 -12 4" stroke="#081c22"/>' % [x+7, 485-height]
		for _s in 3:
			keep += '<rect x="%d" y="%d" width="1.5" height="3" fill="#d39a55" opacity=".62"/>' % [
				x + rng.randi_range(2, 11), 516 - height + rng.randi_range(1, 21)]
	keep += "</g>"
	layer += keep + '<g transform="translate(898 68) scale(-1 .86)">' + keep + '</g>'
	layer += '<path fill="#061a22" d="M0 480 Q160 507 385 532 T898 480 V600 H0Z"/>'
	for i in 98:
		layer += '<path transform="translate(%d %d) scale(%.2f)" fill="#06161c" d="M0 -86L-9 -53 -4 -55 -13 -34 -8 -37 -20 -6 0 -12 20 -6 8 -37 13 -34 4 -55 9 -53Z"/>' % [
			rng.randi_range(0, 900), rng.randi_range(509, 564), rng.randf_range(0.45, 1.18)]
	return _texture("sky", layer, Vector2i(1347, 885), "0 0 898 590")


static func _border() -> String:
	var frame := """<g stroke="url(#gold)" stroke-width="1.25" fill="none" opacity=".8">
<path d="M0 -350 C30 -352 60 -380 15 -392 C72 -388 93 -371 83 -354 C78 -342 64 -355 74 -357 Q58 -346 90 -343"/>
<path d="M3 -355 Q57 -355 49 -379 Q76 -359 51 -355 L15 -352Z" fill="#364c43" stroke="#cfac65" stroke-width=".75"/>
<path d="M13 -382 L31 -382 Q18 -389 6 -399 Q40 -391 52 -385 M58 -378 Q84 -369 95 -346"/>
</g>"""
	var tip := """<path d="M0 -396 11 -373 0 -350 -11 -373Z" stroke="url(#gold)" stroke-width="1.3" fill="#0d2f35"/>
<path d="M0 -390 5 -373 0 -360 -6 -373Z" fill="url(#gold)"/><path d="M0 -389 0 -361 -6 -373Z" fill="#705131"/>
<path d="M0 -58 C-105 -126 47 -183 -9 -259 C-50 -317 1 -370 -20 -379 M-5 -147 C-96 -174 -90 -268 -66 -255 C-48 -245 -77 -211 -76 -236 M2 -226 Q67 -336 90 -288 Q93 -275 82 -277 T82 -290" fill="none" stroke="#e3c772" stroke-width="1.4" opacity=".42"/>
<path d="M0 -72 V-333" stroke="#baba7b" stroke-width=".55" opacity=".34"/>"""
	var ornament := _pair(frame) + tip
	var belt := ""
	for i in 12:
		belt += '<g transform="rotate(%d)" opacity=".74">%s</g>' % [30 * i, ornament]
	return belt


static func _vines() -> String:
	var sides := """<path d="M366 -75 C487 -120 367 -185 480 -254 Q528 -286 557 -235 Q575 -198 547 -194 Q533 -193 531 -208 T549 -217 M432 66 C458 116 397 188 510 223 Q568 239 573 175 Q533 186 526 208" stroke="url(#gold)" stroke-width="1.3" opacity=".62" fill="none"/>"""
	for j in 16:
		sides += '<g transform="translate(%d %.1f) rotate(%d) scale(.68)" fill="%s" opacity=".38">%s</g>' % [
			430 + j * 8, -201 + sin(j * 0.41) * 29, j * 32, "#82936d" if j % 2 == 0 else "#b69852", LEAF]
	var result := _pair(sides + '<g transform="scale(1 -1)" opacity=".56">' + sides + '</g>')
	for i in 24:
		result += '<g transform="rotate(%d)" opacity=".63">' % (15 * i)
		result += '<path d="M0 -70 Q-69 -153 -6 -182 C9 -190 24 -246 2 -257 Q-26 -264 -30 -298 M5 -67 C72 -119 -20 -184 16 -262 Q19 -272 48 -285" fill="none" stroke="#d2ad60" stroke-width=".83" opacity=".44"/>'
		for j in 9:
			result += '<g transform="translate(%.1f %d) rotate(%d) scale(.67)" fill="%s" opacity=".26">%s</g>' % [
				25 * sin(i + j * 0.7), -103 - j * 26, 34 if i % 2 == 0 else -34,
				["#e3cf83", "#a99553", "#8abe8a"][j % 3], LEAF]
		result += '</g>'
	return result


static func dial() -> Texture2D:
	if _cache.has("dial"):
		return _cache.dial
	var svg := GOLD + """<defs>
<radialGradient id="glass">
<stop offset="0" stop-color="#285553" stop-opacity=".85"/>
<stop offset=".6" stop-color="#0b262c" stop-opacity=".8"/>
<stop offset=".92" stop-color="#061a22" stop-opacity=".88"/>
<stop offset="1" stop-color="#04141d" stop-opacity=".61"/>
</radialGradient></defs>
<circle r="410" fill="url(#glass)"/>"""
	for r: int in [48,61,82,110,138,193,248,303,337,347,361,376,383,390]:
		svg += '<circle r="%d" stroke="%s" stroke-width="%.2f" opacity="%.2f" fill="none"/>' % [
			r, "#ad9255" if r > 310 else "#779f95", 1.4 if r in [337,376] else 0.75, 0.63 if r > 310 else 0.38]
	svg += _rays(240,377,4,1.5,"#8e845d",0.94) + _rays(120,331,5,2,"#8d8054",0.85)
	svg += _border() + _vines()
	var rng := RandomNumberGenerator.new()
	rng.seed = 301
	for i in 154:
		var at := Vector2.from_angle(rng.randf_range(0, TAU)) * rng.randf_range(32, 427)
		svg += '<g transform="translate(%.2f %.2f)" fill="#fbe39c" opacity="%.2f">' % [at.x, at.y, rng.randf_range(0.39, 0.96)]
		svg += '<circle r="3" opacity=".13"/><circle r=".94"/>'
		if i % 13 == 0:
			svg += '<g transform="scale(.67)">' + STAR + '</g>'
		svg += '</g>'
	var stem := _pair('<path d="M0 -69 Q26 -58 54 -63 Q44 -57 32 -56 Q75 -53 77 -46 C54 -49 61 -30 30 -44 L0 -56Z" stroke="url(#gold)" stroke-width=".8" fill="#264441" opacity=".82"/>')
	for i in 4:
		svg += '<g transform="rotate(%d)">%s</g>' % [90 * i,stem]
	svg += '<circle r="53" fill="#0a1e21" stroke="url(#gold)" stroke-width="1.2"/>'
	svg += _rays(72,49,6,3,"#d4ad64",1.0)
	return _texture("dial", svg, Vector2i(2268, 1512), "-630 -420 1260 840")


static func constellation() -> Texture2D:
	if _cache.has("group"):
		return _cache.group
	var circles := """<circle r="23" fill="#072029" opacity=".6"/>
<circle r="20" fill="none" stroke="#a38d58" stroke-width=".65"/>
<circle r="18" fill="none" stroke="#ab975e" stroke-width=".42" opacity=".76"/>"""
	return _texture("group", circles + _rays(30,18,0.9,0.42,"#e1cb94",0.38), Vector2i(256,256), "-24 -24 48 48")


static func _seal() -> String:
	var branch := '<path d="M27 33 Q44 19 41 -15" fill="none" stroke="#e9c27a" stroke-width="1.8"/>'
	for i in 8:
		branch += '<g transform="translate(%.1f %.1f) rotate(%d) scale(%.3f)" fill="#e9c27a">%s</g>' % [
			29 + i * (3.48 - i * 0.27), 30 - i * 6.2, i * 4 + 32, 0.57 - 0.024 * i, LEAF]
	return _pair(branch) + """<path d="M0 -36 Q12 -26 30 -28 L27 5 Q24 21 0 37 Q-24 21 -27 5 L-30 -28 Q-12 -26 0 -36Z" fill="#0f3536" stroke="url(#gold)" stroke-width="2.4"/>
<path d="M0 -30 Q13 -21 25 -23 L22 4 Q20 18 0 31 Q-20 18 -22 4 L-25 -23 Q-13 -21 0 -30Z" fill="none" stroke="#bb9e60"/>
<g transform="translate(0 -38)" fill="#ffe894">""" + STAR + '</g><path transform="translate(-22 -23) scale(.92)" fill="none" stroke="#ffdf91" stroke-width="2.8" d="' + GLYPHS.r + '"/>'


static func plate(tier: int, state: int) -> Texture2D:
	var key := "%d:%d" % [tier,state]
	if _cache.has(key):
		return _cache[key]
	var colors: Array = PALETTES[state]
	var metal := "#" + str(colors[0])
	var inlay := "#" + str(colors[1])
	var shade := "#" + str(colors[2])
	var glint := "#" + str(colors[3])
	var svg := GOLD + """<defs>
<linearGradient id="glass" x1="0" x2=".2" y1="0" y2="1">
<stop offset="0" stop-color="#ecffec" stop-opacity=".5"/><stop offset=".2" stop-color="#83d1bf" stop-opacity=".14"/>
<stop offset=".58" stop-color="#021011" stop-opacity=".63"/><stop offset=".86" stop-color="#052020" stop-opacity=".31"/>
<stop offset="1" stop-color="#eec382" stop-opacity=".52"/>
</linearGradient></defs>"""
	if tier in [0,3]:
		svg += _pair("""<path d="M36 -11 Q60 -9 83 -26 Q72 -7 58 -5 L74 -9 Q65 5 53 4 L65 3 Q54 15 38 14Z" stroke="%s" stroke-width="1.55" fill="%s"/>
<path d="M39 -7 Q56 -8 71 -15 L43 -1 60 -3 40 6Z M39 19 Q49 21 55 15 Q51 24 35 25Z" fill="%s"/>""" % [metal,shade,metal])
	svg += '<circle r="50" fill="#031216" stroke="#%s" stroke-width="2"/><circle r="47" fill="%s" stroke="%s" stroke-width="2.8"/>' % [colors[4],shade,metal]
	if tier in [0,2,3]:
		svg += _rays(48,42,4,2,metal,1.5)
		for j in 4:
			svg += '<g transform="rotate(%d)"><path d="M-7 -46 0 -58 7 -46 0 -39Z" stroke="%s" stroke-width="1.5" fill="%s"/><path d="M0 -54 3 -46 0 -43 -3 -46Z" fill="%s"/></g>' % [j*90,metal,shade,glint]
	svg += '<circle r="40" fill="%s" stroke="%s" stroke-width="1.2"/><circle r="38" fill="url(#glass)"/>' % [inlay,metal]
	svg += '<path d="M-31 -21 Q0 -54 31 -21 Q0 -45 -31 -21" fill="%s" opacity=".66"/>' % glint
	if tier == 0:
		svg += '<g transform="scale(.86)">' + _seal() + '</g>'
	if tier == 3:
		svg += _pair('<path d="M-19 -41 -29 -63 -13 -53 -11 -62 0 -48" stroke="%s" stroke-width="1.5" fill="%s"/><path d="M-21 -46 -24 -56 -14 -50Z" fill="%s"/>' % [metal,shade,glint])
		svg += '<g transform="translate(0 -57)" fill="%s">%s</g>' % [glint, STAR]
	return _texture(key, svg, Vector2i(320,256), "-85 -68 170 136")
