extends Control

const Art := preload("res://r02/gear/art.gd")
const GoalStrip := preload("res://r02/insignia/goal_strip.gd")
const KINDS := ["gold", "metal", "alloy"]
const NAMES := ["Золото", "Металл", "Сплав"]
const RIGHT := [183, 252, 348]
const PAPER := Color("#fff1d2")
const BRASS := Color("#ffcf82")
const MINT := Color("#a8e7cb")

var _number := ""
var _rows: Array[PackedStringArray] = []


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	focus_mode = FOCUS_NONE
	size = Vector2(358, 132)
	hide()


func present(view: Dictionary, row: Dictionary) -> void:
	hide()
	_rows.clear()
	_number = ""
	var id := GoalStrip._credited(view, "item_id")
	if id.is_empty() or id == "0" or id != view.get("id") or not _matches(view, row):
		return
	var after: Variant = row.get("remaining") if row.allowed else null
	var rows: Array[PackedStringArray] = []
	for kind: String in KINDS:
		var stock := GoalStrip._credited(view if kind == "alloy" else view.get("workshop_stock"), kind)
		var price := GoalStrip._amount(row, "alloy_cost" if kind == "alloy" else kind)
		var left := GoalStrip._credited(after, kind)
		if stock.is_empty() or price < 0 or (row.allowed and left.is_empty()):
			return
		rows.append(PackedStringArray([stock, str(price), left if row.allowed else "—"]))
	_number = "№" + id
	_rows = rows
	queue_redraw()
	show()


static func _matches(view: Dictionary, row: Dictionary) -> bool:
	var mode: Variant = row.get("id")
	if mode not in ["alloy_sharpen", "reforge"] or not row.get("allowed") is bool:
		return false
	var current: Variant = view.get(mode)
	if not current is Dictionary or not row.get("before") is Dictionary:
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
	art.caption(10, 23, _number, 18, BRASS)
	var headings := ["Сейчас", "Цена", "Остаток"]
	for j in 3:
		art.caption(RIGHT[j], 23, headings[j], 17, PAPER, HORIZONTAL_ALIGNMENT_RIGHT)
	draw_line(Vector2(10, 32), Vector2(348, 32), Color("#53686d"))
	for i in 3:
		var y: int = 49 + 32 * i
		draw_texture_rect(Art.material(KINDS[i]), Rect2(8, y - 12, 24, 24), false)
		art.caption(38, y + 6, NAMES[i], 17, PAPER)
		for j in 3:
			var value: String = _rows[i][j]
			var tone: Color = BRASS if j == 1 else (MINT if j == 2 and value != "—" else PAPER)
			art.caption(RIGHT[j], y + 7, value, 20, tone, HORIZONTAL_ALIGNMENT_RIGHT)
