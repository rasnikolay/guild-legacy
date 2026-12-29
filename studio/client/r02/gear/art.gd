extends RefCounted

const Company := preload("res://r02/insignia/company.gd")
const Collection := preload("collection.gd")
const Treasures := preload("treasures.gd")
const Chasing := preload("chasing.gd")
const Sabre := preload("res://actors/a/sabre.gd")
# Shared presenter colours, independent of grammatical gender and page labels.
const TIERS := {"#c6cfd3": 1, "#9ce3b9": 2, "#96caff": 3}
const DIGITS := {
	"+0": [0,0, 5,0, 5,8, 0,8, 0,0],
	"+1": [0,2, 3,0, 3,8],
	"+2": [0,0, 5,0, 5,4, 0,4, 0,8, 5,8],
	"+3": [0,0, 5,0, 5,8, 0,8],
}
const MATERIALS := {
	"escort": preload("res://r02/insignia/escort.svg"),
	"escort_failed": preload("res://r02/insignia/escort_failed.svg"),
	"mining": preload("res://r02/insignia/mining.svg"),
	"alloy": preload("res://r02/insignia/alloy.svg"),
	"blueprint": preload("res://r02/insignia/blueprint.svg"),
	"plan_escort": preload("res://r02/insignia/plan_escort.svg"),
	"plan_mining": preload("res://r02/insignia/plan_mining.svg"),
	"secured": preload("res://r02/insignia/secured.svg"),
	"reforge": preload("res://r02/insignia/reforge.svg"),
	"group": preload("res://r02/insignia/group.svg"),
	"shield": preload("res://r02/insignia/shield.svg"),
	"gold": preload("res://r02/insignia/gold.svg"),
	"metal": preload("res://r02/insignia/metal.svg"),
	"xp": preload("res://r02/insignia/xp.svg"),
	"sharpen": preload("res://r02/insignia/sharpen.svg"),
	"salvage": preload("res://r02/insignia/salvage.svg"),
	"pin": preload("res://r02/insignia/pin.svg"),
	"guard": preload("res://r02/insignia/guard.svg"),
}

const GOLD := Color("#ebc58a")
const PAPER := Color("#f8ecd5")
const SOFT := Color("#bdcfd2")
const INK := Color("#091219")
const BRASS := Color("#a46a37")
const PALE := Color("#ffedbd")
const STEEL := Color("#809bae")
const RUST := Color("#85462d")
const SLATE := Color("#304253")

const SHAPES := Treasures.SHAPES
const GLINT := Color("#e1f3fc")
const HIDE := Color("#562e28")
const TAN := Color("#be8052")

static var _badge_back: StyleBoxFlat
static var _badge_textures := {}

var _canvas: Control
var _face: Font
var _shade := false
var _empty := false
var _modeling := false
var light := 0.0


static func material(key: String) -> Texture2D:
	return MATERIALS.get(key)


# A reference belongs to a saved set, independently of wearer and manual pin.
static func _references(item: Dictionary) -> Array:
	var names: Variant = item.get("protected_by")
	if not names is Array:
		return []
	for entry in names:
		if not entry is String or entry.is_empty():
			return []
	return names


static func set_protection(item: Dictionary, compact: bool = false) -> String:
	var names := _references(item)
	if names.is_empty():
		return ""
	var title := "Защита наборов · %d" % names.size()
	return title if compact else title + "\n" + "\n".join(PackedStringArray(names))


func _init(canvas: Control) -> void:
	_canvas = canvas
	_face = canvas.get_theme_default_font()


func width(text: String, px: int = 18) -> float:
	return _face.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x


