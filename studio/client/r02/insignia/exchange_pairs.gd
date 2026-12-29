extends Control

const Art := preload("res://r02/gear/art.gd")
const Company := preload("res://r02/insignia/company.gd")
const Amount := preload("res://r02/insignia/goal_strip.gd")
const PairChange := preload("res://r02/insignia/pair_change.gd")

var _pairs: Array[PairChange] = []
var _rows: Array[Dictionary] = []


func _init() -> void:
	size = Vector2(1108, 150)
	mouse_filter = MOUSE_FILTER_IGNORE
	focus_mode = FOCUS_NONE
	for i in 2:
		var pair := PairChange.new()
		pair.position = Vector2(514, 5 + 76 * i)
		add_child(pair)
		_pairs.append(pair)
	hide()


func _clear() -> void:
	hide()
	_rows.clear()
	accessibility_description = ""
	for pair in _pairs:
		pair.present({})


# The preview lists the incoming item first, then the optional return.
# Owner names are not identifiers, even when both captions are identical.
func _matches(transfer: Dictionary, impact: Dictionary) -> bool:
	var incoming := Amount._credited(transfer, "item_id")
	var back := Amount._credited(transfer, "replaced_id")
	if incoming in ["", "0"] or back in ["0", incoming] or transfer.get("replaced_id") != back:
		return false
	var items: Variant = impact.get("items")
	if not items is Array or items.size() != (1 if back.is_empty() else 2):
		return false
	if not items[0] is Dictionary or items[0].get("id") != incoming:
		return false
	return back.is_empty() or (items[1] is Dictionary and items[1].get("id") == back)


func present(offer: Dictionary, people: Array) -> bool:
	_clear()
	if offer.has("save") or not offer.get("transfer") is Dictionary or not offer.get("impact") is Dictionary:
		return false
	var transfer: Dictionary = offer.transfer
	if not _matches(transfer, offer.impact):
		return false
	var donor := Amount._credited(transfer.get("donor"), "hero_id")
	var recipient := Amount._credited(transfer.get("recipient"), "hero_id")
	if donor in ["", "0"] or recipient in ["", "0", donor] or recipient != offer.impact.get("hero_id"):
		return false
	var roster := []
	var names := {}
	for person: Variant in people:
		if not person is Dictionary or not person.get("id") is String or person.id in roster:
			return false
		roster.append(person.id)
		if person.has("items") and person.get("name") is String:
			names[person.id] = person.name.strip_edges()
	if names.get(donor, "") == "" or names.get(recipient, "") == "":
		return false
	var styles := Company.palette(roster)
	var art := Art.new(self)
	var lines := PackedStringArray()
	var changed := false
	for i in 2:
		var owner: Dictionary = transfer.donor if i == 0 else transfer.recipient
		if not _pairs[i].present(owner, true):
			_clear()
			return false
		changed = changed or owner.pair_before.id != owner.pair_after.id
		var title := "№%s  %s" % [owner.hero_id, names[owner.hero_id]]
		var action := ("Отдаёт №%s" if i == 0 else "Получает №%s") % transfer.item_id
		if not transfer.replaced_id.is_empty():
			action += ("  ·  Получает №%s" if i == 0 else "  ·  Отдаёт №%s") % transfer.replaced_id
		if art.width(action, 18) > 422:
			_clear()
			return false
		lines.append(title + " · " + action + "\n" + _pairs[i].accessibility_description)
		_rows.append({"title":art.short_name({"name":title}, 422, 20),
			"action":action, "style":styles[owner.hero_id]})
	if not changed:
		_clear()
		return false
	accessibility_description = "\n".join(lines)
	show()
	queue_redraw()
	return true


func _draw() -> void:
	var art := Art.new(self)
	for i in _rows.size():
		var y := 76 * i
		var row := _rows[i]
		draw_rect(Rect2(0, y, 1108, 74), Art.INK)
		Company.portrait(self, Vector2(38, y + 37), row.style, 29)
		art.caption(78, y + 30, row.title, 20)
		art.caption(78, y + 57, row.action, 18, Art.GOLD)
