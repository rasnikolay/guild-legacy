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
	if _origin.is_empty(): return Decision.PASS
	var captured := _origin
	_origin = {}
	if closing or _campaign.is_empty() or _revision.is_empty() or _campaign != before.get("campaign_id") \
			or _campaign != after.get("campaign_id") or _revision != before.get("revision") \
			or not can_refresh or current != captured or queued.get("op") != "confirm" \
			or queued.get("key") != captured.key:
		return Decision.CANCEL
	# Даже при одинаковом остатке прежнее предложение после settle обновляется.
	return Decision.REFRESH