func caption(x: float, y: float, text: String, px: int = 18, tint: Color = PAPER,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	if align == HORIZONTAL_ALIGNMENT_RIGHT:
		x -= width(text, px)
	elif align == HORIZONTAL_ALIGNMENT_CENTER:
		x -= width(text, px) / 2
	_canvas.draw_string(_face, Vector2(roundf(x), y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, tint)


func short_name(item: Dictionary, limit: float, px: int) -> String:
	var text: String = item.get("short", "")
	if text.is_empty():
		text = item.get("name", "Пусто")
	if width(text, px) <= limit:
		return text
	var count := mini(text.length(), 64)
	while count > 0 and width(text.left(count) + "…", px) > limit:
		count -= 1
	return text.left(count) + "…"


func tint(item: Dictionary) -> Color:
	return Color.from_string(item.get("color", ""), SOFT)


func _points(values: Array) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in range(0, values.size(), 2):
		points.append(Vector2(values[i], values[i + 1]))
	return points


func _plate(tone: Color, vertices: Array) -> void:
	var points := _points(vertices)
	var tint_color := INK if _shade else (SLATE if _empty else tone)
	if _shade or _empty or not _modeling:
		_canvas.draw_colored_polygon(points,tint_color)
		return
	# Блики ложатся на грани каждой пластины. На коже мягкий переход
	# к тени, сталь отражает холодный свет, латунь остаётся тёплой.
	var leather: bool = tone in [RUST,HIDE,TAN]
	var warm: bool = leather or tone in [GOLD,BRASS,PALE]
	var colors := PackedColorArray()
	var gleam := PALE if warm else GLINT
	var shadow := tone.lerp(Color("371920") if warm else INK,0.58)
	for p in points:
		var exposure := clampf(0.54-p.x*0.017-p.y*0.013,0.0,1.0)
		var reflection := maxf(0.0,1.0-absf(p.x*0.06+p.y*0.031+0.38))
		var specular := reflection * (0.13 if leather else 0.43)
		colors.append(shadow.lerp(tone,exposure).lerp(gleam,specular))
	_canvas.draw_polygon(points,colors)


func _edge(tone: Color, vertices: Array, weight: float = 1.4) -> void:
	if not _shade:
		_canvas.draw_polyline(_points(vertices), STEEL if _empty else tone, weight, true)


func _stud(x: float, y: float, radius: float = 1.6) -> void:
	if not _shade and not _empty:
		_canvas.draw_circle(Vector2(x, y), radius + 0.6, BRASS, true, -1, true)
		_canvas.draw_circle(Vector2(x - 0.3, y - 0.5), radius * 0.78, PALE, true, -1, true)


func crest(at: Vector2) -> void:
	_empty = false
	_canvas.draw_set_transform(at)
	_plate(INK, [-23,-22, 0,-18, 23,-22, 18,10, 0,27, -18,10])
	_plate(RUST, [-21,-20, 0,-16, 21,-20, 16,9, 0,24, -16,9])
	_plate(Color("#59332a"), [0,-16, 21,-20, 16,9, 0,24])
	_edge(GOLD, [-21,-20, 0,-16, 21,-20, 16,9, 0,24, -16,9, -21,-20], 2)
	_edge(BRASS, [-17,-15, -13,7, 0,19, 13,7, 17,-15])
	_plate(PALE, [-3,-6, 0,-24, 3,-6, 0,15])
	_plate(GOLD, [-14,-8, -4,-6, 0,-9, 5,-6, 14,-8, 11,-2, 0,-4, -11,-2])
	_stud(0, -5, 2.8)
	_canvas.draw_set_transform(Vector2.ZERO)


func pin(at: Vector2) -> void:
	_empty = false
	_canvas.draw_set_transform(at, 0.48)
	_edge(PALE, [0,2, 0,11], 1.8)
	_plate(GOLD, [-5,-9, 5,-9, 3,-7, 3,-2, 7,2, -7,2, -3,-2, -3,-7])
	_edge(PALE, [-5,-9, 5,-9], 2)
	_canvas.draw_set_transform(Vector2.ZERO)


func _guarded(item: Dictionary) -> bool:
	if item.has("can_salvage"):
		return item.can_salvage == false
	var salvage: Variant = item.get("salvage")
	return salvage is Dictionary and salvage.get("allowed") == false


func icon(at: Vector2, slot: int, item: Dictionary, radius: float) -> void:
	_draw_item(at,slot,item,radius,true)


func showpiece(at: Vector2, slot: int, item: Dictionary, radius: float) -> void:
	_draw_item(at,slot,item,radius,false)


func tile(at: Vector2, slot: int, item: Dictionary, radius: float, compact := true) -> void:
	_draw_item(at,slot,item,radius,false,compact)
	if compact and not item.is_empty():
		_tile_marks(at,radius,item)


# На квадратной ячейке все отметки остаются внутри рамки. На большой
# карточке качество, ранг и защита уже перечислены рядом с изображением.
func _tile_marks(at: Vector2, radius: float, item: Dictionary) -> void:
	var bounds := Rect2((at - Vector2.ONE * radius).round(), Vector2.ONE * floorf(2 * radius))
	var count := _references(item).size()
	var locked := count > 0 or _guarded(item)
	var pinned: bool = item.get("pinned", false)
	if locked or pinned:
		var side := minf(floorf(radius * 0.8), 22 if radius >= 34 else 20)
		var digits := ceilf(width(str(count), 14)) + 2 if count else 0.0
		if locked and pinned:
			side = minf(side, floorf((bounds.size.x - digits - 2) / 2))
		if locked:
			var lock_side := side
			if item.has("part"):
				lock_side = minf(side, floorf(radius - clampf(radius * 0.30, 5, 10) - 1))
			_tile_badge("guard", Rect2(bounds.position, Vector2(lock_side + digits, lock_side)), count)
		if pinned:
			if radius >= 26 and item.get("effective_trait") in ["group", "shield"]:
				side = minf(side, floorf(radius - minf(10, radius * 0.31)))
			var pin_box := Rect2(bounds.end.x - side, bounds.position.y, side, side)
			if not locked and _canvas.size.y < 60:
				pin_box = _beside_number(item, bounds, pin_box)
			_tile_badge("pin", pin_box)

	var right := bounds.end.x - 3
	var rank: String = item.get("rank", "")
	if rank != "+0" and not rank.is_empty():
		var px := 13 if radius >= 20 else 12
		right -= ceilf(width(rank, px))
		var base := Vector2(right, bounds.end.y - 2)
		_canvas.draw_string_outline(_face, base, rank, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 3, INK)
		caption(base.x, base.y, rank, px, GOLD)
	var color := tint(item)
	var tier := int(TIERS.get(item.get("color",""),0))
	var step := minf(6, floorf((right - bounds.position.x - 9) / maxi(1, tier - 1)))
	for i in tier:
		_tile_diamond(Vector2(bounds.position.x + 4 + i * step, bounds.end.y - 5), color)


func _tile_diamond(point: Vector2, color: Color) -> void:
	_canvas.draw_colored_polygon(PackedVector2Array([point+3*Vector2.UP,point+2*Vector2.RIGHT,
		point+3*Vector2.DOWN,point+2*Vector2.LEFT]),color)


# В короткой строке row.gd может занять свободный угол номером с обводкой.
# Если справа тесно и слева нет сектора комплекта, ставим булавку под номером.
func _beside_number(item: Dictionary, bounds: Rect2, box: Rect2) -> Rect2:
	var number := preload("item_ui.gd").number(item)
	var span := width(number, 12)
	if number.is_empty() or span > 27: return box
	var room := floorf(bounds.end.x - (5 + span + 3))
	if room >= box.size.x: return box
	if room >= 12 or item.has("part"):
		return Rect2(bounds.end.x - room, bounds.position.y, room, room)
	var top := 16 + ceilf(_face.get_descent(12)) + 3
	var side := minf(16, bounds.end.y - 9 - top)
	return Rect2(bounds.position.x, top, side, side)


func _tile_badge(key: String, box: Rect2, count := 0) -> void:
	if box.size.y <= 0: return
	if not _badge_back:
		_badge_back = StyleBoxFlat.new()
		_badge_back.bg_color = Color("06121fde")
		_badge_back.set_corner_radius_all(5)
	_canvas.draw_style_box(_badge_back, box)
	# Старые знаки импортированы без уменьшенных копий. Сглаживаем каждый
	# размер один раз, не меняя фильтр всего узла и круглых гнёзд.
	var side := int(box.size.y)
	var pixels := side - 2 if side >= 16 else side
	var id := Vector2i(0 if key == "guard" else 1, pixels)
	if not _badge_textures.has(id):
		var image := material(key).get_image()
		image.resize(pixels, pixels, Image.INTERPOLATE_LANCZOS)
		_badge_textures[id] = ImageTexture.create_from_image(image)
	_canvas.draw_texture(_badge_textures[id], box.position + Vector2.ONE * ((side - pixels) / 2))
	if count:
		var px := clampi(side - 2, 12, 14)
		var baseline := box.get_center().y + (_face.get_ascent(px) - _face.get_descent(px)) / 2
		caption(box.position.x + side, roundf(baseline), str(count), px, PALE)


func _chasing(item: Dictionary, radius: float, socket: bool) -> Chasing:
	if item.is_empty(): return null
	return Chasing.new(_canvas, radius, light, socket, item)


func _draw_item(at: Vector2, slot: int, item: Dictionary, radius: float, socket: bool, compact := false) -> void:
	_empty = item.is_empty()
	var color := tint(item) if not _empty else Color("#72909a")
	if socket: _socket(at, radius, color)
	if slot < 0 or slot >= 16:
		return
	var trait_key: Variant = item.get("effective_trait")
	var has_trait: bool = slot == 0 and radius >= 26.0 and trait_key is String and trait_key in ["group", "shield"]
	var detail := _chasing(item, radius, socket)
	if socket:
		_round_item(at, slot, item, radius, color, has_trait, detail)
	else:
		# В короткой строке номер одноимённой вещи занимает угол защиты.
		var number_space := _canvas.size.y < 60 and item.has("id")
		var top: bool = compact and (number_space or _guarded(item)
				or not _references(item).is_empty() or item.get("pinned", false))
		var bottom: bool = compact and item.get("rank", "") not in ["", "+0"]
		Treasures.draw(_canvas, at, slot, item, radius, top, bottom, has_trait, detail)
	if _empty: return
	if item.has("part"): _part(at, radius, item)
	if socket: _marks(at, radius, item, color)
	if has_trait:
		var side := minf(20.0, radius * 0.62)
		var center := at + Vector2(radius - side * 0.5, 0)
		_canvas.draw_circle(center, side * 0.5, INK)
		_canvas.draw_texture_rect(material(trait_key),
				Rect2(center - Vector2.ONE * side * 0.5, Vector2.ONE * side), false)


# У круглых знаков добычи и услуг своя посадка под герб и дуги гнезда.
func _round_item(at: Vector2, slot: int, item: Dictionary, radius: float, color: Color,
		has_trait: bool, detail: Chasing) -> void:
	var shape: Variant = item.get("shape", "")
	var known: bool = slot < SHAPES.size() and shape is String and shape in SHAPES[slot]
	var factor := radius / 32.0
	var angle := 0.69 if slot == 0 else -0.12
	# A property occupies the right edge. Hold its blade at the same angle
	# on the shelf and on the wearer, clear of the pin and the rank.
	if has_trait:
		# The curved guard needs extra room opposite the lower right stamp.
		angle = 0.34 if shape == "d" else 0.10
		factor *= 0.84 if shape == "d" else 0.91
	elif item.get("pinned", false) or item.get("owner_id", "") != "" or _guarded(item):
		angle = 0.14 if slot == 0 else -0.06
		factor *= 0.91
	elif _empty:
		factor *= 0.79
	_modeling = true
	for shadow in [true, false]:
		_shade = shadow
		var offset := Vector2(3, 4) * factor if _shade else Vector2.ZERO
		# Короткая тень сохраняет просветы в узких вырезах.
		if known:
			offset *= 0.4
		_canvas.draw_set_transform(at + offset, angle, Vector2.ONE * factor)
		if known:
			_shape(shape, color)
			continue
		var wide: bool = item.get("wide", false)
		match slot:
			0: _blade(color, wide)
			1: _chest(color, wide)
			2: _glove(color, wide)
			3: _boot(color, wide)
			_: _accessory(slot, color)
	_modeling = false
	if not _empty:
		var index := Treasures.cell(slot,item)
		var unit := factor * (0.80 if slot < 4 else 0.76)
		_canvas.draw_set_transform(at,angle,Vector2.ONE*unit)
		detail.carve(slot,index)
	_canvas.draw_set_transform(Vector2.ZERO)


# Подсвечен сектор данной части. В старом снимке у ромба две половины.
func _part(at: Vector2, radius: float, item: Dictionary) -> void:
	var part: Dictionary = item.part
	var center := at + Vector2(3-radius,0)
	var unit := clampf(radius*0.30,5,10)
	var ink := Color("ffa483") if part.family==1 else Color("aaceff")
	_canvas.draw_circle(center,unit+1,INK)
	var count := Collection.capacity(item)
	if count>2:
		for i in count:
			var a := Vector2.LEFT.rotated(TAU*i/count)
			var b := Vector2.LEFT.rotated(TAU*(i+1)/count)
			var offset := center + (a+b)*0.6
			var sector := PackedVector2Array([offset,offset+a*unit,offset+b*unit])
			_canvas.draw_colored_polygon(sector,ink if part.index==i+1 else SLATE)
		return
	for i in 2:
		var x := -unit if i==0 else unit
		var point := center + Vector2(x,0)
		var edge := center + Vector2(signf(x),0)
		var triangle := PackedVector2Array([edge+Vector2.UP*unit,point,edge+Vector2.DOWN*unit])
		_canvas.draw_colored_polygon(triangle,ink if part.index==i+1 else SLATE)


func _socket(at: Vector2, radius: float, color: Color) -> void:
	_canvas.draw_circle(at, radius, INK, true, -1, true)
	if _empty:
		for i in 8:
			var start := TAU * i / 8.0
			_canvas.draw_arc(at, radius - 1, start, start + 0.52, 6, color, 2, true)
		return
	_canvas.draw_circle(at, radius - 2, Color(color, 0.12), true, -1, true)
	_canvas.draw_circle(at + Vector2(-0.09, -0.10) * radius, radius * 0.76,
			Color(color, 0.08), true, -1, true)
	_canvas.draw_arc(at, radius - 1, 0, TAU, 48, color, 1.8, true)
	_canvas.draw_arc(at, radius - 3.5, 3.45, 5.19, 16, Color(color, 0.62), 1.6, true)
	_canvas.draw_arc(at, radius - 3.5, 0.10, 1.55, 16, BRASS, 1.6, true)


func _marks(at: Vector2, radius: float, item: Dictionary, color: Color) -> void:
	var unit := clampf(radius / 26.0, 0.9, 1.18)
	var edge := radius - 8.0 * unit
	var tier := int(TIERS.get(item.get("color", ""), 0))
	if tier > 0:
		var corner := at - Vector2.ONE * edge
		_canvas.draw_set_transform(corner, 0.0, Vector2.ONE * unit)
		_canvas.draw_rect(Rect2(-8, -5, 16, 10), INK)
		for index in tier:
			var x := 5 * index - (tier - 1) * 2.5
			_canvas.draw_line(Vector2(x - 1, 3), Vector2(x + 1, -3), color, 3, true)
	var owner: Variant = item.get("owner_id", "")
	if owner is String and owner.is_valid_int() and owner.left(1) in "123456789":
		_canvas.draw_set_transform(Vector2.ZERO)
		Company.stamp(_canvas, at + Vector2(-edge, edge), Company.crest(owner), 8 * unit)
	var pinned: bool = item.get("pinned", false)
	var references := _references(item).size()
	var pin_at := at + Vector2(edge, -edge)
	if references > 0:
		_canvas.draw_set_transform(Vector2.ZERO)
		_set_badge(at, radius, references, pinned)
		if pinned:
			pin_at.x = at.x + radius - 5
	if pinned or (references == 0 and _guarded(item)):
		_canvas.draw_set_transform(pin_at, 0.0, Vector2.ONE * unit)
		_canvas.draw_circle(Vector2.ZERO, 8, INK)
		_canvas.draw_texture_rect(material("pin" if pinned else "guard"), Rect2(-8, -8, 16, 16), false)
	var rank: Variant = item.get("rank")
	if DIGITS.has(rank):
		_canvas.draw_set_transform(at + Vector2(radius, radius), 0.0, Vector2.ONE * unit)
		_canvas.draw_rect(Rect2(-18, -13, 18, 13), INK)
		_canvas.draw_line(Vector2(-16, -6), Vector2(-10, -6), GOLD, 2)
		_canvas.draw_line(Vector2(-13, -9), Vector2(-13, -3), GOLD, 2)
		_canvas.draw_set_transform(at + Vector2(radius, radius) - Vector2(7, 10) * unit,
				0.0, Vector2.ONE * unit)
		_canvas.draw_polyline(_points(DIGITS[rank]), PALE, 1.8, true)
		if rank == "+3":
			_canvas.draw_line(Vector2(1, 4), Vector2(5, 4), PALE, 1.8)
	_canvas.draw_set_transform(Vector2.ZERO)


func _set_badge(at: Vector2, radius: float, count: int, pinned: bool) -> void:
	# In the 78 px bag row the pin has its own 16 px cell to the right.
	var corner := at + Vector2(radius - (34 if pinned else 24), -radius - 9)
	_canvas.draw_rect(Rect2(corner, Vector2(27, 16)), INK)
	_canvas.draw_texture_rect(material("guard"), Rect2(corner, Vector2(15, 15)), false)
	# Two sets per member, three members. Keep a single readable digit.
	_canvas.draw_string(_face, corner + Vector2(15, 13), str(count),
			HORIZONTAL_ALIGNMENT_CENTER, 12, 14, PALE)


func _blade(color: Color, wide: bool) -> void:
	var w := 7 if wide else 4
	var shoulder := -27 if wide else -20
	_plate(RUST, [-3,8, 3,8, 3,26, -3,26])
	for y in range(13, 25, 4):
		_edge(BRASS, [-3,y, 3,y-2], 2)
	_plate(STEEL, [-w,7, -w,shoulder, 1,-30, w,-20, w,7, 0,12])
	_plate(SLATE, [1,-30, w,-20, w,7, 0,10])
	_plate(color, [-w,7, -w,shoulder, 1,-30, -1,-18, -2,5])
	_edge(Color("#e1f3fc"), [-w,4, -w,shoulder, 1,-30], 1.5)
	_edge(color, [w,-18, w,5])
	_plate(BRASS, [-15,4, -10,7, 0,5, 11,7, 15,4, 13,11, 0,10, -13,11])
	_edge(PALE, [-15,4, -10,7, 0,5, 11,7, 15,4])
	_plate(GOLD, [0,1, 5,8, 0,14, -5,8])
	_plate(color.darkened(0.35), [0,4, 3,8, 0,11, -3,8])
	_stud(0, 27, 3.4)


func _chest(color: Color, wide: bool) -> void:
	var point := 25 if wide else 20
	_plate(RUST, [-17,-17, 17,-17, 14,21, 0,26, -14,21])
	_plate(STEEL, [-20,-17, -10,-22, 0,-14, 10,-22, 20,-17, 14,-3, 16,15, 0,point, -16,15, -14,-3])
	_plate(SLATE, [0,-14, 10,-22, 20,-17, 14,-3, 16,15, 0,point])
	_plate(color, [-14,-10, 0,-5, 14,-10, 11,-3, 0,2, -12,-3])
	_edge(PALE, [-11,-22, -7,-16, 0,-12, 7,-16, 11,-22], 2)
	_edge(GOLD, [-15,13, 0,point-2, 15,13], 2.4)
	_edge(Color("#c5d5dc"), [-13,6, 0,11, 13,6])
	_edge(PALE, [0,-12, 0,11])
	for s in [-1, 1]:
		_plate(BRASS, [s*10,-22, s*19,-20, s*26,-9, s*17,-7])
		_edge(GOLD, [s*10,-22, s*19,-20, s*26,-9])
		_stud(s*18, -14)


func _glove(color: Color, wide: bool) -> void:
	var lip := 11 if wide else 16
	_plate(RUST, [-10,13, -21,-3, -18,-9, -11,-5, -12,-18, 11,-18, 15,0, 9,13])
	for i in 4:
		var x: int = i * 7 - 13
		var y: int = [-20,-25,-23,-17][i]
		_plate(STEEL, [x,-4, x,y+2, x+3,y, x+6,y+2, x+6,-4])
		_edge(SLATE, [x,y+7, x+6,y+7], 2)
		_edge(color, [x,y+2, x+3,y, x+6,y+2])
	_plate(SLATE, [-12,-6, 4,-9, 14,-5, 9,8, -8,10])
	_edge(color, [-12,-6, 4,-9, 14,-5], 2.5)
	_plate(BRASS, [-11,8, 10,7, 15,22, -14,23])
	_plate(RUST, [-10,11, 10,10, 13,20, -12,21])
	_edge(GOLD, [-11,8, 10,7], 2)
	_edge(GOLD, [-14,23, lip,22], 2)
	_stud(-6, 15)
	_stud(6, 15)


func _boot(color: Color, wide: bool) -> void:
	var cut := -16 if wide else -23
	_plate(RUST, [-8,-21, 16,-21, 12,5, 15,20, 5,20, 1,17, -22,20, -22,13, -7,4])
	_plate(Color("#562e28"), [6,-13, 16,-13, 12,5, 14,16, 4,13])
	_plate(STEEL, [-11,-23, 19,cut, 17,-12, 6,-8, -9,-12])
	_plate(SLATE, [6,-12, 19,cut, 17,-12, 6,-8])
	_edge(color, [-11,-23, 19,cut], 2.6)
	_edge(GOLD, [-9,-12, 6,-8, 17,-12])
	_edge(BRASS, [-7,-2, 13,3], 4)
	_plate(STEEL, [-23,13, -14,8, -8,10, -4,16, -23,17])
	_edge(color, [-23,13, -14,8, -8,10])
	_edge(GOLD, [-22,20, 1,17, 5,20, 15,20], 2)
	_stud(6, 1, 2.6)


func _shape(shape: String, color: Color) -> void:
	match shape:
		"a": _form_a(color)
		"b", "c": _form_bc(color, shape == "c")
		"d": _form_d(color)
		"e": _form_e(color)
		"f", "g": _form_fg(color, shape == "g")
		"h", "i": _form_hi(color, shape == "i")
		"j", "k": _form_jk(color, shape == "k")
		"l", "m": _form_lm(color, shape == "m")


func _form_a(color: Color) -> void:
	_plate(TAN, [-4,8, 4,8, 4,25, 0,28, -4,25])
	_plate(RUST, [1,9, 4,9, 4,25, 0,28])
	_plate(HIDE, [-4,13, -1,14, 0,17, -4,20])
	_edge(GOLD, [-4,23, 4,23], 2)
	_plate(STEEL, [-5,8, -5,-16, 0,-23, 5,-16, 5,8])
	_plate(SLATE, [0,-23, 5,-16, 5,8, 0,8])
	_edge(GLINT, [-5,4, -5,-16, 0,-23], 1.8)
	_plate(SLATE, [-16,-5, -11,-5, -11,3, 0,6, 11,3, 11,-5, 16,-5,
			16,7, 5,11, -5,11, -16,7])
	_edge(STEEL, [-16,-5, -16,7, -5,11, 5,11, 16,7, 16,-5])
	_edge(GLINT, [-11,-4, -11,3, 0,6, 11,3, 11,-4], 1.8)
	_plate(color, [-4,6, 0,4, 4,6, 0,11])


func _wrap(end: int) -> void:
	_plate(HIDE, [-3,5, 3,5, 3,end, -3,end])
	for y in range(11, end, 4):
		_edge(TAN, [-3,y, 3,y-2], 2)


func _bar(color: Color, span: int, y: int) -> void:
	_plate(BRASS, [-span,y, span,y, span,y+4, -span,y+4])
	_edge(PALE, [-span,y, span,y], 1.8)
	_plate(color, [-4,y-1, 4,y-1, 3,y+5, -3,y+5])
	_stud(0, y+2)


func _form_bc(color: Color, broad: bool) -> void:
	_wrap(25)
	var w := 7 if broad else 4
	var left := -24 if broad else -14
	var right := -17 if broad else -14
	_plate(STEEL, [-w,6, -w,left, 0,-30, w,right, w,6])
	_plate(SLATE, [0,-30, w,right, w,6, 0,6])
	_plate(GLINT, [-w,5, -w,left, 0,-30, 2-w,left+1, 2-w,5])
	_edge(color, [w,right, w,4])
	if broad:
		_plate(BRASS, [-7,-9, 0,-4, 7,-9, 7,-5, 0,1, -7,-5])
		_edge(PALE, [-7,-9, 0,-4, 7,-9], 1.6)
	else:
		_edge(INK, [0,-15, 0,2], 1.8)
	_bar(color, 16, 5)
	_plate(BRASS, [-4,26, -2,23, 2,23, 4,26, 2,29, -2,29])
	_stud(0, 26, 3.2)


func _form_d(color: Color) -> void:
	# Turn the model's grip upright and broaden the bevel for the bag.
	# Keep the owner's seal, property and rank in their existing corners.
	var pose := Transform2D(Vector2(-0.08,-1), Vector2(1.33,-0.25), Vector2(-3,10))
	var steel := pose * PackedVector2Array(Sabre.PROFILE)
	# A 44 px row cannot fit the full guard above the fixed rank stamp.
	# Foreshorten just the grip on canvases smaller than a 26 px socket.
	var compact := _canvas.size.y > 0 and _canvas.size.y < 52
	var grip := pose
	if compact:
		grip.origin += grip.x * 9.0
		grip.x *= 0.7
		grip.y *= 0.76
	var bow := grip * PackedVector2Array(Sabre.BOW)
	_plate(RUST, [-7,0, -1,0, 3,21, 0,25, -4,22] if compact else [-7,6, -1,5, 3,21, 0,25, -4,22])
	_canvas.draw_colored_polygon(steel, INK if _shade else SLATE)
	_canvas.draw_polyline(bow, INK, 6, true)
	if _shade:
		return
	_canvas.draw_colored_polygon(pose * Sabre.bevel(), STEEL)
	_canvas.draw_polyline(steel.slice(5), GLINT, 2.1, true)
	var ridge := pose * PackedVector2Array(Sabre.RIDGE)
	_canvas.draw_polyline(ridge, INK, 3.6, true)
	_canvas.draw_polyline(ridge, Sabre.INLAY, 1.8, true)
	_canvas.draw_line(ridge[2], ridge[3], Color.WHITE, 2, true)
	_edge(HIDE, [-5,12, 0,10, -5,16, 1,14, -4,20, 2,18], 1.8)
	if not compact:
		_edge(TAN, [0,20, 6,23, 3,27], 2.4)
		_edge(GOLD, [1,20, 10,23], 1.8)
	_stud(0,21,3.3)
	_canvas.draw_polyline(bow, BRASS, 4.2, true)
	_canvas.draw_polyline(bow, PALE, 1.7, true)
	if compact:
		_plate(color, [-12,1, -8,-3, -4,1, -8,5])
		return
	for i in [2,4]:
		_stud(bow[i].x, bow[i].y, 2)
	_plate(BRASS, [-12,6, -7,1, -2,6, -7,11])
	_plate(color, [-10,6, -7,3, -4,6, -7,9])


func _form_e(color: Color) -> void:
	_wrap(26)
	_plate(BRASS, [-4,23, 4,23, 4,27, -4,27])
	_plate(SLATE, [-7,-28, 9,-21, 9,-9, 3,-9, 3,6, -3,6, -7,-4])
	_plate(STEEL, [-7,-28, 0,-21, 0,5, -3,5, -7,-4])
	_edge(GLINT, [-2,4, -6,-4, -6,-27], 2.6)
	_edge(STEEL, [-7,-28, 9,-21, 9,-9, 3,-9], 1.6)
	_edge(INK, [-4,1, 3,1], 2)
	_bar(color, 9, 4)
	_plate(GLINT, [1,-17, 7,-18, 4,-13, 1,-12])
	_edge(STEEL, [-6,22, 6,22], 3.5)


func _form_fg(color: Color, deep: bool) -> void:
	var top := 17 if deep else 23
	_plate(STEEL, [-6,4, -6,-26, -4,-28, 4,-28, 6,-26, 6,4])
	_plate(SLATE, [2,-28, 4,-28, 6,-26, 6,4, 2,4])
	_edge(GLINT, [-5,2, -5,-26, -4,-27, 4,-27], 2)
	_plate(RUST, [-3,5, 3,5, 3,top-3, -3,top-3])
	_plate(STEEL, [-2,top-3, 2,top-3, 2,top, -2,top])
	_bar(color, 18, 2)
	_plate(BRASS, [-8,top, 8,top, 8,28, -8,28])
	if deep:
		_plate(INK, [-3,-25, 4,-25, 4,-8, 0,-3, -3,-8])
		_edge(GLINT, [0,-22, 0,-9], 2.4)
		_plate(color, [-3,-9, 3,-9, 0,-4])
		_plate(HIDE, [-8,23, 8,21, 8,28, -8,28])
		_edge(BRASS, [-8,28, 8,28])
	else:
		for y in [-22, -15, -8]:
			_edge(INK, [-5,y, 5,y], 3.2)
			_edge(GLINT, [-4,y+2, 4,y+2], 1.4)
	_edge(PALE, [-8,top, 8,top], 2)


func _form_hi(color: Color, flat: bool) -> void:
	# У обеих петель середина открыта, в том числе в проходе тени.
	for y in [-11, 5]:
		_plate(BRASS, [12,y, 22,y, 24,y+3, 24,y+8, 21,y+10, 12,y+10,
				12,y+8, 21,y+8, 21,y+2, 12,y+2])
		_edge(GOLD, [14,y, 22,y, 24,y+3], 1.6)
	_plate(RUST, [-20,-11, -9,-18, 8,-18, 17,-12, 14,-9, 14,18, 0,24,
			-2,16, -14,20, -14,-5, -20,-6])
	_plate(HIDE, [-1,-9, 14,-9, 14,18, 0,24, -2,16])
	_plate(STEEL, [-13,-11, 12,-11, 11,-2, -12,0])
	_plate(SLATE, [0,-11, 12,-11, 11,-2, 0,-1])
	_edge(TAN, [-14,18, -2,14, 0,22, 14,16], 2)
	_edge(BRASS, [-13,9, 13,6], 4)
	_edge(color, [-3,-7, -2,14], 3)
	_edge(GOLD, [-8,-2, -4,-1, 13,-10], 2)
	_stud(-8, -2, 2.4)
	_stud(2, 7, 2)
	if flat:
		_plate(HIDE, [-20,-18, -9,-18, -6,-6, -20,-3])
		_plate(TAN, [-20,-18, -9,-18, -6,-10, -20,-7])
		for x in [-19, -14, -9]:
			_edge(SOFT, [x,-5, x+3,-6], 2)
		_plate(RUST, [-12,-23, 12,-23, 11,-12, 0,-8, -11,-12])
		_plate(HIDE, [-12,-23, 12,-23, 10,-19, -9,-19])
		_edge(TAN, [-12,-23, 12,-23], 2.5)
		_edge(GOLD, [-11,-12, 0,-8, 11,-12])
		for y in [1, 7]:
			for x in [-10, -3, 4]:
				_edge(SLATE, [x,y, x+3,y+3, x+6,y], 3.6)
				_edge(GLINT, [x,y, x+3,y+3, x+6,y], 1.6)
	else:
		_plate(TAN, [-14,-18, -11,-25, -5,-21, 6,-22, 11,-25, 14,-16,
				9,-10, 0,-7, -10,-11])
		_plate(PAPER, [-14,-18, -11,-25, -5,-21, 6,-22, 11,-25, 14,-16,
				8,-14, 4,-16, 0,-11, -6,-15, -10,-13])
		_plate(HIDE, [-9,-21, 0,-18, 9,-21, 5,-17, -4,-16])


func _form_jk(color: Color, flat: bool) -> void:
	_plate(TAN, [-9,-16, 15,-16, 13,0, 8,11, -9,11, -13,5, -22,-5,
			-22,-11, -18,-12, -10,-5])
	_plate(RUST, [-9,-16, 15,-16, 13,0, 8,11, 1,9, -6,4])
	_edge(HIDE, [-18,-8, -8,1, -2,2], 2)
	_plate(HIDE, [-9,-17, 15,-17, 14,-10, -9,-10])
	# Keep the crest and the folded rim distinct even without a tier tint.
	var rim := [-10,-17, -6,-22, 10,-22, 15,-17] if flat else [
			-9,-17, -6,-23, -2,-18, 2,-26, 6,-18, 10,-23, 15,-17]
	_plate(BRASS if flat else STEEL, rim + [15,-12, -9,-12])
	_plate(Color("#42544e") if flat else SLATE, [2,-17, 15,-17, 15,-12, -9,-12, -9,-15])
	_edge(PALE if flat else GLINT, rim, 2.4)
	_edge(GOLD if flat else STEEL, [-9,-12, 15,-12], 2)
	_plate(BRASS, [-10,8, 9,8, 14,22, -15,22])
	_plate(HIDE, [-10,11, 9,11, 12,20, -13,20])
	_edge(color, [-10,9, 9,9], 2.6)
	_edge(GOLD, [-15,22, 14,22], 2)
	_stud(-6, 15)
	_stud(6, 15)
	if flat:
		# One hammered shell with a recessed rivet.
		_plate(BRASS, [-8,-11, 13,-11, 11,1, 2,7, -6,2])
		_plate(TAN, [-8,-11, 13,-11, 2,-3, 2,7, -6,2])
		_edge(PALE, [-6,0, -7,-10, 12,-10], 2.2)
		_plate(HIDE, [-4,-3, 2,-9, 8,-3, 2,3])
		_stud(2, -3, 2.7)
	else:
		# Open channels through the three ribs survive the compact bag row.
		_plate(SLATE, [-9,-11, 14,-11, 10,1, 1,7, -8,2])
		for x in [-7, 0, 7]:
			var end := 5 if x == 0 else 2
			_plate(STEEL, [x,-11, x+4,-11, x+3,end-3, x-1,end])
			_edge(GLINT, [x+1,-10, x,end-1], 2.2)


func _form_lm(color: Color, soft: bool) -> void:
	_plate(BRASS, [10,-14, 20,-14, 22,-11, 21,-2, 12,-1, 12,-4, 19,-5, 19,-11, 10,-11])
	_edge(GOLD, [13,-14, 20,-14, 22,-11], 1.6)
	_plate(RUST, [-7,-14, 13,-17, 12,3, 15,10, 15,19, 5,19, 4,12, -3,12,
			-6,18, -17,18, -23,13, -24,6, -16,9, -6,3])
	_plate(HIDE, [5,-14, 13,-17, 12,3, 15,10, 5,10, 1,6])
	_plate(TAN, [-24,6, -16,9, -6,3, 3,4, -14,13, -21,11])
	_edge(BRASS, [-6,-3, 12,2], 4)
	_stud(5, 0, 2)
	_edge(HIDE, [-23,11, -17,16, -7,16, -4,10, 5,10], 2.6)
	_edge(GOLD, [-23,13, -17,18, -6,18, -3,12, 4,12], 1.6)
	_plate(STEEL, [5,14, 15,13, 15,19, 5,19])
	_edge(GLINT, [5,19, 15,19])
	if soft:
		_plate(TAN, [-13,-11, -13,-17, -10,-21, -5,-22, 0,-19, 4,-24, 10,-26,
				15,-23, 17,-18, 16,-12, 9,-9, 3,-11, -4,-7, -10,-8])
		_plate(PAPER, [-13,-14, -13,-17, -10,-21, -5,-22, 0,-19, 4,-24, 10,-26,
				15,-23, 17,-18, 11,-14, 5,-16, 2,-12, 0,-17, -5,-12, -9,-11])
		_plate(HIDE, [-9,-19, 0,-17, 12,-23, 7,-18, 2,-16, -5,-16])
	else:
		_plate(TAN, [-8,-19, 12,-24, 12,-13, -7,-9])
		_plate(HIDE, [-8,-19, 12,-24, 8,-19, -5,-16])
		_edge(GOLD, [-8,-19, 12,-24], 2)
		_plate(STEEL, [-24,6, -15,9, -11,13, -19,14, -23,11])
		_edge(GLINT, [-24,6, -15,9, -11,13], 2)
	_edge(color, [-6,-9, 7,-10, 12,-12], 2.4)


func _accessory(slot: int, color: Color) -> void:
	match slot:
		4:
			_plate(STEEL, [-20,12,-18,-11,-12,-19,0,-24,13,-18,19,-9,20,13,10,20,12,0,3,4,0,22,-4,4,-13,0,-10,20])
			_plate(SLATE, [0,-22,14,-16,19,-5,2,-1])
			_edge(color, [-18,-8,0,-3,19,-8],3)
			_edge(PALE, [0,-23,0,17],2)
		5:
			_plate(HIDE, [-24,-8,23,-12,23,8,-23,12])
			_edge(TAN, [-23,-7,22,-11,22,6,-23,11,-23,-7],3)
			_edge(GOLD, [-10,-10,9,-11,9,10,-10,11,-10,-10],4)
			_edge(color, [1,0,15,-1],3)
		6:
			_plate(SLATE, [-13,-16,0,-24,13,-16,23,20,0,16,-25,22])
			_plate(color, [-12,-15,0,-11,-9,15,-23,21])
			_edge(GOLD, [-21,16,0,11,21,15],2)
			_edge(STEEL, [3,-11,8,7],3)
			_stud(0,-13,4)
		7,11,15:
			if slot == 7:
				_edge(GOLD, [-21,-20,-16,-7,0,3,16,-7,21,-20],3)
			elif slot == 11:
				_edge(STEEL, [-21,20,21,-20],3)
				_edge(PALE, [-22,-9,0,1,22,-9],5)
			else:
				_edge(GOLD, [-10,-15,-19,-22,-18,9,0,23,18,9,19,-22,10,-15],3)
			var y := 10 if slot == 7 else 0
			_plate(BRASS, [0,y-15,12,y,0,y+15,-12,y])
			_plate(color, [0,y-11,8,y,0,y+11,-8,y])
			_plate(GLINT, [0,y-9,0,y,-6,y])
			_stud(0,y-14)
		8:
			_plate(SLATE, [-20,-16,0,-23,20,-16,17,7,0,24,-17,7])
			_edge(color, [-20,-16,0,-23,20,-16,17,7,0,24,-17,7,-20,-16],3)
			_plate(STEEL, [0,-17,13,-12,11,5,0,17])
			_stud(0,-1,6)
		9:
			_plate(HIDE, [-18,-16,14,-23,20,13,-5,22])
			for i in 3:
				var x := i*4
				var y := i*13
				_edge(color, [-17+x,-11+y,14+x,-18+y],5)
				_stud(-10+x,-12+y,2)
		10:
			_plate(STEEL, [-24,1,-17,-14,-2,-21,14,-15,24,1,17,14,-12,20])
			_plate(SLATE, [-23,2,4,-6,23,1,16,15,-13,20])
			_edge(color, [-22,2,4,-6,23,1],3)
			_edge(GOLD, [-13,11,5,4,17,9],3)
			_stud(4,-6,3)
		12,13,14:
			_edge(GOLD, [-14,-8,-16,5,-11,17,0,22,11,17,16,5,14,-8,0,-16,-14,-8],5)
			if slot == 14:
				_plate(RUST, [-16,-19,16,-19,16,-3,-16,-3])
				_edge(PALE, [-6,-8,0,-15,6,-8],3)
			else:
				_plate(color, [-12,-14,0,-24,12,-14,0,-4])
				_edge(GLINT, [-9,-14,0,-21,6,-16],2)
