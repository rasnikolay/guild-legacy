extends Node

const Clips := preload("res://features/ambience/clips.gd")
const FADE_SECONDS := 0.55
const PAUSE_GAIN := 0.38

var _home := AudioStreamPlayer.new()
var _dungeon := AudioStreamPlayer.new()
var _detail := AudioStreamPlayer.new()
var _place := "silent"
var _muted := false
var _paused := false
var _step := 0


func _ready() -> void:
	_home.stream = Clips.HEARTH
	_dungeon.stream = Clips.DRAFT
	for bed in [_home, _dungeon]:
		bed.volume_linear = 0.0
		add_child(bed)
	add_child(_detail)
	_switch_background()


func set_place(place: String) -> void:
	if place == _place or place not in ["home", "dungeon", "silent"]:
		return
	_place = place
	_switch_background()


func set_muted(value: bool) -> void:
	if value != _muted:
		_muted = value
		_switch_background()


func set_paused(value: bool) -> void:
	if value != _paused:
		_paused = value
		if _paused:
			_detail.stop()
		set_process(not _muted)


func step() -> void:
	if _place != "dungeon" or _detail.playing or _paused or _muted or not is_inside_tree():
		return
	_detail.stream = Clips.STEPS[_step % Clips.STEPS.size()]
	_step += 1
	_detail.volume_db = -15.0
	_detail.play()


func equipped() -> void:
	if _place == "home" and not _muted and is_inside_tree():
		_detail.stream = Clips.BUCKLE
		_detail.volume_db = -15.0
		_detail.play()


func _switch_background() -> void:
	if not _detail.is_inside_tree():
		return
	_detail.stop()
	if _muted or _place == "silent":
		for bed in [_home, _dungeon]:
			bed.stop()
			bed.volume_linear = 0.0
		set_process(false)
	else:
		set_process(true)


func _process(delta: float) -> void:
	var home_ready := _fade(_home, _place == "home", -19.0, delta)
	var dungeon_ready := _fade(_dungeon, _place == "dungeon", -24.0, delta)
	if home_ready and dungeon_ready:
		set_process(false)


func _fade(bed: AudioStreamPlayer, active: bool, level_db: float, delta: float) -> bool:
	var gain := db_to_linear(level_db)
	var target := gain * (PAUSE_GAIN if _paused else 1.0) if active else 0.0
	if active and not bed.playing:
		bed.play()
	var next := move_toward(bed.volume_linear, target, gain * delta / FADE_SECONDS)
	bed.volume_linear = next
	if next == 0.0:
		bed.stop()
	return is_equal_approx(next, target)
