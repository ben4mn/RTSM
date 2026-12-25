class_name UndoStack
extends RefCounted
## What can still be taken back, newest first. Time stands still in a pause.

signal changed

const LIMIT := 5
const SECONDS := 8.0

var _entries: Array[Dictionary] = []


## `callback` takes no arguments and does the undoing. A second push with the
## same `key` replaces the first, for an action that keeps growing. The entry
## goes as soon as `still_possible` (no arguments) says false.
func push(label: String, seconds: float, callback: Callable, key: StringName = &"", still_possible: Callable = Callable()) -> void:
	if key != &"":
		_drop(key)
	_entries.push_back({"label": label, "left": seconds, "callback": callback, "key": key, "still_possible": still_possible})
	if _entries.size() > LIMIT:
		# One without an end, a tap that waits, does not make room for the others.
		_entries.remove_at(maxi(0, _entries.find_custom(func(entry: Dictionary) -> bool: return is_finite(entry["left"]))))
	changed.emit()


## Undoes the newest action. Returns its label, or "" when nothing was undone:
## there was none, its callback is gone, or the callback returned false. One
## that returns nothing counts as done.
func pop() -> String:
	if _entries.is_empty():
		return ""
	var entry: Dictionary = _entries.pop_back()
	changed.emit()
	var callback: Callable = entry["callback"]
	if not callback.is_valid():
		return ""
	var answer: Variant = callback.call()
	return "" if answer is bool and not answer else str(entry["label"])


func rename(key: StringName, label: String) -> void:
	for entry: Dictionary in _entries:
		if entry["key"] == key and entry["label"] != label:
			entry["label"] = label
			changed.emit()


func has(key: StringName) -> bool:
	return _entries.any(func(entry: Dictionary) -> bool: return entry["key"] == key)


## Where this one stands, counted from the oldest, or -1.
func place_of(key: StringName) -> int:
	return _entries.find_custom(func(entry: Dictionary) -> bool: return entry["key"] == key)


## The newest was ordered earlier than the others: it goes back to `place`, so
## that a thumb already on its way to Undo takes back what it read there.
func sink_newest(place: int) -> void:
	if place >= 0 and place < _entries.size() - 1:
		_entries.insert(place, _entries.pop_back())
		changed.emit()


func remove(key: StringName) -> void:
	if _drop(key):
		changed.emit()


func clear() -> void:
	if not _entries.is_empty():
		_entries.clear()
		changed.emit()


## The entry itself, to tell with `is_same()` whether another one is on top.
func newest() -> Dictionary:
	return {} if _entries.is_empty() else _entries.back()


func newest_label() -> String:
	return "" if _entries.is_empty() else str(_entries.back()["label"])


func size() -> int:
	return _entries.size()


func tick(seconds: float) -> void:
	var before: int = _entries.size()
	for entry: Dictionary in _entries:
		entry["left"] = float(entry["left"]) - seconds
	_entries = _entries.filter(func(entry: Dictionary) -> bool:
		return entry["left"] > 0.0 and (not entry["still_possible"].is_valid() or entry["still_possible"].call()))
	if _entries.size() != before:
		changed.emit()


func _drop(key: StringName) -> bool:
	var before: int = _entries.size()
	_entries = _entries.filter(func(entry: Dictionary) -> bool: return entry["key"] != key)
	return _entries.size() != before
