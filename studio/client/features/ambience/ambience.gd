extends Node

const Clips := preload("res://features/ambience/clips.gd")
const Mixer := preload("res://features/sound/mixer.gd")
const FADE_SECONDS := 0.55
const PAUSE_GAIN := 0.38

var _home := AudioStreamPlayer.new()
var _music := preload("res://features/ambience/music.gd").new()
var _dungeon := AudioStreamPlayer.new()
var _rain := AudioStreamPlayer.new()
var _rainfall := 0.0
var _detail := AudioStreamPlayer.new()
var _place := "silent"
var _theme := "silent"
var _muted := false
var _silent_scene := false
var _paused := false
var _step := 0


func _ready() -> void:
	# Headless scene checks can free the tree without the normal quit fade.
	# Keep standalone mixer checks (no scene owner) on the real playback path.
	_silent_scene = owner != null and DisplayServer.get_name() == "headless"
	if _silent_scene:
		_muted = true
	_music.name = "Music"
	add_child(_music)
	_home.stream = Clips.HEARTH
	_dungeon.stream = Clips.DRAFT
	_rain.stream = Clips.SHOWER
	for bed in [_home, _dungeon, _rain]:
		Mixer.route(bed, Mixer.EFFECTS)
		bed.volume_linear = 0.0
		add_child(bed)
	Mixer.route(_detail, Mixer.EFFECTS)
	add_child(_detail)
	_switch_background()


func _exit_tree() -> void:
	# При снятии сцены Godot ставит плееры на паузу. Старая сцена
	# не должна удерживать дорожки или возобновлять их при возврате в дерево.
	set_place("silent")


func set_place(place: String) -> void:
	if place == "dungeon":
		place = "dungeon_01"
	var background := "home"
	var theme := place
	if place == "silent":
		background = "silent"
	elif place.begins_with("dungeon_") or place.begins_with("chapter_"):
		var prefix := "dungeon_" if place.begins_with("dungeon_") else "chapter_"
		var number := place.trim_prefix(prefix).to_int()
		if number < 1 or number > 10 or place != prefix + "%02d" % number:
			return
		background = "dungeon" if prefix == "dungeon_" else "home"
		theme = "chapter_%02d" % number
	elif place not in ["home", "tavern", "world", "lands"]:
		return
	if background == _place and theme == _theme:
		return
	_theme = theme
	if background != _place:
		_place = background
		_switch_background()
	elif _music.is_inside_tree():
		_music.play_place(_theme, _muted)


func set_muted(value: bool) -> void:
	if _silent_scene:
		return
	if value != _muted:
		_muted = value
		_switch_background()


func set_rain(value: float) -> void:
	var amount := smoothstep(0.02, 0.96, value)
	if is_equal_approx(amount, _rainfall):
		return
	_rainfall = amount
	if not _muted and _place == "home":
		set_process(true)


func set_paused(value: bool) -> void:
	if value != _paused:
		_paused = value
		_music.set_paused(value)
		if _paused:
			_detail.stop()
		set_process(not _muted and _place != "silent")


func step() -> void:
	if _place != "dungeon" or _detail.playing or _paused or _muted or not is_inside_tree():
		return
	_detail.stream = Clips.STEPS[_step % Clips.STEPS.size()]
	_step += 1
	_detail.volume_db = -15.0
	_detail.play()


func equipped(sharpened := false) -> void:
	if _place == "home" and not _muted and is_inside_tree():
		_detail.stream = Clips.HAMMER if sharpened else Clips.BUCKLE
		_detail.volume_db = -18.5 if sharpened else -15.0
		_detail.play()


func _switch_background() -> void:
	if not _detail.is_inside_tree() and _place != "silent":
		return
	_music.play_place(_theme, _muted)
	_detail.stop()
	if _muted or _place == "silent":
		for bed in [_home, _dungeon, _rain]:
			bed.stop()
			bed.volume_linear = 0.0
		set_process(false)
	else:
		set_process(true)


func _process(delta: float) -> void:
	var home_weight := 1.0 - 0.82 * _rainfall if _place == "home" else 0.0
	var home_ready := _fade(_home, home_weight, -19.0, delta)
	var rain_ready := _fade(_rain, _rainfall if _place == "home" else 0.0, -16.5, delta)
	var dungeon_ready := _fade(_dungeon, 1.0 if _place == "dungeon" else 0.0, -24.0, delta)
	if home_ready and dungeon_ready and rain_ready:
		set_process(false)


func _fade(bed: AudioStreamPlayer, weight: float, level_db: float, delta: float) -> bool:
	var gain := db_to_linear(level_db)
	var target := gain * weight * (PAUSE_GAIN if _paused else 1.0)
	if weight > 0.0 and not bed.playing:
		bed.play()
	var next := move_toward(bed.volume_linear, target, gain * delta / FADE_SECONDS)
	bed.volume_linear = next
	if next == 0.0:
		bed.stop()
	return is_equal_approx(next, target)
