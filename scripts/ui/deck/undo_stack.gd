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
		_entries.pop_front()
	changed.emit()


## Undoes the newest action. Returns its label, or "" when there was none.
func pop() -> String:
	if _entries.is_empty():
		return ""
	var entry: Dictionary = _entries.pop_back()
	changed.emit()
	if (entry["callback"] as Callable).is_valid():
		(entry["callback"] as Callable).call()
	return entry["label"]


func remove(key: StringName) -> void:
	if _drop(key):
		changed.emit()


func clear() -> void:
	if not _entries.is_empty():
		_entries.clear()
		changed.emit()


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
