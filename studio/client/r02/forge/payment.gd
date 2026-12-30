extends RefCounted

# Здесь только обычное подтверждение страницы. У перехода к обучению
# и у вложенных окон есть собственные проверки и место возврата.
enum Decision { PASS, REFRESH, CANCEL }

var _campaign: String
var _revision: String
var _origin: Dictionary


func _init(home: Dictionary, origin: Dictionary) -> void:
	_campaign = home.get("campaign_id","")
	_revision = home.get("revision","")
	_origin = origin.duplicate()


func on_settled(before: Dictionary, after: Dictionary, queued: Dictionary,
		current: Dictionary, closing: bool, can_refresh: bool) -> Decision:
	if _origin.is_empty():
		return Decision.CANCEL if queued.get("op") == "confirm" else Decision.PASS
	var captured := _origin
	_origin = {}
	if closing or _campaign.is_empty() or _revision.is_empty() or _campaign != before.get("campaign_id") \
			or _campaign != after.get("campaign_id") or _revision != before.get("revision") \
			or not _current_revision(after.get("revision")) or not can_refresh or current != captured or queued.get("op") != "confirm" \
			or not captured.get("key") is String or captured.key.is_empty() or queued.get("key") != captured.key:
		return Decision.CANCEL
	# Даже при одинаковом остатке прежнее предложение после settle обновляется.
	return Decision.REFRESH


# Ревизии в ответе — десятичные u64. Преобразование в int теряет старший разряд.
func _current_revision(value: Variant) -> bool:
	for number in [_revision,value]:
		if not number is String or not number.is_valid_int() or not number[0] in "0123456789" \
				or (number.length() > 1 and number[0] == "0") or number.length() > 20 \
				or (number.length() == 20 and number > "18446744073709551615"):
			return false
	return value.length() > _revision.length() or (value.length() == _revision.length() and value >= _revision)
