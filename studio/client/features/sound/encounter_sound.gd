extends Node

const Effects := preload("res://features/sound/effects.gd")
const Mixer := preload("res://features/sound/mixer.gd")
const FAST_GAP_MS := 200

var _cue := AudioStreamPlayer.new()
var _impact := AudioStreamPlayer.new()
var _speed := 1
var _muted := false
var _finished := false
var _last_contact_ms := -FAST_GAP_MS
var _hits := 0
var _counters := 0


func _init() -> void:
	Mixer.route(_cue, Mixer.EFFECTS)
	Mixer.route(_impact, Mixer.EFFECTS)
	add_child(_cue)
	add_child(_impact)


func reset() -> void:
	_stop()
	_finished = false


func _stop() -> void:
	_cue.stop()
	_impact.stop()
	_last_contact_ms = -FAST_GAP_MS


func set_muted(value: bool) -> void:
	_muted = value
	if _muted:
		_stop()


func set_speed(value: int) -> void:
	if value == _speed or value not in [0, 1, 2, 4]:
		return
	_speed = value
	if value == 0:
		_stop()
	elif value != 1:
		_cue.stop()


func play_event(event: Dictionary) -> void:
	if _muted or _speed == 0 or _finished or not is_inside_tree():
		return
	var bus := AudioServer.get_bus_index(Mixer.EFFECTS)
	if bus <= 0 or AudioServer.is_bus_mute(bus) or AudioServer.get_bus_volume_db(bus) <= -80.0:
		return
	# Для помощи союзнику нет удара оружием, включая распределённое лечение.
	if event.get("attack") == "mend" or event.get("kind") == "heal":
		return
	match event.get("kind"):
		"started":
			# В ускоренном бою оставляем место для самих контактов.
			if _speed != 1:
				return
			if event.get("attack") == "counter":
				_play(_cue, Effects.SCUFF, -21.0)
			else:
				_play(_cue, Effects.SWING[_hits % Effects.SWING.size()], -19.0)
		"contact":
			_contact(event)
		"finished":
			# Финальный контакт должен прозвучать до конца.
			_finished = true


func _contact(event: Dictionary) -> void:
	var now := Time.get_ticks_msec()
	var attack: String = event.get("attack", "")
	var emphatic: bool = event.get("hp") == 0 or attack == "power_strike"
	if _speed == 4 and not emphatic and now - _last_contact_ms < FAST_GAP_MS:
		return
	_last_contact_ms = now
	var trim := -3.0 if _speed == 4 else 0.0
	if event.get("damage") == 0:
		_play(_impact, Effects.SCUFF, -17.0 + trim)
	elif attack == "counter":
		_play(_impact, Effects.ARMOUR[_counters % Effects.ARMOUR.size()], -14.5 + trim)
		_counters += 1
	elif attack == "power_strike":
		_play(_impact, Effects.HEAVY, -9.0 + trim)
		_hits += 1
	else:
		_play(_impact, Effects.HIT[_hits % Effects.HIT.size()], -12.0 + trim)
		_hits += 1


func _play(voice: AudioStreamPlayer, clip: AudioStream, level_db: float) -> void:
	voice.stream = clip
	voice.volume_db = level_db
	voice.play()
