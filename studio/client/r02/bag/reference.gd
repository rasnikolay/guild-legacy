extends "res://r02/gear/impact.gd"

const GuildUI := preload("res://r02/insignia/interface.gd")
const Nav := preload("res://studio/navigation.gd")

signal requested(command: Dictionary)

var link := {}
var _original := ""
var _key := ""
var _message := ""
var _returning := false
var _items := ""


func _ready() -> void:
	super()
	GuildUI.apply(self)
	GuildUI.button(_cancel, "back")
	_cancel.position = Vector2(36, 20)
	_cancel.size = Vector2(48, 44)
	_details.position = Vector2(100, 24)
	_details.size = Vector2(1140, 550)
	GuildUI.button(_confirm, "primary")
	cancelled.connect(leave)
	accepted.connect(_apply)


func begin(selected: Dictionary, original: String) -> void:
	link = selected.duplicate()
	_original = original
	_key = ""
	_message = ""
	_items = ""
	_returning = false
	requested.emit({"op":"select_hero", "id":link.hero_id, "page":"gear"})


func _lookup(view: Dictionary) -> Dictionary:
	var index := 0 if link.preset == "first" else 1
	var sets: Array = view.get("loadouts", [])
	if index >= sets.size() or view.get("hero_id") != link.hero_id:
		return {}
	var row: Dictionary = sets[index]
	_items = "%s · набор %d «%s»\n%s\n%s" % [
		view.hero_name, index + 1, row.name, row.skills, "\n".join(row.items)]
	for candidate in row.get("replacements", []):
		if candidate.hero_id == link.hero_id and candidate.preset == link.preset and candidate.item_id == link.item_id:
			return candidate
	return {}


func _display(text: String) -> void:
	_details.text = text
	_confirm.visible = not _key.is_empty()
	_confirm.text = "Заменить только эту вещь в наборе"
	_cancel.tooltip_text = "К сумке    Esc" if _key.is_empty() else "Отмена    Esc"
	_cancel.accessibility_name = _cancel.tooltip_text
	show()
	Nav.link([[_cancel, _details], [_confirm]])
	_details.scroll_to_line(0)
	_cancel.grab_focus()


func receive(op: String, answer: Dictionary) -> void:
	_key = ""
	if not answer.get("ok", false):
		_display(answer.get("error", "Проверьте набор заново."))
		return
	var view: Dictionary = answer.view
	if op == "confirm":
		_message = "Ссылка в наборе обновлена. №%s не добавлен к разбору." % link.item_id
		leave()
		return
	if op == "select_hero":
		var candidate := _lookup(view)
		if candidate.is_empty() or candidate.key.is_empty():
			_display("Проверка вещи №%s\n%s\n\n%s" % [link.item_id,
				candidate.get("reason", "Вещь больше не указана в этом наборе."), _items])
			return
		link.new_id = candidate.new_id
		requested.emit({"op":"loadout_preview", "key":candidate.key})
		return
	var offer: Dictionary = view.get("loadout_offer", {})
	var impact: Dictionary = offer.get("impact", {})
	if view.get("hero_id") != link.hero_id or not offer.get("replacement", false) or not offer.get("save", false) or (
		impact.get("hero_id") != link.hero_id or impact.get("preset") != link.preset or
		not impact.items.any(func(item): return item.id == link.item_id) or not impact.items.any(func(item): return item.id == link.new_id)):
		_display("Состав набора изменился. Откройте защиту заново.")
		return
	_key = offer.key
	_display("%s · набор %d «%s» · №%s → №%s\nНадетые вещи и умения останутся прежними.\n\nСейчас\n%s\n\nПосле замены\n%s" % [
		impact.hero_name, 1 if link.preset == "first" else 2, impact.name, link.item_id, link.new_id,
		side(impact, false), side(impact, true)])


func _apply() -> void:
	if _key.is_empty() or _returning:
		return
	var token := _key
	_key = ""
	requested.emit({"op":"confirm", "key":token})


func leave() -> void:
	_key = ""
	_returning = true
	requested.emit({"op":"select_hero", "id":_original, "page":"bag"})


func finish(view: Dictionary) -> void:
	view.erase("focus_id")
	view.reference_id = link.item_id
	if not view.rows.any(func(row): return row.id == link.item_id):
		view.message = "Вещи №%s больше нет в сумке." % link.item_id
	elif not _message.is_empty():
		view.message = _message
	reset()


func reset() -> void:
	hide()
	link = {}
	_key = ""
	_original = ""
	_returning = false
