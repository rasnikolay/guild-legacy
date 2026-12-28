extends Control

const Company := preload("res://r02/insignia/company.gd")
const Art := preload("res://r02/gear/art.gd")
const SIDE := 594

var _cells: Array[Dictionary] = []


func _init() -> void:
	size = Vector2(1200, 120)
	mouse_filter = MOUSE_FILTER_IGNORE
	focus_mode = FOCUS_NONE
	hide()


# Party owns the draft and checks the response revision. Keep only the
# visible identities, in seat order, never the keys or the response itself.
func present(before: Array, after: Array, people: Array, places: Array) -> bool:
	hide()
	_cells.clear()
	accessibility_description = ""
	if before.size() != 5 or after.size() != 5 or places.size() != 5:
		return false
	var roster := []
	var names := {}
	for person: Variant in people:
		if not person is Dictionary or not person.get("id") is String or person.id in roster:
			return false
		roster.append(person.id)
		if person.has("items") and person.get("name") is String and person.get("reason") == "":
			names[person.id] = person.name.strip_edges()
	var seats: Array[int] = []
	var moved: Array[int] = []
	for i in 5:
		if not before[i] is String or not after[i] is String:
			return false
		if before[i].is_empty() and after[i].is_empty():
			continue
		if before[i].is_empty() or names.get(before[i], "") == "" or before.count(before[i]) != 1:
			return false
		if not places[i] is String or places[i].is_empty():
			return false
		seats.append(i)
		if before[i] != after[i]:
			moved.append(i)
	if seats.size() > 3 or moved.size() != 2:
		return false
	if before[moved[0]] != after[moved[1]] or before[moved[1]] != after[moved[0]]:
		return false
	var styles := Company.palette(roster)
	var art := Art.new(self)
	var width := float(SIDE) / seats.size()
	var lines := PackedStringArray()
	for side in 2:
		lines.append("Сейчас" if side == 0 else "После обмена")
		for i in seats:
			var id: String = before[i] if side == 0 else after[i]
			var title := "№%s  %s" % [id, names[id]]
			lines.append("%s · %s" % [places[i], title])
			_cells.append({"place":places[i], "moved":i in moved, "style":styles[id],
				"title":art.short_name({"name":title}, width - 18, 18)})
	accessibility_description = "\n".join(lines)
	show()
	queue_redraw()
	return true


func _draw() -> void:
	if _cells.is_empty():
		return
	var art := Art.new(self)
	var count := _cells.size() >> 1
	var width := float(SIDE) / count
	for side in 2:
		for col in count:
			var cell := _cells[side * count + col]
			var x := 606 * side + width * col
			var center := x + width * 0.5
			draw_rect(Rect2(x + 2, 0, width - 4, 120), Art.INK)
			if cell.moved:
				draw_line(Vector2(x + 8, 2), Vector2(x + width - 8, 2), Art.GOLD, 3)
			art.caption(center, 23, cell.place, 17, Art.PAPER if cell.moved else Art.SOFT, HORIZONTAL_ALIGNMENT_CENTER)
			Company.portrait(self, Vector2(center, 60), cell.style, 28 if cell.moved else 22)
			art.caption(center, 110, cell.title, 18, Art.PAPER, HORIZONTAL_ALIGNMENT_CENTER)
