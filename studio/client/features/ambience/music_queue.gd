extends RefCounted

const ROOT := "res://assets/music/"
var _rng := RandomNumberGenerator.new()
var _bag: Array[String] = []
var _last := ""


# В PCK может остаться только импортированный ресурс с перенаправлением.
static func _available(path: String) -> bool:
	if not ResourceLoader.exists(path, "AudioStreamOggVorbis"):
		return false
	# В рабочей папке .import может появиться раньше самого результата импорта.
	if FileAccess.file_exists(path) and FileAccess.file_exists(path + ".import"):
		var metadata := ConfigFile.new()
		if metadata.load(path + ".import") == OK:
			return FileAccess.file_exists(metadata.get_value("remap", "path", ""))
	return true


func next(theme: String) -> AudioStreamOggVorbis:
	if theme != "home":
		var path := ROOT + theme + ".ogg"
		return load(path) as AudioStreamOggVorbis if _available(path) else null
	if _bag.is_empty():
		for i in range(1, 4):
			var path := ROOT + "yard_%02d.ogg" % i
			if _available(path):
				_bag.append(path)
	while not _bag.is_empty():
		var pick := _rng.randi_range(0, _bag.size() - 1)
		if _bag.size() > 1 and _bag[pick] == _last:
			pick = (pick + 1) % _bag.size()
		var path: String = _bag.pop_at(pick)
		var clip := load(path) as AudioStreamOggVorbis
		if clip != null:
			_last = path
			return clip
	return null
