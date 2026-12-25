extends RefCounted
## Best solo times per difficulty and the last result, in a small file beside
## the solo save. Tests get the same temporary folder that SoloSave uses.

const FILE_NAME := "solo-records.json"
const MAX_BYTES := 64 * 1024
const STORY := preload("res://scripts/main/match_story.gd")


## Stores a finished match at once, so a reload cannot lose it. Returns what the
## card shows: {"best": seconds, "previous": seconds or -1, "is_new": bool}.
static func finish(won: bool, seconds: float, difficulty: int, match_mode: int) -> Dictionary:
	var data: Dictionary = _read()
	var key: String = "%d:%d" % [match_mode, difficulty]
	var previous: float = float(data.best.get(key, -1.0))
	var is_new: bool = won and (previous < 0.0 or seconds < previous)
	if is_new:
		data.best[key] = seconds
	data.last = {"won": won, "seconds": seconds, "seen": false}
	_write(data)
	return {"best": seconds if is_new else previous, "previous": previous, "is_new": is_new}


## Under the difficulty keys: his best time there, what is still to be beaten once
## he has won on the level below, else nothing.
static func best_line(difficulty: int, match_mode: int) -> String:
	var best: Dictionary = _read().best
	var key: String = "%d:%d" % [match_mode, difficulty]
	if best.has(key):
		return "Your best: %s." % STORY.clock(best[key])
	return "Not beaten yet." if best.has("%d:%d" % [match_mode, difficulty - 1]) else ""


static func mark_seen() -> void:
	var data: Dictionary = _read()
	if not data.last.is_empty() and not data.last.seen:
		data.last.seen = true
		_write(data)


## The last result if its card never opened, else {}. Reported only once.
static func take_unseen() -> Dictionary:
	var last: Dictionary = _read().last
	if last.is_empty() or last.seen:
		return {}
	mark_seen()
	return last


static func file_path() -> String:
	return "" if SoloSave.SLOTS.is_empty() else SoloSave.SLOTS[0].get_base_dir().path_join(FILE_NAME)


static func _read() -> Dictionary:
	var path: String = file_path()
	for candidate: String in [path, path + ".bak"]:
		var data: Dictionary = _parse(candidate)
		if not data.is_empty():
			return data
	return {"best": {}, "last": {}}


static func _parse(path: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ) if FileAccess.file_exists(path) else null
	if file == null or file.get_length() > MAX_BYTES:
		return {}
	var parser := JSON.new()
	if parser.parse(file.get_buffer(file.get_length()).get_string_from_utf8()) != OK or not parser.data is Dictionary:
		return {}
	var raw: Dictionary = parser.data
	if not raw.get("best") is Dictionary:
		return {}
	var best: Dictionary = {}
	for key: Variant in raw.best:
		var seconds: Variant = raw.best[key]
		if seconds is float and is_finite(seconds) and seconds > 0.0:
			best[str(key)] = seconds
	var last: Variant = raw.get("last")
	if not last is Dictionary or not last.get("won") is bool or not last.get("seen") is bool or not last.get("seconds") is float:
		last = {}
	return {"best": best, "last": last}


static func _write(data: Dictionary) -> void:
	var path: String = file_path()
	if path.is_empty():
		return
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify(data))
	file.close()
	if _parse(path + ".tmp").is_empty():
		return
	# Never replace a good backup with a damaged file.
	if not _parse(path).is_empty():
		DirAccess.rename_absolute(path, path + ".bak")
	DirAccess.rename_absolute(path + ".tmp", path)
