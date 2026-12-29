extends RefCounted

const MUSIC := &"GL Music"
const EFFECTS := &"GL Effects"
const DEFAULTS := {"music":65, "effects":100}


static func _bus(channel: StringName) -> int:
	var index := AudioServer.get_bus_index(channel)
	if index < 0:
		AudioServer.add_bus()
		index = AudioServer.bus_count - 1
		if index > 0:
			AudioServer.set_bus_name(index, channel)
			AudioServer.set_bus_send(index, &"Master")
	return index


static func route(player: AudioStreamPlayer, channel: StringName) -> void:
	if _bus(channel) > 0:
		player.bus = channel


static func level(config: ConfigFile, key: String) -> int:
	var raw: Variant = config.get_value("audio", key, DEFAULTS[key])
	return clampi(raw, 0, 100) if raw is int else DEFAULTS[key]


static func disabled(config: ConfigFile, key: String) -> bool:
	var raw: Variant = config.get_value("audio", key + "_muted", false)
	return raw is bool and raw


# Не трогаем Master. Уровень хранится и меняется даже при выключенной категории.
static func apply(config: ConfigFile, silent: bool) -> void:
	for key: String in DEFAULTS:
		var index := _bus(MUSIC if key == "music" else EFFECTS)
		if index <= 0:
			continue
		var amount := level(config, key)
		var off := silent or disabled(config, key) or amount == 0
		if off:
			AudioServer.set_bus_mute(index, true)
		AudioServer.set_bus_volume_db(index, linear_to_db(amount / 100.0) if amount > 0 else -80.0)
		if not off:
			AudioServer.set_bus_mute(index, false)
