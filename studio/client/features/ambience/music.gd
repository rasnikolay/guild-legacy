extends Node

# Собственная партитура. Каждая строка задаёт восемь долей, ноль — пауза.
# При перемене места доигрываем такт. Остатки нот затихают естественно.
const Mixer := preload("res://features/sound/mixer.gd")
const YARD := [
	[50, 0, 69, 74, 0, 65, 0, 67],
	[48, 0, 0, 64, 71, 0, 67, 0],
	[43, 62, 0, 0, 69, 67, 0, 64],
	[45, 0, 60, 0, 64, 0, 0, 0],
	[50, 0, 69, 76, 0, 65, 72, 0],
	[53, 0, 0, 69, 67, 0, 64, 0],
	[47, 62, 0, 65, 0, 69, 0, 62],
	[48, 0, 67, 0, 64, 0, 0, 0],
]
const HALL := [
	[38, 0, 57, 50, 0, 65, 64, 0],
	[41, 0, 60, 53, 0, 57, 0, 67],
	[40, 0, 59, 52, 0, 62, 0, 0],
	[45, 0, 57, 48, 0, 64, 0, 60],
	[38, 0, 57, 50, 0, 69, 65, 0],
	[36, 0, 55, 48, 0, 62, 0, 59],
	[43, 0, 62, 55, 0, 64, 0, 60],
	[45, 0, 57, 52, 0, 0, 0, 0],
]
const RATE := 16000
var _voices: Array[AudioStreamPlayer] = []
var _pluck: AudioStreamWAV
var _pad: AudioStreamWAV
var _next := 0.0
var _beat := 0
var _bar := 0
var _place := "silent"
var _pending := "silent"
var _gain := 1.0


func _ready() -> void:
	set_process(false)
	for i in 12:
		var voice := AudioStreamPlayer.new()
		Mixer.route(voice, Mixer.MUSIC)
		add_child(voice)
		_voices.append(voice)


# Два коротких тембра в памяти. Плавная огибающая на обоих концах каждого звука.
static func _timbre(soft: bool) -> AudioStreamWAV:
	var length := 2.4 if soft else 1.6
	var attack := 0.24 if soft else 0.014
	var base := 110.0 if soft else 293.6648
	var samples := PackedByteArray()
	samples.resize(2 * int(length * RATE))
	for i in int(length * RATE):
		var t := float(i) / RATE
		var phase := TAU * base * t
		var envelope := smoothstep(0.0, attack, t) * (1.0 - smoothstep(length * 0.55, length, t))
		var wave := sin(phase)
		if soft:
			wave += 0.36 * sin(phase * 2.004) + 0.18 * sin(phase * 3.0)
		else:
			envelope *= exp(-2.2 * t)
			wave += 0.32 * sin(phase * 2.0) + 0.24 * sin(phase * 4.01) * exp(-6.0 * t)
		samples.encode_s16(i * 2, int(wave * envelope * 18800))
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate = RATE
	clip.data = samples
	return clip


func play_place(place: String, silent: bool) -> void:
	_pending = place
	if silent or place == "silent":
		set_process(false)
		_place = "silent"
		_next = 0.0
		_beat = 0
		_bar = 0
		if silent:
			for voice in _voices:
				voice.stop()
		return
	if _pluck == null:
		_pluck = _timbre(false)
		_pad = _timbre(true)
	set_process(true)


func set_paused(value: bool) -> void:
	_gain = 0.38 if value else 1.0


func _process(delta: float) -> void:
	_next -= delta
	if _next > 0.0:
		return
	if _beat == 0 and _pending != _place:
		_place = _pending
		_bar = 0
	var hall := _place == "dungeon"
	var score: Array = HALL if hall else YARD
	var pitch: int = score[_bar][_beat]
	if pitch != 0:
		_note(pitch, _beat == 0, -19.0 if _beat == 0 else -21.0)
		if _beat == 0:
			_note(pitch + 7, true, -27.0)
	_next = maxf(-0.06, _next) + (0.32 if hall else 0.42)
	_beat = (_beat + 1) % 8
	if _beat == 0:
		_bar = (_bar + 1) % score.size()


func _note(pitch: int, soft: bool, volume: float) -> void:
	for voice in _voices:
		if not voice.playing:
			voice.stream = _pad if soft else _pluck
			voice.pitch_scale = pow(2.0, (pitch - (45 if soft else 62)) / 12.0)
			voice.volume_db = volume + linear_to_db(_gain)
			voice.play()
			return
