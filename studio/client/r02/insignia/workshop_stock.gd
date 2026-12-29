extends Control

const Art := preload("res://r02/gear/art.gd")
const GoalStrip := preload("res://r02/insignia/goal_strip.gd")
const KINDS := ["gold", "metal", "alloy"]
const NAMES := ["Золото", "Металл", "Сплав"]
const HEADINGS := ["Сейчас", "Цена", "Остаток"]
const SHORTAGE := ["Сейчас", "Цена", "Нехватка"]
const RIGHT := [183, 252, 348]
const WIDTH := [73, 59, 86]
const PAPER := Color("#fff1d2")
const BRASS := Color("#ffcf82")
const MINT := Color("#a8e7cb")

var _headings := HEADINGS
var _number := ""
var _mode := ""
var _rows: Array[PackedStringArray] = []


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	focus_mode = FOCUS_NONE
	size = Vector2(358, 132)
	hide()


func present(view: Dictionary, row: Dictionary) -> void:
	hide()
	_rows.clear()
	_headings = HEADINGS
	_number = ""
	_mode = ""
	accessibility_description = ""
	var id := GoalStrip._credited(view, "item_id")
	if id.is_empty() or id == "0" or id != view.get("id") or not _matches(view, row):
		return
	var after: Variant = row.get("remaining") if row.allowed else null
	var art := Art.new(self)
	if size.x < 358 or size.y < 132 or art.width("№" + id, 18) > 68:
		return
	var rows: Array[PackedStringArray] = []
	var description := PackedStringArray(["Заточка со сплавом" if row.id == "alloy_sharpen" else "Смена свойства"])
	description[0] += " · вещь №" + id
	for kind: String in KINDS:
		var stock := GoalStrip._credited(view if kind == "alloy" else view.get("workshop_stock"), kind)
		var price := GoalStrip._amount(row, "alloy_cost" if kind == "alloy" else kind)
		var left := GoalStrip._credited(after, kind)
		if stock.is_empty() or price < 0 or (row.allowed and left.is_empty()):
			return
		rows.append(PackedStringArray([stock, str(price), left if row.allowed else "—"]))
	# Only a confirmed single deficit replaces the entire remainder column.
	var shortage: bool = (not row.allowed and row.get("remaining") == null
			and GoalStrip._amount(row, "missing_gold") == 0
			and GoalStrip._amount(row, "missing_metal") == 0
			and GoalStrip._amount(row, "missing_alloy") == 1
			and row.alloy_cost > 0 and view.alloy == str(int(row.alloy_cost) - 1))
	if shortage:
		rows[2] = PackedStringArray([rows[2][0], rows[2][1], "1"])
		_headings = SHORTAGE
	# Keep exact digits together. The main scrollable quote remains available.
	for i in 3:
		if art.width(NAMES[i], 17) > 66 or art.width(_headings[i], 17) > WIDTH[i]:
			return
		for j in 3:
			if art.width(rows[i][j], 20) > WIDTH[j]:
				return
		var text: String = "%s · сейчас %s, цена %s" % [NAMES[i], rows[i][0], rows[i][1]]
		if row.allowed:
			text += ", после расхода " + rows[i][2]
		elif shortage and i == 2:
			text += ", не хватает 1"
		description.append(text)
	accessibility_description = "\n".join(description)
	_number = "№" + id
	_mode = "alloy" if row.id == "alloy_sharpen" else "reforge"
	_rows = rows
	queue_redraw()
	show()


static func _matches(view: Dictionary, row: Dictionary) -> bool:
	var mode: Variant = row.get("id")
	if mode not in ["alloy_sharpen", "reforge"] or not row.get("allowed") is bool:
		return false
	var current: Variant = view.get(mode)
	var level := GoalStrip._amount(row.get("before"), "level")
	if (not current is Dictionary or not row.get("after") is Dictionary
			or level < 0 or view.get("rank") != ("+%d" % level)
			or not row.get("hero_id") is String or row.hero_id.is_empty()
			or view.get("owner_id") not in ["", row.hero_id]):
		return false
	# Confirmation has its own payment key. Match the quote in the same reply.
	if view.get("reforge_offer", current) != row:
		return false
	for field in ["id", "hero_id", "before", "after", "gold", "metal", "alloy_cost", "allowed", "remaining"]:
		if current.get(field) != row.get(field):
			return false
	if row.allowed and (not row.get("key") is String or row.key.is_empty()):
		return false
	if mode == "reforge" and row.allowed:
		return view.get("plan_escort") == true and view.get("plan_mining") == true
	return true


func _draw() -> void:
	if _rows.is_empty():
		return
	var art := Art.new(self)
	draw_rect(Rect2(0, 0, 358, 132), Color("#0c1921"))
	draw_texture_rect(Art.material(_mode), Rect2(8, 4, 24, 24), false)
	art.caption(38, 23, _number, 18, BRASS)
	for j in 3:
		art.caption(RIGHT[j], 23, _headings[j], 17, PAPER, HORIZONTAL_ALIGNMENT_RIGHT)
	draw_line(Vector2(10, 32), Vector2(348, 32), Color("#53686d"))
	for i in 3:
		var y: int = 49 + 32 * i
		draw_texture_rect(Art.material(KINDS[i]), Rect2(8, y - 12, 24, 24), false)
		art.caption(38, y + 6, NAMES[i], 17, PAPER)
		for j in 3:
			var value: String = _rows[i][j]
			var tone: Color = BRASS if j == 1 else PAPER
			if j == 2 and value != "—":
				tone = BRASS if _headings == SHORTAGE else MINT
			art.caption(RIGHT[j], y + 7, value, 20, tone, HORIZONTAL_ALIGNMENT_RIGHT)
