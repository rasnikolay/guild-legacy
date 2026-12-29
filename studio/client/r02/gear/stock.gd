extends RefCounted

# На карточках и в фильтрах один экземпляр кольца. Целевая рука меняет
# только сравнение, а не идентификатор или выданный адаптером ключ.
const Board := preload("res://r02/gear/board.gd")
const FILTERS := ["Все вещи", "Закреплённые"] + Board.SLOTS
const QUALITIES := ["Все редкости", "Серые", "Зелёные", "Синие"]
const SORTS := ["Сначала новые", "По месту", "По заточке", "По имени", "По редкости"]
const Art := preload("art.gd")
const GOALS := ["По группе", "По боссу", "Защита"]
const KEYS := ["group", "single", "guard"]
var full := false
var by_id := {}
var rows: Array = []
var filter := 0
var quality := 0
var sort := 0
var goal := 0
var start := 0
# В узкой вкладке шире сама сетка, обе раскладки используют один набор кнопок.
const WIDE_COLUMNS := 4
const NARROW_COLUMNS := 6
const WIDE_COUNT := WIDE_COLUMNS * 4
const NARROW_COUNT := NARROW_COLUMNS * 3

var columns := WIDE_COLUMNS
var count := WIDE_COUNT
var held := ""
var ring := 12
var explicit_ring := false
var active := {}


func read(view: Dictionary, reset: bool) -> void:
	full = view.get("rows") is Array
	active = {}
	by_id.clear()
	if reset or not full: clear_filters()
	if reset:
		held = ""
		start = 0
		explicit_ring = false
		ring = 12
	if full:
		for card: Dictionary in view.rows:
			if card.get("id") is String and int(card.get("slot",-1)) in range(16):
				by_id[card.id] = card
	refresh()


func _before(a: Dictionary, b: Dictionary) -> bool:
	match sort:
		0:
			if a.get("new",false) != b.get("new",false):
				return a.get("new",false)
		1:
			if a.slot != b.slot: return a.slot < b.slot
		2:
			if a.get("rank","") != b.get("rank",""):
				return a.get("rank","").naturalnocasecmp_to(b.get("rank","")) > 0
		3:
			if a.name != b.name: return a.name.naturalnocasecmp_to(b.name) < 0
		4:
			var left := _tier(a)
			var right := _tier(b)
			if left != right: return left > right
	# Сравниваем десятичные номера без округления при переводе в double.
	if a.id.length() != b.id.length(): return a.id.length() > b.id.length()
	return a.id > b.id


static func _is_ring(slot: Variant) -> bool:
	# JSON передаёт 12.0 и 13.0. В отличие от «in» числовое равенство
	# сопоставляет их с целыми номерами мест без округления.
	return slot == 12 or slot == 13


static func _tier(card: Dictionary) -> int:
	return int(Art.TIERS.get(card.get("color",""),0))


func filtered() -> bool:
	return filter != 0 or quality != 0


func clear_filters() -> void:
	filter = 0
	quality = 0


func accepts(card: Dictionary) -> bool:
	if quality != 0 and _tier(card) != quality: return false
	if filter == 0: return true
	if filter == 1: return card.get("pinned",false)
	if _is_ring(filter-2): return _is_ring(card.slot)
	return card.slot == filter-2


func refresh() -> void:
	rows = by_id.values().filter(accepts)
	rows.sort_custom(_before)
	start = 0
	if not held.is_empty() and not reveal(held):
		held = ""


func reveal(id: String) -> bool:
	if not by_id.has(id) or not accepts(by_id[id]): return false
	var index := rows.find(by_id[id])
	if index < 0: return false
	start = index - index % count
	return true


func card_at(row: Dictionary, worn: Dictionary) -> Dictionary:
	if not _is_ring(row.slot): return row
	var card := row.duplicate()
	card.slot = ring
	card.erase("score")
	card.erase("collection_change")
	for option: Dictionary in row.get("ring_comparisons",[]):
		if option.slot == ring and option.worn_id == worn.get("id",""):
			card.comparison = option.comparison
			if option.has("score"): card.score = option.score
			if option.has("collection_change"): card.collection_change = option.collection_change
			card.note = option.note
			return card
	card.can_equip = false
	card.can_trial = false
	card.comparison_changed = true
	card.comparison = []
	card.note = "Сравнение изменилось. Откройте вещь заново."
	return card
