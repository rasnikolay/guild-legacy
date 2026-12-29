extends RefCounted

const Art := preload("art.gd")
const QUALITIES := {"gray":1, "green":2, "blue":3}


static func valid_slot(value: Variant) -> bool:
	return (value is int or value is float) and value >= 0 and value < 16 and int(value) == value


static func is_ring(value: Variant) -> bool:
	# JSON возвращает float. Оператор in для массива целых здесь неприменим.
	return valid_slot(value) and (value == 12 or value == 13)


static func tier(card: Dictionary) -> int:
	if card.has("quality_key"):
		return int(QUALITIES.get(card.quality_key, 0))
	return int(Art.TIERS.get(card.get("color",""), 0))


static func display(card: Dictionary) -> Dictionary:
	if not card.has("quality_key") or tier(card) != 0: return card
	var row := card.duplicate()
	row.quality = "Неизвестная редкость"
	return row
