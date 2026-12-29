extends Node

const Mixer := preload("res://features/sound/mixer.gd")
const Layer := preload("res://features/ambience/music_layer.gd")
const Queue := preload("res://features/ambience/music_queue.gd")
const FADE_SECONDS := 1.5
const PAUSE_GAIN := 0.38

var _queue := Queue.new()
var _current := Layer.new()
var _previous := Layer.new()
var _target := "silent"
var _blend := 1.0
var _duration := FADE_SECONDS
var _gain := 1.0
var _paused := false
var _muted := false
var _last_tick := 0


func _ready() -> void:
	set_process(false)
	for layer in [_current, _previous]:
		Mixer.route(layer, Mixer.MUSIC)
		add_child(layer)
		layer.finished.connect(_finished.bind(layer))


func play_place(theme: String, muted: bool) -> void:
	_target = theme
	_muted = muted
	if theme == "silent" or (muted and theme != _current.theme):
		_previous.release_track()
		_current.release_track()
		_blend = 1.0
	_current.hold(muted)
	_previous.hold(muted)
	set_process(not muted and theme != "silent")
	if not is_processing():
		return
	_last_tick = Time.get_ticks_usec()
	if _current.theme == theme:
		return
	# Обратный переход не перезапускает запись. При третьем запросе
	# быстро гасим более тихую сторону, оставляя в очереди только последний выбор.
	if _previous.theme == theme or (_blend < 0.5 and not _previous.theme.is_empty()):
		_swap()
		_blend = 1.0 - _blend
	if _blend >= 1.0:
		_previous.release_track()
	if _previous.theme.is_empty() and _current.theme != theme:
		_start()


func set_paused(value: bool) -> void:
	_paused = value


func _swap() -> void:
	var spare := _previous
	_previous = _current
	_current = spare


func _start(seconds := FADE_SECONDS) -> void:
	_swap()
	_duration = seconds
	_blend = 1.0 if _previous.theme.is_empty() else 0.0
	_current.start(_target, _queue.next(_target), _gain * _blend)


func _finished(layer: Layer) -> void:
	# Завершение старого потока не должно прерывать уже занятый канал.
	if layer.theme.is_empty() or layer.has_stream_playback():
		return
	var gain := layer.volume_linear
	layer.release_track()
	if _muted or _target == "silent":
		return
	# Обычно доиграл хвост перехода. Если кадр пропустил конец записи,
	# finished сам запускает следующую тему без ожидания таймера.
	if layer == _current:
		_current.start(_target, _queue.next(_target), gain)


func _process(_delta: float) -> void:
	# Файлы и переходы идут по обычным часам при любой скорости боя.
	var now := Time.get_ticks_usec()
	_advance((now - _last_tick) / 1000000.0)
	_last_tick = now


func _advance(delta: float) -> void:
	if _muted or _target == "silent":
		return
	var gain := move_toward(_gain, PAUSE_GAIN if _paused else 1.0, delta * 4.0)
	var changing := _blend < 1.0
	if changing:
		var seconds := _duration if _target == _current.theme else 0.12
		_blend = minf(1.0, _blend + delta / seconds)
		# В конце файла даём предыдущей записи самой послать finished.
		if _blend >= 1.0 and (_previous.theme != _current.theme or _target != _current.theme):
			_previous.release_track()
	if changing or _gain != gain:
		_gain = gain
		_current.set_gain(sin(_blend * PI * 0.5) * gain)
		_previous.set_gain(cos(_blend * PI * 0.5) * gain)
	_current.advance_score(delta)
	_previous.advance_score(delta)
	if _blend < 1.0:
		return
	if _target != _current.theme:
		_start()
	elif _current.stream != null:
		var left := _current.stream.get_length() - _current.get_playback_position()
		if left > 0.0 and left <= FADE_SECONDS:
			_start(left)
